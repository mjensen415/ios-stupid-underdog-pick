-- LOCAL SUPABASE ONLY. Seeds postseason contest data for the iOS end-to-end
-- run (UITests/ContestPickUITests.swift + manual screenshots). Never run this
-- against production.
--
-- Needs: the local stack loaded with the prod schema + postseason migrations
-- (which seed the three 2026 contests as drafts), and three auth users made
-- first through the local auth admin API: e2e-player@sup.test,
-- rival-1@sup.test, rival-2@sup.test.
--
-- Result:
--   * 2026 Championship Week: CLOSED (cap 2 locally), two final games. e2e-player won one
--     (+10) and lost one.
--   * 2026 Bowl Games: forced OPEN (as on Tue Dec 8), cap set to 2 locally
--     so the cap is quick to hit. Five games: two this week, a CFP game on
--     Jan 1 and a bowl on Jan 9 (January games are season 2026), and one
--     already kicked off. e2e-player has no bowl picks; rivals have some.
--   * Group "E2E Crew" (e2e-player owner + rival-1) with its own bowl cap of 3.
--   psql -v ON_ERROR_STOP=1 -f scripts/e2e/seed_contest_e2e.sql
\set ON_ERROR_STOP on
begin;

create temp table u as
select (select id from auth.users where email = 'e2e-player@sup.test') as me,
       (select id from auth.users where email = 'rival-1@sup.test')    as r1,
       (select id from auth.users where email = 'rival-2@sup.test')    as r2;
do $$ begin
  if (select me is null or r1 is null or r2 is null from u) then
    raise exception 'create the three local test users first';
  end if;
end $$;

insert into public.profiles (user_id, display_name, has_onboarded, is_public)
select me, 'E2E Player', true, true from u union all
select r1, 'Rival One', true, true from u union all
select r2, 'Rival Two', true, true from u
on conflict do nothing;

-- Teams (real names and logo URLs, fake ids).
create temp table t (k text primary key, id uuid default gen_random_uuid(), school text, nick text, logo text);
insert into t (k, school, nick, logo) values
 ('tol','Toledo','Rockets','Toledo_Rockets_logo-300x300.png'),
 ('buf','Buffalo','Bulls','Buffalo_Bulls_logo-300x300.png'),
 ('ucla','UCLA','Bruins','UCLA_Bruins-300x300.png'),
 ('ind','Indiana','Hoosiers','Indiana_Hoosiers_logo-300x300.png'),
 ('tex','Texas','Longhorns','Texas_Longhorns_logo-300x300.png'),
 ('uga','Georgia','Bulldogs','Georgia_Bulldogs_logo-300x300.png'),
 ('wake','Wake Forest','Demon Deacons','Wake_Forest_Demon_Deacons_logo-300x300.png'),
 ('mia','Miami','Hurricanes','Miami_Hurricanes_logo-300x300.png'),
 ('unt','North Texas','Mean Green','North_Texas_Mean_Green_logo-300x300.png'),
 ('utsa','UTSA','Roadrunners',null);
insert into public.teams (id, name, short_name, sport, school_name, team_name, display_short, logo_url)
select id, school, left(school, 4), 'cfb', school, nick, school,
       case when logo is null then 'https://a.espncdn.com/combiner/i?img=/i/teamlogos/ncaa/500/2636.png&w=200&h=200'
            else 'https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/' || logo || '?width=200&height=200&resize=contain' end
from t;

-- Games. Spreads are home-relative: negative = home favored (away is the dog).
create temp table gm (k text primary key, id uuid default gen_random_uuid(), contest text, away text, home text,
                      start timestamptz, spread numeric, notes text, cfp boolean default false, season_type text, week int);
insert into gm (k, contest, away, home, start, spread, notes, cfp, season_type, week) values
 ('cw1','cfb-2026-championship-week','tex','uga', now() + interval '1 hour', -10,  'SEC Championship', false, 'regular', 14),
 ('cw2','cfb-2026-championship-week','ind','ucla',now() + interval '1 hour',  14,  'Big Ten Championship', false, 'regular', 14),
 ('b1', 'cfb-2026-bowl-games','tol','buf',  now() + interval '1 day',   3.5, 'Gasparilla Bowl', false, 'postseason', 1),
 ('b2', 'cfb-2026-bowl-games','ucla','ind', now() + interval '2 days', -14,  'Las Vegas Bowl', false, 'postseason', 1),
 ('b3', 'cfb-2026-bowl-games','tex','uga',  '2027-01-01T21:00:00Z',    -6.5, 'Rose Bowl', true, 'postseason', 1),
 ('b4', 'cfb-2026-bowl-games','unt','utsa', '2027-01-09T00:30:00Z',     2.5, 'Frisco Bowl', false, 'postseason', 1),
 ('b5', 'cfb-2026-bowl-games','wake','mia', now() + interval '1 hour',  -3,  'Pinstripe Bowl', false, 'postseason', 1);
