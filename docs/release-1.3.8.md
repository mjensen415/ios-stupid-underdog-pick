# 1.3.8 (23) release notes

## What's New (App Store)

Postseason contests are now in the app. Make your Championship Week and Bowl Games picks right here, follow your picks, and check the leaderboard for everyone or for your groups. Pick underdogs, they have to win outright, and you get the spread when you picked.

## Expedited review request (App Store Connect → Contact Us → App Review → Request an Expedited App Review)

> Stupid Underdog Pick is a free college football pick'em game with no entry fees and no money involved. Our postseason contests are time-sensitive: the Bowl Games contest opens Tuesday, December 8, and picks lock at each game's kickoff. Version 1.3.8 lets players view the postseason contests and make their picks inside the app for the first time. Until now they had to use our website. Without an expedited review, iOS players will be unable to make postseason picks in the app during the contest window. Thank you for considering this request.

## Upload steps

1. In `~/Desktop/Code Projects/ios-sup-postseason` (branch `feat/1.3.8-native-contests`): `xcodegen generate`, then open `Stupid Underdog Pick.xcodeproj`.
2. Check Signing & Capabilities: team 8HDX48DM4U, version 1.3.8, build 23.
3. Scheme "Stupid Underdog Pick", destination "Any iOS Device (arm64)", Product → Archive.
4. Organizer → Distribute App → App Store Connect → Upload.
5. In App Store Connect, add build 23 to a new 1.3.8 version, paste the What's New above, submit for review, then file the expedited review request.

## Server notes

- No new endpoints and no server changes are needed for 1.3.8.
- `get_contests` hides open contests from builds 22 and earlier (applied Dec 3, PR winner-circle-dev #98). Build 23+ sees them normally.
- Bowl Games appears in the app on its own once its status is set to `open` on Dec 8.
- The CFP Bracket isn't native yet. The app doesn't list it, and nothing in the app links to the web for it (needs the owner's sign-off first).
