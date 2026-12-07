import Foundation

// CFP bracket predictor (contest kind "bracket"), native since 1.3.9.
// Same RPCs and rules as web (winner-circle-dev src/lib/bracket.ts +
// src/lib/api/bracket.ts): 12 teams, seeds 1-4 have byes, no re-seeding,
// 11 picks, 1/2/4/8 points by round. The server is the authority: it re-checks
// every pick, enforces the lock and hides other brackets until then. This file
// only mirrors the rules so the picker never offers something that can't save.

// MARK: - Server shapes

/// get_bracket
struct BracketShell: Decodable, Equatable {
  struct ContestInfo: Decodable, Equatable {
    let id: String
    let name: String
    let season: Int
    let status: String
  }
  let contest: ContestInfo
  let lock_at: Date?
  let locked: Bool
  let config: BracketConfig
  let seeds: [BracketSeed]
  let slots: [BracketSlotResult]
}

struct BracketConfig: Decodable, Equatable {
  let round_points: [String: Int]
  let underdog_bonus: Bool

  func points(_ round: BracketRound) -> Int { round_points[round.rawValue] ?? round.defaultPoints }
  static let standard = BracketConfig(round_points: ["R1": 1, "QF": 2, "SF": 4, "F": 8], underdog_bonus: false)
}

struct BracketSeed: Decodable, Equatable, Identifiable {
  let seed: Int
  let team_id: UUID
  let name: String
  let short: String
  let logo_url: String?
  var id: Int { seed }
}

/// One slot as it actually played (or will): teams once known, the linked
/// game, scores and the winner.
struct BracketSlotResult: Decodable, Equatable {
  let slot: String
  let round: String
  var team_a: UUID? = nil
  var team_b: UUID? = nil
  var game_id: UUID? = nil
  var start_time: Date? = nil
  var a_points: Int? = nil
  var b_points: Int? = nil
  var game_status: String? = nil
  var winner: UUID? = nil
}

/// get_my_bracket / get_bracket_entry / save_bracket
struct BracketEntry: Decodable, Equatable {
  struct Pick: Decodable, Equatable {
    let slot: String
    let round: String
    let team_id: UUID
    /// correct | wrong | eliminated (its team already lost earlier) | pending
    let status: String
    let points: Int
    var bonus: Int = 0

    enum CodingKeys: String, CodingKey { case slot, round, team_id, status, points, bonus }
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      slot = try c.decode(String.self, forKey: .slot)
      round = try c.decode(String.self, forKey: .round)
      team_id = try c.decode(UUID.self, forKey: .team_id)
      status = try c.decode(String.self, forKey: .status)
      points = try c.decode(Int.self, forKey: .points)
      // Always 0 since M14; tolerate the server dropping it.
      bonus = try c.decodeIfPresent(Int.self, forKey: .bonus) ?? 0
    }
  }
  let user_id: UUID
  let display_name: String
  let tiebreak_points: Int?
  let updated_at: Date?
  let points: Int
  let picks: [Pick]

  var pickMap: [String: UUID] { Dictionary(picks.map { ($0.slot, $0.team_id) }, uniquingKeysWith: { a, _ in a }) }
}

/// get_bracket_leaderboard row
struct BracketBoardRow: Decodable, Equatable, Identifiable {
  let rank: Int
  let user_id: UUID
  let display_name: String
  let points: Int
  let correct: Int
  let wrong: Int
  let pending: Int
  let picks_made: Int
  let max_possible: Int
  let tiebreak_points: Int?
  let tiebreak_diff: Int?
  let champion_team_id: UUID?
  var id: UUID { user_id }
}

// MARK: - Slots

enum BracketRound: String, CaseIterable, Identifiable {
  case r1 = "R1", qf = "QF", sf = "SF", f = "F"
  var id: String { rawValue }

