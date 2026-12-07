import XCTest
@testable import Stupid_Underdog_Pick

/// CFP bracket (1.3.9): slot resolution, dependent clearing, official
/// display order, lock handling, partial saves, January dates, decoding and
/// error copy. Seeds are the real 2026 field, same as web's scripts/bracket.test.ts.
final class BracketLogicTests: XCTestCase {
  private static let names = ["Georgia", "Utah", "Notre Dame", "Wake Forest", "Texas", "Tennessee", "Miami", "BYU",
                              "Indiana", "Texas Tech", "Iowa", "Boise State"]
  /// Team id per seed: 00000000-0000-0000-0000-0000000000NN.
  private static func id(_ seed: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", seed))! }
  private let seeds: [Int: UUID] = Dictionary(uniqueKeysWithValues: (1...12).map { ($0, BracketLogicTests.id($0)) })
  private let names: [Int: String] = Dictionary(uniqueKeysWithValues: (1...12).map { ($0, BracketLogicTests.names[$0 - 1]) })
  private let pt = TimeZone(identifier: "America/Los_Angeles")!
  private let et = TimeZone(identifier: "America/New_York")!
  private func t(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
  private func def(_ s: String) -> BracketSlotDef { BracketLogic.def(s)! }

  /// A full bracket: Indiana, Texas, Texas Tech, Tennessee win R1; Georgia, Texas, Miami... (see below).
  private var full: BracketPicks {
    [
      "R1-8v9": Self.id(9), "R1-5v12": Self.id(5), "R1-7v10": Self.id(7), "R1-6v11": Self.id(6),
      "QF-1": Self.id(1), "QF-4": Self.id(5), "QF-2": Self.id(7), "QF-3": Self.id(6),
      "SF-A": Self.id(1), "SF-B": Self.id(7),
      "F": Self.id(1),
    ]
  }

  // MARK: Slots

  func testLayoutMatchesServerSlotsNoReseeding() {
    XCTAssertEqual(BracketLogic.slots.count, 11)
    XCTAssertTrue(BracketLogic.slotTeams(def("R1-8v9"), seeds: seeds, picks: [:]) == (Self.id(8), Self.id(9)))
    XCTAssertTrue(BracketLogic.slotTeams(def("QF-1"), seeds: seeds, picks: ["R1-8v9": Self.id(9)]) == (Self.id(1), Self.id(9)))
    XCTAssertTrue(BracketLogic.slotTeams(def("QF-3"), seeds: seeds, picks: [:]) == (Self.id(3), nil))
    XCTAssertTrue(BracketLogic.slotTeams(def("SF-A"), seeds: seeds, picks: full) == (Self.id(1), Self.id(5)))
    XCTAssertTrue(BracketLogic.slotTeams(def("SF-B"), seeds: seeds, picks: full) == (Self.id(7), Self.id(6)))
    XCTAssertTrue(BracketLogic.slotTeams(def("F"), seeds: seeds, picks: full) == (Self.id(1), Self.id(7)))
  }

  func testOfficialDisplayOrder() {
    XCTAssertEqual(BracketLogic.displaySlots(.r1).map(\.slot), ["R1-5v12", "R1-8v9", "R1-6v11", "R1-7v10"])
    XCTAssertEqual(BracketLogic.displaySlots(.qf).map(\.slot), ["QF-4", "QF-1", "QF-3", "QF-2"])
    XCTAssertEqual(BracketLogic.displaySlots(.sf).map(\.slot), ["SF-A", "SF-B"])
    XCTAssertEqual(BracketLogic.displaySlots(.f).map(\.slot), ["F"])
    XCTAssertEqual(BracketLogic.displaySlots().count, 11)
    // Each first-round winner feeds the quarterfinal in the same position.
    let feeds = BracketLogic.displaySlots(.qf).map { d -> String in
      if case .from(let s) = d.b { return s }
      return ""
    }
    XCTAssertEqual(feeds, BracketLogic.displaySlots(.r1).map(\.slot))
    // The review screen's two halves plus the final cover every slot once.
    XCTAssertEqual(Set(BracketLogic.topHalf + BracketLogic.bottomHalf + ["F"]), Set(BracketLogic.displayOrder))
    XCTAssertEqual((BracketLogic.topHalf + BracketLogic.bottomHalf).count, 10)
  }

  func testCardSideOrder() {
    // R1: visiting lower seed on top ("No. 12 at No. 5").
    XCTAssertEqual(BracketLogic.displaySides(def("R1-5v12")), [.seed(12), .seed(5)])
    // QF: bye team on top.
    XCTAssertEqual(BracketLogic.displaySides(def("QF-4")), [.seed(4), .from("R1-5v12")])
    // SF: QF-4 over QF-1, QF-3 over QF-2.
    XCTAssertEqual(BracketLogic.displaySides(def("SF-A")), [.from("QF-4"), .from("QF-1")])
    XCTAssertEqual(BracketLogic.displaySides(def("SF-B")), [.from("QF-3"), .from("QF-2")])
    XCTAssertEqual(BracketLogic.displaySides(def("F")), [.from("SF-A"), .from("SF-B")])
  }

  // MARK: Dependent clearing

  func testChangingFirstRoundPickClearsItsQuarterSemiAndFinal() {
    // Flip 7v10 from Miami (7) to Texas Tech (10): QF-2, SF-B and F all had Miami.
    let next = BracketLogic.toggle(full, slot: "R1-7v10", team: Self.id(10), seeds: seeds)
    XCTAssertEqual(next["R1-7v10"], Self.id(10))
    XCTAssertNil(next["QF-2"])
    XCTAssertNil(next["SF-B"])
    XCTAssertNil(next["F"])
    // The other half is untouched.
    for s in ["R1-8v9", "R1-5v12", "R1-6v11", "QF-1", "QF-4", "QF-3", "SF-A"] { XCTAssertEqual(next[s], full[s], s) }
    XCTAssertEqual(BracketLogic.pickCount(next), 8)
  }

  func testChangingPickOnlyClearsWhatDependedOnIt() {
    // Flip 8v9 to BYU: QF-1 had Georgia (a bye team), so it stays.
    let next = BracketLogic.toggle(full, slot: "R1-8v9", team: Self.id(8), seeds: seeds)
    XCTAssertEqual(next["QF-1"], Self.id(1))
    XCTAssertEqual(next["F"], Self.id(1))
    XCTAssertEqual(BracketLogic.pickCount(next), 11)
  }

  func testTappingPickedTeamUnpicksItAndItsDependents() {
    let next = BracketLogic.toggle(full, slot: "SF-A", team: Self.id(1), seeds: seeds)
    XCTAssertNil(next["SF-A"])
    XCTAssertNil(next["F"], "Georgia can't be the champion without winning SF-A")
    XCTAssertEqual(next["SF-B"], Self.id(7))
    // Tapping a first-round pick off clears its whole path.
    let r1 = BracketLogic.toggle(full, slot: "R1-5v12", team: Self.id(5), seeds: seeds)
    XCTAssertNil(r1["R1-5v12"]); XCTAssertNil(r1["QF-4"]); XCTAssertNil(r1["SF-A"]); XCTAssertNil(r1["F"])
  }

  func testCleanPicksDropsImpossiblePicks() {
    XCTAssertEqual(BracketLogic.cleanPicks(["R1-8v9": Self.id(1), "QF-1": Self.id(9)], seeds: seeds), [:])
    XCTAssertEqual(BracketLogic.cleanPicks(["QF-1": Self.id(1)], seeds: seeds), [:], "other side not known yet")
    XCTAssertEqual(BracketLogic.cleanPicks(full, seeds: seeds), full)
  }

  // MARK: Counts, partial saves

  func testProgressAndPartialSaves() {
    XCTAssertEqual(BracketLogic.pickCount(full), 11)
    XCTAssertTrue(BracketLogic.roundProgress(.r1, picks: ["R1-8v9": Self.id(9), "R1-5v12": Self.id(5)]) == (2, 4))
    XCTAssertTrue(BracketLogic.roundProgress(.f, picks: full) == (1, 1))
    XCTAssertFalse(BracketLogic.isComplete(full, tiebreak: nil), "tiebreaker required for complete")
    XCTAssertTrue(BracketLogic.isComplete(full, tiebreak: 52))
    var partial = full
    partial["F"] = nil
    XCTAssertFalse(BracketLogic.isComplete(partial, tiebreak: 52))
    // A partial bracket still saves: payload has exactly the picks made, lowercase ids.
    let p = BracketLogic.payload(["R1-8v9": Self.id(9)])
    XCTAssertEqual(p, ["R1-8v9": Self.id(9).uuidString.lowercased()])
    XCTAssertEqual(BracketLogic.payload(full).count, 11)
  }

  func testMaxPoints() {
    XCTAssertEqual(BracketLogic.maxPoints(full), 28)
    XCTAssertEqual(BracketLogic.maxPoints(["R1-8v9": Self.id(9), "QF-1": Self.id(1)]), 3)
    let cfg = BracketConfig(round_points: ["R1": 2, "QF": 3, "SF": 5, "F": 10], underdog_bonus: false)
    XCTAssertEqual(BracketLogic.maxPoints(full, config: cfg), 4 * 2 + 4 * 3 + 2 * 5 + 10)
  }

  func testSamePicks() {
    XCTAssertTrue(BracketLogic.samePicks(full, full))
    XCTAssertFalse(BracketLogic.samePicks(full, [:]))
  }

  // MARK: Copy

  func testRoundCaptionsAndByes() {
    XCTAssertEqual(BracketLogic.roundCaption(.r1), "1 point per correct pick. Top 4 seeds have byes.")
    XCTAssertEqual(BracketLogic.roundCaption(.qf), "2 points each. Your round 1 winners meet the bye teams.")
    XCTAssertEqual(BracketLogic.roundCaption(.sf), "4 points each.")
    XCTAssertEqual(BracketLogic.roundCaption(.f), "8 points, plus the tiebreaker on the next screen.")
    XCTAssertEqual(BracketLogic.byesLine(names), "BYES: 1 Georgia · 2 Utah · 3 Notre Dame · 4 Wake Forest")
    XCTAssertNil(BracketLogic.byesLine([1: "Georgia"]))
  }

  func testSlotLabels() {
    XCTAssertEqual(BracketLogic.slotLabel(def("R1-5v12"), names: names, kickoff: nil, site: "Austin", timeZone: pt),
                   "No. 12 at No. 5 · Kickoff TBD")
    XCTAssertEqual(BracketLogic.slotLabel(def("R1-5v12"), names: names, kickoff: t("2026-12-19T20:30:00Z"), site: "Austin", timeZone: pt),
                   "No. 12 at No. 5 · Sat 12:30 PM · Austin")
    // Local time: the same kickoff reads 3:30 PM in the East.
    XCTAssertEqual(BracketLogic.slotLabel(def("R1-5v12"), names: names, kickoff: t("2026-12-19T20:30:00Z"), site: nil, timeZone: et),
                   "No. 12 at No. 5 · Sat 3:30 PM")
    XCTAssertEqual(BracketLogic.slotLabel(def("QF-4"), names: names, kickoff: nil, site: nil), "Quarterfinal · No. 4 Wake Forest had a bye")
    XCTAssertEqual(BracketLogic.slotLabel(def("SF-B"), names: names, kickoff: nil, site: nil), "Semifinal")
    XCTAssertEqual(BracketLogic.slotLabel(def("F"), names: names, kickoff: nil, site: nil), "National title")
  }

  // MARK: Lock

  private func shell(lockAt: String?, locked: Bool = false, status: String = "open") -> BracketShell {
    BracketShell(contest: .init(id: "cfb-2026-cfp-bracket", name: "2026 CFP Bracket", season: 2026, status: status),
                 lock_at: lockAt.map(t), locked: locked, config: .standard, seeds: [], slots: [])
  }

  func testLockLineAndCountdown() {
    let lock = t("2026-12-19T01:00:00Z") // Fri Dec 18, 5:00 PM PT
    XCTAssertEqual(BracketLogic.lockLine(lock, timeZone: pt), "Locks Fri, Dec 18 · 5:00 PM")
    XCTAssertEqual(BracketLogic.lockLine(lock, timeZone: et), "Locks Fri, Dec 18 · 8:00 PM")
    XCTAssertEqual(BracketLogic.lockShort(lock, timeZone: pt), "Locks Fri Dec 18")
    XCTAssertEqual(BracketLogic.countdown(to: lock, now: t("2026-12-07T07:00:00Z")), "11D 18H")
    XCTAssertEqual(BracketLogic.countdown(to: lock, now: t("2026-12-18T21:48:00Z")), "3H 12M")
    XCTAssertEqual(BracketLogic.countdown(to: lock, now: t("2026-12-19T00:47:55Z")), "12M 05S")
    XCTAssertNil(BracketLogic.countdown(to: lock, now: lock))
    XCTAssertNil(BracketLogic.countdown(to: nil, now: lock))
  }

  func testLockedWhenServerSaysSoOrTimePassedOrClosed() {
    let before = t("2026-12-18T12:00:00Z"), after = t("2026-12-19T01:00:01Z")
    XCTAssertFalse(BracketLogic.isLocked(shell: shell(lockAt: "2026-12-19T01:00:00Z"), now: before))
    XCTAssertTrue(BracketLogic.isLocked(shell: shell(lockAt: "2026-12-19T01:00:00Z"), now: after), "device clock passed the lock")
    XCTAssertTrue(BracketLogic.isLocked(shell: shell(lockAt: "2026-12-19T01:00:00Z", locked: true), now: before), "server wins")
    XCTAssertTrue(BracketLogic.isLocked(shell: shell(lockAt: nil, status: "closed"), now: before))
    XCTAssertFalse(BracketLogic.isLocked(shell: shell(lockAt: nil), now: before), "no lock time yet: still editable")
    XCTAssertFalse(BracketLogic.isLocked(shell: nil, now: after))
  }

  // MARK: January

  func testJanuaryDates() {
    // Title game Jan 25 2027 belongs to the 2026 season, and its line reads in local time.
    XCTAssertEqual(BracketLogic.titleGameLine(season: 2026, kickoff: nil, timeZone: pt), "Jan 25, Las Vegas")
    XCTAssertEqual(BracketLogic.titleGameLine(season: 2026, kickoff: t("2027-01-26T00:30:00Z"), timeZone: pt), "Jan 25, Las Vegas")
    XCTAssertEqual(BracketLogic.titleGameLine(season: 2026, kickoff: t("2027-01-26T00:30:00Z"), timeZone: TimeZone(identifier: "Europe/London")!),
                   "Jan 26, Las Vegas")
    XCTAssertNil(BracketLogic.titleGameLine(season: 2031, kickoff: nil))
    XCTAssertEqual(BracketLogic.titleGameLine(season: 2031, kickoff: t("2032-01-20T00:30:00Z"), timeZone: pt), "Jan 19")
    // In January the hub still lists the 2026 bracket (season of a Jan 2027 date is 2026).
    let bracket = Contest(id: "cfb-2026-cfp-bracket", kind: "bracket", name: "2026 CFP Bracket", season: 2026, status: "closed",
                          default_picks_per_user: 11, include_cfp: true, game_count: 11,
                          first_kickoff: t("2026-12-19T01:00:00Z"), last_kickoff: t("2026-12-19T01:00:00Z"), sort_order: 3)
    let hub = ContestLogic.hub([bracket], now: t("2027-01-10T18:00:00Z"))
    XCTAssertEqual(hub.recentlyClosed.map(\.id), ["cfb-2026-cfp-bracket"])
    // Countdown across the new year.
    XCTAssertEqual(BracketLogic.countdown(to: t("2027-01-26T00:30:00Z"), now: t("2026-12-31T00:30:00Z")), "26D 0H")
  }

  // MARK: Hub + deep link

  func testBracketIsNativeAndOpenInHub() {
    let open = Contest(id: "cfb-2026-cfp-bracket", kind: "bracket", name: "2026 CFP Bracket", season: 2026, status: "open",
                       default_picks_per_user: 11, include_cfp: true, game_count: 11,
                       first_kickoff: t("2026-12-19T01:00:00Z"), last_kickoff: t("2026-12-19T01:00:00Z"), sort_order: 3)
    XCTAssertTrue(open.isNative)
    XCTAssertEqual(open.bracketLockAt, t("2026-12-19T01:00:00Z"))
    XCTAssertEqual(ContestLogic.hub([open], now: t("2026-12-10T00:00:00Z")).open.map(\.id), ["cfb-2026-cfp-bracket"])
    let unknown = Contest(id: "x", kind: "survivor", name: "X", season: 2026, status: "open", default_picks_per_user: 1,
                          include_cfp: false, game_count: 1, first_kickoff: nil, last_kickoff: nil, sort_order: 9)
    XCTAssertTrue(ContestLogic.hub([unknown]).open.isEmpty, "unknown kinds stay out of the app")
  }

  @MainActor func testContestDeepLinks() {
    XCTAssertEqual(DeepLinkHandler.contestId(from: URL(string: "sup://contests/cfb-2026-cfp-bracket")!), "cfb-2026-cfp-bracket")
    XCTAssertEqual(DeepLinkHandler.contestId(from: URL(string: "sup://underdog/contests/cfb-2026-cfp-bracket")!), "cfb-2026-cfp-bracket")
    XCTAssertEqual(DeepLinkHandler.contestId(from: URL(string: "https://stupidunderdogpick.com/contests/cfb-2026-cfp-bracket?tab=leaderboard")!),
                   "cfb-2026-cfp-bracket")
    XCTAssertNil(DeepLinkHandler.contestId(from: URL(string: "sup://underdog#access_token=abc")!), "auth callbacks aren't contests")
    XCTAssertNil(DeepLinkHandler.contestId(from: URL(string: "sup://contests/")!))
    XCTAssertNil(DeepLinkHandler.contestId(from: URL(string: "sup://contests/..%2F..%2Fetc")!))
    XCTAssertNil(DeepLinkHandler.groupJoinToken(from: URL(string: "sup://contests/cfb-2026-cfp-bracket")!))
  }

  /// Website links the app can't open go to Safari with web=1, which the
  /// site's apple-app-site-association excludes, so iOS doesn't bounce them back.
  @MainActor func testWebLinksTheAppCantOpenGoToSafari() {
    XCTAssertTrue(DeepLinkHandler.isWeb(URL(string: "https://stupidunderdogpick.com/contests/cfb-2026-cfp-bracket")!))
    XCTAssertFalse(DeepLinkHandler.isWeb(URL(string: "sup://contests/cfb-2026-cfp-bracket")!))
    XCTAssertEqual(DeepLinkHandler.safariURL(URL(string: "https://stupidunderdogpick.com/contests/cfb-2027-cfp-bracket")!)?.absoluteString,
                   "https://stupidunderdogpick.com/contests/cfb-2027-cfp-bracket?web=1")
    XCTAssertEqual(DeepLinkHandler.safariURL(URL(string: "https://stupidunderdogpick.com/contests/x?tab=board&web=0")!)?.absoluteString,
                   "https://stupidunderdogpick.com/contests/x?tab=board&web=1")
  }

  // MARK: Decoding

  func testDecodesGetBracket() throws {
    let json = #"""
    {"contest":{"id":"cfb-2026-cfp-bracket","name":"2026 CFP Bracket","season":2026,"status":"open"},
     "lock_at":"2026-12-19T01:00:00+00:00","locked":false,
     "config":{"round_points":{"R1":1,"QF":2,"SF":4,"F":8},"underdog_bonus":false,"tiebreak":"title_game_combined_points"},
     "seeds":[{"seed":1,"team_id":"00000000-0000-0000-0000-000000000001","name":"Georgia Bulldogs","short":"Georgia","logo_url":null}],
     "slots":[{"slot":"R1-8v9","round":"R1","a_seed":8,"a_from":null,"b_seed":9,"b_from":null,"team_a":"00000000-0000-0000-0000-000000000008","team_b":"00000000-0000-0000-0000-000000000009","game_id":null,"start_time":"2026-12-19T01:00:00.000000+00:00","a_points":null,"b_points":null,"game_status":null,"winner":null,"overridden":false}]}
    """#
    let s = try ContestsService.decoder().decode(BracketShell.self, from: Data(json.utf8))
    XCTAssertEqual(s.config.points(.f), 8)
    XCTAssertEqual(s.seeds.first?.short, "Georgia")
    XCTAssertEqual(s.lock_at, t("2026-12-19T01:00:00Z"))
    XCTAssertEqual(s.slots.first?.start_time, t("2026-12-19T01:00:00Z"))
  }

  func testDecodesEntryAndNull() throws {
    XCTAssertNil(try BracketService.decodeEntry(Data("null".utf8)))
    let json = #"{"user_id":"00000000-0000-0000-0000-0000000000aa","display_name":"Player","tiebreak_points":52,"updated_at":"2026-12-07T02:00:00.123456+00:00","points":3,"picks":[{"slot":"R1-8v9","round":"R1","team_id":"00000000-0000-0000-0000-000000000009","status":"correct","points":1,"bonus":0},{"slot":"F","round":"F","team_id":"00000000-0000-0000-0000-000000000001","status":"pending","points":0,"bonus":0}]}"#
    let e = try XCTUnwrap(try BracketService.decodeEntry(Data(json.utf8)))
    XCTAssertEqual(e.pickMap["R1-8v9"], Self.id(9))
    XCTAssertEqual(BracketLogic.result(e.picks[0]), .correct(points: 1))
    XCTAssertEqual(BracketLogic.championStatus(e), "is still alive.")
  }

  func testDecodesLeaderboard() throws {
    let json = #"[{"rank":1,"user_id":"00000000-0000-0000-0000-0000000000aa","display_name":"Player","points":12,"correct":6,"wrong":2,"pending":3,"picks_made":11,"max_possible":24,"tiebreak_points":52,"tiebreak_diff":null,"champion_team_id":"00000000-0000-0000-0000-000000000001"}]"#
    let rows = try ContestsService.decoder().decode([BracketBoardRow].self, from: Data(json.utf8))
    XCTAssertEqual(rows.first?.max_possible, 24)
  }

  // MARK: Unsaved picks

  private func entry(_ picks: BracketPicks, tiebreak: Int?) throws -> BracketEntry {
    let rows = picks.map { #"{"slot":"\#($0.key)","round":"R1","team_id":"\#($0.value.uuidString)","status":"pending","points":0}"# }
    let tb = tiebreak.map(String.init) ?? "null"
    let json = #"{"user_id":"00000000-0000-0000-0000-0000000000aa","display_name":"Player","tiebreak_points":\#(tb),"updated_at":"2026-12-07T02:00:00+00:00","points":0,"picks":[\#(rows.joined(separator: ","))]}"#
    return try XCTUnwrap(try BracketService.decodeEntry(Data(json.utf8)))
  }

  func testDraftStoreIsPerUserPerContestAndClears() throws {
    let suite = "bracket-draft-tests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = BracketDraftStore(defaults: defaults)
    let me = Self.id(100), other = Self.id(101)
    let draft = BracketDraft(picks: ["R1-8v9": Self.id(9), "QF-1": Self.id(9)], tiebreak: 52)

    store.save(draft, userId: me, contestId: "cfb-2026-cfp-bracket")
    XCTAssertEqual(store.load(userId: me, contestId: "cfb-2026-cfp-bracket"), draft, "survives a round trip")
    XCTAssertNil(store.load(userId: other, contestId: "cfb-2026-cfp-bracket"), "another account doesn't see it")
    XCTAssertNil(store.load(userId: me, contestId: "cfb-2027-cfp-bracket"), "another contest doesn't see it")
    // A fresh store over the same defaults (an app relaunch) still has it.
    XCTAssertEqual(BracketDraftStore(defaults: defaults).load(userId: me, contestId: "cfb-2026-cfp-bracket"), draft)
    store.clear(userId: me, contestId: "cfb-2026-cfp-bracket")
    XCTAssertNil(store.load(userId: me, contestId: "cfb-2026-cfp-bracket"))
  }

  func testStartingPicksPreferAnUnsavedDraftUntilTheLock() throws {
    let saved = try entry(["R1-8v9": Self.id(8)], tiebreak: 40)
    let draft = BracketDraft(picks: ["R1-8v9": Self.id(9), "QF-1": Self.id(9)], tiebreak: 52)

    let open = BracketLogic.startingPicks(saved: saved, draft: draft, locked: false, seeds: seeds)
    XCTAssertTrue(open.fromDraft)
    XCTAssertEqual(open.picks, draft.picks)
    XCTAssertEqual(open.tiebreak, 52)

    let locked = BracketLogic.startingPicks(saved: saved, draft: draft, locked: true, seeds: seeds)
    XCTAssertFalse(locked.fromDraft, "after the lock only the saved bracket counts")
    XCTAssertEqual(locked.picks, ["R1-8v9": Self.id(8)])
    XCTAssertEqual(locked.tiebreak, 40)

    let none = BracketLogic.startingPicks(saved: saved, draft: nil, locked: false, seeds: seeds)
    XCTAssertFalse(none.fromDraft)
    XCTAssertEqual(none.picks, ["R1-8v9": Self.id(8)])

    let same = BracketLogic.startingPicks(saved: saved, draft: BracketDraft(picks: ["R1-8v9": Self.id(8)], tiebreak: 40),
                                          locked: false, seeds: seeds)
    XCTAssertFalse(same.fromDraft, "a draft equal to the saved bracket isn't 'unsaved'")

    let tiebreakOnly = BracketLogic.startingPicks(saved: saved, draft: BracketDraft(picks: ["R1-8v9": Self.id(8)], tiebreak: 61),
                                                  locked: false, seeds: seeds)
    XCTAssertTrue(tiebreakOnly.fromDraft)
    XCTAssertEqual(tiebreakOnly.tiebreak, 61)

    let fresh = BracketLogic.startingPicks(saved: nil, draft: draft, locked: false, seeds: seeds)
    XCTAssertTrue(fresh.fromDraft, "no bracket saved yet: the draft comes back")
    XCTAssertEqual(fresh.picks, draft.picks)

    // A draft pick that no longer fits (its team isn't in that game) is dropped.
    let stale = BracketLogic.startingPicks(saved: nil, draft: BracketDraft(picks: ["QF-1": Self.id(9)], tiebreak: nil),
                                           locked: false, seeds: seeds)
    XCTAssertEqual(stale.picks, [:])
  }

  // MARK: Errors

  func testErrorCopy() {
    XCTAssertEqual(BracketLogic.errorMessage("P0001: BRACKET_LOCKED"), "The playoff has kicked off, so brackets are locked.")
    XCTAssertEqual(BracketLogic.errorMessage("BRACKET_LOCK_UNKNOWN"), "The lock time isn't set yet. Try again later.")
    XCTAssertEqual(BracketLogic.errorMessage("TEAM_NOT_IN_SLOT"), "That team can't be in that game given your earlier picks. Reload and try again.")
    XCTAssertEqual(BracketLogic.errorMessage("BRACKET_HIDDEN_UNTIL_LOCK"), "Other brackets show up once the playoff kicks off.")
    XCTAssertEqual(BracketLogic.errorMessage("BAD_TIEBREAK"), "Title-game points must be between 0 and 200.")
    XCTAssertEqual(BracketLogic.errorMessage("weird"), "Something went wrong. Try again.")
  }
}
