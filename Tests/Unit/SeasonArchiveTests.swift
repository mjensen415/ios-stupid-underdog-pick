import XCTest
@testable import Stupid_Underdog_Pick

/// Past seasons (1.3.10): which seasons are archived, week winners, my
/// pick per week, and Championship Week's headline (same as web).
final class SeasonArchiveTests: XCTestCase {
  private let a = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
  private let b = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
  private let c = UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!

  // MARK: Seasons

  func testCurrentSeasonIsArchivedOnceTheFlagIsOn() {
    XCTAssertEqual(SeasonArchive.seasons(current: 2026, regularSeasonOver: true, withStandings: [2026, 2025, 2025, 2024]),
                   [2026, 2025, 2024])
  }

  func testCurrentSeasonIsNotArchivedWhileItsRegularSeasonRuns() {
    XCTAssertEqual(SeasonArchive.seasons(current: 2026, regularSeasonOver: false, withStandings: [2026, 2025]), [2025])
  }

  func testNoFutureSeasonsAndNoContextKeepsWhatHasStandings() {
    XCTAssertEqual(SeasonArchive.seasons(current: 2026, regularSeasonOver: true, withStandings: [2027]), [2026])
    XCTAssertEqual(SeasonArchive.seasons(current: nil, regularSeasonOver: false, withStandings: [2024, 2025]), [2025, 2024])
  }

  func testTitle() {
    XCTAssertEqual(SeasonArchive.title(season: 2026, sport: "cfb"), "2026 CFB Season · Final")
  }

  // MARK: Weeks

  private func row(_ u: UUID, _ w: Int, _ p: Double) -> SeasonArchive.WeekRow {
    .init(user_id: u, week: w, points: p, win: p > 0 ? 1 : 0, loss: p > 0 ? 0 : 1)
  }

  func testWeekWinnersTiesAndScorelessWeeks() {
    let results = SeasonArchive.weekResults([
      row(a, 1, 0), row(b, 1, 6),
      row(a, 2, 0), row(b, 2, 0),
      row(a, 6, 3.5), row(c, 6, 3.5), row(b, 6, 0),
    ])
    XCTAssertEqual(results.map(\.week), [1, 2, 6])
    XCTAssertEqual(results[0], .init(week: 1, top: 6, winners: [b]))
    XCTAssertEqual(results[1], .init(week: 2, top: 0, winners: []))
    XCTAssertEqual(results[2].winners, [a, c])
    let names = [a: "E2E Player", b: "Rival One", c: "Rival Two"]
    XCTAssertEqual(SeasonArchive.winnersLabel(results[0], names: names), "Rival One")
    XCTAssertEqual(SeasonArchive.winnersLabel(results[1], names: names), "Nobody cashed a dog")
    XCTAssertEqual(SeasonArchive.winnersLabel(results[2], names: names), "Tie: E2E Player and Rival Two")
  }

  private func history(_ json: String) throws -> [PickHistoryRow] {
    let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601withFallback
    return try d.decode([PickHistoryRow].self, from: Data(json.utf8))
  }

  func testMyPickPerWeek() throws {
    let t = "00000000-0000-0000-0000-0000000000f1", o = "00000000-0000-0000-0000-0000000000f2"
    func pick(_ w: Int, final: Bool, winner: String?, pts: Double) -> String {
      #"{"game_id":"\#(UUID().uuidString)","week":\#(w),"start_time":"2026-09-05T19:00:00+00:00","picked_team_id":"\#(t)","home_team_id":"\#(t)","away_team_id":"\#(o)","awarded_points":\#(pts),"is_final":\#(final),"winner_team_id":\#(winner.map { "\"\($0)\"" } ?? "null"),"picked_team":{"id":"\#(t)","name":"Toledo Rockets","short_name":"Toledo","logo_url":null},"home_team":null,"away_team":null}"#
    }
    let h = try history("[\(pick(3, final: true, winner: t, pts: 3.5)),\(pick(4, final: true, winner: o, pts: 0)),\(pick(5, final: false, winner: nil, pts: 0))]")
    XCTAssertEqual(SeasonArchive.myWeekText(SeasonArchive.myWeek(3, history: h)), "Toledo · won, +3.5")
    XCTAssertEqual(SeasonArchive.myWeekText(SeasonArchive.myWeek(4, history: h)), "Toledo · lost")
    XCTAssertEqual(SeasonArchive.myWeekText(SeasonArchive.myWeek(5, history: h)), "Toledo · pending")
    XCTAssertEqual(SeasonArchive.myWeekText(SeasonArchive.myWeek(7, history: h)), "No pick")
  }

  // MARK: Championship Week

  private func game(home: String, away: String, spread: Double?, closing: Double? = nil, hp: Int?, ap: Int?,
                    status: String = "final") -> ContestGame {
    var g = ContestGame(id: UUID(), start_time: nil, status: status, home_team_id: UUID(), away_team_id: UUID(),
                        home_name: home, away_name: away, latest_spread: spread)
    g.closing_spread = closing; g.home_points = hp; g.away_points = ap
    return g
  }

  func testDogWinnersMatchWeb() {
    let dogs = SeasonArchive.dogWinners([
      game(home: "Georgia", away: "Jacksonville State", spread: -12, closing: -13, hp: 20, ap: 27),  // away dog won, closing line used
      game(home: "Wake Forest", away: "Clemson", spread: 3, hp: 24, ap: 21),                       // home dog won
      game(home: "Ohio State", away: "Michigan", spread: -7, hp: 30, ap: 10),                      // favorite won
      game(home: "A", away: "B", spread: 0, hp: 10, ap: 13),                                       // pick'em: no dog
      game(home: "C", away: "D", spread: 3, hp: nil, ap: nil, status: "scheduled"),                // not final
    ])
    XCTAssertEqual(dogs, [.init(name: "Jacksonville State", points: 13), .init(name: "Wake Forest", points: 3)])
  }

  private func board(_ ranks: [(Int, String, Double)]) -> [ContestLeaderboardRow] {
    ranks.map { .init(rank: $0.0, user_id: UUID(), display_name: $0.1, points: $0.2, wins: 0, losses: 0, pending: 0, picks_used: 1, cap: 1) }
  }

  func testWinnerLineNobodyCashed() {
    let dogs = [SeasonArchive.DogWinner(name: "Jacksonville State", points: 13), .init(name: "Wake Forest", points: 3)]
    let line = SeasonArchive.winnerLine(board([(1, "A", 0), (1, "B", 0)]), dogs: dogs)
    XCTAssertEqual(line?.title, "Nobody cashed a dog")
    XCTAssertEqual(line?.detail, "Jacksonville State (+13) and Wake Forest (+3) won outright, but nobody picked either one. Nobody scored this time.")
  }

  func testWinnerLineWinnerTieAndNoDogs() {
    XCTAssertEqual(SeasonArchive.winnerLine(board([(1, "Rival One", 10), (2, "B", 0)]), dogs: [])?.title, "Rival One wins")
    XCTAssertEqual(SeasonArchive.winnerLine(board([(1, "A", 3.5), (1, "B", 3.5)]), dogs: [])?.detail, "3.5 points each")
    XCTAssertEqual(SeasonArchive.winnerLine(board([(1, "A", 0)]), dogs: [])?.title, "No dog won outright")
    XCTAssertNil(SeasonArchive.winnerLine([], dogs: []))
  }

  func testJoinNames() {
    XCTAssertEqual(SeasonArchive.joinNames(["A", "B", "C"]), "A, B and C")
  }
}
