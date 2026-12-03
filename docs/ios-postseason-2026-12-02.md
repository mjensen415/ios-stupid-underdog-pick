# iOS postseason contests: handoff (1.3.7 → 1.3.8)

## TL;DR

- **1.3.8 (23) is ready to archive** from `feat/1.3.8-native-contests`. Postseason contests are native: hub, 1-to-N pick screen, My picks, leaderboards for everyone or per group. No new server endpoints.
- **The 1.3.7 "make your picks on the web" banner is gone** from the app. For the 1.3.7 builds already out, production `get_contests` stops reporting open contests to builds 22 and earlier (applied Dec 3, winner-circle-dev PR #98), so the banner no longer shows there either.
- **Bowl Games works with no app change** once its status is set to `open` on Tue Dec 8. Tested locally with it forced open.
- **Tests:** 97 unit tests (2 skipped, same as before), 0 failures. 4 of 4 end-to-end UI tests pass against a local Supabase.
- **Not done:** Phase 2 (native bracket) and the web-fallback token-exchange proposal. Nothing is merged or submitted.

## PRs

| PR | What | State |
|---|---|---|
| ios #7 | 1.3.7 (22) banner overlap fix (the build that's live) | open, not merged |
| ios (this PR) | 1.3.8 (23) native contests, stacked on #7 | open, not merged |
| winner-circle-dev #98 | Records the prod `get_contests` change (hide open contests from builds ≤ 22) | open, not merged; already applied to prod |

## What 1.3.8 does

- **Home:** a "Postseason" section lists open contests (native kinds only). The season-over block's button opens the in-app hub. Its copy no longer says "on the web".
- **Hub:** open contests first, then this postseason's finished ones. Each card shows Open/Final, dates, game count and picks.
- **Contest screen,** with three tabs and an Everyone / group picker:
  - **Picks:** "X of N picks used", games by local day, with bowl name, local kickoff time, DOG/FAV with the spread and a CFP tag. Each game shows one of: Pick, Picked + Remove, Locked, Started, Line soon, Won +X, No points. Picking and removing are one tap. Server errors show inline and as an alert, in the same words as web.
  - **My picks:** points, won, lost, pending, and each picked game with its date.
  - **Leaderboard:** rank, player, picks used, W–L and points. My row is highlighted and marked "(you)". Tapping a row opens the player's profile.
- **Caps:** the cap comes from `get_contest_state`, which already resolves group overrides, so it's the same as web. Group copy matches web: the group "uses your main picks" or "has its own pick count".
- **Refresh:** every 60 seconds while a contest is open on screen, and on pull to refresh.
- **Accessibility:**
  - Dynamic Type everywhere. Caps: intro text at AX1, tabs at xxxLarge, game rows at AX3, leaderboard at AX2. Each cap is set where the SE at AX5 broke.
  - VoiceOver labels on rows, picks, statuses and leaderboard rows.
  - 44pt tap targets.
- **Bracket:** the CFP Bracket (kind `bracket`) and unknown kinds aren't shown at all. No web link.

Same RPCs as web: `get_contests`, `contest_games` + `v_games_named` + `games.notes`, `get_contest_state`, `contest_add_pick`, `contest_remove_pick`, `get_contest_leaderboard`, plus the `groups-mine` edge function for the group list.

Not ported from web (follow-ups):
- "Copy my main picks" for groups with their own cap.
- Viewing other players' picks (`get_contest_picks`).
- Group owners setting a group's pick count.

## Tests

- **Unit (`Tests/Unit/ContestLogicTests.swift`, 30 tests):**
  - Decoding the real RPC and view shapes, including Postgres microsecond timestamps.
  - Underdog from the spread.
  - Every row state: open, cap reached, closed contest, no line, started, picked, locked, won at the locked spread, lost when the dog covered but lost, away-dog win.
  - Cap with group overrides.
  - Group eligibility, matching web's filter.
  - January games belong to season 2026: season-for-date, the hub in January, a Jan 9 game pickable in a 2026 contest, and the Dec–Jan date range.
  - Error copy.
- **UI (`UITests/ContestPickUITests.swift`):**
  - Tests: pick then unpick; cap blocks a third pick; a kicked-off game shows Started; the leaderboard highlights me.
  - Runs against a local Supabase only. They skip unless `TEST_RUNNER_SUP_E2E_*` variables point at localhost.
- **Bugs the end-to-end run caught, both fixed with tests added:**
  - Game rows failed to decode, because `is_cfp` and `notes` aren't on `v_games_named`.
  - Microsecond timestamps didn't parse.
- **Local setup:**
  - `supabase start` with the Dec 1 prod schema dump and every repo migration through #98.
  - Three local test users created through the local auth admin API.
  - Seed: `scripts/e2e/seed_contest_e2e.sql`. It forces Bowl Games open with a local cap of 2, makes Championship Week closed with a win and a loss, and adds a group with its own cap of 3.

## Screenshots (`docs/screenshots/1.3.8-23/`)

Four sets of 9: `se-*` (iPhone SE, default text), `se-ax5-*` (SE, largest accessibility text), `pro-*` (iPhone 17 Pro), `promax-*` (17 Pro Max).

| # | Screen |
|---|---|
| 01 | Home with the Postseason section |
| 02 | Hub |
| 03 | Bowl Games picks, nothing picked |
| 04 | After a pick |
| 05 | Later games, including the Jan 1 CFP game and a Jan 9 bowl |
| 06 | Bowl leaderboard |
| 07 | Championship Week (closed) results |
| 08 | My picks |
| 09 | Championship Week leaderboard |

All against local data. Production was never written to.

## Server dependencies

- None new for 1.3.8.
- Tue Dec 8: set Bowl Games to `open` (web admin). The app picks it up on its own.
- The prod `get_contests` filter (builds ≤ 22) can be removed once 1.3.7 is out of use.

## Phase 2 (not started)

- Native bracket: target 1.3.9.
- Token-exchange proposal for a signed-in in-app browser fallback: not investigated yet, so there's nothing to propose. Per the new rule, any web fallback needs Matt's sign-off before it ships.

## Open questions for Matt

1. **CFP Bracket in 1.3.8:** hide it entirely (current behavior), or show a "coming soon" card with no link?
2. **Tab or menu entry:** contests are reachable from Home only (Postseason section and season-over block). A sixth tab would push Settings into "More". OK to leave it on Home?
3. **Profile legal links** (About, Terms, Privacy, Responsible Gaming, Disclosures) open the website in an in-app Safari view. Keep them? They're web hand-offs under the new rule.