  /// Segmented-control label.
  var short: String {
    switch self { case .r1: "Round 1"; case .qf: "Quarters"; case .sf: "Semis"; case .f: "Title" }
  }
  var title: String {
    switch self { case .r1: "First round"; case .qf: "Quarterfinals"; case .sf: "Semifinals"; case .f: "National title" }
  }
  /// Prefix on review lines ("R1 Texas over Boise St").
  var tag: String { rawValue }
  var defaultPoints: Int {
    switch self { case .r1: 1; case .qf: 2; case .sf: 4; case .f: 8 }
  }
  var next: BracketRound? {
    switch self { case .r1: .qf; case .qf: .sf; case .sf: .f; case .f: nil }
  }
}

/// One side of a slot: a fixed seed, or the winner of an earlier slot.
enum BracketSide: Equatable {
  case seed(Int)
  case from(String)
}

struct BracketSlotDef: Equatable, Identifiable {
  let slot: String
  let round: BracketRound
  let a: BracketSide
  let b: BracketSide
  var id: String { slot }
}

/// Slot -> picked team id.
typealias BracketPicks = [String: UUID]

enum BracketLogic {
  /// Same as public._bracket_slots() and web's SLOTS (round order matters:
  /// cleanPicks walks it top to bottom).
  ///   QF-1 = 1 v W(8v9)   QF-4 = 4 v W(5v12)   SF-A = W(QF-1) v W(QF-4)
  ///   QF-2 = 2 v W(7v10)  QF-3 = 3 v W(6v11)   SF-B = W(QF-2) v W(QF-3)
  ///   F = W(SF-A) v W(SF-B)
  static let slots: [BracketSlotDef] = [
    .init(slot: "R1-8v9", round: .r1, a: .seed(8), b: .seed(9)),
    .init(slot: "R1-5v12", round: .r1, a: .seed(5), b: .seed(12)),
    .init(slot: "R1-7v10", round: .r1, a: .seed(7), b: .seed(10)),
    .init(slot: "R1-6v11", round: .r1, a: .seed(6), b: .seed(11)),
    .init(slot: "QF-1", round: .qf, a: .seed(1), b: .from("R1-8v9")),
    .init(slot: "QF-4", round: .qf, a: .seed(4), b: .from("R1-5v12")),
    .init(slot: "QF-2", round: .qf, a: .seed(2), b: .from("R1-7v10")),
    .init(slot: "QF-3", round: .qf, a: .seed(3), b: .from("R1-6v11")),
    .init(slot: "SF-A", round: .sf, a: .from("QF-1"), b: .from("QF-4")),
    .init(slot: "SF-B", round: .sf, a: .from("QF-2"), b: .from("QF-3")),
    .init(slot: "F", round: .f, a: .from("SF-A"), b: .from("SF-B")),
  ]
  static let slotCount = 11

  /// The official CFP graphic, top to bottom (same as web's DISPLAY_ORDER).
  static let displayOrder: [String] = [
    "R1-5v12", "R1-8v9", "R1-6v11", "R1-7v10",
    "QF-4", "QF-1", "QF-3", "QF-2",
    "SF-A", "SF-B",
    "F",
  ]

  /// Top half feeds SF-A, bottom half SF-B (review screen cards).
  static let topHalf: [String] = ["R1-5v12", "R1-8v9", "QF-4", "QF-1", "SF-A"]
  static let bottomHalf: [String] = ["R1-6v11", "R1-7v10", "QF-3", "QF-2", "SF-B"]

  private static let byId: [String: BracketSlotDef] = Dictionary(uniqueKeysWithValues: slots.map { ($0.slot, $0) })
  static func def(_ slot: String) -> BracketSlotDef? { byId[slot] }

  /// One round's slots (or all), in official display order.
  static func displaySlots(_ round: BracketRound? = nil) -> [BracketSlotDef] {
    displayOrder.compactMap { byId[$0] }.filter { round == nil || $0.round == round }
  }

  /// Which side goes on top in a card. First round: the visiting lower seed,
  /// then the host ("No. 12 at No. 5"). Semifinals: QF-4 over QF-1, QF-3 over
  /// QF-2. Quarterfinals: the bye team on top. Title: SF-A on top.
  static func displaySides(_ d: BracketSlotDef) -> [BracketSide] {
    switch d.round {
    case .r1, .sf: return [d.b, d.a]
    case .qf, .f: return [d.a, d.b]
    }
  }

  // MARK: Picks

