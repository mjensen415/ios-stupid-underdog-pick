import Foundation

// Past seasons (1.3.10): a read-only "2026 CFB Season · Final" screen.
// Same server data as web (no new RPCs): get_season_leaderboard and the
// groups-leaderboard edge function for standings, leaderboard_week (global
// rows) for week winners, get_user_picks_history for my pick per week, and
// get_contests / get_contest_leaderboard / contest games for Championship
// Week. Everything here is pure and unit-tested.

enum SeasonArchive {
  /// Archived seasons, newest first. The current season counts once its
  /// regular-season-over flag is on (owner decision, Dec 7 2026: the flag
  /// alone, open postseason contests don't hold it back). Earlier seasons
  /// with standings always count. Never a future season.
  static func seasons(current: Int?, regularSeasonOver: Bool, withStandings: [Int]) -> [Int] {
    var set = Set(withStandings)
    if let current {
      set = set.filter { $0 < current }
      if regularSeasonOver { set.insert(current) }
    }
    return set.sorted(by: >)
  }

  /// "2026 CFB Season · Final".
  static func title(season: Int, sport: String) -> String {
    "\(season) \(sport == "nfl" ? "Pro Ball" : "CFB") Season · Final"
  }

  // MARK: Weeks

  /// A leaderboard_week row (global: group_id is null).
  struct WeekRow: Decodable, Equatable {
    let user_id: UUID
    let week: Int
    let points: Double
    let win: Int?
    let loss: Int?
  }

  struct WeekResult: Equatable, Identifiable {
    let week: Int
    /// Top score that week; 0 when nobody cashed a dog.
    let top: Double
    /// Everyone on the top score (ties share it). Empty when top is 0.
    let winners: [UUID]
    var id: Int { week }
  }

  /// One result per week that has any rows, in week order.
  static func weekResults(_ rows: [WeekRow]) -> [WeekResult] {
    Dictionary(grouping: rows, by: \.week).keys.sorted().map { week in
      let inWeek = rows.filter { $0.week == week }
      let top = inWeek.map(\.points).max() ?? 0
      guard top > 0 else { return WeekResult(week: week, top: 0, winners: []) }
      // Stable order for ties.
      let winners = inWeek.filter { $0.points == top }.map(\.user_id).sorted { $0.uuidString < $1.uuidString }
      return WeekResult(week: week, top: top, winners: winners)
    }
  }

  /// "Rival One", "Tie: A and B", "Nobody cashed a dog".
  static func winnersLabel(_ r: WeekResult, names: [UUID: String]) -> String {
    guard !r.winners.isEmpty else { return "Nobody cashed a dog" }
    let list = joinNames(r.winners.map { names[$0] ?? "A player" }
      .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
    return r.winners.count == 1 ? list : "Tie: \(list)"
  }

  enum MyWeek: Equatable {
    case noPick
    case won(team: String, points: Double)
    case lost(team: String)
    case pending(team: String)
  }

  /// My pick that week, from get_user_picks_history rows.
  static func myWeek(_ week: Int, history: [PickHistoryRow]) -> MyWeek {
    guard let p = history.first(where: { $0.week == week }) else { return .noPick }
    let team = p.pickedTeam.map { $0.shortName ?? $0.name } ?? "Your pick"
    guard p.isFinal else { return .pending(team: team) }
    if let w = p.winnerTeamId, w == p.pickedTeamId { return .won(team: team, points: p.awardedPoints) }
    return .lost(team: team)
  }

  static func myWeekText(_ m: MyWeek) -> String {
    switch m {
    case .noPick: return "No pick"
    case let .won(team, points): return "\(team) · won, +\(ContestLogic.fmtLine(points))"
    case let .lost(team): return "\(team) · lost"
    case let .pending(team): return "\(team) · pending"
    }
  }

  // MARK: Championship Week (same rules as web's landingState.ts)

  struct DogWinner: Equatable {
    let name: String
    let points: Double
  }

  /// Underdogs that won outright in finished games. Home-relative spread
  /// (positive = home is the dog), closing line first. Same as web's dogWinners().
  static func dogWinners(_ games: [ContestGame]) -> [DogWinner] {
    games.compactMap { g in
      guard g.status == "final", let spread = g.closing_spread ?? g.latest_spread, spread != 0,
            let hp = g.home_points, let ap = g.away_points, hp != ap else { return nil }
      let homeIsDog = spread > 0
      guard homeIsDog ? hp > ap : ap > hp else { return nil }
      return DogWinner(name: homeIsDog ? g.homeLabel : g.awayLabel, points: abs(spread))
    }
  }

  /// The headline for a finished contest. Same wording as web's winnerLine().
  static func winnerLine(_ rows: [ContestLeaderboardRow], dogs: [DogWinner]) -> (title: String, detail: String)? {
    let top = rows.filter { $0.rank == 1 }
    guard let first = top.first else { return nil }
    guard first.points > 0 else {
      if dogs.isEmpty { return ("No dog won outright", "Every favorite held on. Nobody scored this time.") }
      let list = joinNames(dogs.map { "\($0.name) (+\(ContestLogic.fmtLine($0.points)))" })
      let them = dogs.count == 1 ? "them" : dogs.count == 2 ? "either one" : "any of them"
      return ("Nobody cashed a dog", "\(list) won outright, but nobody picked \(them). Nobody scored this time.")
    }
    let p = ContestLogic.fmtLine(first.points)
    if top.count == 1 { return ("\(first.display_name) wins", "\(p) points") }
    return ("Tie: \(joinNames(top.map(\.display_name)))", "\(p) points each")
  }

  static func joinNames(_ names: [String]) -> String {
    if names.count <= 2 { return names.joined(separator: " and ") }
    return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
  }
}
