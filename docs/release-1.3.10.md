# 1.3.10 (26) release notes: Past seasons

1.3.10 adds a read-only archive of finished seasons. It's stacked on the 1.3.9 (25) branch (`feat/1.3.9-home-postseason`), so merge that PR first.

## What's in it

- **Where to find it:**
  - The contests hub ("All" on Home): a "Past seasons" section at the bottom.
  - The CFB leaderboard: the "Past seasons" tab.
  - Nothing on Home.
- **Season page:** "2026 CFB Season · Final", with three tabs.
  - **Standings:** final season standings for everyone. If you're in CFB groups, a menu switches to one group's board. Your row is highlighted.
  - **Weeks:** weeks 1–13, each showing the week's winner(s) and points, plus your pick and result (e.g. "Toledo · won, +3.5", "No pick").
    - Ties read "Tie: A and B", with names in alphabetical order.
    - A week where no dog won reads "Nobody cashed a dog".
  - **Champ Week:** shown only if that season has a Championship Week contest. It has the final leaderboard plus the dogs that won, with the same headline wording as the web.
- **Which seasons count as archived:**
  - Every earlier season with standings.
  - The current season, as soon as its `regular_season_over` flag is on, even while postseason contests are still open.
  - Nothing is hard-coded to 2026.

## Server data

No new RPCs, migrations or edge functions. The archive reads the same sources the web does:

| Tab | Source |
| --- | --- |
| Standings (everyone) | `get_season_leaderboard(p_season, p_sport)` |
| Standings (group) | `groups-leaderboard` edge function, `scope=season` |
| Weeks: winners | `leaderboard_week`, global rows only (`group_id is null`) |
| Weeks: my pick | `get_user_picks_history(p_user_id, p_season, p_sport)` |
| Names | `profiles` |
| Champ Week | `get_contests`, `get_contest_leaderboard`, `contest_games` + `v_games_named` (closing spread first, then the latest line) |

## Also fixed

`LeaderboardService.fetchWeek` now filters to global rows (`group_id is null`). Before, a weekly board could mix in group rows for the same user and week.

## Tests

- **Unit:** `SeasonArchiveTests` covers:
  - Which seasons are archived.
  - The page title.
  - Week winners, including ties and scoreless weeks.
  - My pick text.
  - Dog winners and the headline wording.
- **UI:** `BracketUITests/testPastSeasonsArchive` runs against the local stack seeded with `Scripts/e2e/seed_archive_e2e.sql`. It goes:
  1. Home has no archive entry.
  2. All → Past seasons → 2026.
  3. Global standings, then E2E Crew standings.
  4. Weeks: a win, a scoreless week, a tie, and "No pick".
  5. Champ Week.
- **Local stack note:** the group board needs the `groups-*` edge functions loaded into the local edge runtime (copy `supabase/functions` from `winner-circle-dev`).

Screenshots: `docs/screenshots/1.3.10-archive/`, on iPhone 17 Pro and on iPhone SE at the largest accessibility text size. Team names in the Weeks shots ("Nort", "Indi") are the local seed's 4-letter short names. Production `short_name` holds the full name.

## What's New (App Store)

Look back at finished seasons. Past seasons shows the final standings for everyone and for your groups, every week's winners with your pick and result, and how Championship Week ended. Free to play, always.
