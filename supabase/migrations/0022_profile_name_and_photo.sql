-- Run this in the Supabase SQL editor after 0021_fix_reminder_policy.sql.
-- Adds columns, functions, a storage bucket and its policies: safe to run on a live project. Take a production backup first.
--
-- A profile name and photo. Both are set through functions (profiles stay read-only for clients).
-- Photos live in the private `avatars` bucket at `<user id>/avatar.jpg`: only you can change yours,
-- and only you and people connected to you can see it. Emails are never shown to anyone else.

alter table public.profiles add column if not exists display_name text;
alter table public.profiles add column if not exists avatar_path text;
alter table public.profiles drop constraint if exists profiles_display_name_length;
alter table public.profiles add constraint profiles_display_name_length
  check (display_name is null or char_length(display_name) between 1 and 50);

-- ---------------------------------------------------------------- your profile

drop function if exists public.my_profile();
create function public.my_profile()
returns table (username text, discoverable boolean, display_name text, avatar_path text)
language sql security definer stable set search_path = public as $$
  select p.username, p.discoverable, p.display_name, p.avatar_path from profiles p where p.id = auth.uid();
$$;

-- Blank clears the name. Returns what was saved.
create or replace function public.set_display_name(p_name text)
returns text
language plpgsql security definer set search_path = public as $$
declare
  v_name text := nullif(btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g')), '');
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  if v_name is not null and char_length(v_name) > 50 then
    raise exception 'Names can be up to 50 characters';
  end if;
  update profiles set display_name = v_name where id = auth.uid();
  return v_name;
end;
$$;

-- Points your profile at your uploaded photo, or clears it. Only your own folder is accepted.
create or replace function public.set_avatar(p_has_photo boolean)
returns text
language plpgsql security definer set search_path = public as $$
declare
  v_path text := case when p_has_photo then auth.uid()::text || '/avatar.jpg' end;
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  update profiles set avatar_path = v_path where id = auth.uid();
  return v_path;
end;
$$;

-- Name and photo of everyone you're connected to, for showing their photo on your side.
create or replace function public.connected_profiles()
returns table (user_id uuid, display_name text, avatar_path text)
language sql security definer stable set search_path = public as $$
  select p.id, p.display_name, p.avatar_path
  from connections c
  join profiles p on p.id = case when c.user_a = auth.uid() then c.user_b else c.user_a end
  where auth.uid() in (c.user_a, c.user_b) and c.user_b is not null;
$$;

-- Friend requests and new friends use your name when you've set one.
create or replace function public.sender_label(p_user uuid)
returns text
language sql security definer stable set search_path = public as $$
  select coalesce(
    (select case
       when p.display_name is not null and p.username is not null then p.display_name || ' (@' || p.username || ')'
       when p.username is not null then '@' || p.username
     end
     from profiles p where p.id = p_user),
    'Someone');
$$;
revoke all on function public.sender_label(uuid) from public, anon, authenticated;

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
    values (v_me, coalesce((select coalesce(display_name, username) from profiles where id = v_request.sender_id), 'Friend'),
            v_request.sender_id, v_request.connection_id);
  end if;

  update friend_requests set status = 'accepted', responded_at = now() where id = v_request.id;
  return v_request.connection_id;
end;
$$;

revoke all on function public.my_profile() from public;
revoke all on function public.set_display_name(text) from public;
revoke all on function public.set_avatar(boolean) from public;
revoke all on function public.connected_profiles() from public;
grant execute on function public.my_profile() to authenticated;
grant execute on function public.set_display_name(text) to authenticated;
grant execute on function public.set_avatar(boolean) to authenticated;
grant execute on function public.connected_profiles() to authenticated;

-- ---------------------------------------------------------------- photo storage

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 1048576, array['image/jpeg'])
on conflict (id) do update
  set public = false, file_size_limit = 1048576, allowed_mime_types = array['image/jpeg'];

drop policy if exists "Upload your own photo" on storage.objects;
create policy "Upload your own photo" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg');

drop policy if exists "Replace your own photo" on storage.objects;
create policy "Replace your own photo" on storage.objects
  for update to authenticated
  using (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg')
  with check (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg');

drop policy if exists "Delete your own photo" on storage.objects;
create policy "Delete your own photo" on storage.objects
  for delete to authenticated
  using (bucket_id = 'avatars' and name = auth.uid()::text || '/avatar.jpg');

-- You and the people connected to you can see your photo.
drop policy if exists "See your and your friends' photos" on storage.objects;
create policy "See your and your friends' photos" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'avatars'
    and (
      name = auth.uid()::text || '/avatar.jpg'
      or exists (
        select 1 from public.connections c
        where c.user_b is not null and auth.uid() in (c.user_a, c.user_b)
          and name = (case when c.user_a = auth.uid() then c.user_b else c.user_a end)::text || '/avatar.jpg'
      )
    )
  );
