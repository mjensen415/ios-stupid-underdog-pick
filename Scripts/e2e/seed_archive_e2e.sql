-- LOCAL SUPABASE ONLY. Seeds a finished 2026 CFB regular season for the
-- 1.3.10 season-archive UI test (UITests/SeasonArchiveUITests.swift) and
-- screenshots. Never run this against production.
--
-- Needs: seed_contest_e2e.sql already run (the three local users, the
-- cfb teams and the "E2E Crew" group). Safe to re-run: it removes its own
-- games (cfbd_game_id 992000001-992000026) and their picks first.
--
-- Result, weeks 1-13, two games a week, every game final:
--   game a: home team is the dog (+3.5); the dog wins in weeks 3, 6, 9, 12.
--   game b: away team is the dog (+6);   the dog wins in weeks 1, 5, 9, 13.
--   e2e-player picks game a's dog every week except week 7 (no pick).
--   rival-1 picks game b's dog every week. rival-2 picks game a's dog in even weeks.
-- So: week 1 rival-1 (6); week 2 nobody scores; week 3 e2e-player (3.5);
-- week 6 a tie (e2e-player and rival-2, 3.5 each); week 9 rival-1 (6) beats
-- e2e-player (3.5). Season: rival-1 24, e2e-player 14, rival-2 7.
--   psql -v ON_ERROR_STOP=1 -f Scripts/e2e/seed_archive_e2e.sql
\set ON_ERROR_STOP on
begin;

create temp table u as
select (select id from auth.users where email = 'e2e-player@sup.test') as me,
       (select id from auth.users where email = 'rival-1@sup.test')    as r1,
       (select id from auth.users where email = 'rival-2@sup.test')    as r2;
do $$ begin
  if (select me is null or r1 is null or r2 is null from u) then
    raise exception 'run seed_contest_e2e.sql first (needs the three local test users)';
  end if;
end $$;

-- Re-run: drop this seed's games and their picks.
delete from public.picks where game_id in (select id from public.games where cfbd_game_id between 992000001 and 992000026);
delete from public.games where cfbd_game_id between 992000001 and 992000026;

create temp table tm as
select id, school_name, row_number() over (order by school_name) - 1 as i
from public.teams where sport = 'cfb' and school_name is not null;

create temp table gw as
select gen_random_uuid() as id, w as week, k,
       case k when 'a' then 3.5 else -6 end::numeric as spread
from generate_series(1, 13) w, (values ('a'), ('b')) v(k);

insert into public.games (id, sport, season, week, season_type, home_team_id, away_team_id, home_team, away_team,
                          start_time, status, latest_spread, cfbd_game_id)
select gw.id, 'cfb', 2026, gw.week, 'regular', th.id, ta.id, th.school_name, ta.school_name,
       now() + interval '2 days', 'scheduled'::game_status, gw.spread,
       992000000 + gw.week * 2 - (case gw.k when 'a' then 1 else 0 end)
from gw
join tm th on th.i = ((gw.week * 4 + case gw.k when 'a' then 0 else 2 end) % (select count(*) from tm))
join tm ta on ta.i = ((gw.week * 4 + case gw.k when 'a' then 1 else 3 end) % (select count(*) from tm));

-- Picks while the games are still in the future (the dog of each game).
insert into public.picks (user_id, game_id, picked_team_id, season, week, sport)
select u.me, g.id, g.home_team_id, 2026, gw.week, 'cfb' from u, gw join public.games g on g.id = gw.id
 where gw.k = 'a' and gw.week <> 7
union all
select u.r1, g.id, g.away_team_id, 2026, gw.week, 'cfb' from u, gw join public.games g on g.id = gw.id
 where gw.k = 'b'
union all
select u.r2, g.id, g.home_team_id, 2026, gw.week, 'cfb' from u, gw join public.games g on g.id = gw.id
 where gw.k = 'a' and gw.week % 2 = 0;

-- Play the season: Saturdays from Sep 5, 2026.
update public.games g set
  start_time = timestamptz '2026-09-05 19:00:00+00' + (gw.week - 1) * interval '7 days',
  status = 'final', picks_locked = true,
  home_points = case when gw.k = 'a' and gw.week % 3 = 0 then 24
                     when gw.k = 'a' then 17
                     when gw.week % 4 = 1 then 20 else 31 end,
  away_points = case when gw.k = 'a' and gw.week % 3 = 0 then 21
                     when gw.k = 'a' then 27
                     when gw.week % 4 = 1 then 23 else 14 end
from gw where g.id = gw.id;

-- The local group needs a slug for groups-leaderboard.
update public.groups set slug = 'e2e-crew' where id = '00000000-0000-0000-0000-00000000e2e0' and slug is null;

insert into public.site_settings (key, value) values ('regular_season_over_cfb', 'true'::jsonb)
on conflict (key) do update set value = excluded.value;

commit;

select week, count(*) filter (where points > 0) as scorers, max(points) as top
from public.leaderboard_week where season = 2026 and sport = 'cfb' and group_id is null
group by week order by week;
