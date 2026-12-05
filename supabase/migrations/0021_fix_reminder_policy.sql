-- Run this in the Supabase SQL editor after 0020_search_shows_connected.sql.
-- Replaces one policy and adds a function: safe to run on a live project. Take a production backup first.
--
-- 0017's insert policy on reminders read reminders itself to enforce "one a day", which made Postgres
-- re-apply the table's policies inside its own check ("infinite recursion detected in policy"), so
-- every reminder was refused. The check now runs in a security-definer function, outside RLS.

-- Whether you sent a reminder on this connection in the last 20 hours. Only about your own reminders.
create or replace function public.reminded_recently(p_connection_id uuid)
returns boolean
language sql security definer stable set search_path = public as $$
  select exists (
    select 1 from reminders
    where connection_id = p_connection_id and sender_id = auth.uid()
      and created_at > now() - interval '20 hours'
  );
$$;
revoke all on function public.reminded_recently(uuid) from public, anon;
grant execute on function public.reminded_recently(uuid) to authenticated;

drop policy if exists "Members send at most one reminder a day" on public.reminders;
create policy "Members send at most one reminder a day" on public.reminders
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and exists (
      select 1 from connections c
      where c.id = connection_id and c.user_b is not null and auth.uid() in (c.user_a, c.user_b)
    )
    and not public.reminded_recently(connection_id)
  );
