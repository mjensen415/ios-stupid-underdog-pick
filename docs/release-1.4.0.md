# 1.4.0 (27) release notes: Pro bowl season + team history

1.4.0 brings two SUP Pro updates from the web (winner-circle-dev PR #108) to iOS. It's built on main (1.3.9 content, shipped as 1.3.9 (26)).

## What's in it

- **Underdog Board covers bowl season.** Once the regular season is over (`regular_season_over` from `get_current_context_ios`), the board reads the postseason, which is stored as week 101 (every bowl + CFP game). The header reads "Bowl season" and each row shows the bowl name.
- **Dog record on the board.** Under each dog: its record as an underdog over the last two seasons, plus the SUP points it would have paid ("As a dog: 4–7, +38 pts"). Tapping a row opens that team's history.
- **Team history (new, Pro only).** "Team history" in the Pro tools list:
  - **List:** every bowl and Playoff matchup, with both teams' dog and favorite records and the game's dog and line. There's also a search for any team.
  - **Team page:**
    - Record as a dog, with model-expected wins.
    - SUP points as a dog, if you'd picked them every time.
    - Record as a favorite, with upset losses.
    - Big-dog record (+10 or more).
    - The next or bowl game.
    - A game log for each of the last two seasons.
- **Non-Pro:** the same teaser as the other Pro tools. No prices and no upgrade or web links (App Store rules for this app).

## Server data

There are no new RPCs, migrations or edge functions. Everything reads tables a signed-in player can already read: `games`, `teams` and `market_latest`. History matches on school name, because older seasons have game rows without team ids. The math in `Sources/Core/TeamHistory.swift` mirrors the web's `src/lib/teamHistory.ts`.

## Not in iOS

Line alerts and group odds are web-only Pro tools, and they stay web-only. The web versions now cover bowl season.

## Tests

- `TeamHistoryTests` (unit): team-relative lines, dog-only SUP points, dog and favorite records, and the bowl-season week switch.
- `ProSnapshotTests`: adds `pro-08-team-history` and `pro-09-team-usc`.
- `TeamHistory.swift` and `TeamHistoryService.swift` were compiled with Swift 6.0.3 against supabase-swift on Linux, and the logic checks passed. The SwiftUI views were not compiled there (there's no SwiftUI on Linux), so build them in Xcode before submitting.
