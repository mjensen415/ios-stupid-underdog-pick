import XCTest

/// Walks the contest screens and attaches a screenshot of each, for the
/// release handoff. LOCAL Supabase only, and only when SUP_E2E_SCREENSHOTS=1
/// (see ContestPickUITests for the other variables). Leaves no picks behind.
final class ContestScreenshotTests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    let env = ProcessInfo.processInfo.environment
    guard env["SUP_E2E_SCREENSHOTS"] == "1", let url = env["SUP_E2E_URL"], let key = env["SUP_E2E_ANON_KEY"],
          let email = env["SUP_E2E_EMAIL"], let password = env["SUP_E2E_PASSWORD"],
          let host = URL(string: url)?.host, ["127.0.0.1", "localhost"].contains(host) else {
      throw XCTSkip("Screenshot run not requested")
    }
    app = XCUIApplication()
    app.launchEnvironment = ["SUPABASE_URL": url, "SUPABASE_ANON_KEY": key,
                             "SUP_UITEST_EMAIL": email, "SUP_UITEST_PASSWORD": password]
    app.launch()
  }

  func testContestScreens() {
    let bowl = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2026 Bowl Games")).firstMatch
    XCTAssertTrue(bowl.waitForExistence(timeout: 20))
    for _ in 0..<3 where !bowl.isHittable { app.swipeUp() }
    sleep(2)
    shot("01-home-postseason")

    app.buttons["All"].firstMatch.tap()
    sleep(2)
    shot("02-hub")

    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2026 Bowl Games")).firstMatch.tap()
    XCTAssertTrue(app.staticTexts["contest-usage"].waitForExistence(timeout: 15))
    sleep(3)
    shot("03-bowl-picks")
    app.buttons.matching(identifier: "pick-button").firstMatch.tap()
    sleep(3)
    shot("04-bowl-picked")
    app.swipeUp(); sleep(1)
    shot("05-bowl-later-games")
    app.swipeDown(); app.swipeDown(); sleep(1)
    app.buttons["contest-tab-Leaderboard"].tap(); sleep(3)
    shot("06-bowl-leaderboard")
    app.buttons["contest-tab-Picks"].tap(); sleep(1)
    if app.buttons["remove-button"].firstMatch.waitForExistence(timeout: 5) { app.buttons["remove-button"].firstMatch.tap() }
    sleep(2)

    app.navigationBars.buttons.element(boundBy: 0).tap()
    let cw = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2026 Championship Week")).firstMatch
    XCTAssertTrue(cw.waitForExistence(timeout: 10))
    cw.tap(); sleep(3)
    shot("07-cw-results")
    app.buttons["contest-tab-My picks"].tap(); sleep(2)
    shot("08-cw-my-picks")
    app.buttons["contest-tab-Leaderboard"].tap(); sleep(3)
    shot("09-cw-leaderboard")
  }

  private func shot(_ name: String) {
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }
}
