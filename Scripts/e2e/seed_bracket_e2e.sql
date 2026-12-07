-- LOCAL SUPABASE ONLY. Never run against production.
-- CFP bracket fixtures for the iOS bracket UI tests and screenshots
-- (UITests/BracketUITests.swift, UITests/BracketScreenshotTests.swift).
--
--   psql ... -v mode=open   -f scripts/e2e/seed_bracket_e2e.sql   # unlocked: lock Fri Dec 18 5:00 PM PT
--   psql ... -v mode=locked -f scripts/e2e/seed_bracket_e2e.sql   # two R1 games final, lock passed
--   psql ... -v mode=draft  -f scripts/e2e/seed_bracket_e2e.sql   # back to draft (default local state)
--
-- The field is the real 2026 one (team rows match production's names and
-- logos). The four first-round games are made-up fixtures (cfbd 990001001-4).
\set ON_ERROR_STOP on
begin;
create temp table f(pid uuid, name text, short text, disp text, logo text, loc text, sport text, seed int) on commit drop;
insert into f values
('c559e927-d507-4bd0-b17c-991f9b7547d4','Georgia','Georgia',NULL,'https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Georgia_Bulldogs_logo-300x300.png?width=200&height=200&resize=contain','Athens, GA','cfb',1),
('86adeb7e-189a-4e78-b7d5-dca9b0685e6b','Utah','Utah',NULL,'https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Utah_Utes_logo-300x300.png?width=200&height=200&resize=contain','Salt Lake City, UT','cfb',2),
('117dd5a3-bb83-4cf1-abfb-29270ce157d7','Notre Dame','Notre Dame','Notre Dame','https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Notre_Dame_Fighting_Irish_logo-300x300.png?width=200&height=200&resize=contain','Notre Dame, IN','cfb',3),
('d7edc837-f133-4b5f-917e-70c486cc4f79','Wake Forest','Wake Forest','Wake Forest','https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Wake_Forest_Demon_Deacons_logo-300x300.png?width=200&height=200&resize=contain','Winston-Salem, NC','cfb',4),
('e5437536-2a06-41f3-afc1-a1adc4fa60fd','Texas','Texas',NULL,'https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Texas_Longhorns_logo-300x300.png?width=200&height=200&resize=contain','Austin, TX','cfb',5),
('388782a1-4f87-44d1-96b8-9c0990e9e6ff','Tennessee','Tennessee','Tennessee','https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Tennessee_Volunteers_logo-300x300.png?width=200&height=200&resize=contain','Knoxville, TN','cfb',6),
('80df0ec3-6ba7-4e98-bb4c-7195a2035262','Miami','Miami',NULL,'https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Miami_Hurricanes_logo-300x300.png?width=200&height=200&resize=contain','Miami Gardens, FL','cfb',7),
('79fa2955-91a8-4647-8ad4-1add256e48f1','BYU','BYU',NULL,'https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/BYU_Cougars_logo-300x300.png?width=200&height=200&resize=contain','Provo, UT','cfb',8),
('f1509b52-6ec1-4ee1-8f90-50617255f09a','Indiana','Indiana',NULL,'https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Indiana_Hoosiers_logo-300x300.png?width=200&height=200&resize=contain','Bloomington, IN','cfb',9),
('168a6ad2-ec1a-42e1-989e-3e0d2a10096b','Texas Tech','Texas Tech','Texas Tech','https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Texas_Tech_Red_Raiders_logo-300x300.png?width=200&height=200&resize=contain','Lubbock, TX','cfb',10),
('531bfe77-2666-43d9-b276-297d9e8157de','Iowa','Iowa',NULL,'https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Iowa_Hawkeyes_logo-300x300.png?width=200&height=200&resize=contain','Iowa City, IA','cfb',11),
('d5f06c40-d218-4f6b-a1e3-7e54353a2153','Boise State','Boise State','Boise State','https://fftsbjbeaxzdhtyieluk.supabase.co/storage/v1/render/image/public/team-logos/Boise_State_Broncos_Logo-300x300.png?width=200&height=200&resize=contain','Boise, ID','cfb',12);
alter table f add column lid uuid;
update f set lid = (select t.id from teams t where t.name = f.name limit 1);
insert into teams (id, name, short_name, display_short, logo_url, stadium_location, sport)
select pid, name, short, disp, logo, loc, sport from f where lid is null;
update f set lid = pid where lid is null;
update teams t set logo_url = f.logo, stadium_location = f.loc, display_short = coalesce(t.display_short, f.disp) from f where t.id = f.lid;
delete from bracket_seeds where contest_id = 'cfb-2026-cfp-bracket';
insert into bracket_seeds (contest_id, seed, team_id) select 'cfb-2026-cfp-bracket', seed, lid from f;


-- First-round fixtures, host = higher seed (cfbd 990001001-4).
delete from games where cfbd_game_id between 990001001 and 990001004;
insert into games (cfbd_game_id, season, week, week_number, sport, season_type, home_team_id, away_team_id,
                   start_time, start_time_tbd, status, picks_locked)
select 990001000 + n, 2026, 101, 101, 'cfb', 'postseason', h.team_id, a.team_id, t::timestamptz, false, 'scheduled', false
from (values (1, 8, 9,  '2026-12-19 01:00:00+00'),   -- Fri 5:00 PM PT: the first kickoff, so the lock
             (2, 5, 12, '2026-12-19 20:30:00+00'),   -- Sat 12:30 PM PT
             (3, 6, 11, '2026-12-20 00:00:00+00'),
             (4, 7, 10, '2026-12-20 03:30:00+00')) v(n, hs, aws, t)
join bracket_seeds h on h.contest_id = 'cfb-2026-cfp-bracket' and h.seed = v.hs
join bracket_seeds a on a.contest_id = 'cfb-2026-cfp-bracket' and a.seed = v.aws;

update contests set locks_at = '2026-12-19 01:00:00+00' where id = 'cfb-2026-cfp-bracket';

\if :{?mode}
\else
\set mode open
\endif
select :'mode' = 'locked' as is_locked, :'mode' = 'draft' as is_draft \gset
\if :is_locked
-- Lock passed: 8v9 and 5v12 kicked off a day ago and are final (Indiana and Texas win).
update games set start_time = now() - interval '1 day', status = 'final', picks_locked = true,
       home_points = case cfbd_game_id when 990001001 then 24 else 31 end,
       away_points = case cfbd_game_id when 990001001 then 27 else 17 end
 where cfbd_game_id in (990001001, 990001002);
update contests set locks_at = now() - interval '1 day', status = 'open' where id = 'cfb-2026-cfp-bracket';
\elif :is_draft
update contests set status = 'draft' where id = 'cfb-2026-cfp-bracket';
\else
update contests set status = 'open' where id = 'cfb-2026-cfp-bracket';
-- Fresh start for the pick flow test (the write guard only allows this while open and before the lock).
delete from bracket_picks where contest_id = 'cfb-2026-cfp-bracket';
delete from bracket_entries where contest_id = 'cfb-2026-cfp-bracket';
\endif
commit;