  static func team(_ side: BracketSide, seeds: [Int: UUID], picks: BracketPicks) -> UUID? {
    switch side {
    case .seed(let n): return seeds[n]
    case .from(let s): return picks[s]
    }
  }

  /// The two teams a slot holds for this user: seeds plus their own earlier picks.
  static func slotTeams(_ d: BracketSlotDef, seeds: [Int: UUID], picks: BracketPicks) -> (UUID?, UUID?) {
    (team(d.a, seeds: seeds, picks: picks), team(d.b, seeds: seeds, picks: picks))
  }

  /// Drop every pick that no longer fits its slot (an earlier pick changed).
  /// Walks rounds in order, so one change clears exactly what depended on it.
  static func cleanPicks(_ picks: BracketPicks, seeds: [Int: UUID]) -> BracketPicks {
    var out: BracketPicks = [:]
    for d in slots {
      guard let p = picks[d.slot] else { continue }
      let (a, b) = slotTeams(d, seeds: seeds, picks: out)
      if let a, let b, p == a || p == b { out[d.slot] = p }
    }
    return out
  }

  /// Tap a team: pick it, or un-pick it if it's already picked; then clear
  /// every later pick that depended on the old choice.
  static func toggle(_ picks: BracketPicks, slot: String, team: UUID, seeds: [Int: UUID]) -> BracketPicks {
    var next = picks
    if next[slot] == team { next[slot] = nil } else { next[slot] = team }
    return cleanPicks(next, seeds: seeds)
  }

  static func pickCount(_ picks: BracketPicks) -> Int { slots.filter { picks[$0.slot] != nil }.count }

  static func roundProgress(_ round: BracketRound, picks: BracketPicks) -> (picked: Int, total: Int) {
    let s = slots.filter { $0.round == round }
    return (s.filter { picks[$0.slot] != nil }.count, s.count)
  }

  static func isComplete(_ picks: BracketPicks, tiebreak: Int?) -> Bool {
    pickCount(picks) == slotCount && tiebreak != nil
  }

  static func samePicks(_ a: BracketPicks, _ b: BracketPicks) -> Bool {
    slots.allSatisfy { a[$0.slot] == b[$0.slot] }
  }

  /// save_bracket's p_picks: {slot: team_id}.
  static func payload(_ picks: BracketPicks) -> [String: String] {
    Dictionary(uniqueKeysWithValues: slots.compactMap { d in picks[d.slot].map { (d.slot, $0.uuidString.lowercased()) } })
  }

  /// "Points if it all hits": round points of every slot picked (28 for a full bracket).
  static func maxPoints(_ picks: BracketPicks, config: BracketConfig = .standard) -> Int {
    slots.filter { picks[$0.slot] != nil }.reduce(0) { $0 + config.points($1.round) }
  }

  // MARK: Copy

  /// One line under the segmented control.
  static func roundCaption(_ round: BracketRound, config: BracketConfig = .standard) -> String {
    let p = config.points(round)
    switch round {
    case .r1: return "\(p) point\(p == 1 ? "" : "s") per correct pick. Top 4 seeds have byes."
    case .qf: return "\(p) points each. Your round 1 winners meet the bye teams."
    case .sf: return "\(p) points each."
    case .f: return "\(p) points, plus the tiebreaker on the next screen."
    }
  }

  /// "BYES: 1 Georgia · 2 Utah · 3 Notre Dame · 4 Wake Forest". Nil until all four are in.
  static func byesLine(_ names: [Int: String]) -> String? {
    let byes = (1...4).compactMap { n in names[n].map { "\(n) \($0)" } }
    return byes.count == 4 ? "BYES: " + byes.joined(separator: " · ") : nil
  }

  private static func seedOf(_ s: BracketSide) -> Int? {
    if case .seed(let n) = s { return n }
    return nil
  }

