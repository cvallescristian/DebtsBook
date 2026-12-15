-- Run this in the Supabase SQL editor after 0025_fixed_budgets.sql.
-- Adds nullable columns only: safe to run on a live project. Take a production backup first.
--
-- Paying in another currency. `amount` stays in the home currency everywhere, so balances,
-- splits and budgets don't change; these columns keep what was paid, the rate and the fee.
-- - Expenses (`expenses`, `personal_expenses`): foreign_amount, foreign_currency, exchange_rate,
--   fee_percent. All null for an expense paid in the home currency.
-- - Budgets (`expense_groups`, `shared_budgets`): currency_code and fee_percent, the currency
--   new expenses in the budget start in.
--
-- Apply before shipping a build that sends these columns: its pushes fail on a project without them.

alter table public.expenses add column if not exists foreign_amount numeric;
alter table public.expenses add column if not exists foreign_currency text;
alter table public.expenses add column if not exists exchange_rate numeric;
alter table public.expenses add column if not exists fee_percent numeric;

alter table public.personal_expenses add column if not exists foreign_amount numeric;
alter table public.personal_expenses add column if not exists foreign_currency text;
alter table public.personal_expenses add column if not exists exchange_rate numeric;
alter table public.personal_expenses add column if not exists fee_percent numeric;

alter table public.expense_groups add column if not exists currency_code text;
alter table public.expense_groups add column if not exists fee_percent numeric;

alter table public.shared_budgets add column if not exists currency_code text;
alter table public.shared_budgets add column if not exists fee_percent numeric;

-- Three-letter codes, positive amounts and rates, a fee under 100%.
alter table public.expenses drop constraint if exists expenses_foreign_check;
alter table public.expenses add constraint expenses_foreign_check check (
  (foreign_currency is null or foreign_currency ~ '^[A-Z]{3}$')
  and (foreign_amount is null or foreign_amount > 0)
  and (exchange_rate is null or exchange_rate > 0)
  and (fee_percent is null or (fee_percent >= 0 and fee_percent < 100)));

alter table public.personal_expenses drop constraint if exists personal_expenses_foreign_check;
alter table public.personal_expenses add constraint personal_expenses_foreign_check check (
  (foreign_currency is null or foreign_currency ~ '^[A-Z]{3}$')
  and (foreign_amount is null or foreign_amount > 0)
  and (exchange_rate is null or exchange_rate > 0)
  and (fee_percent is null or (fee_percent >= 0 and fee_percent < 100)));

alter table public.expense_groups drop constraint if exists expense_groups_currency_check;
alter table public.expense_groups add constraint expense_groups_currency_check check (
  (currency_code is null or currency_code ~ '^[A-Z]{3}$')
  and (fee_percent is null or (fee_percent >= 0 and fee_percent < 100)));

alter table public.shared_budgets drop constraint if exists shared_budgets_currency_check;
alter table public.shared_budgets add constraint shared_budgets_currency_check check (
  (currency_code is null or currency_code ~ '^[A-Z]{3}$')
  and (fee_percent is null or (fee_percent >= 0 and fee_percent < 100)));
