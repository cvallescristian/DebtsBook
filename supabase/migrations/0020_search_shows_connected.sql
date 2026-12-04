-- Run this in the Supabase SQL editor after 0019_username_only_requests.sql.
-- Replaces one function: safe to run on a live project. Take a production backup first.
--
-- Username autocomplete also lists people you're already connected to, marked `connected`, so the
-- app can show "Already connected" instead of "No one found". You already know them, so this
-- reveals nothing new.

drop function if exists public.search_usernames(text);
create function public.search_usernames(p_prefix text)
returns table (username text, connected boolean)
language sql security definer set search_path = public as $$
  select note_username_search(lower(trim(both '@ ' from coalesce(p_prefix, ''))));
  -- left() rather than LIKE, so "_" in a prefix is a literal underscore, not a wildcard.
  select p.username,
    exists (
      select 1 from connections c
      where (c.user_a = auth.uid() and c.user_b = p.id) or (c.user_a = p.id and c.user_b = auth.uid())
    )
  from profiles p
  where lower(trim(both '@ ' from coalesce(p_prefix, ''))) ~ '^[a-z0-9_]{3,20}$'
    and p.username is not null
    and p.discoverable
    and p.id <> auth.uid()
    and left(lower(p.username), length(lower(trim(both '@ ' from coalesce(p_prefix, ''))))) = lower(trim(both '@ ' from coalesce(p_prefix, '')))
  order by p.username
  limit 5;
$$;

revoke all on function public.search_usernames(text) from public;
grant execute on function public.search_usernames(text) to authenticated;