  /// Card label. First round: "No. 12 at No. 5 · Sat 12:30 PM · Austin"
  /// (local time; "Kickoff TBD" until the game is linked). Quarterfinal:
  /// "Quarterfinal · No. 4 Wake Forest had a bye". Then "Semifinal",
  /// "National title".
  static func slotLabel(_ d: BracketSlotDef, names: [Int: String], kickoff: Date?, site: String?,
                        timeZone: TimeZone = .current) -> String {
    switch d.round {
    case .r1:
      let host = seedOf(d.a) ?? 0, visitor = seedOf(d.b) ?? 0
      var parts = ["No. \(visitor) at No. \(host)"]
      if let kickoff {
        parts.append(fmt(kickoff, "EEE h:mm a", timeZone))
        if let site, !site.isEmpty { parts.append(site) }
      } else {
        parts.append("Kickoff TBD")
      }
      return parts.joined(separator: " · ")
    case .qf:
      let bye = seedOf(d.a) ?? 0
      return "Quarterfinal · No. \(bye)\(names[bye].map { " \($0)" } ?? "") had a bye"
    case .sf:
      return "Semifinal"
    case .f:
      return "National title"
    }
  }

  /// Lock bar: "Locks Fri, Dec 18 · 5:00 PM", in the user's time zone.
  static func lockLine(_ lockAt: Date, timeZone: TimeZone = .current) -> String {
    "Locks \(fmt(lockAt, "EEE, MMM d", timeZone)) · \(fmt(lockAt, "h:mm a", timeZone))"
  }

  /// Hub card: "Locks Fri Dec 18".
  static func lockShort(_ lockAt: Date, timeZone: TimeZone = .current) -> String {
    "Locks \(fmt(lockAt, "EEE MMM d", timeZone))"
  }

  /// Review note: "Fri Dec 18 at 5:00 PM".
  static func lockLong(_ lockAt: Date, timeZone: TimeZone = .current) -> String {
    "\(fmt(lockAt, "EEE MMM d", timeZone)) at \(fmt(lockAt, "h:mm a", timeZone))"
  }

  /// Gold countdown: "11D 17H", "3H 12M", "12M 05S". Nil once locked.
  static func countdown(to lockAt: Date?, now: Date) -> String? {
    guard let lockAt else { return nil }
    let total = Int(lockAt.timeIntervalSince(now))
    guard total > 0 else { return nil }
    let d = total / 86_400, h = (total % 86_400) / 3_600, m = (total % 3_600) / 60, s = total % 60
    if d > 0 { return "\(d)D \(h)H" }
    if h > 0 { return "\(h)H \(m)M" }
    return String(format: "%dM %02dS", m, s)
  }

  /// Locked when the server says so, or once the lock time has passed on this device.
  static func isLocked(shell: BracketShell?, now: Date) -> Bool {
    guard let shell else { return false }
    if shell.locked { return true }
    if let l = shell.lock_at, now >= l { return true }
    return shell.contest.status == "closed"
  }

  /// Title game: "Jan 25, Las Vegas". The date comes from the linked game when
  /// there is one; the 2026 season's site and date are known (Allegiant
  /// Stadium, Jan 25 2027) and fill in until then.
  static func titleGameLine(season: Int, kickoff: Date?, timeZone: TimeZone = .current) -> String? {
    let known = knownTitleGames[season]
    guard let date = kickoff ?? known?.date else { return nil }
    let day = fmt(date, "MMM d", timeZone)
    return known.map { "\(day), \($0.site)" } ?? day
  }

  static let knownTitleGames: [Int: (date: Date, site: String)] = [
    // CFP National Championship, Allegiant Stadium, Mon Jan 25 2027, 7:30 PM ET (2027-01-26 00:30 UTC).
    2026: (Date(timeIntervalSince1970: 1_800_923_400), "Las Vegas"),
  ]

