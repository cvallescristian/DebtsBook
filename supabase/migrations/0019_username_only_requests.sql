-- Run this in the Supabase SQL editor after 0018_request_rules_and_usernames.sql.
-- Replaces functions and adds a column and a table: safe to run on a live project.
-- Take a production backup first. Apply to staging, test, then production.
--
-- Friend requests go by @username only. No email is ever used to find someone or shown to anyone,
-- so nothing can reveal whether an email has an account. Usernames are public handles by choice:
--   * Sending needs your own username (the recipient sees "@you wants to connect").
--   * The sender sees "declined", and can't ask the same person again for 30 days.
--   * Autocomplete: prefix search from 3 characters, at most 5 results, usernames only, only people
--     who allow it (profiles.discoverable), never yourself or people you're already connected to,
--     and at most 60 searches an hour per account.

-- ---------------------------------------------------------------- profile settings

alter table public.profiles add column if not exists discoverable boolean not null default true;

create or replace function public.my_profile()
returns table (username text, discoverable boolean)
language sql security definer stable set search_path = public as $$
  select p.username, p.discoverable from profiles p where p.id = auth.uid();
$$;

create or replace function public.set_discoverable(p_discoverable boolean)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  update profiles set discoverable = coalesce(p_discoverable, true) where id = auth.uid();
end;
$$;

-- Senders are only ever shown by their @username.
create or replace function public.sender_label(p_user uuid)
returns text
language sql security definer stable set search_path = public as $$
  select coalesce('@' || (select username from profiles where id = p_user), 'Someone');
