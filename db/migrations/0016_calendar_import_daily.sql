-- 0016_calendar_import_daily.sql
-- Run the calendar import every day at 20:00 UTC instead of Mondays at 07:00.
--
-- The expotential-calendar refresh is scheduled for Mondays 05:00 UTC, but
-- GitHub starts scheduled workflows late: every run from 31 Aug to 30 Nov 2026
-- began between 09:49 and 16:22 UTC. A Monday 07:00 import therefore read the
-- previous week's data/shows.json every time. The import is an idempotent
-- upsert, so running it daily is safe; an evening run picks up Monday's
-- refresh the same day, and also any refresh that is triggered by hand.
select cron.unschedule('calendar-import-weekly');
select cron.schedule('calendar-import-daily', '0 20 * * *', $$ select public.calendar_import_run(); $$);
