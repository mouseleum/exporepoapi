-- 0015_calendar_normalize_name.sql
-- Name matching now folds accents ("Elmässan" = "Elmassan") instead of
-- dropping accented letters. calendar_shows.name_normalized is written by the
-- import (expotential-calendar scripts/lib/calendar-rows.ts normalizeName);
-- this function is the same rule in SQL, for the other side of each
-- comparison: the search text in calendar_search_shows and the event names in
-- calendar_event_link_candidates. Keep the two in step.
-- Only replaces functions; no table or policy changes.

create function calendar_normalize_name(p text) returns text
language sql immutable parallel safe set search_path = '' as $$
  select regexp_replace(
    replace(replace(replace(replace(replace(replace(
      regexp_replace(normalize(lower(coalesce(p, '')), NFD), '[\u0300-\u036F]', '', 'g'),
      'ø', 'o'), 'æ', 'ae'), 'œ', 'oe'), 'ß', 'ss'), 'ł', 'l'), 'đ', 'd'),
    '[^a-z0-9]', '', 'g');
$$;
grant execute on function calendar_normalize_name(text) to anon, authenticated, service_role;

create or replace function calendar_search_shows(
  p_query          text    default null,
  p_countries      text[]  default null,
  p_cities         text[]  default null,
  p_industries     text[]  default null,
  p_date_from      date    default null,
  p_date_to        date    default null,
  p_iso_year       integer default null,
  p_week_from      integer default null,
  p_week_to        integer default null,
  p_min_exhibitors integer default null,
  p_date_status    text    default null,
  p_limit          integer default 25,
  p_offset         integer default 0
) returns jsonb
language sql stable security invoker set search_path = public, extensions as $$
  with q as (
    select nullif(calendar_normalize_name(p_query), '') as norm
  ),
  matched as (
    select s.*
    from calendar_shows s, q
    where (q.norm is null
           or s.name_normalized like '%' || q.norm || '%'
           or word_similarity(q.norm, s.name_normalized) >= 0.5)
      and (p_countries  is null or s.country_code = any (p_countries))
      and (p_cities     is null or lower(s.city) = any (select lower(c) from unnest(p_cities) c))
      and (p_industries is null or s.industries && p_industries)
      and (p_date_from  is null or coalesce(s.end_date, s.start_date) >= p_date_from)
      and (p_date_to    is null or s.start_date <= p_date_to)
      and (p_iso_year   is null or s.iso_year = p_iso_year)
      and (p_week_from  is null or s.iso_week_start >= p_week_from)
      and (p_week_to    is null or s.iso_week_start <= p_week_to)
      and (p_min_exhibitors is null or s.exhibitors_estimate >= p_min_exhibitors)
      and (p_date_status is null or s.date_status = p_date_status)
  )
  select jsonb_build_object(
    'total', (select count(*) from matched),
    'rows', coalesce((
      select jsonb_agg(r order by r.start_date nulls last, r.name)
      from (
        select id, name, series_key, edition_year, start_date, end_date,
               iso_week_start, iso_week_end, city, country_code, venue, industries,
               exhibitors_estimate, frequency, date_status, website, last_seen_at
        from matched
        order by start_date nulls last, name
        limit least(greatest(coalesce(p_limit, 25), 1), 50)
        offset greatest(coalesce(p_offset, 0), 0)
      ) r
    ), '[]'::jsonb)
  );
$$;

create or replace function calendar_event_link_candidates(p_threshold real default 0.6)
returns table (
  show_id uuid, show_name text, show_year integer, show_start_date date,
  event_id uuid, event_name text, event_year integer,
  similarity real, exact boolean
)
language sql stable security invoker set search_path = public, extensions as $$
  with e as (
    select ev.id, ev.name,
           coalesce(ev.year, substring(ev.name from '(?:19|20)\d{2}')::integer) as yr,
           regexp_replace(calendar_normalize_name(ev.name), '(19|20)\d{2}', '', 'g') as norm
    from events ev
  ),
  s as (
    select cs.id, cs.name, cs.edition_year, cs.start_date,
           regexp_replace(cs.name_normalized, '(19|20)\d{2}', '', 'g') as norm
    from calendar_shows cs
  )
  select s.id, s.name, s.edition_year, s.start_date,
         e.id, e.name, e.yr,
         extensions.similarity(s.norm, e.norm), s.norm = e.norm
  from s join e on e.yr = s.edition_year
  where s.norm = e.norm or extensions.similarity(s.norm, e.norm) >= p_threshold;
$$;
