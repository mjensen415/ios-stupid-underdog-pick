import Foundation

// SUP Pro team history: how a team has done as an underdog and as a
// favorite, in SUP terms (a dog scores only by winning outright, and scores
// its line). Mirrors the web's src/lib/teamHistory.ts; pure Foundation so it
// is unit-tested without the app.
//
// Lines: closing line when we have one, else the latest line, home-relative
// (negative = home favored). No line or a pick'em (0) counts for the record
// but not as dog or favorite. Matching is by team name: older seasons have
// game rows without team ids.

/// Week the Pro tools look at: the current week, or the postseason (all bowls
/// + CFP are stored as week 100 + CFBD postseason week 1 = 101) once the
/// regular season is over. Same rule as the web's src/lib/proWeek.ts.
enum ProWeek {
  static let postseason = 101

  static func week(current: Int, regularSeasonOver: Bool) -> Int {
    regularSeasonOver ? postseason : current
  }

  static func isPostseason(_ week: Int?) -> Bool { (week ?? 0) > 100 }

  /// "Week 9", or "Bowl season".
  static func label(_ week: Int) -> String { isPostseason(week) ? "Bowl season" : "Week \(week)" }

  /// "this week" / "this bowl season", for copy.
  static func period(_ week: Int?) -> String { isPostseason(week) ? "this bowl season" : "this week" }
}

struct HistGame: Equatable, Identifiable {
  let id: String
  let season: Int
  let week: Int
  let postseason: Bool
  let home: String
  let away: String
  let homePoints: Int?
  let awayPoints: Int?
  /// Home-relative: negative = home favored. Nil = no line.
  let spread: Double?
  let startTime: Date
  let final: Bool
  /// Bowl / CFP name for postseason games.
  let event: String?
}

enum TeamRole: Equatable { case dog, fav, none }

struct TeamGame: Equatable, Identifiable {
  var id: String { game.id }
  let game: HistGame
  let opp: String
  let home: Bool
  /// Team-relative: +7 = 7-point dog, -7 = 7-point favorite. Nil = no line / pick'em.
  let line: Double?
  let role: TeamRole
  /// "W" / "L" once final.
  let result: String?
  let pf: Int?
  let pa: Int?
  /// What a SUP pick on this team scored: the line, if it was the dog and won outright.
  let supPts: Double
  /// Model chance the dog wins outright (spread -> win %, sigma 13). Nil unless the team was the dog.
  let dogWinProb: Double?
}

struct RoleRecord: Equatable {
  let games: Int
  let wins: Int
  let losses: Int
  let points: Double
  let avgLine: Double?
  let expectedWins: Double
  let bigGames: Int
  let bigWins: Int
}

struct TeamSummary: Equatable {
  let team: String
  let dog: RoleRecord
  let fav: RoleRecord
}

enum TeamHistory {
  /// 1 - Phi(line / 13): the web's cfbInsights.baseWin.
  static func baseWin(_ line: Double) -> Double { 0.5 * erfc(line / 13 / 2.0.squareRoot()) }

  static func teamGames(_ team: String, _ games: [HistGame]) -> [TeamGame] {
    var out: [TeamGame] = []
    for g in games {
      let home = g.home == team
      guard home || g.away == team else { continue }
      var line: Double? = nil
      if let s = g.spread, s != 0 { line = home ? s : -s }
      let role: TeamRole = line == nil ? .none : (line! > 0 ? .dog : .fav)
      let pf = home ? g.homePoints : g.awayPoints
      let pa = home ? g.awayPoints : g.homePoints
      var result: String? = nil
      if g.final, let pf, let pa, pf != pa { result = pf > pa ? "W" : "L" }
      out.append(TeamGame(
        game: g, opp: home ? g.away : g.home, home: home, line: line, role: role, result: result, pf: pf, pa: pa,
        supPts: role == .dog && result == "W" ? line! : 0,
        dogWinProb: role == .dog ? baseWin(line!) : nil))
    }
    return out.sorted { $0.game.startTime > $1.game.startTime }
  }

  static func roleRecord(_ games: [TeamGame], _ role: TeamRole) -> RoleRecord {
    let g = games.filter { $0.role == role && $0.result != nil }
    let wins = g.filter { $0.result == "W" }.count
    let lines = g.map { abs($0.line ?? 0) }
    let big = g.filter { abs($0.line ?? 0) >= 10 }
    return RoleRecord(
      games: g.count, wins: wins, losses: g.count - wins,
      points: role == .dog ? g.reduce(0) { $0 + $1.supPts } : 0,
      avgLine: lines.isEmpty ? nil : lines.reduce(0, +) / Double(lines.count),
      expectedWins: role == .dog ? g.reduce(0) { $0 + ($1.dogWinProb ?? 0) } : 0,
      bigGames: big.count, bigWins: big.filter { $0.result == "W" }.count)
  }

  static func overall(_ games: [TeamGame], season: Int? = nil) -> (wins: Int, losses: Int) {
    let g = games.filter { $0.result != nil && (season == nil || $0.game.season == season) }
    let w = g.filter { $0.result == "W" }.count
    return (w, g.count - w)
  }

  static func summarize(_ team: String, _ games: [HistGame]) -> TeamSummary {
    let tg = teamGames(team, games)
    return TeamSummary(team: team, dog: roleRecord(tg, .dog), fav: roleRecord(tg, .fav))
  }

  static func wl(_ w: Int, _ l: Int) -> String { "\(w)–\(l)" }

  /// "As a dog: 4–7, +38 pts". Nil when the team was never a dog.
  static func dogLine(_ s: TeamSummary?) -> String? {
    guard let s, s.dog.games > 0 else { return nil }
    let pts = (s.dog.points * 10).rounded() / 10
    let p = pts.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(pts)) : String(format: "%.1f", pts)
    return "As a dog: \(wl(s.dog.wins, s.dog.losses))" + (pts > 0 ? ", +\(p) pts" : "")
  }
}
