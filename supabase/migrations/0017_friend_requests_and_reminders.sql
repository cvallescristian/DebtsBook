-- Run this in the Supabase SQL editor after 0016_custom_split.sql.
-- Mostly additive (new tables, functions, a trigger on auth.users). It also removes clients' write
-- access to public.profiles; no app version writes profiles, so it's safe on a live project.
-- Take a production backup first. Apply to staging, test, then production.
--
-- Friend requests: connect by email instead of sharing a code. The sender's friend already has a
-- `connections` row (user_b null, like an unredeemed invite); accepting fills user_b and links both
-- friends rows, the same end state as redeem_invite.
--
-- Privacy: there is no search. A request is matched on the exact email only, and the sender is never
-- told whether that email has an account: unknown emails wait, and reach that person once they
-- sign up and confirm that email. Identity always comes from auth.users with a confirmed email, never from
-- profiles.email (which this migration also makes read-only). The table has no direct access at all (recipient_id would reveal an account), only the
-- functions below. Requests are rate-limited per sender, and a declined sender is silently ignored
-- for 30 days.
--
-- Reminders: a connected member can nudge the other about what they owe, at most once a day.
--
-- After running: add Database Webhooks (INSERT) on public.friend_requests and public.reminders
-- pointing at the notify-activity function, with the same x-webhook-secret header as the
-- activities webhook. Deploy the updated notify-activity function.

-- ---------------------------------------------------------------- identity

