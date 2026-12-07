import Foundation

// Postseason contests ("2026 Championship Week", "2026 Bowl Games"), native
// since 1.3.8. Same RPCs and rules as web (winner-circle-dev
// src/lib/api/contests.ts + src/pages/Contest.tsx): pick underdogs, they must
// win outright, points = the spread when you picked, N picks per contest,
// each locks at its own kickoff. The server enforces the cap, locks and the
// underdog rule; everything here only mirrors it so the UI never offers
// something that can only fail.

/// get_contests row. Only open/closed contests come back (never drafts).
struct Contest: Decodable, Identifiable, Equatable {
  let id: String
  let kind: String
  let name: String
  let season: Int
  let status: String
  let default_picks_per_user: Int
  let include_cfp: Bool
  let game_count: Int
  let first_kickoff: Date?
  let last_kickoff: Date?
  let sort_order: Int

  var isOpen: Bool { status == "open" }

  /// Kinds the app plays natively (the CFP bracket since 1.3.9).
  /// Anything else is left out of the app entirely: no web hand-off without
  /// the owner's sign-off.
  static let nativeKinds: Set<String> = ["championship_week", "bowl_season", "bracket"]
  var isNative: Bool { Self.nativeKinds.contains(kind) }
  var isBracket: Bool { kind == "bracket" }
  /// For a bracket, get_contests sends the lock time as first_kickoff.
  var bracketLockAt: Date? { isBracket ? first_kickoff : nil }
}

struct ContestPick: Decodable, Equatable {
  let game_id: UUID
  let picked_team_id: UUID
  /// Home-relative spread when the pick was made; its sign fixed the underdog.
  let locked_spread: Double
  let locked: Bool
}

/// get_contest_state / contest_add_pick / contest_remove_pick result.
struct ContestState: Decodable, Equatable {
  let contest_id: String
  let group_id: UUID?
  /// Null when the main entry is in use (no group, or a group on the default cap).
  let entry_group_id: UUID?
  let custom_cap: Bool
  let cap: Int
  let used: Int
  let first_kickoff: Date?
  let setting_locked: Bool
  let picks: [ContestPick]
}

/// A contest game: v_games_named + games.notes + contest_games.is_cfp.
struct ContestGame: Decodable, Identifiable, Equatable {
  let id: UUID
  let start_time: Date?
  let status: String
  let home_team_id: UUID?
  let away_team_id: UUID?
  let home_name: String
  let away_name: String
  var home_short: String? = nil
  var away_short: String? = nil
  var home_logo_url: String? = nil
  var away_logo_url: String? = nil
  let latest_spread: Double?
  /// The line at kickoff; web's dogWinners() prefers it to latest_spread.
  var closing_spread: Double? = nil
  var home_points: Int? = nil
  var away_points: Int? = nil
  var picks_locked: Bool? = nil
  var notes: String? = nil
  var is_cfp: Bool = false

  /// notes and is_cfp aren't on v_games_named: ContestsService fills them in
  /// from games and contest_games, so they're left out of decoding.
  enum CodingKeys: String, CodingKey {
    case id, start_time, status, home_team_id, away_team_id, home_name, away_name, home_short, away_short,
         home_logo_url, away_logo_url, latest_spread, closing_spread, home_points, away_points, picks_locked
  }

  var homeLabel: String { home_short ?? home_name }
  var awayLabel: String { away_short ?? away_name }
  var isFinal: Bool { status == "final" && home_points != nil && away_points != nil }
}

struct ContestLeaderboardRow: Decodable, Identifiable, Equatable {
  let rank: Int
  let user_id: UUID
  let display_name: String
  let points: Double
  let wins: Int
  let losses: Int
  let pending: Int
  let picks_used: Int
  let cap: Int
  var id: UUID { user_id }
}

// MARK: - Rules (pure, unit-tested)

enum ContestLogic {
  struct Underdog: Equatable {
    let teamId: UUID
    let homeIsDog: Bool
    let points: Double
  }

  /// The underdog from a home-relative spread (negative = home favored).
  /// Nil when there's no usable line. Same as web's underdogOf.
  static func underdog(homeTeamId: UUID?, awayTeamId: UUID?, spread: Double?) -> Underdog? {
    guard let spread, spread != 0 else { return nil }
    let homeIsDog = spread > 0
    guard let team = homeIsDog ? homeTeamId : awayTeamId else { return nil }
    return Underdog(teamId: team, homeIsDog: homeIsDog, points: abs(spread))
  }

  /// Same as web's gameHasStarted.
  static func hasStarted(_ g: ContestGame, now: Date = Date()) -> Bool {
    if g.picks_locked == true || g.status != "scheduled" { return true }
    if let t = g.start_time, now >= t { return true }
    return false
  }

