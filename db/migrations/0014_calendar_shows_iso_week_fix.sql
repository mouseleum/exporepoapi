-- 0014_calendar_shows_iso_week_fix.sql
-- 0012 used extract(isoweek from ...), which Postgres doesn't have (the first
-- insert failed with: unit "isoweek" not recognized for type date). The ISO 8601
-- week number is extract(week from ...); iso_year (extract(isoyear ...)) was fine.
-- Recreates the two generated columns and their index. Applied while
-- calendar_shows was still empty.
alter table calendar_shows drop column iso_week_start, drop column iso_week_end;
alter table calendar_shows
  add column iso_week_start integer generated always as (extract(week from start_date)::integer) stored,
  add column iso_week_end   integer generated always as (extract(week from end_date)::integer) stored;
create index calendar_shows_iso_week_idx on calendar_shows (iso_year, iso_week_start);
