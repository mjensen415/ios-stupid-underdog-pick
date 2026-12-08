import XCTest
@testable import Stupid_Underdog_Pick

/// SUP Pro team history + bowl-season week (web: src/lib/teamHistory.ts,
/// src/lib/proWeek.ts, tested in src/lib/proPostseason.test.ts).
final class TeamHistoryTests: XCTestCase {
  private var n = 0
  private func game(_ h: String, _ a: String, _ s: Double?, _ hp: Int?, _ ap: Int?) -> HistGame {
    n += 1
    return HistGame(id: "g\(n)", season: 2026, week: n, postseason: false, home: h, away: a, homePoints: hp, awayPoints: ap,
                    spread: s, startTime: Date(timeIntervalSince1970: Double(n) * 86400), final: hp != nil, event: nil)
  }

  private lazy var games: [HistGame] = [
    game("Ole Miss", "USC", -7, 20, 24),  // USC +7 road dog, wins: +7
    game("USC", "Utah", 3.5, 10, 30),     // USC +3.5 home dog, loses
    game("USC", "UCLA", -14, 35, 7),      // USC -14, wins
    game("USC", "Oregon", -2, 21, 24),    // USC -2, upset loss
    game("USC", "Stanford", nil, 28, 3),  // no line
    game("USC", "Nevada", 0, 31, 10),     // pick'em
  ]

  func testLinesAreTeamRelativeAndOnlyDogWinsScore() {
    let tg = TeamHistory.teamGames("USC", games)
    XCTAssertEqual(tg.count, 6)
    let om = tg.first { $0.opp == "Ole Miss" }!
    XCTAssertEqual(om.line, 7); XCTAssertEqual(om.role, .dog); XCTAssertEqual(om.result, "W"); XCTAssertEqual(om.supPts, 7)
    XCTAssertEqual(tg.first { $0.opp == "UCLA" }!.line, -14)
    XCTAssertEqual(tg.first { $0.opp == "UCLA" }!.supPts, 0)
    XCTAssertEqual(tg.first { $0.opp == "Stanford" }!.role, .none)
    XCTAssertEqual(tg.first { $0.opp == "Nevada" }!.role, .none)
  }

  func testRecordsAsDogAndFavorite() {
    let tg = TeamHistory.teamGames("USC", games)
    let d = TeamHistory.roleRecord(tg, .dog)
    XCTAssertEqual([d.games, d.wins, d.losses], [2, 1, 1])
    XCTAssertEqual(d.points, 7)
    XCTAssertEqual(d.avgLine!, 5.25, accuracy: 1e-9)
    XCTAssertEqual(d.expectedWins, TeamHistory.baseWin(7) + TeamHistory.baseWin(3.5), accuracy: 1e-9)
    let f = TeamHistory.roleRecord(tg, .fav)
    XCTAssertEqual([f.wins, f.losses], [1, 1])
    XCTAssertEqual(TeamHistory.overall(tg).wins, 4)
    XCTAssertEqual(TeamHistory.dogLine(TeamHistory.summarize("USC", games)), "As a dog: 1–1, +7 pts")
    XCTAssertEqual(TeamHistory.baseWin(10), 0.2209, accuracy: 0.001)  // 1 - Phi(10/13)
  }

  func testUpcomingGamesCountNowhere() {
    let up = [game("Texas", "Boise State", -20.5, nil, nil)]
    XCTAssertEqual(TeamHistory.teamGames("Boise State", up)[0].line, 20.5)
    XCTAssertNil(TeamHistory.teamGames("Boise State", up)[0].result)
    XCTAssertNil(TeamHistory.dogLine(TeamHistory.summarize("Boise State", up)))
  }

  func testProWeekSwitchesToBowlsAfterTheRegularSeason() {
    XCTAssertEqual(ProWeek.week(current: 13, regularSeasonOver: false), 13)
    XCTAssertEqual(ProWeek.week(current: 13, regularSeasonOver: true), 101)
    XCTAssertEqual(ProWeek.label(101), "Bowl season")
    XCTAssertEqual(ProWeek.label(9), "Week 9")
    XCTAssertEqual(ProWeek.period(101), "this bowl season")
    XCTAssertEqual(ProWeek.period(9), "this week")
  }
}