  enum RowState: Equatable {
    /// Can pick this dog now.
    case open(Underdog)
    /// Would be open, but every pick is used (or picking is otherwise off).
    case capReached(Underdog)
    case noLine
    /// Not picked and already kicked off.
    case started(final: Bool)
    /// Picked, not kicked off: can still remove it.
    case picked(Underdog?)
    /// Picked and kicked off, not final yet.
    case locked(Underdog?)
    case won(points: Double)
    case lost
  }

  /// What one game row shows. Mirrors web's ContestGameRow.
  static func rowState(game g: ContestGame, pick: ContestPick?, used: Int, cap: Int,
                       contestOpen: Bool, now: Date = Date()) -> RowState {
    let started = hasStarted(g, now: now)
    // A made pick shows the line it was made at; otherwise the current line.
    let spread = pick.map(\.locked_spread) ?? g.latest_spread
    let dog = underdog(homeTeamId: g.home_team_id, awayTeamId: g.away_team_id, spread: spread)
    if let pick {
      if g.isFinal {
        let dogWon = dogWon(g, dog: dog, pickedTeam: pick.picked_team_id)
        return dogWon ? .won(points: dog?.points ?? abs(pick.locked_spread)) : .lost
      }
      return (started || pick.locked) ? .locked(dog) : .picked(dog)
    }
    if started { return .started(final: g.isFinal) }
    guard let dog else { return .noLine }
    return (contestOpen && used < cap) ? .open(dog) : .capReached(dog)
  }

  private static func dogWon(_ g: ContestGame, dog: Underdog?, pickedTeam: UUID) -> Bool {
    guard let hp = g.home_points, let ap = g.away_points else { return false }
    let pickedHome = pickedTeam == g.home_team_id
    return pickedHome ? hp > ap : ap > hp
  }

  /// The cap actually in force: the server's (which already resolved any
  /// group override) once state has loaded, else the contest default.
  static func effectiveCap(state: ContestState?, contest: Contest) -> Int {
    state?.cap ?? contest.default_picks_per_user
  }

  /// Groups that can have a contest board, same filter as web: joined (not
  /// pending), plays Underdog Pick, college football.
  static func eligibleGroups(_ groups: [MyGroup]) -> [MyGroup] {
    groups.filter { $0.my_role != .pending && $0.game_type != .pickems && ($0.sport == .cfb || $0.sport == .both) }
  }

  /// CFB season a date belongs to: January bowls/CFP are the previous
  /// season (Jan 2027 games are season 2026). Months Jan-Jul -> year - 1.
  static func season(for date: Date, calendar: Calendar = .current) -> Int {
    let c = calendar.dateComponents([.year, .month], from: date)
    return (c.month ?? 1) <= 7 ? (c.year ?? 0) - 1 : (c.year ?? 0)
  }

  struct Hub: Equatable {
    let open: [Contest]
    let recentlyClosed: [Contest]
  }

  /// Hub sections: native contests only; open first, then closed ones from
  /// the current postseason (season of `now`). Server order (sort_order) kept.
  static func hub(_ contests: [Contest], now: Date = Date(), calendar: Calendar = .current) -> Hub {
    let native = contests.filter(\.isNative)
    let current = season(for: now, calendar: calendar)
    return Hub(open: native.filter(\.isOpen),
               recentlyClosed: native.filter { !$0.isOpen && $0.season >= current })
  }

  /// "Dec 5", or "Dec 19 – Jan 12" across days.
  static func dateRange(_ a: Date?, _ b: Date?, timeZone: TimeZone = .current) -> String {
    guard let a else { return "Games coming soon" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US")
    f.timeZone = timeZone
    f.dateFormat = "MMM d"
    let sa = f.string(from: a)
    guard let b else { return sa }
    let sb = f.string(from: b)
    return sa == sb ? sa : "\(sa) – \(sb)"
  }

  /// Server error code -> copy (same wording as web). Unknown -> generic.
  static func errorMessage(_ error: Error) -> String {
    errorMessage(String(describing: error) + " " + error.localizedDescription)
  }

  static func errorMessage(_ raw: String) -> String {
    for (code, copy) in errorCopy where raw.contains(code) { return copy }
    return "Something went wrong. Try again."
  }

  // Ordered: longer codes before any code they contain.
  static let errorCopy: [(String, String)] = [
    ("PICK_CAP_REACHED", "You've used all your picks. Remove one that hasn't kicked off to pick a different game."),
    ("PICKS_LOCKED_AFTER_KICKOFF", "That game has kicked off, so the pick is locked."),
    ("NOT_UNDERDOG", "You can only pick the underdog. The line may have changed, so reload and try again."),
    ("NO_LINE", "This game doesn't have a line yet."),
    ("CONTEST_NOT_OPEN", "This contest isn't open for picks."),
    ("GAME_NOT_IN_CONTEST", "That game isn't part of this contest."),
    ("ALREADY_PICKED", "You already picked this game."),
    ("NOT_A_GROUP_MEMBER", "You're not a member of that group."),
    ("GROUP_NOT_ELIGIBLE", "That group doesn't play Underdog Pick for college football."),
    ("NOT_AUTHENTICATED", "Sign in to make picks."),
  ]

  static func fmtLine(_ n: Double) -> String {
    n.rounded() == n ? String(Int(n)) : String(format: "%.1f", n)
  }
}

// MARK: - Home's Postseason section (1.3.9, pure, unit-tested)

/// One entry per contest on Home, never two: a dark "fill" card until your
/// picks are in, then a plain progress row. Championship Week is left off
/// Home (the CFB regular season is over); it stays in the contests hub.
enum HomePostseason {
  /// My progress in one contest. points/rank/of come from the leaderboard
  /// once games have started; nil before that or if it didn't load.
  struct Progress: Equatable {
    var picked: Int
    var total: Int
    /// Bracket: all 11 picks and the tiebreaker saved. Others: picked >= total.
    var complete: Bool
    var points: Double? = nil
    var rank: Int? = nil
    var of: Int? = nil
  }

