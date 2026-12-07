import XCTest
@testable import Stupid_Underdog_Pick

/// Postseason contests (1.3.8): decoding the RPC shapes, row states, the cap
/// with group overrides, group eligibility, January dates and error copy.
final class ContestLogicTests: XCTestCase {
  private let home = UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!
  private let away = UUID(uuidString: "00000000-0000-0000-0000-0000000000b2")!
  private let gameId = UUID(uuidString: "00000000-0000-0000-0000-0000000000c3")!
  private let now = ISO8601DateFormatter().date(from: "2026-12-05T12:00:00Z")!

  private func game(status: String = "scheduled", start: String = "2026-12-05T20:00:00Z", spread: Double? = 7,
                    hp: Int? = nil, ap: Int? = nil, picksLocked: Bool? = false) -> ContestGame {
    ContestGame(id: gameId, start_time: ISO8601DateFormatter().date(from: start), status: status,
                home_team_id: home, away_team_id: away, home_name: "Home U", away_name: "Away St",
                latest_spread: spread, home_points: hp, away_points: ap, picks_locked: picksLocked)
  }

  private func pick(team: UUID, spread: Double, locked: Bool = false) -> ContestPick {
    ContestPick(game_id: gameId, picked_team_id: team, locked_spread: spread, locked: locked)
  }

  private func contest(kind: String = "bowl_season", status: String = "open", season: Int = 2026, cap: Int = 10) -> Contest {
    Contest(id: "cfb-\(season)-\(kind)", kind: kind, name: "\(season) \(kind)", season: season, status: status,
            default_picks_per_user: cap, include_cfp: true, game_count: 40, first_kickoff: nil, last_kickoff: nil, sort_order: 1)
  }

  // MARK: Decoding (shapes the RPCs actually return)

  func testDecodesContestsWithPostgresTimestamps() throws {
    let json = #"[{"id":"cfb-2026-bowl-games","kind":"bowl_season","name":"2026 Bowl Games","season":2026,"status":"open","default_picks_per_user":10,"include_cfp":true,"game_count":41,"first_kickoff":"2026-12-19T16:00:00+00:00","last_kickoff":"2027-01-11T00:30:00.123+00:00","sort_order":2}]"#
    let rows = try ContestsService.decoder().decode([Contest].self, from: Data(json.utf8))
    XCTAssertEqual(rows.first?.default_picks_per_user, 10)
    XCTAssertNotNil(rows.first?.first_kickoff)
    XCTAssertNotNil(rows.first?.last_kickoff, "fractional seconds must decode")
  }

  func testParsesEveryTimestampShapePostgresSends() {
    let expected = ISO8601DateFormatter().date(from: "2026-11-27T17:25:30Z")!
    for s in ["2026-11-27T17:25:30+00:00", "2026-11-27T17:25:30Z", "2026-11-27T17:25:30.342296+00:00",
              "2026-11-27T17:25:30.342+00:00", "2026-11-27 17:25:30+00", "2026-11-27T17:25:30.3+00:00"] {
      guard let d = ContestDates.parse(s) else { XCTFail("didn't parse \(s)"); continue }
      XCTAssertEqual(d.timeIntervalSince(expected), 0, accuracy: 1, s)
    }
    XCTAssertNil(ContestDates.parse("not a date"))
  }

  func testDecodesAGamesViewRow() throws {
    // Exactly what v_games_named returns for the columns ContestsService asks for
    // (no notes / is_cfp: those come from other tables).
    let json = #"[{"id":"9e8c8b1a-0631-4d8c-8b4e-2128154e33e7","start_time":"2026-12-04T17:25:30.342296+00:00","status":"scheduled","home_team_id":"b387d644-b323-4898-8edc-ed2f90dcea7b","away_team_id":"496c17df-bad1-4b02-8248-ffe8a631dd41","home_name":"Buffalo Bulls","away_name":"Toledo Rockets","home_short":"Buffalo","away_short":"Toledo","home_logo_url":null,"away_logo_url":null,"latest_spread":3.5,"home_points":null,"away_points":null,"picks_locked":null}]"#
    let games = try ContestsService.decoder().decode([ContestGame].self, from: Data(json.utf8))
    XCTAssertEqual(games.first?.homeLabel, "Buffalo")
    XCTAssertEqual(games.first?.latest_spread, 3.5)
    XCTAssertFalse(games.first?.is_cfp ?? true)
  }

