# Native CFP bracket, 1.3.9 (24): handoff, Dec 6 2026

Branch `feat/1.3.9-cfp-bracket`, built on what shipped as 1.3.8 (23): `feat/1.3.8-native-contests` at `889319b` (iOS PR 8). Nothing is merged, uploaded or submitted, and no production data was written. Release steps, What's New, App Review notes and the expedited text are in `docs/release-1.3.9.md`.

**Target:** submitted with an expedited review request by **Wed Dec 9**. Brackets lock **Fri Dec 18, 5:00 PM PT**.

## Status

| Item | State |
| --- | --- |
| Pick by round (R1, QF, SF, Title) | Done |
| Review and save, with tiebreaker | Done |
| After the lock: results, leaderboard, other brackets | Done |
| Hub row, Home "Fill out your CFP bracket" card | Done |
| Unsaved picks kept on the device, "Save or discard?" on leaving | Done (new) |
| Deep link `sup://contests/cfb-2026-cfp-bracket` | Done |
| Website contest links (universal links) | App side done. The web AASA change is winner-circle-dev PR 103, held until 1.3.9 is approved |
| Accessibility: VoiceOver labels, 48pt targets, Dynamic Type | Done, tested at AX5 on an iPhone SE |
| Web banners for supported contests | None left (removed in 1.3.8) |
| Web fallback (in-app browser with one-time token) | Not built, per your call. The proposal stays in `docs/proposal-web-fallback-handoff.md` |
| Version 1.3.9, build 24 | Done |

## Live 1.3.8 with the bracket open: safe

I ran the exact 1.3.8 build (`889319b`) against a local database with `cfb-2026-cfp-bracket` open:

- The contest list decodes.
- Home and the hub show no bracket and nothing about the web.
- Both `sup://` bracket links do nothing, and the user stays signed in.
- A relaunch is fine.

In production, every field 1.3.8's model requires is `NOT NULL` for the bracket row, and its lock time is set. **No server workaround is needed.** Details and screenshots are in `docs/release-1.3.9.md` and `docs/screenshots/1.3.8-live-bracket-open-check/`.

## What changed since the 1.3.8 (24) draft

- **Unsaved picks survive.** Picks and the tiebreaker are kept in UserDefaults, keyed by user and contest. They're restored on reopen, with "Unsaved picks restored. Save your bracket to keep them." The device copy is cleared by:
  - a successful save;
  - Discard;
  - the lock;
  - or a draft that matches the saved bracket.

  Leaving the bracket with unsaved changes asks "You have unsaved picks. Save or discard?", with Save, Discard and Keep editing. If Save fails, the review screen opens with the error.
- **Website contest links.** These reach 1.3.9 only after PR 103 deploys.
  - For the three contests it plays, the app opens the contest screen.
  - For any other contest, or a website link it doesn't handle, it reopens the same link in Safari with `?web=1`. The AASA excludes `?web=1`, so iOS can't hand it back to the app.
  - Sign-in callbacks are unaffected: they all use `sup://underdog`.
- **Large text.**
  - At accessibility sizes a picked team shows a checkmark instead of the "Picked" tag, which was breaking names mid-word.
  - The lock bar stacks instead of filling the screen.
- **Decoding.** A bracket pick's `bonus` is now optional. Production still sends it, but it has been 0 since M14.
- **Title game.** Mon Jan 25, 2027, Las Vegas (confirmed).

## Files

- New:
  - `Sources/Data/Models/Bracket.swift`: models, `BracketLogic`, `BracketDraftStore`
  - `Sources/Services/BracketService.swift`
  - `Sources/UI/Contests/Bracket/`
- Changed:
  - `Contest.swift`
  - `ContestsHubView.swift`
  - `HomeView.swift`
  - `AppState.swift`
  - `DeepLinkHandler.swift`
  - `project.yml` and `Info.plist` (1.3.9, build 24)
- Tests:
  - `Tests/Unit/BracketLogicTests.swift`
  - `UITests/BracketUITests.swift`
- Local-only seed: `Scripts/e2e/seed_bracket_e2e.sql` (`-v mode=open|locked|draft`). It has no production guard, so **never run it against production**.

## Test results (Dec 6, local Supabase)

- **Unit:** 121 run, 119 passed, 2 skipped, 0 failed. New since the last draft:
  - the draft store (per user, per contest, survives a relaunch, clears);
  - which picks to start with (a draft before the lock, the saved bracket after it, stale picks dropped);
  - the Safari URL for unhandled website links.
- **UI, bracket suite (each mode skips the other mode's tests):**

  | Device | Open: pick, save, restore | Open: unsaved picks and leave prompt | Locked |
  | --- | --- | --- | --- |
  | iPhone 17 Pro, default text | pass | pass | pass |
  | iPhone SE, AX5 text | pass | pass | pass |

  The new UI test:
  1. Changes a pick without saving and kills the app.
  2. Relaunches and checks the pick and the note came back.
  3. Checks Keep editing, then Discard (back to saved).
  4. Changes it again and leaves with Save.
  5. Relaunches and checks it was saved and nothing is left unsaved.
- **Web (PR 103):** Deno, 206 passed.

## Screenshots

`docs/screenshots/1.3.9-24-bracket/`: `pro-*` are from the iPhone 17 Pro, and `se-ax5-*` from the iPhone SE at AX5.

| Shot | Screen |
| --- | --- |
| 00 | Home with the "Fill out your CFP bracket" card |
| 01–04 | Pick by round: empty R1, R1 done, quarters, Title |
| 02b | Review after a partial save |
| 05–06 | Review and save, then saved |
| 07–10 | After the lock: my bracket, lower down, leaderboard, another player's bracket |
| 11 | Unsaved picks restored after the app was killed |
| 12 | "You have unsaved picks. Save or discard?" |

## iOS PRs 5, 7 and 8

| PR | What | Recommendation |
| --- | --- | --- |
| 8: 1.3.8 (23) native contests, stacked on 7 | Exactly what shipped as 1.3.8. Contains all of 5 and 7 | **Keep and merge.** Retarget it to `main` and merge, so `main` matches the App Store. 1.3.9 is stacked on it. |
| 7: 1.3.7 (22) banner overlap | Contained in 8 | **Close** once 8 is merged into `main`. |
| 5: 1.3.7 (20) postseason banner | Contained in 7 and 8. Its "make your picks on the web" banner was removed in 1.3.8 | **Close.** |

## Open questions for Matt

1. **Demo account.** The App Review notes point to the existing review account in App Store Connect. Is it still valid? I didn't create or change any account.
2. **PR order.** OK to retarget PR 8 to `main` and merge it, then close 5 and 7? After that, the 1.3.9 PR can be retargeted to `main` too.
3. **AASA timing.** Merge PR 103 right after 1.3.9 is approved, or wait a week or two? People still on 1.3.8 get a silent no-op from website bracket links.
4. **Shipped commit.** I assumed 1.3.8 (23) was archived from `889319b`, the head of PR 8. If it came from somewhere else, tell me and I'll rebase.
