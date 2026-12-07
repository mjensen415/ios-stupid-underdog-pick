# 1.3.9 (24) release notes

1.3.9 adds the native CFP bracket. It's built on exactly what shipped as 1.3.8 (23): branch `feat/1.3.8-native-contests` at `889319b`. Build 24 has never been uploaded, so it's free to use.

**Deadline:** submit with an expedited review request by **Wed Dec 9**. Brackets lock **Fri Dec 18, 5:00 PM PT**.

## What's New (App Store)

Fill out your College Football Playoff bracket right in the app. Pick every round, from the first round to the national title, choose your champion, and set your tiebreaker. Your picks are saved as you go until you save the bracket. After the first kickoff, follow your results and the leaderboard, for everyone or just your groups. Free to play, always.

## Promotional text (optional, 170 characters max)

Fill out your CFP bracket in the app. Pick every round, choose your champion, and climb the leaderboard. Free to play, always.

## App Review notes

Paste into App Store Connect → version 1.3.9 → App Review Information → Notes. Use the existing review demo account in Sign-In Information (the credentials stay in App Store Connect, never in git). Before submitting, check that you can still sign in with it.

> Stupid Underdog Pick is a free college football pick'em game. There are no entry fees, no purchases, and no money is held or paid out. It is not betting advice.
>
> This update adds our College Football Playoff bracket contest. To reach it:
> 1. Sign in with the demo account above.
> 2. On the Home tab, tap "Fill out your CFP bracket" (or scroll to Postseason and tap "2026 CFP Bracket").
> 3. Pick a winner in each first-round game, then tap "Next round" to move through the quarterfinals, semifinals and national title.
> 4. Tap "Review bracket", enter a tiebreaker (total points in the title game), and tap "Save bracket".
> 5. "Leaderboard" (top right) shows the standings. Other players' brackets become visible after the first playoff game kicks off on December 18.
>
> Picks can be changed, and the bracket saved again, until December 18 at 5:00 PM Pacific. The demo account's picks don't affect anyone else.

**Server state during review:** `cfb-2026-cfp-bracket` must be **open** (seeds loaded) before you submit. Otherwise the reviewer sees no bracket.

## Expedited review request

Where: App Store Connect → Contact Us → App Review → Request an Expedited App Review. Choose "Time-sensitive event" if it's offered.

> Stupid Underdog Pick is a free college football pick'em game with no entry fees and no money involved. Version 1.3.9 adds our College Football Playoff bracket contest to the app. Brackets lock at the first playoff kickoff, on Friday, December 18 at 5:00 PM Pacific. After that, no one can enter or change a bracket. Today, iOS players can only fill out a bracket on our website. Without an expedited review, they can't fill one out in the app before it locks. Thank you for considering this request.

## Upload and submit

1. Open the server side:
   - Open the bracket (`cfb-2026-cfp-bracket` → `open`) once the seeds are final.
   - Live 1.3.8 handles this safely: it hides the bracket. See "Live 1.3.8 with the bracket open" below.
2. In `~/Desktop/Code Projects/ios-sup-postseason` on branch `feat/1.3.9-cfp-bracket`, run `xcodegen generate`, then open `Stupid Underdog Pick.xcodeproj`.
3. Check Signing & Capabilities: team 8HDX48DM4U, bundle `com.stupidunderdogpick.app`, version **1.3.9**, build **24**.
   - This is the SwiftUI app. Don't archive `winner-circle-dev/ios/App/App.xcodeproj`, the Capacitor shell that showed up as "App 1.0 (1)".
4. Choose scheme "Stupid Underdog Pick" and destination "Any iOS Device (arm64)", then Product → Archive.
5. In the Organizer, check the archive reads **Stupid Underdog Pick 1.3.9 (24)**. Then Distribute App → App Store Connect → Upload.
6. In App Store Connect:
   - Add a new iOS version **1.3.9** (the "+" next to iOS App). 1.3.8 is live, so it can't be edited.
   - Once processing finishes, select build 24.
   - Paste What's New and the App Review notes above, and check the demo account still signs in.
   - Submit for review, then file the expedited request.
7. Release: manual, or automatic after approval. Either works.
8. After approval:
   - Merge the web AASA PR (winner-circle-dev PR 103) so that website contest links open the app.
   - Optionally wait a week or two first, since people still on 1.3.8 get a silent no-op from those links.

## Live 1.3.8 with the bracket open

Checked Dec 6 against a local database with the bracket open, running the exact 1.3.8 build (`889319b`). Screenshots are in `docs/screenshots/1.3.8-live-bracket-open-check/`.

- **Contest list:** decodes fine. The bracket row has no nulls (in production too, where every field the model requires is `NOT NULL`).
- **Home:** Postseason shows Bowl Games only. No bracket card, and nothing about the web.
- **Postseason hub:** Bowl Games (Open) and Championship Week (Final). No bracket row.
- **`sup://contests/cfb-2026-cfp-bracket` and `sup://underdog/contests/...`:** nothing happens. The app stays where it was and stays signed in.
- **`https://stupidunderdogpick.com/contests/...`:** opens the website, because 1.3.8's AASA doesn't claim it.
- **After a relaunch:** still signed in, and the list still loads.

Nothing needs a server-side workaround.

## Server notes

- No new endpoints and no server changes. Same RPCs as the web.
- `get_contests` still hides open contests from builds 22 and earlier, using the User-Agent filter applied Dec 3. Builds 23 and later see everything, and 1.3.8 filters out kinds it can't play.