  func testDecodesStateWithGroupOverride() throws {
    let json = #"{"contest_id":"cfb-2026-bowl-games","group_id":"00000000-0000-0000-0000-0000000000d4","entry_group_id":"00000000-0000-0000-0000-0000000000d4","custom_cap":true,"cap":3,"used":1,"first_kickoff":"2026-12-19T16:00:00+00:00","setting_locked":false,"picks":[{"game_id":"00000000-0000-0000-0000-0000000000c3","picked_team_id":"00000000-0000-0000-0000-0000000000a1","locked_spread":6.5,"locked":false,"created_at":"2026-12-04T10:00:00+00:00"}]}"#
    let s = try ContestsService.decoder().decode(ContestState.self, from: Data(json.utf8))
    XCTAssertTrue(s.custom_cap)
    XCTAssertEqual(s.cap, 3)
    XCTAssertEqual(s.picks.first?.locked_spread, 6.5)
  }

  func testDecodesStateForMainEntry() throws {
    let json = #"{"contest_id":"x","group_id":null,"entry_group_id":null,"custom_cap":false,"cap":10,"used":0,"first_kickoff":null,"setting_locked":false,"picks":[]}"#
    let s = try ContestsService.decoder().decode(ContestState.self, from: Data(json.utf8))
    XCTAssertNil(s.group_id)
    XCTAssertEqual(s.picks.count, 0)
  }

  func testDecodesLeaderboardWithNumericPoints() throws {
    let json = #"[{"rank":1,"user_id":"00000000-0000-0000-0000-0000000000e5","display_name":"Pat","points":13.5,"wins":2,"losses":1,"pending":0,"picks_used":3,"cap":3}]"#
    let rows = try ContestsService.decoder().decode([ContestLeaderboardRow].self, from: Data(json.utf8))
    XCTAssertEqual(rows.first?.points, 13.5)
  }

  // MARK: Underdog

  func testUnderdogFromHomeRelativeSpread() {
    XCTAssertEqual(ContestLogic.underdog(homeTeamId: home, awayTeamId: away, spread: 7)?.teamId, home)
    XCTAssertEqual(ContestLogic.underdog(homeTeamId: home, awayTeamId: away, spread: -3.5)?.teamId, away)
    XCTAssertEqual(ContestLogic.underdog(homeTeamId: home, awayTeamId: away, spread: -3.5)?.points, 3.5)
    XCTAssertNil(ContestLogic.underdog(homeTeamId: home, awayTeamId: away, spread: 0), "pick'em has no dog")
    XCTAssertNil(ContestLogic.underdog(homeTeamId: home, awayTeamId: away, spread: nil))
  }

  // MARK: Row state

  func testOpenGameWithPicksLeftIsPickable() {
    let s = ContestLogic.rowState(game: game(), pick: nil, used: 2, cap: 10, contestOpen: true, now: now)
    XCTAssertEqual(s, .open(.init(teamId: home, homeIsDog: true, points: 7)))
  }

  func testAtCapGamesAreNotPickable() {
    let s = ContestLogic.rowState(game: game(), pick: nil, used: 3, cap: 3, contestOpen: true, now: now)
    guard case .capReached = s else { return XCTFail("\(s)") }
  }

  func testClosedContestIsNotPickable() {
    let s = ContestLogic.rowState(game: game(), pick: nil, used: 0, cap: 10, contestOpen: false, now: now)
    guard case .capReached = s else { return XCTFail("\(s)") }
  }

  func testNoLine() {
    XCTAssertEqual(ContestLogic.rowState(game: game(spread: nil), pick: nil, used: 0, cap: 10, contestOpen: true, now: now), .noLine)
  }

  func testKickedOffUnpickedGameIsStarted() {
    let past = ContestLogic.rowState(game: game(start: "2026-12-05T11:00:00Z"), pick: nil, used: 0, cap: 10, contestOpen: true, now: now)
    XCTAssertEqual(past, .started(final: false))
    let flagged = ContestLogic.rowState(game: game(picksLocked: true), pick: nil, used: 0, cap: 10, contestOpen: true, now: now)
    XCTAssertEqual(flagged, .started(final: false))
    let live = ContestLogic.rowState(game: game(status: "in_progress"), pick: nil, used: 0, cap: 10, contestOpen: true, now: now)
    XCTAssertEqual(live, .started(final: false))
  }