insert into public.games (id, sport, season, week, season_type, home_team_id, away_team_id, home_team, away_team,
                          start_time, status, latest_spread, cfbd_game_id, notes)
select gm.id, 'cfb', 2026, gm.week, gm.season_type, th.id, ta.id, th.school, ta.school, gm.start,
       'scheduled'::game_status, gm.spread, 991000000 + row_number() over (order by gm.k), gm.notes
from gm join t th on th.k = gm.home join t ta on ta.k = gm.away;

update public.contests set status = 'open' where id in ('cfb-2026-championship-week', 'cfb-2026-bowl-games');
-- Local caps: 2 for both, so Championship Week can hold a win and a loss.
update public.contests set default_picks_per_user = 2 where id in ('cfb-2026-championship-week', 'cfb-2026-bowl-games');
insert into public.contest_games (contest_id, game_id, is_cfp) select contest, id, cfp from gm;

-- Picks while every game is still in the future (the guard rejects picks
-- after kickoff), as postgres. locked_spread = the line when picked.
insert into public.contest_picks (contest_id, user_id, game_id, picked_team_id, locked_spread)
select 'cfb-2026-championship-week', u.me, gm.id, ta.id, gm.spread from u, gm join t ta on ta.k = gm.away where gm.k = 'cw1' union all
select 'cfb-2026-championship-week', u.me, gm.id, th.id, gm.spread from u, gm join t th on th.k = gm.home where gm.k = 'cw2' union all
select 'cfb-2026-championship-week', u.r1, gm.id, th.id, gm.spread from u, gm join t th on th.k = gm.home where gm.k = 'cw2' union all
select 'cfb-2026-bowl-games', u.r1, gm.id, th.id, gm.spread from u, gm join t th on th.k = gm.home where gm.k = 'b1' union all
select 'cfb-2026-bowl-games', u.r2, gm.id, ta.id, gm.spread from u, gm join t ta on ta.k = gm.away where gm.k = 'b5';

-- A group with its own cap of 3 for Bowl Games (set before any kickoff:
-- the cap freezes at the first one).
insert into public.groups (id, name, created_by, game_type, sport, is_private)
select '00000000-0000-0000-0000-00000000e2e0'::uuid, 'E2E Crew', me, 'underdog', 'cfb', true from u;
insert into public.group_members (group_id, user_id, role)
select '00000000-0000-0000-0000-00000000e2e0'::uuid, me, 'owner' from u union all
select '00000000-0000-0000-0000-00000000e2e0'::uuid, r1, 'member' from u;
insert into public.contest_group_settings (contest_id, group_id, picks_per_user)
values ('cfb-2026-bowl-games', '00000000-0000-0000-0000-00000000e2e0', 3);

-- Championship Week is over: Texas (+10) won outright, UCLA (+14) lost.
update public.games g set start_time = now() - interval '6 days', status = 'final',
       home_points = case gm.k when 'cw1' then 21 else 10 end,
       away_points = case gm.k when 'cw1' then 24 else 31 end
from gm where g.id = gm.id and gm.k in ('cw1','cw2');
update public.contests set status = 'closed' where id = 'cfb-2026-championship-week';
-- One bowl has kicked off.
update public.games g set start_time = now() - interval '1 hour', status = 'in_progress', home_points = 3, away_points = 7
from gm where g.id = gm.id and gm.k = 'b5';

insert into public.site_settings (key, value) values ('regular_season_over_cfb', 'true'::jsonb)
on conflict (key) do update set value = excluded.value;

-- Recompute whatever the leaderboard reads from finished games.
do $$
declare r record;
begin
  if exists (select 1 from pg_proc where proname = 'recompute_contest_scores') then
    perform public.recompute_contest_scores('cfb-2026-championship-week');
  end if;
end $$;

commit;
select id, status, default_picks_per_user from public.contests order by sort_order;