$$;
revoke all on function public.sender_label(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- sending

drop function if exists public.send_friend_request(uuid, text);

create or replace function public.create_friend_request(
  p_sender uuid, p_connection_id uuid, p_recipient uuid, p_email text, p_label text
)
returns void
language plpgsql security definer set search_path = public as $$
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
  if p_recipient = p_sender then
    raise exception 'That''s your own username';
  end if;
  if exists (
    select 1 from connections
    where (user_a = p_sender and user_b = p_recipient) or (user_a = p_recipient and user_b = p_sender)
  ) then
    raise exception 'You''re already connected to this person';
  end if;
  if exists (
    select 1 from friend_requests
    where sender_id = p_sender and recipient_id = p_recipient and status = 'declined'
      and responded_at > now() - interval '30 days'
  ) then
    raise exception 'They declined your last request. You can ask again in 30 days.';
  end if;

  -- One open request per connection, and per person you're asking.
  update friend_requests set status = 'cancelled', responded_at = now()
  where sender_id = p_sender and status = 'pending'
    and (connection_id = p_connection_id or recipient_id = p_recipient);

  insert into friend_requests (sender_id, recipient_email, recipient_id, connection_id, recipient_label)
  values (p_sender, '', p_recipient, p_connection_id, p_label);
end;
$$;
revoke all on function public.create_friend_request(uuid, uuid, uuid, text, text) from public, anon, authenticated;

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
  if not exists (select 1 from profiles where id = auth.uid() and username is not null) then
    raise exception 'Set your username first';
  end if;
  select id into v_recipient from profiles where lower(username) = v_name;
  if v_recipient is null then
    raise exception 'No one has that username';
  end if;
  perform create_friend_request(auth.uid(), p_connection_id, v_recipient, '', '@' || v_name);
end;
$$;

-- ---------------------------------------------------------------- reading

create or replace function public.my_friend_requests()
returns table (id uuid, sender_email text, created_at timestamptz)
language sql security definer stable set search_path = public as $$
  select r.id, sender_label(r.sender_id), r.created_at
  from friend_requests r
  where r.status = 'pending' and r.recipient_id = auth.uid() and r.sender_id <> auth.uid()
  order by r.created_at desc;
$$;

-- The latest request per connection, with its status (usernames are public, so "declined" is fine).
drop function if exists public.my_sent_friend_requests();
create or replace function public.my_sent_friend_requests()
returns table (id uuid, connection_id uuid, recipient_email text, status text)
language sql security definer stable set search_path = public as $$
  select r.id, r.connection_id, coalesce(r.recipient_label, ''), r.status
  from friend_requests r
  where r.sender_id = auth.uid() and r.status in ('pending', 'declined')
    and not exists (
      select 1 from friend_requests newer
      where newer.connection_id = r.connection_id and newer.created_at > r.created_at
    );
$$;

-- Same as 0017, except a new friend is named after the sender's username, never their email.
create or replace function public.accept_friend_request(p_request_id uuid, p_existing_friend_id uuid default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_request friend_requests;
begin
  select * into v_request from friend_requests
  where id = p_request_id and status = 'pending' and sender_id <> v_me and recipient_id = v_me
  for update;
  if v_request is null then
    raise exception 'This request is no longer available';
  end if;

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
    values (v_me, coalesce((select username from profiles where id = v_request.sender_id), 'Friend'),
            v_request.sender_id, v_request.connection_id);
  end if;

  update friend_requests set status = 'accepted', responded_at = now() where id = v_request.id;
  return v_request.connection_id;
end;
$$;

-- ---------------------------------------------------------------- autocomplete

create table if not exists public.username_searches (
  user_id uuid not null references public.profiles (id) on delete cascade,
  searched_at timestamptz not null default now()
);
create index if not exists username_searches_user_idx on public.username_searches (user_id, searched_at);
alter table public.username_searches enable row level security;
revoke all on public.username_searches from anon, authenticated;

-- Checks the caller and the hourly limit, and records the search. Not callable by clients directly.
create or replace function public.note_username_search(p_prefix text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  if p_prefix !~ '^[a-z0-9_]{3,20}$' then
    return;
  end if;
  delete from username_searches where user_id = auth.uid() and searched_at < now() - interval '1 hour';
  if (select count(*) from username_searches where user_id = auth.uid()) >= 60 then
    raise exception 'Too many searches. Try again in a while.';
  end if;
  insert into username_searches (user_id) values (auth.uid());
end;
$$;
revoke all on function public.note_username_search(text) from public, anon, authenticated;

drop function if exists public.search_usernames(text);
create function public.search_usernames(p_prefix text)
returns table (username text)
language sql security definer set search_path = public as $$
  select note_username_search(lower(trim(both '@ ' from coalesce(p_prefix, ''))));
  -- left() rather than LIKE, so "_" in a prefix is a literal underscore, not a wildcard.
  select p.username
  from profiles p
  where lower(trim(both '@ ' from coalesce(p_prefix, ''))) ~ '^[a-z0-9_]{3,20}$'
    and p.username is not null
    and p.discoverable
    and p.id <> auth.uid()
    and left(lower(p.username), length(lower(trim(both '@ ' from coalesce(p_prefix, ''))))) = lower(trim(both '@ ' from coalesce(p_prefix, '')))
    and not exists (
      select 1 from connections c
      where (c.user_a = auth.uid() and c.user_b = p.id) or (c.user_a = p.id and c.user_b = auth.uid())
    )
  order by p.username
  limit 5;
$$;

revoke all on function public.my_profile() from public;
revoke all on function public.set_discoverable(boolean) from public;
revoke all on function public.send_friend_request_to_username(uuid, text) from public;
revoke all on function public.my_friend_requests() from public;
revoke all on function public.my_sent_friend_requests() from public;
revoke all on function public.search_usernames(text) from public;
grant execute on function public.my_profile() to authenticated;
grant execute on function public.set_discoverable(boolean) to authenticated;
grant execute on function public.send_friend_request_to_username(uuid, text) to authenticated;
grant execute on function public.my_friend_requests() to authenticated;
grant execute on function public.my_sent_friend_requests() to authenticated;
grant execute on function public.search_usernames(text) to authenticated;
