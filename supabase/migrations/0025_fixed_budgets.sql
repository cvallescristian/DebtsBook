-- Run this in the Supabase SQL editor after 0024_more_notification_switches.sql.
-- Adds columns and replaces one trigger function: safe to run on a live project. Take a production backup first.
--
-- Fixed budgets: one total that never repeats (a trip, a project) instead of a weekly, monthly
-- or yearly limit.
-- - Personal: `expense_groups.fixed_limit` and `fixed_start`. A fixed group has no `budgets` rows,
--   so older builds read it as a budget with no limit.
-- - Shared: `shared_budgets.is_fixed`. `period` keeps a valid value, so older builds read a fixed
--   shared budget as a monthly one.
--
-- Apply before shipping a build that sends these columns: its pushes fail on a project without them.

alter table public.expense_groups add column if not exists fixed_limit numeric(12, 2);
alter table public.expense_groups add column if not exists fixed_start timestamptz;
alter table public.expense_groups drop constraint if exists expense_groups_fixed_limit_check;
alter table public.expense_groups add constraint expense_groups_fixed_limit_check
  check (fixed_limit is null or (fixed_limit > 0 and fixed_limit < 10000000));

alter table public.shared_budgets add column if not exists is_fixed boolean not null default false;

-- Same as 0023, plus switching between fixed and a period counts as a change worth logging.
create or replace function public.shared_budgets_log()
returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_row shared_budgets := coalesce(new, old);
  v_type text;
begin
  if tg_op = 'DELETE' and not exists (select 1 from connections where id = old.connection_id) then
    return old;
  end if;
  if tg_op = 'UPDATE' and new.name = old.name and new.limit_amount is not distinct from old.limit_amount
     and new.period = old.period and new.is_fixed = old.is_fixed then
    return new;
  end if;
  v_type := case tg_op when 'INSERT' then 'budgetCreated' when 'UPDATE' then 'budgetUpdated' else 'budgetDeleted' end;
  insert into activities (id, connection_id, type, expense_title, amount, actor_user_id, date)
  values (gen_random_uuid(), v_row.connection_id, v_type, v_row.name, coalesce(v_row.limit_amount, 0), auth.uid(), now());
  return v_row;
end;
$$;
revoke all on function public.shared_budgets_log() from public, anon, authenticated;