  func testPickedBeforeKickoffCanBeRemoved() {
    let s = ContestLogic.rowState(game: game(), pick: pick(team: home, spread: 7), used: 1, cap: 10, contestOpen: true, now: now)
    guard case .picked = s else { return XCTFail("\(s)") }
  }

  func testPickedAfterKickoffIsLocked() {
    let s = ContestLogic.rowState(game: game(start: "2026-12-05T11:00:00Z"), pick: pick(team: home, spread: 7),
                                  used: 1, cap: 10, contestOpen: true, now: now)
    guard case .locked = s else { return XCTFail("\(s)") }
    let serverLocked = ContestLogic.rowState(game: game(), pick: pick(team: home, spread: 7, locked: true),
                                             used: 1, cap: 10, contestOpen: true, now: now)
    guard case .locked = serverLocked else { return XCTFail("\(serverLocked)") }
  }

  func testPickShowsTheLineItWasMadeAtNotTheCurrentOne() {
    // Picked home +7; the line has since moved to home +3.
    let s = ContestLogic.rowState(game: game(spread: 3), pick: pick(team: home, spread: 7), used: 1, cap: 10, contestOpen: true, now: now)
    XCTAssertEqual(s, .picked(.init(teamId: home, homeIsDog: true, points: 7)))
  }

  func testFinalDogWinScoresTheLockedSpread() {
    let s = ContestLogic.rowState(game: game(status: "final", spread: 3, hp: 24, ap: 21), pick: pick(team: home, spread: 7),
                                  used: 1, cap: 10, contestOpen: false, now: now)
    XCTAssertEqual(s, .won(points: 7))
  }

  func testFinalDogLossOrCoverOnlyScoresNothing() {
    // Dog (home +7) lost by 3: covered, but only outright wins count.
    let s = ContestLogic.rowState(game: game(status: "final", hp: 21, ap: 24), pick: pick(team: home, spread: 7),
                                  used: 1, cap: 10, contestOpen: false, now: now)
    XCTAssertEqual(s, .lost)
  }

  func testAwayDogWin() {
    let s = ContestLogic.rowState(game: game(status: "final", spread: -4.5, hp: 10, ap: 17), pick: pick(team: away, spread: -4.5),
                                  used: 1, cap: 10, contestOpen: false, now: now)
    XCTAssertEqual(s, .won(points: 4.5))
  }

  // MARK: Cap with group overrides

  private func state(cap: Int, custom: Bool, used: Int = 0) -> ContestState {
    ContestState(contest_id: "x", group_id: custom ? UUID() : nil, entry_group_id: nil, custom_cap: custom,
                 cap: cap, used: used, first_kickoff: nil, setting_locked: false, picks: [])
  }

  func testCapFallsBackToContestDefaultBeforeStateLoads() {
    XCTAssertEqual(ContestLogic.effectiveCap(state: nil, contest: contest(cap: 10)), 10)
  }

  func testGroupOverrideCapWins() {
    // A group set 3 picks: the server resolves it; the app uses the server's cap.
    XCTAssertEqual(ContestLogic.effectiveCap(state: state(cap: 3, custom: true), contest: contest(cap: 10)), 3)
  }

  func testGroupOnDefaultCapUsesMain() {
    XCTAssertEqual(ContestLogic.effectiveCap(state: state(cap: 10, custom: false), contest: contest(cap: 10)), 10)
  }

  func testGroupCapGatesPicking() {
    let cap = ContestLogic.effectiveCap(state: state(cap: 2, custom: true, used: 2), contest: contest(cap: 10))
    let s = ContestLogic.rowState(game: game(), pick: nil, used: 2, cap: cap, contestOpen: true, now: now)
    guard case .capReached = s else { return XCTFail("\(s)") }
  }

  // MARK: Groups

  func testEligibleGroupsMatchWeb() throws {
    func g(_ name: String, sport: String, type: String, role: String) -> String {
      #"{"group_id":"\#(UUID().uuidString)","name":"\#(name)","slug":"\#(name)","avatar_url":null,"is_private":false,"description":null,"sport":"\#(sport)","game_type":"\#(type)","member_count":3,"my_role":"\#(role)","joined_at":null,"rank":null,"my_points":null,"leader_points":null}"#
    }
    let json = "[" + [g("cfb", sport: "cfb", type: "underdog", role: "member"),
                      g("both", sport: "both", type: "both", role: "owner"),
                      g("nfl", sport: "nfl", type: "underdog", role: "member"),
                      g("pickems", sport: "nfl", type: "pickems", role: "member"),
                      g("pending", sport: "cfb", type: "underdog", role: "pending")].joined(separator: ",") + "]"
    let groups = try JSONDecoder().decode([MyGroup].self, from: Data(json.utf8))
    XCTAssertEqual(ContestLogic.eligibleGroups(groups).map(\.name), ["cfb", "both"])
  }

