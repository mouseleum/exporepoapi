-- 0013_calendar_import_schedule.sql
-- Runs the calendar sync inside Supabase every week, so no service key has to
-- live in GitHub, Vercel or anyone's .env.
--
-- pg_cron calls the calendar-import Edge Function (source in the
-- expotential-calendar repo, supabase/functions/calendar-import) every Monday
-- at 07:00 UTC, two hours after that repo's weekly refresh commits a new
-- data/shows.json. The function fetches the file, upserts calendar_shows and
-- links exhibitor-list events, using the service key from its own environment.
--
-- The call is authorised by a random token kept only in Vault under the name
-- `calendar_import_token`. Create it once (not in this file, which is committed):
--   select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'calendar_import_token');
-- Rotate: select vault.update_secret(id, <new value>) from vault.secrets where name = 'calendar_import_token';
--
-- Run it by hand:   select calendar_import_run();
-- Check the result: select * from calendar_scrape_runs order by started_at desc limit 5;

create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

-- The Edge Function asks this whether a caller's token is right. Service role
-- only; the token never leaves the database.
create function calendar_import_token_ok(p_token text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(p_token <> '' and p_token = (
    select decrypted_secret from vault.decrypted_secrets where name = 'calendar_import_token'
  ), false);
$$;
revoke execute on function calendar_import_token_ok(text) from public, anon, authenticated;
grant execute on function calendar_import_token_ok(text) to service_role;

-- Fires the import. Returns the pg_net request id; the response lands in
-- net._http_response and the outcome in calendar_scrape_runs.
create function calendar_import_run(p_dry_run boolean default false) returns bigint
language sql security definer set search_path = '' as $$
  select net.http_post(
    url := 'https://hihhgpzcklusonxnbfcn.supabase.co/functions/v1/calendar-import',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-import-token', (select decrypted_secret from vault.decrypted_secrets where name = 'calendar_import_token')
    ),
    body := jsonb_build_object('dry_run', p_dry_run),
    timeout_milliseconds := 150000
  );
$$;
revoke execute on function calendar_import_run(boolean) from public, anon, authenticated;

select cron.schedule('calendar-import-weekly', '0 7 * * 1', $$ select public.calendar_import_run(); $$);
