-- Run this in the Supabase SQL editor after 0017_friend_requests_and_reminders.sql.
-- Additive (a column, functions) and replaces send_friend_request: safe to run on a live project.
-- Take a production backup first. Apply to staging, test, then production.
--
-- Friend request rules:
--   * You can't send a request to someone you're already connected to (you already know them).
--   * A new request to the same email or username cancels your older pending one.
--   * If 5 or more of your requests were declined in the last 30 days, you can't send new ones.
--
-- Usernames: an optional, unique @username people can be found by, exact match only (no search,
-- no listing). Opt-in, so only people who set one are findable this way. Set through set_username
-- (profiles is read-only for clients since 0017).

-- ---------------------------------------------------------------- usernames

alter table public.profiles add column if not exists username text;
create unique index if not exists profiles_username_unique on public.profiles (lower(username)) where username is not null;
alter table public.profiles drop constraint if exists profiles_username_format;
alter table public.profiles add constraint profiles_username_format
  check (username is null or username ~ '^[a-z0-9_]{3,20}$');

-- What the sender typed (an email or @username), shown back to them only.
alter table public.friend_requests add column if not exists recipient_label text;

-- Read by notify-activity to name the sender in the push.
grant select on public.profiles to service_role;

create or replace function public.my_username()
returns text
language sql security definer stable set search_path = public as $$
  select username from profiles where id = auth.uid();
$$;

create or replace function public.set_username(p_username text)
returns text
language plpgsql security definer set search_path = public as $$
declare
  v_name text := nullif(lower(trim(both '@ ' from coalesce(p_username, ''))), '');
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  if v_name is not null and v_name !~ '^[a-z0-9_]{3,20}$' then
    raise exception 'Use 3 to 20 letters, numbers or underscores';
  end if;
  begin
    update profiles set username = v_name where id = auth.uid();
  exception when unique_violation then
    raise exception 'That username is taken';
  end;
  return v_name;
end;
$$;

-- How a request's sender is shown to its recipient: their @username if they have one, otherwise
-- their confirmed email.
create or replace function public.sender_label(p_user uuid)
returns text
language sql security definer stable set search_path = public as $$
  select coalesce('@' || (select username from profiles where id = p_user), confirmed_email_of(p_user));
$$;
revoke all on function public.sender_label(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- sending, shared rules

-- Every send goes through here. Not callable by clients directly.
create or replace function public.create_friend_request(
  p_sender uuid, p_connection_id uuid, p_recipient uuid, p_email text, p_label text
)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_recipient uuid := p_recipient;
begin
  if (select count(*) from friend_requests where sender_id = p_sender and created_at > now() - interval '1 day') >= 20 then
    raise exception 'Too many requests today. Try again tomorrow.';
  end if;
  if (select count(*) from friend_requests
      where sender_id = p_sender and status = 'declined' and responded_at > now() - interval '30 days') >= 5 then
    raise exception 'Too many of your requests were declined. Try again later.';
  end if;
  if not exists (select 1 from connections where id = p_connection_id and user_a = p_sender and user_b is null) then
    raise exception 'This friend is already connected';
  end if;
  if v_recipient = p_sender then
    return;
  end if;
  -- Already connected to this person through another friend: say so, they know each other already.
  if v_recipient is not null and exists (
    select 1 from connections
    where (user_a = p_sender and user_b = v_recipient) or (user_a = v_recipient and user_b = p_sender)
  ) then
    raise exception 'You''re already connected to this person';
  end if;
  -- They declined you recently: keep it undelivered, so it looks like any other sent request.
  if v_recipient is not null and exists (
    select 1 from friend_requests
    where sender_id = p_sender and recipient_id = v_recipient and status = 'declined'
      and responded_at > now() - interval '30 days'
  ) then
    v_recipient := null;
  end if;

  -- One open request per connection, and per person you're asking.
  update friend_requests set status = 'cancelled', responded_at = now()
  where sender_id = p_sender and status = 'pending'
    and (connection_id = p_connection_id or recipient_label = p_label or (p_email <> '' and recipient_email = p_email));

  insert into friend_requests (sender_id, recipient_email, recipient_id, connection_id, recipient_label)
  values (p_sender, p_email, v_recipient, p_connection_id, p_label);
end;
$$;
revoke all on function public.create_friend_request(uuid, uuid, uuid, text, text) from public, anon, authenticated;

create or replace function public.send_friend_request(p_connection_id uuid, p_email text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_email text := lower(trim(p_email));
  v_recipient uuid;
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  if v_email is null or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Enter a valid email';
  end if;
  select u.id into v_recipient from auth.users u where lower(u.email) = v_email and u.email_confirmed_at is not null;
  perform create_friend_request(auth.uid(), p_connection_id, v_recipient, v_email, v_email);
end;
$$;

-- Usernames are public handles by choice, so "no one has that username" is fine to say.
create or replace function public.send_friend_request_to_username(p_connection_id uuid, p_username text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_name text := lower(trim(both '@ ' from coalesce(p_username, '')));
  v_recipient uuid;
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  select id into v_recipient from profiles where lower(username) = v_name;
  if v_recipient is null then
    raise exception 'No one has that username';
  end if;
  perform create_friend_request(auth.uid(), p_connection_id, v_recipient, '', '@' || v_name);
end;
$$;

-- ---------------------------------------------------------------- reading, with labels

create or replace function public.my_friend_requests()
returns table (id uuid, sender_email text, created_at timestamptz)
language sql security definer stable set search_path = public as $$
  select r.id, sender_label(r.sender_id), r.created_at
  from friend_requests r
  where r.status = 'pending'
    and r.sender_id <> auth.uid()
    and (
      r.recipient_id = auth.uid()
      or (r.recipient_id is null and r.recipient_email <> '' and r.recipient_email = confirmed_email_of(auth.uid())
          and not exists (
            select 1 from friend_requests d
            where d.sender_id = r.sender_id and d.recipient_id = auth.uid() and d.status = 'declined'
              and d.responded_at > now() - interval '30 days'))
    )
  order by r.created_at desc;
$$;

create or replace function public.my_sent_friend_requests()
returns table (id uuid, connection_id uuid, recipient_email text)
language sql security definer stable set search_path = public as $$
  select r.id, r.connection_id, coalesce(r.recipient_label, r.recipient_email)
  from friend_requests r
  where r.sender_id = auth.uid() and r.status in ('pending', 'declined')
    and not exists (
      select 1 from friend_requests newer
      where newer.connection_id = r.connection_id and newer.created_at > r.created_at
    );
$$;

revoke all on function public.my_username() from public;
revoke all on function public.set_username(text) from public;
revoke all on function public.send_friend_request(uuid, text) from public;
revoke all on function public.send_friend_request_to_username(uuid, text) from public;
revoke all on function public.my_friend_requests() from public;
revoke all on function public.my_sent_friend_requests() from public;
grant execute on function public.my_username() to authenticated;
grant execute on function public.set_username(text) to authenticated;
grant execute on function public.send_friend_request(uuid, text) to authenticated;
grant execute on function public.send_friend_request_to_username(uuid, text) to authenticated;
grant execute on function public.my_friend_requests() to authenticated;
grant execute on function public.my_sent_friend_requests() to authenticated;