  enum Item: Equatable, Identifiable {
    case fill(Contest, title: String, detail: String, started: Bool)
    case row(Contest, detail: String)
    var contest: Contest {
      switch self { case .fill(let c, _, _, _), .row(let c, _): return c }
    }
    var id: String { contest.id }
  }

  /// Bracket first, then Bowl Games, then anything else open. Championship
  /// Week never shows on Home.
  static func ordered(_ open: [Contest]) -> [Contest] {
    func rank(_ c: Contest) -> Int { c.isBracket ? 0 : c.kind == "bowl_season" ? 1 : 2 }
    return open.filter { $0.kind != "championship_week" }
      .enumerated()
      .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
      .map(\.element)
  }

  static func items(_ open: [Contest], progress: [String: Progress], now: Date = Date(),
                    timeZone: TimeZone = .current) -> [Item] {
    ordered(open).map { item($0, progress: progress[$0.id], now: now, timeZone: timeZone) }
  }

  static func item(_ c: Contest, progress p: Progress?, now: Date = Date(), timeZone: TimeZone = .current) -> Item {
    if c.isBracket {
      let total = BracketLogic.slotCount
      let picked = p?.picked ?? 0
      guard let lock = c.bracketLockAt, lock <= now else {
        // Before the lock. A failed fetch (p == nil) still nudges.
        let lockText = c.bracketLockAt.map { BracketLogic.lockShort($0, timeZone: timeZone) }
        if let p, p.complete {
          return .row(c, detail: join(["\(total)/\(total) picked", lockText]))
        }
        let progress = picked == 0 ? "\(total) picks" : "\(picked) of \(total) picked"
        return .fill(c, title: "Fill out your CFP bracket", detail: join([progress, lockText]), started: picked > 0)
      }
      // Locked: points and rank, or how far you got.
      if let standing = standing(p) { return .row(c, detail: standing) }
      if let p, p.picked > 0 { return .row(c, detail: "\(p.picked)/\(total) picked · Locked") }
      return .row(c, detail: "Locked")
    }

    let total = p?.total ?? c.default_picks_per_user
    let picked = p?.picked ?? 0
    let dates = ContestLogic.dateRange(c.first_kickoff, c.last_kickoff, timeZone: timeZone)
    let pickingOver = c.last_kickoff.map { $0 <= now } ?? false
    if c.isOpen && !pickingOver && !(p?.complete ?? false) {
      let noun = c.kind == "bowl_season" ? "bowl picks" : total == 1 ? "pick" : "picks"
      let title = total == 1 && c.kind == "bowl_season" ? "Make your bowl pick" : "Make your \(total) \(noun)"
      let progress = picked == 0 ? nil : "\(picked) of \(total) picked"
      return .fill(c, title: title, detail: join([progress, dates]), started: picked > 0)
    }
    let started = c.first_kickoff.map { $0 <= now } ?? false
    if started, let standing = standing(p) {
      return .row(c, detail: "\(picked)/\(total) picked · \(standing)")
    }
    return .row(c, detail: "\(picked)/\(total) picked · \(dates)")
  }

  /// "12 pts · #3 of 40". Nil without a rank.
  static func standing(_ p: Progress?) -> String? {
    guard let p, let rank = p.rank, let points = p.points else { return nil }
    let pts = "\(ContestLogic.fmtLine(points)) \(points == 1 ? "pt" : "pts")"
    return p.of.map { "\(pts) · #\(rank) of \($0)" } ?? "\(pts) · #\(rank)"
  }

  private static func join(_ parts: [String?]) -> String { parts.compactMap { $0 }.joined(separator: " · ") }
}
