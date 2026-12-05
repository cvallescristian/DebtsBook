-- Run this in the Supabase SQL editor after 0022_profile_name_and_photo.sql.
-- Adds a table, a column, triggers and policies: safe to run on a live project. Take a production backup first.
--
-- Shared budgets: a limit two connected people plan together (e.g. groceries). Expenses shared
-- on that connection can be tagged to one, and its full amount counts. Both members can create,
-- edit and delete it; nobody else can see it. It goes away with the connection (disconnect).
-- Every change is logged in `activities` by a trigger, so the other person gets a push through
-- the existing notify-activity webhook.

create table if not exists public.shared_budgets (
  id uuid primary key default gen_random_uuid(),
  connection_id uuid not null references public.connections (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 40),
  limit_amount numeric(12, 2),
  period text not null check (period in ('week', 'month', 'year')),
  created_by uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- The limit is optional (null: it only tracks spending). Written as alters so this file can run
-- again on a project that applied an earlier draft with a required limit.
alter table public.shared_budgets alter column limit_amount drop not null;
alter table public.shared_budgets drop constraint if exists shared_budgets_limit_amount_check;
alter table public.shared_budgets add constraint shared_budgets_limit_amount_check
  check (limit_amount is null or (limit_amount > 0 and limit_amount < 10000000));
-- Icon and colour, the same choices as personal budgets (an SF Symbol and a GroupStyle colour name).
alter table public.shared_budgets add column if not exists icon_name text
  check (icon_name is null or char_length(icon_name) between 1 and 60);
alter table public.shared_budgets add column if not exists color_name text
  check (color_name is null or char_length(color_name) between 1 and 20);
create index if not exists shared_budgets_connection_idx on public.shared_budgets (connection_id);

alter table public.shared_budgets enable row level security;
grant select, insert, update, delete on public.shared_budgets to authenticated;

-- Only accepted connections (two members) can share a budget.
drop policy if exists "Connection members manage shared budgets" on public.shared_budgets;
create policy "Connection members manage shared budgets"
  on public.shared_budgets for all
  to authenticated
  using (exists (
    select 1 from public.connections c
    where c.id = shared_budgets.connection_id and c.user_b is not null and auth.uid() in (c.user_a, c.user_b)
  ))
  with check (exists (
    select 1 from public.connections c
    where c.id = shared_budgets.connection_id and c.user_b is not null and auth.uid() in (c.user_a, c.user_b)
  ));

-- Members can't move a budget to another connection or rewrite who created it.
create or replace function public.shared_budgets_guard()
returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.created_by := auth.uid();
    new.created_at := now();
  else
    new.connection_id := old.connection_id;
    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;
  new.name := btrim(new.name);
  new.updated_at := now();
  return new;
end;
$$;
drop trigger if exists shared_budgets_guard on public.shared_budgets;
create trigger shared_budgets_guard before insert or update on public.shared_budgets
  for each row execute function public.shared_budgets_guard();

-- ---------------------------------------------------------------- tagging expenses

alter table public.expenses add column if not exists shared_budget_id uuid
  references public.shared_budgets (id) on delete set null;

-- An expense can only be tagged to a budget of its own connection.
create or replace function public.expenses_shared_budget_check()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.shared_budget_id is not null and not exists (
    select 1 from shared_budgets b where b.id = new.shared_budget_id and b.connection_id = new.connection_id
  ) then
    raise exception 'That shared budget belongs to someone else';
  end if;
  return new;
end;
$$;
drop trigger if exists expenses_shared_budget_check on public.expenses;
create trigger expenses_shared_budget_check before insert or update of shared_budget_id, connection_id on public.expenses
  for each row execute function public.expenses_shared_budget_check();

-- ---------------------------------------------------------------- activity log

-- budgetCreated / budgetUpdated / budgetDeleted rows: expense_title holds the budget name and
-- amount its limit (0 without one). Skipped when the whole connection is being removed (disconnect).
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
  if tg_op = 'UPDATE' and new.name = old.name and new.limit_amount is not distinct from old.limit_amount and new.period = old.period then
    return new;
  end if;
  v_type := case tg_op when 'INSERT' then 'budgetCreated' when 'UPDATE' then 'budgetUpdated' else 'budgetDeleted' end;
  insert into activities (id, connection_id, type, expense_title, amount, actor_user_id, date)
  values (gen_random_uuid(), v_row.connection_id, v_type, v_row.name, coalesce(v_row.limit_amount, 0), auth.uid(), now());
  return v_row;
end;
$$;
revoke all on function public.shared_budgets_log() from public, anon, authenticated;
drop trigger if exists shared_budgets_log on public.shared_budgets;
create trigger shared_budgets_log after insert or update or delete on public.shared_budgets
  for each row execute function public.shared_budgets_log();
