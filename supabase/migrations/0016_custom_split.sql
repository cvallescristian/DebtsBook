-- Run this in the Supabase SQL editor after 0015_shared_expense_groups.sql.
-- Additive only (new nullable columns, a widened check): safe to run on a live project.
-- Take a production backup first. Apply to staging, test, then production.
--
-- Custom split: instead of "split equally" or "the full amount", the expense records exactly how
-- much the person who didn't pay owes the one who did. `owed_amount` holds that amount and is only
-- set when split_type = 'custom'. It's the same number for both members of a connection; each
-- app reads it from its own side (paid_by_user_id / paid_by_me says who's owed).
--
-- Apply before shipping a build that sends owed_amount: that build writes and reads the column on
-- every sync, and the sync shows as failed against a project without it.
-- Older builds read split_type 'custom' as 'equally'.

alter table public.expenses add column if not exists owed_amount numeric;
alter table public.personal_expenses add column if not exists owed_amount numeric;

alter table public.personal_expenses drop constraint if exists personal_expenses_split_type_check;
alter table public.personal_expenses add constraint personal_expenses_split_type_check
  check (split_type in ('equally', 'fullAmount', 'custom'));

-- A custom split needs an amount between zero and the expense amount.
alter table public.expenses drop constraint if exists expenses_owed_amount_check;
alter table public.expenses add constraint expenses_owed_amount_check
  check (split_type <> 'custom' or (owed_amount is not null and owed_amount >= 0 and owed_amount <= amount));

alter table public.personal_expenses drop constraint if exists personal_expenses_owed_amount_check;
alter table public.personal_expenses add constraint personal_expenses_owed_amount_check
  check (split_type <> 'custom' or (owed_amount is not null and owed_amount >= 0 and owed_amount <= amount));