  static func fmt(_ d: Date, _ format: String, _ tz: TimeZone) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = tz
    f.dateFormat = format
    f.amSymbol = "AM"
    f.pmSymbol = "PM"
    return f.string(from: d)
  }

  // MARK: Results

  enum PickResult: Equatable {
    case correct(points: Int)
    case wrong
    /// The picked team already lost in an earlier round.
    case eliminated
    case pending
  }

  static func result(_ p: BracketEntry.Pick) -> PickResult {
    switch p.status {
    case "correct": return .correct(points: p.points + p.bonus)
    case "wrong": return .wrong
    case "eliminated": return .eliminated
    default: return .pending
    }
  }

  /// "Still alive" card for the champion pick.
  static func championStatus(_ entry: BracketEntry?) -> String? {
    guard let f = entry?.picks.first(where: { $0.slot == "F" }) else { return nil }
    switch result(f) {
    case .correct: return "won the title. Nice call."
    case .wrong, .eliminated: return "is out. Your champion pick can't score."
    case .pending: return "is still alive."
    }
  }

  // MARK: Errors

  /// Server error code -> copy (same wording as web's bracketErrorMessage).
  static func errorMessage(_ error: Error) -> String {
    errorMessage(String(describing: error) + " " + error.localizedDescription)
  }

  static func errorMessage(_ raw: String) -> String {
    for (code, copy) in errorCopy where raw.contains(code) { return copy }
    return "Something went wrong. Try again."
  }

  // Ordered: longer codes before any code they contain (BRACKET_LOCK_UNKNOWN before BRACKET_LOCKED isn't
  // a substring issue, but keep the specific ones first anyway).
  static let errorCopy: [(String, String)] = [
    ("BRACKET_LOCK_UNKNOWN", "The lock time isn't set yet. Try again later."),
    ("BRACKET_LOCKED", "The playoff has kicked off, so brackets are locked."),
    ("BRACKET_NOT_READY", "The playoff field isn't set yet."),
    ("BRACKET_HIDDEN_UNTIL_LOCK", "Other brackets show up once the playoff kicks off."),
    ("CONTEST_NOT_OPEN", "This bracket isn't open."),
    ("CONTEST_NOT_FOUND", "This bracket isn't open."),
    ("TEAM_NOT_IN_SLOT", "That team can't be in that game given your earlier picks. Reload and try again."),
    ("PICK_EARLIER_ROUND_FIRST", "Pick the earlier round first."),
    ("BAD_TIEBREAK", "Title-game points must be between 0 and 200."),
    ("NOT_AUTHENTICATED", "Sign in to save a bracket."),
  ]
}

// MARK: - Unsaved picks (kept on the device until Save)

/// Picks and tiebreaker the user changed but hasn't saved yet.
struct BracketDraft: Codable, Equatable {
  var picks: BracketPicks
  var tiebreak: Int?
}

/// One draft per user per contest, in UserDefaults. Cleared on a successful
/// save, on Discard, once the bracket locks, or when it matches the saved one.
struct BracketDraftStore {
  var defaults: UserDefaults = .standard

  static func key(userId: UUID, contestId: String) -> String {
    "bracket-draft.\(userId.uuidString.lowercased()).\(contestId)"
  }

  func load(userId: UUID, contestId: String) -> BracketDraft? {
    guard let data = defaults.data(forKey: Self.key(userId: userId, contestId: contestId)) else { return nil }
    return try? JSONDecoder().decode(BracketDraft.self, from: data)
  }

  func save(_ draft: BracketDraft, userId: UUID, contestId: String) {
    guard let data = try? JSONEncoder().encode(draft) else { return }
    defaults.set(data, forKey: Self.key(userId: userId, contestId: contestId))
  }

  func clear(userId: UUID, contestId: String) {
    defaults.removeObject(forKey: Self.key(userId: userId, contestId: contestId))
  }
}

extension BracketLogic {
  /// What the pick screen starts with: an unsaved draft if there is one that
  /// differs from the saved bracket and the bracket isn't locked, else the
  /// saved bracket. Picks that no longer fit the field are dropped.
  static func startingPicks(saved: BracketEntry?, draft: BracketDraft?, locked: Bool,
                            seeds: [Int: UUID]) -> (picks: BracketPicks, tiebreak: Int?, fromDraft: Bool) {
    let server = cleanPicks(saved?.pickMap ?? [:], seeds: seeds)
    if !locked, let draft {
      let picks = cleanPicks(draft.picks, seeds: seeds)
      if !samePicks(picks, server) || draft.tiebreak != saved?.tiebreak_points {
        return (picks, draft.tiebreak, true)
      }
    }
    return (server, saved?.tiebreak_points, false)
  }
}
