-- Run this in the Supabase SQL editor after 0026_foreign_currency.sql.
-- Additive only (new table, new nullable columns): safe to run on a live project. Take a production backup first.
--
-- Labels split one of your budgets (expense_groups) into parts, e.g. "Free to spend" into
-- Clothes, Fun and Skin care. A label belongs to one budget and never changes its limit.
-- - `budget_labels`: owner-only, soft-deleted like the other owner tables.
-- - `personal_expenses.label_id`: the label of a personal expense.
-- - `shared_expense_groups.label_id`: your label for a shared expense (each member keeps their own).
--
-- Apply before shipping a build that syncs labels: its pushes fail on a project without them.

create table if not exists public.budget_labels (
  id uuid primary key,
  owner_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  group_id uuid not null,
  name text not null check (char_length(name) between 1 and 40),
  color_name text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (id, owner_id),
  foreign key (group_id, owner_id) references public.expense_groups (id, owner_id) on delete cascade
);

alter table public.budget_labels enable row level security;
grant select, insert, update, delete on public.budget_labels to authenticated;
drop policy if exists "Owners manage their own rows" on public.budget_labels;
create policy "Owners manage their own rows" on public.budget_labels
  for all to authenticated
  using (owner_id = auth.uid()) with check (owner_id = auth.uid());
drop trigger if exists set_updated_at on public.budget_labels;
create trigger set_updated_at before insert or update on public.budget_labels
  for each row execute function public.set_updated_at();
create index if not exists budget_labels_owner_updated_idx on public.budget_labels (owner_id, updated_at);

alter table public.personal_expenses add column if not exists label_id uuid;
alter table public.personal_expenses drop constraint if exists personal_expenses_label_fk;
alter table public.personal_expenses add constraint personal_expenses_label_fk
  foreign key (label_id, owner_id) references public.budget_labels (id, owner_id) on delete set null (label_id);

alter table public.shared_expense_groups add column if not exists label_id uuid;
alter table public.shared_expense_groups drop constraint if exists shared_expense_groups_label_fk;
alter table public.shared_expense_groups add constraint shared_expense_groups_label_fk
  foreign key (label_id, owner_id) references public.budget_labels (id, owner_id) on delete set null (label_id);
