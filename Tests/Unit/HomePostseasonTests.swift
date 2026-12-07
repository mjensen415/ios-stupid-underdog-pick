import XCTest
@testable import Stupid_Underdog_Pick

/// Home's Postseason section (1.3.9): order, and exactly one entry per
/// contest (a fill card until the picks are in, then a progress row).
final class HomePostseasonTests: XCTestCase {
  private let pt = TimeZone(identifier: "America/Los_Angeles")!
  // Mon Dec 7 2026, noon PT.
  private let now = ISO8601DateFormatter().date(from: "2026-12-07T20:00:00Z")!
  // Fri Dec 18 2026, 5 PM PT.
  private let lock = ISO8601DateFormatter().date(from: "2026-12-19T01:00:00Z")!

  private func c(_ kind: String, id: String? = nil, cap: Int = 10, first: Date? = nil, last: Date? = nil,
                 status: String = "open") -> Contest {
    let name = ["bracket": "2026 CFP Bracket", "bowl_season": "2026 Bowl Games",
                "championship_week": "2026 Championship Week"][kind] ?? "Other"
    return Contest(id: id ?? "cfb-2026-\(kind)", kind: kind, name: name, season: 2026, status: status,
                   default_picks_per_user: cap, include_cfp: true, game_count: 40,
                   first_kickoff: first, last_kickoff: last, sort_order: 1)
  }

  private var bracket: Contest { c("bracket", first: lock, last: lock) }
  private var bowls: Contest {
    c("bowl_season", first: now.addingTimeInterval(12 * 86_400), last: now.addingTimeInterval(36 * 86_400))
  }

  func testOrderIsBracketThenBowlsThenTheRestAndNoChampionshipWeek() {
    let other = c("survivor", id: "x")
    let cw = c("championship_week")
    let ids = HomePostseason.ordered([other, bowls, cw, bracket]).map(\.id)
    XCTAssertEqual(ids, ["cfb-2026-bracket", "cfb-2026-bowl_season", "x"])
  }

  func testIncompleteBracketIsOnlyTheFillCard() {
    let items = HomePostseason.items([bracket], progress: ["cfb-2026-bracket": .init(picked: 4, total: 11, complete: false)],
                                     now: now, timeZone: pt)
    XCTAssertEqual(items, [.fill(bracket, title: "Fill out your CFP bracket", detail: "4 of 11 picked · Locks Fri Dec 18", started: true)])
  }

  func testElevenPicksWithoutTheTiebreakerStillNudges() {
    let item = HomePostseason.item(bracket, progress: .init(picked: 11, total: 11, complete: false), now: now, timeZone: pt)
    guard case .fill = item else { return XCTFail("\(item)") }
  }

  func testBracketThatFailedToLoadStillNudges() {
    let item = HomePostseason.item(bracket, progress: nil, now: now, timeZone: pt)
    XCTAssertEqual(item, .fill(bracket, title: "Fill out your CFP bracket", detail: "11 picks · Locks Fri Dec 18", started: false))
  }

  func testCompleteBracketIsOnlyTheRow() {
    let item = HomePostseason.item(bracket, progress: .init(picked: 11, total: 11, complete: true), now: now, timeZone: pt)
    XCTAssertEqual(item, .row(bracket, detail: "11/11 picked · Locks Fri Dec 18"))
  }

  func testLockedBracketShowsPointsAndRank() {
    let after = lock.addingTimeInterval(86_400)
    let ranked = HomePostseason.item(bracket, progress: .init(picked: 11, total: 11, complete: true, points: 6, rank: 3, of: 40),
                                     now: after, timeZone: pt)
    XCTAssertEqual(ranked, .row(bracket, detail: "6 pts · #3 of 40"))
    // No nudge after the lock, even if unfinished.
    XCTAssertEqual(HomePostseason.item(bracket, progress: .init(picked: 5, total: 11, complete: false), now: after, timeZone: pt),
                   .row(bracket, detail: "5/11 picked · Locked"))
    XCTAssertEqual(HomePostseason.item(bracket, progress: nil, now: after, timeZone: pt), .row(bracket, detail: "Locked"))
  }

  func testBowlsAreAFillCardUntilEveryPickIsIn() {
    let none = HomePostseason.item(bowls, progress: .init(picked: 0, total: 10, complete: false), now: now, timeZone: pt)
    XCTAssertEqual(none, .fill(bowls, title: "Make your 10 bowl picks", detail: "Dec 19 – Jan 12", started: false))
    let some = HomePostseason.item(bowls, progress: .init(picked: 3, total: 10, complete: false), now: now, timeZone: pt)
    XCTAssertEqual(some, .fill(bowls, title: "Make your 10 bowl picks", detail: "3 of 10 picked · Dec 19 – Jan 12", started: true))
    let all = HomePostseason.item(bowls, progress: .init(picked: 10, total: 10, complete: true), now: now, timeZone: pt)
    XCTAssertEqual(all, .row(bowls, detail: "10/10 picked · Dec 19 – Jan 12"))
  }

  func testBowlsAfterKickoffShowPointsAndRank() {
    let during = now.addingTimeInterval(20 * 86_400)
    let item = HomePostseason.item(bowls, progress: .init(picked: 10, total: 10, complete: true, points: 7.5, rank: 1, of: 12),
                                   now: during, timeZone: pt)
    XCTAssertEqual(item, .row(bowls, detail: "10/10 picked · 7.5 pts · #1 of 12"))
  }

  func testNoBowlNudgeOncePickingIsOver() {
    let after = now.addingTimeInterval(40 * 86_400)
    let item = HomePostseason.item(bowls, progress: .init(picked: 4, total: 10, complete: false), now: after, timeZone: pt)
    guard case .row = item else { return XCTFail("\(item)") }
  }

  func testEachContestAppearsOnce() {
    let items = HomePostseason.items([bracket, bowls], progress: [:], now: now, timeZone: pt)
    XCTAssertEqual(items.map(\.id), ["cfb-2026-bracket", "cfb-2026-bowl_season"])
  }
}
