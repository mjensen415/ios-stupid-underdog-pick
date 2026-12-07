import XCTest

/// End-to-end pick flow against a LOCAL Supabase seeded with
/// scripts/e2e/seed_contest_e2e.sql (an open Bowl Games contest, cap 2,
/// three future games with lines, one game already kicked off).
///
/// Run with the local stack up:
///   TEST_RUNNER_SUP_E2E_URL=http://127.0.0.1:54321 \
///   TEST_RUNNER_SUP_E2E_ANON_KEY=<local anon key> \
///   TEST_RUNNER_SUP_E2E_EMAIL=e2e@sup.test TEST_RUNNER_SUP_E2E_PASSWORD=<seed password> \
///   xcodebuild test ... -only-testing:"Stupid Underdog PickUITests"
/// Without those variables every test is skipped, so the normal suite
/// never touches a real server.
final class ContestPickUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    let env = ProcessInfo.processInfo.environment
    guard let url = env["SUP_E2E_URL"], let key = env["SUP_E2E_ANON_KEY"],
          let email = env["SUP_E2E_EMAIL"], let password = env["SUP_E2E_PASSWORD"],
          let host = URL(string: url)?.host, ["127.0.0.1", "localhost"].contains(host) else {
      throw XCTSkip("Local Supabase E2E variables not set")
    }
    app = XCUIApplication()
    app.launchEnvironment = [
      "SUPABASE_URL": url, "SUPABASE_ANON_KEY": key,
      "SUP_UITEST_EMAIL": email, "SUP_UITEST_PASSWORD": password,
    ]
    app.launch()
  }

  /// Home -> Postseason card -> the contest's Picks tab.
  private func openContest() {
    // 1.3.9: "Make your N bowl picks" until every pick is in, then the row.
    let fill = app.descendants(matching: .any)["home-fill-cfb-2026-bowl-games"]
    let row = app.descendants(matching: .any)["home-contest-cfb-2026-bowl-games"]
    XCTAssertTrue(fill.waitForExistence(timeout: 20) || row.exists, "Home shows the open contest")
    let card = fill.exists ? fill : row
    // Clear the floating tab bar before tapping.
    for _ in 0..<3 where !card.isHittable { app.swipeUp() }
    // Home reloads its cards on appear; a tap mid-reload can miss, so retry.
    let usage = app.staticTexts["contest-usage"]
    for _ in 0..<3 where !usage.exists {
      (fill.exists ? fill : row).tap()
      _ = usage.waitForExistence(timeout: 8)
    }
    XCTAssertTrue(usage.waitForExistence(timeout: 7))
  }

  private func usage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
    let label = app.staticTexts["contest-usage"]
    let ok = NSPredicate(format: "label == %@", text)
    let exp = expectation(for: ok, evaluatedWith: label)
    wait(for: [exp], timeout: 10)
  }

  func testPickThenUnpick() {
    openContest()
    usage("0 of 2 picks used")
    app.buttons.matching(identifier: "pick-button").firstMatch.tap()
    usage("1 of 2 picks used")
    XCTAssertTrue(app.descendants(matching: .any)["status-Picked"].waitForExistence(timeout: 5))
    attach("after-pick")
    app.buttons["remove-button"].firstMatch.tap()
    usage("0 of 2 picks used")
    XCTAssertFalse(app.buttons["remove-button"].exists)
  }

  func testCapBlocksAThirdPick() {
    openContest()
    usage("0 of 2 picks used")
    let picks = app.buttons.matching(identifier: "pick-button")
    picks.element(boundBy: 0).tap()
    usage("1 of 2 picks used")
    picks.element(boundBy: 0).tap()   // the first remaining open game
    usage("2 of 2 picks used")
    let left = app.buttons.matching(identifier: "pick-button").firstMatch
    XCTAssertTrue(left.waitForExistence(timeout: 5))
    XCTAssertFalse(left.isEnabled, "at the cap, remaining games can't be picked")
    attach("at-cap")
    // Clean up so the tests can run in any order.
    while app.buttons["remove-button"].firstMatch.exists {
      app.buttons["remove-button"].firstMatch.tap()
      sleep(2)
    }
    usage("0 of 2 picks used")
  }

  func testKickedOffGameIsLocked() {
    openContest()
    // The seeded started game has no pick button, only its status.
    XCTAssertTrue(app.descendants(matching: .any)["status-Started"].waitForExistence(timeout: 10))
    attach("started-game")
  }

  func testLeaderboardHighlightsMe() {
    openContest()
    usage("0 of 2 picks used")
    // On the board once you've picked.
    app.buttons.matching(identifier: "pick-button").firstMatch.tap()
    usage("1 of 2 picks used")
    app.buttons["contest-tab-Leaderboard"].tap()
    XCTAssertTrue(app.descendants(matching: .any)["contest-board-me"].waitForExistence(timeout: 10))
    attach("leaderboard")
    app.buttons["contest-tab-Picks"].tap()
    app.buttons["remove-button"].firstMatch.tap()
    usage("0 of 2 picks used")
  }

  private func attach(_ name: String) {
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }
}
