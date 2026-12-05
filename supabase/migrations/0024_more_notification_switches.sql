-- Run this in the Supabase SQL editor after 0023_shared_budgets.sql.
-- Adds columns only: safe to run on a live project. Take a production backup first.
--
-- Per-device switches for the pushes added in the redesign: friend requests, reminders and
-- shared budget changes. They default to true so devices registered by older builds keep
-- getting them. Read by the notify-activity Edge Function.
--
-- Apply before shipping a build that sends these columns: its device token upsert fails
-- against a table without them.

alter table public.device_tokens add column if not exists notify_friend_requests boolean not null default true;
alter table public.device_tokens add column if not exists notify_reminders boolean not null default true;
alter table public.device_tokens add column if not exists notify_budgets boolean not null default true;