-- profiles.email used to be writable by its owner (0001's update policy). Nothing in the app writes
-- profiles, so clients lose write access, and the column follows auth.users instead.
revoke insert, update, delete on public.profiles from anon, authenticated;
drop policy if exists "Users manage their own profile" on public.profiles;

create or replace function public.sync_profile_email()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update profiles set email = new.email where id = new.id;
  return new;
end;
$$;

drop trigger if exists on_auth_user_email_changed on auth.users;
create trigger on_auth_user_email_changed
  after update of email on auth.users
  for each row when (old.email is distinct from new.email)
  execute function public.sync_profile_email();

-- The caller's own confirmed email, or null. The only source of "who am I" for requests.
create or replace function public.confirmed_email_of(p_user uuid)
returns text
language sql security definer stable set search_path = public, auth as $$
  select lower(u.email) from auth.users u where u.id = p_user and u.email_confirmed_at is not null;
$$;
revoke all on function public.confirmed_email_of(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- friend requests

create table if not exists public.friend_requests (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles (id) on delete cascade,
  recipient_email text not null,
  recipient_id uuid references public.profiles (id) on delete cascade,
  connection_id uuid not null references public.connections (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined', 'cancelled')),
  created_at timestamptz not null default now(),
  responded_at timestamptz
);

create unique index if not exists friend_requests_one_pending_per_connection
  on public.friend_requests (connection_id) where status = 'pending';
create index if not exists friend_requests_recipient_idx on public.friend_requests (recipient_id, status);
create index if not exists friend_requests_email_idx on public.friend_requests (recipient_email) where recipient_id is null;

-- No policies and no grants: clients can't read or write this table directly. Reading recipient_id
-- would tell a sender whether an email has an account, so every read and write goes through the
-- security-definer functions below, which only return what each side may see.
alter table public.friend_requests enable row level security;
revoke all on public.friend_requests from anon, authenticated;
drop policy if exists "Senders and recipients see their requests" on public.friend_requests;

create or replace function public.send_friend_request(p_connection_id uuid, p_email text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_sender uuid := auth.uid();
  v_email text := lower(trim(p_email));
  v_recipient uuid;
begin
  if v_sender is null then
    raise exception 'Not signed in';
  end if;
  if v_email is null or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Enter a valid email';
  end if;
  if (select count(*) from friend_requests where sender_id = v_sender and created_at > now() - interval '1 day') >= 20 then
    raise exception 'Too many requests today. Try again tomorrow.';
  end if;
  if not exists (select 1 from connections where id = p_connection_id and user_a = v_sender and user_b is null) then
    raise exception 'This friend is already connected';
  end if;

  -- auth.users enforces one account per email; only confirmed emails count.
  select u.id into v_recipient from auth.users u where lower(u.email) = v_email and u.email_confirmed_at is not null;
  -- Your own email: accept silently, nothing to send.
  if v_recipient = v_sender then
    return;
  end if;
  -- They declined you recently: keep it undelivered (no recipient, so no push and it never shows
  -- for them). The sender sees "Request sent" exactly as for any other email, so nothing leaks.
  if v_recipient is not null and exists (
    select 1 from friend_requests
    where sender_id = v_sender and recipient_id = v_recipient and status = 'declined'
      and responded_at > now() - interval '30 days'
  ) then
    v_recipient := null;
  end if;

  update friend_requests set status = 'cancelled', responded_at = now()
  where connection_id = p_connection_id and status = 'pending';

  insert into friend_requests (sender_id, recipient_email, recipient_id, connection_id)
  values (v_sender, v_email, v_recipient, p_connection_id);
end;
$$;

-- Incoming pending requests: addressed to you, or to your confirmed email before you had an account.
-- The sender is shown by their confirmed auth email, which they can't change at will.
create or replace function public.my_friend_requests()
returns table (id uuid, sender_email text, created_at timestamptz)
language sql security definer stable set search_path = public as $$
  select r.id, confirmed_email_of(r.sender_id), r.created_at
  from friend_requests r
  where r.status = 'pending'
    and r.sender_id <> auth.uid()
    and (
      r.recipient_id = auth.uid()
      or (r.recipient_id is null and r.recipient_email = confirmed_email_of(auth.uid())
          and not exists (
            select 1 from friend_requests d
            where d.sender_id = r.sender_id and d.recipient_id = auth.uid() and d.status = 'declined'
              and d.responded_at > now() - interval '30 days'))
    )
  order by r.created_at desc;
$$;

-- Your own open requests. Leaves out recipient_id, and shows declined ones as still sent, so the
-- sender can never tell an email with an account (which can decline) from one without.
create or replace function public.my_sent_friend_requests()
returns table (id uuid, connection_id uuid, recipient_email text)
language sql security definer stable set search_path = public as $$
  select r.id, r.connection_id, r.recipient_email
  from friend_requests r
  where r.sender_id = auth.uid() and r.status in ('pending', 'declined')
    and not exists (
      select 1 from friend_requests newer
      where newer.connection_id = r.connection_id and newer.created_at > r.created_at
    );
$$;

-- Accept: link to one of your existing (unconnected) friends, or create a new one.
create or replace function public.accept_friend_request(p_request_id uuid, p_existing_friend_id uuid default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_request friend_requests;
begin
  select * into v_request from friend_requests
  where id = p_request_id and status = 'pending' and sender_id <> v_me
    and (recipient_id = v_me or (recipient_id is null and recipient_email = confirmed_email_of(v_me)))
  for update;
  if v_request is null then
    raise exception 'This request is no longer available';
  end if;
  update friend_requests set recipient_id = v_me where id = v_request.id;

  update connections set user_b = v_me
  where id = v_request.connection_id and user_b is null;
  if not found then
    raise exception 'This request is no longer available';
  end if;

  update friends set linked_user_id = v_me
  where owner_id = v_request.sender_id and connection_id = v_request.connection_id;

  if p_existing_friend_id is not null then
    update friends set connection_id = v_request.connection_id, linked_user_id = v_request.sender_id
    where id = p_existing_friend_id and owner_id = v_me and connection_id is null and deleted_at is null;
    if not found then
      raise exception 'That friend is already connected to someone else';
    end if;
  else
    insert into friends (owner_id, name, linked_user_id, connection_id)
    values (v_me, split_part(coalesce(confirmed_email_of(v_request.sender_id), 'friend'), '@', 1), v_request.sender_id, v_request.connection_id);
  end if;

  update friend_requests set status = 'accepted', responded_at = now() where id = v_request.id;
  return v_request.connection_id;
end;
$$;

create or replace function public.decline_friend_request(p_request_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
begin
  update friend_requests set status = 'declined', responded_at = now(), recipient_id = auth.uid()
  where id = p_request_id and status = 'pending' and sender_id <> auth.uid()
    and (recipient_id = auth.uid() or (recipient_id is null and recipient_email = confirmed_email_of(auth.uid())));
end;
$$;

create or replace function public.cancel_friend_request(p_request_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
begin
  update friend_requests set status = 'cancelled', responded_at = now()
  where id = p_request_id and sender_id = auth.uid() and status in ('pending', 'declined');
end;
$$;

revoke all on function public.send_friend_request(uuid, text) from public;
revoke all on function public.my_friend_requests() from public;
revoke all on function public.my_sent_friend_requests() from public;
revoke all on function public.accept_friend_request(uuid, uuid) from public;
revoke all on function public.decline_friend_request(uuid) from public;
revoke all on function public.cancel_friend_request(uuid) from public;
grant execute on function public.send_friend_request(uuid, text) to authenticated;
grant execute on function public.my_friend_requests() to authenticated;
grant execute on function public.my_sent_friend_requests() to authenticated;
grant execute on function public.accept_friend_request(uuid, uuid) to authenticated;
grant execute on function public.decline_friend_request(uuid) to authenticated;
grant execute on function public.cancel_friend_request(uuid) to authenticated;

-- No sign-up trigger: a request to an email without an account matches that person once their
-- email is confirmed (my_friend_requests / accept check confirmed_email_of at read time).
drop trigger if exists on_profile_attach_friend_requests on public.profiles;
drop function if exists public.attach_friend_requests();

-- ---------------------------------------------------------------- reminders

create table if not exists public.reminders (
  id uuid primary key default gen_random_uuid(),
  connection_id uuid not null references public.connections (id) on delete cascade,
  sender_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  amount numeric not null check (amount > 0 and amount < 10000000),
  -- Sender-written text shown in a push: one short line, no line breaks.
  summary text not null default '' check (char_length(summary) <= 200 and summary !~ '[\r\n]'),
  created_at timestamptz not null default now()
);

create index if not exists reminders_connection_idx on public.reminders (connection_id, sender_id, created_at);

alter table public.reminders enable row level security;
grant select, insert on public.reminders to authenticated;

drop policy if exists "Members see their reminders" on public.reminders;
create policy "Members see their reminders" on public.reminders
  for select to authenticated
  using (exists (select 1 from connections c where c.id = connection_id and auth.uid() in (c.user_a, c.user_b)));

-- Only a member of an accepted connection, at most once every 20 hours per connection.
drop policy if exists "Members send at most one reminder a day" on public.reminders;
create policy "Members send at most one reminder a day" on public.reminders
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and exists (
      select 1 from connections c
      where c.id = connection_id and c.user_b is not null and auth.uid() in (c.user_a, c.user_b)
    )
    and not exists (
      select 1 from reminders r
      where r.connection_id = reminders.connection_id and r.sender_id = auth.uid()
        and r.created_at > now() - interval '20 hours'
    )
  );