  // MARK: January belongs to the previous season

  private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
  private func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

  func testJanuaryIsPreviousSeason() {
    XCTAssertEqual(ContestLogic.season(for: date("2027-01-12T01:00:00Z"), calendar: utc), 2026)
    XCTAssertEqual(ContestLogic.season(for: date("2026-12-05T12:00:00Z"), calendar: utc), 2026)
    XCTAssertEqual(ContestLogic.season(for: date("2026-08-29T12:00:00Z"), calendar: utc), 2026)
    XCTAssertEqual(ContestLogic.season(for: date("2026-07-31T12:00:00Z"), calendar: utc), 2025)
  }

  func testHubInJanuaryStillShowsThisSeasonsContests() {
    let all = [contest(kind: "championship_week", status: "closed"), contest(kind: "bowl_season", status: "open"),
               contest(kind: "bowl_season", status: "closed", season: 2025)]
    let hub = ContestLogic.hub(all, now: date("2027-01-05T12:00:00Z"), calendar: utc)
    XCTAssertEqual(hub.open.map(\.kind), ["bowl_season"])
    XCTAssertEqual(hub.recentlyClosed.map(\.id), ["cfb-2026-championship_week"], "last season's contests aren't 'recent'")
  }

  func testHubShowsTheBracketButLeavesOutUnknownKinds() {
    // The bracket is native since 1.3.9; unknown kinds still get no card and no web link.
    let hub = ContestLogic.hub([contest(kind: "bracket"), contest(kind: "something_new"), contest(kind: "championship_week")],
                               now: date("2026-12-05T12:00:00Z"), calendar: utc)
    XCTAssertEqual(hub.open.map(\.kind), ["bracket", "championship_week"])
  }

  func testDateRangeAcrossNewYear() {
    let utcZone = TimeZone(identifier: "UTC")!
    XCTAssertEqual(ContestLogic.dateRange(date("2026-12-19T16:00:00Z"), date("2027-01-11T20:00:00Z"), timeZone: utcZone), "Dec 19 – Jan 11")
    XCTAssertEqual(ContestLogic.dateRange(date("2026-12-05T16:00:00Z"), date("2026-12-05T23:00:00Z"), timeZone: utcZone), "Dec 5")
    XCTAssertEqual(ContestLogic.dateRange(nil, nil), "Games coming soon")
  }

  func testJanuaryGameInASeason2026ContestIsPickable() {
    // CFP/bowl games in January are part of the 2026 contest; nothing about
    // the calendar year should block them.
    let jan = game(start: "2027-01-09T00:30:00Z", spread: -2.5)
    let s = ContestLogic.rowState(game: jan, pick: nil, used: 0, cap: 10, contestOpen: true, now: date("2027-01-02T12:00:00Z"))
    XCTAssertEqual(s, .open(.init(teamId: away, homeIsDog: false, points: 2.5)))
  }

  // MARK: Errors

  func testServerErrorCodesMapToCopy() {
    XCTAssertEqual(ContestLogic.errorMessage("PostgrestError(message: \"PICK_CAP_REACHED\")"),
                   "You've used all your picks. Remove one that hasn't kicked off to pick a different game.")
    XCTAssertEqual(ContestLogic.errorMessage("PICKS_LOCKED_AFTER_KICKOFF"), "That game has kicked off, so the pick is locked.")
    XCTAssertEqual(ContestLogic.errorMessage("NOT_UNDERDOG"),
                   "You can only pick the underdog. The line may have changed, so reload and try again.")
    XCTAssertEqual(ContestLogic.errorMessage("weird"), "Something went wrong. Try again.")
  }

  func testLineFormatting() {
    XCTAssertEqual(ContestLogic.fmtLine(7), "7")
    XCTAssertEqual(ContestLogic.fmtLine(3.5), "3.5")
  }
}
