import XCTest

/// CFP bracket end to end, against a LOCAL Supabase only. Same variables as
/// ContestPickUITests, plus SUP_E2E_BRACKET to say which state the local DB is in:
///
///   psql ... -v mode=open -f scripts/e2e/seed_bracket_e2e.sql
///   TEST_RUNNER_SUP_E2E_BRACKET=open   xcodebuild test ... -only-testing:"Stupid Underdog PickUITests/BracketUITests"
///   psql ... -v mode=locked -f scripts/e2e/seed_bracket_e2e.sql
///   TEST_RUNNER_SUP_E2E_BRACKET=locked xcodebuild test ... -only-testing:"Stupid Underdog PickUITests/BracketUITests"
///
/// Each test skips unless its mode is set, so the normal suite never touches a server.
/// Screenshots of all three screens are attached (keepAlways) for the handoff.
final class BracketUITests: XCTestCase {
  private var app: XCUIApplication!
  private var mode = ""

  override func setUpWithError() throws {
    continueAfterFailure = false
    let env = ProcessInfo.processInfo.environment
    guard let url = env["SUP_E2E_URL"], let key = env["SUP_E2E_ANON_KEY"],
          let email = env["SUP_E2E_EMAIL"], let password = env["SUP_E2E_PASSWORD"],
          let host = URL(string: url)?.host, ["127.0.0.1", "localhost"].contains(host),
          let m = env["SUP_E2E_BRACKET"] else {
      throw XCTSkip("Local bracket E2E variables not set")
    }
    mode = m
    app = XCUIApplication()
    app.launchEnvironment = ["SUPABASE_URL": url, "SUPABASE_ANON_KEY": key,
                             "SUP_UITEST_EMAIL": email, "SUP_UITEST_PASSWORD": password]
  }

  // MARK: Helpers

  private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

  private func scrollTo(_ el: XCUIElement, maxSwipes: Int = 6) {
    for _ in 0..<maxSwipes where !(el.exists && el.isHittable) { app.swipeUp() }
    // The pick screen's bottom bar sits over the scroll view: a row half under
    // it reports hittable, but the tap lands on the bar. Nudge it clear.
    let bar = element("bracket-pick-count")
    guard bar.exists else { return }
    let barTop = bar.frame.minY - 16
    for _ in 0..<4 where el.frame.maxY > barTop {
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
      start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -160)))
    }
  }

  private func openBracketFromHome() {
    let card = element("home-fill-bracket")
    let contestCard = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2026 CFP Bracket")).firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 25) || contestCard.waitForExistence(timeout: 5), "Home shows the bracket")
    tapCard(card.exists ? card : contestCard, until: element("bracket-lock-bar"))
  }

  private func count(_ n: Int, file: StaticString = #filePath, line: UInt = #line) {
    let label = element("bracket-pick-count")
    let exp = expectation(for: NSPredicate(format: "label == %@", "\(n) of 11 picked"), evaluatedWith: label)
    wait(for: [exp], timeout: 10)
  }

  private func pick(_ slot: String, seed: Int) {
    let b = element("bracket-team-\(slot)-\(seed)")
    XCTAssertTrue(b.waitForExistence(timeout: 10), "\(slot) seed \(seed)")
    scrollTo(b)
    b.tap()
  }

  /// Tap a card once scrolling has settled; a tap during the swipe's momentum only stops the scroll.
  private func tapCard(_ card: XCUIElement, until destination: XCUIElement) {
    scrollTo(card)
    for _ in 0..<3 {
      sleep(1)
      card.tap()
      if destination.waitForExistence(timeout: 10) { return }
    }
  }

  /// The round tabs sit near the top; at large text sizes they can end up under
  /// the bottom bar, so bring them back into view before tapping.
  private func round(_ r: String) {
    let tab = element("bracket-round-\(r)")
    let bar = element("bracket-pick-count")
    for _ in 0..<6 where bar.exists && tab.frame.maxY > bar.frame.minY - 16 { app.swipeDown() }
    tab.tap()
  }

  private func isPicked(_ slot: String, seed: Int) -> Bool {
    (element("bracket-team-\(slot)-\(seed)").label).hasSuffix(", picked")
  }

  private func shot(_ name: String) {
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }

  // MARK: Open (before the lock)

  /// Pick round 1 and save a partial bracket; finish it, change an early pick
  /// (its later picks clear), save, leave, reopen: everything comes back.
  func testPickFullBracketChangeSaveAndRestore() throws {
    guard mode == "open" else { throw XCTSkip("needs mode=open") }
    app.launch()
    shot("00-home-fill-bracket")
    openBracketFromHome()
    XCTAssertTrue(element("bracket-lock-bar").waitForExistence(timeout: 15))
    XCTAssertTrue(element("bracket-byes").exists)
    count(0)
    shot("01-pick-round1-empty")

    // Round 1, official order: 12 at 5, 9 at 8, 11 at 6, 10 at 7.
    pick("R1-5v12", seed: 5); pick("R1-8v9", seed: 9); pick("R1-6v11", seed: 6); pick("R1-7v10", seed: 7)
    count(4)
    shot("02-pick-round1-done")

    // A partial bracket saves, and review says what's missing.
    round("F")
    element("bracket-review").tap()
    XCTAssertTrue(element("bracket-missing").waitForExistence(timeout: 5))
    scrollTo(element("bracket-save"))
    element("bracket-save").tap()
    XCTAssertTrue(element("bracket-saved").waitForExistence(timeout: 10))
    XCTAssertTrue(element("bracket-saved").label.contains("4 of 11 picked"), element("bracket-saved").label)
    shot("02b-review-partial-saved")
    element("bracket-edit-picks").tap()
    round("R1")
    element("bracket-next-round").tap()
    XCTAssertTrue(element("bracket-team-QF-4-5").waitForExistence(timeout: 5), "my R1 winner meets the bye team")
    pick("QF-4", seed: 5); pick("QF-1", seed: 1); pick("QF-3", seed: 6); pick("QF-2", seed: 7)
    count(8)
    shot("03-pick-quarters")
    element("bracket-next-round").tap()
    pick("SF-A", seed: 1); pick("SF-B", seed: 7)
    element("bracket-next-round").tap()
    pick("F", seed: 1)
    count(11)
    shot("04-pick-title")

    // Change an early pick: Texas Tech over Miami clears QF-2, SF-B and F.
    round("R1")
    pick("R1-7v10", seed: 10)
    count(8)
    round("QF")
    XCTAssertTrue(element("bracket-team-QF-2-10").waitForExistence(timeout: 5))
    XCTAssertFalse(isPicked("QF-2", seed: 10))
    round("SF")
    XCTAssertTrue(element("bracket-empty-SF-B").exists, "SF-B waits on the cleared quarterfinal")
    // Tapping a picked team un-picks it (and its dependents).
    pick("SF-A", seed: 1)
    count(7)
    pick("SF-A", seed: 1)
    count(8)
    // Finish again with the new path.
    round("QF"); pick("QF-2", seed: 10)
    round("SF"); pick("SF-B", seed: 10)
    round("F"); pick("F", seed: 1)
    count(11)

    element("bracket-review").tap()
    XCTAssertTrue(element("bracket-champion-card").waitForExistence(timeout: 5))
    let tb = app.textFields["bracket-tiebreak"]
    tb.tap()
    tb.typeText("52")
    app.buttons["Done"].firstMatch.tap()
    shot("05-review")
    scrollTo(element("bracket-save"))
    element("bracket-save").tap()
    XCTAssertTrue(element("bracket-saved").waitForExistence(timeout: 10), "saved")
    shot("06-review-saved")

    // Leave and come back: the saved bracket is restored.
    app.terminate()
    app.launch()
    let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2026 CFP Bracket")).firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 25))
    XCTAssertFalse(element("home-fill-bracket").exists, "a complete bracket hides the Home nudge")
    XCTAssertTrue(card.label.contains("11/11 picked"), card.label)
    XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2026 CFP Bracket")).count, 1,
                   "one bracket entry on Home")
    shot("06b-home-bracket-row")
    tapCard(card, until: element("bracket-lock-bar"))
    XCTAssertTrue(element("bracket-lock-bar").waitForExistence(timeout: 15))
    count(11)
    XCTAssertTrue(isPicked("R1-7v10", seed: 10))
    round("F")
    let champ = element("bracket-team-F-1")
    if !champ.waitForExistence(timeout: 10) {
      shot("debug-restored-final")
      let tree = XCTAttachment(string: app.debugDescription)
      tree.name = "debug-tree"; tree.lifetime = .keepAlways; add(tree)
    }
    XCTAssertTrue(champ.exists)
    XCTAssertTrue(isPicked("F", seed: 1))
  }

  /// Unsaved picks survive the app being killed, and leaving asks to save
  /// or discard. Works whatever is saved already (runs after the test above).
  func testUnsavedPicksSurviveRelaunchAndLeavingAsks() throws {
    guard mode == "open" else { throw XCTSkip("needs mode=open") }
    app.launch()
    openBracketFromHome()
    XCTAssertTrue(element("bracket-lock-bar").waitForExistence(timeout: 15))
    XCTAssertFalse(element("bracket-unsaved-note").exists)
    // Flip the 12-at-5 pick: whatever was saved, this is now an unsaved change.
    let was12 = isPicked("R1-5v12", seed: 12)
    let seed = was12 ? 5 : 12
    pick("R1-5v12", seed: seed)
    XCTAssertTrue(isPicked("R1-5v12", seed: seed))

    // Kill the app without saving, relaunch: the change is back, with a note.
    app.terminate()
    app.launch()
    openBracketFromHome()
    XCTAssertTrue(element("bracket-unsaved-note").waitForExistence(timeout: 15), "restored note")
    XCTAssertTrue(isPicked("R1-5v12", seed: seed), "unsaved pick restored after relaunch")
    shot("11-unsaved-restored")

    // Leaving asks. Discard goes back to what was saved.
    element("bracket-back").tap()
    let alert = app.alerts["You have unsaved picks. Save or discard?"]
    XCTAssertTrue(alert.waitForExistence(timeout: 5))
    shot("12-leave-save-or-discard")
    alert.buttons["Keep editing"].tap()
    XCTAssertTrue(element("bracket-lock-bar").exists, "Keep editing stays")
    element("bracket-back").tap()
    XCTAssertTrue(alert.waitForExistence(timeout: 5))
    alert.buttons["Discard"].tap()
    openBracketFromHome()
    XCTAssertTrue(element("bracket-lock-bar").waitForExistence(timeout: 15))
    XCTAssertEqual(isPicked("R1-5v12", seed: 12), was12, "discarded")
    XCTAssertFalse(element("bracket-unsaved-note").exists)

    // Change it again and leave with Save: it's kept, and nothing is left unsaved.
    pick("R1-5v12", seed: seed)
    element("bracket-back").tap()
    XCTAssertTrue(alert.waitForExistence(timeout: 5))
    alert.buttons["Save"].tap()
    XCTAssertTrue(element("bracket-lock-bar").waitForNonExistence(timeout: 15), "saved and left")
    app.terminate()
    app.launch()
    openBracketFromHome()
    XCTAssertTrue(element("bracket-lock-bar").waitForExistence(timeout: 15))
    XCTAssertTrue(isPicked("R1-5v12", seed: seed), "saved from the prompt")
    XCTAssertFalse(element("bracket-unsaved-note").exists, "the device copy was cleared on save")
    XCTAssertFalse(element("bracket-back").exists, "nothing unsaved, so the normal back button")
  }

  // MARK: Home (1.3.9)

  /// Postseason leads Home, one entry per contest (bracket, then Bowl
  /// Games), and no CFB regular-season cards once that season is over.
  func testHomeLeadsWithPostseasonOneEntryEach() throws {
    guard mode == "open" else { throw XCTSkip("needs mode=open") }
    app.launch()
    let fill = element("home-fill-bracket")
    XCTAssertTrue(fill.waitForExistence(timeout: 25), "unfinished bracket: the dark card")
    XCTAssertFalse(element("home-contest-cfb-2026-cfp-bracket").exists, "no second bracket entry")
    XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2026 CFP Bracket")).count, 0)

    let bowlsFill = element("home-fill-cfb-2026-bowl-games"), bowlsRow = element("home-contest-cfb-2026-bowl-games")
    XCTAssertTrue(bowlsFill.waitForExistence(timeout: 10) || bowlsRow.exists, "Bowl Games on Home")
    XCTAssertFalse(bowlsFill.exists && bowlsRow.exists, "one Bowl Games entry")
    XCTAssertLessThan(fill.frame.minY, (bowlsFill.exists ? bowlsFill : bowlsRow).frame.minY, "bracket before Bowl Games")
    XCTAssertFalse(element("home-contest-cfb-2026-championship-week").exists, "no Championship Week on Home")

    let header = app.staticTexts["Postseason"]
    XCTAssertTrue(header.exists)
    for below in ["This week", "Join another contest", "Your groups"] where app.staticTexts[below].exists {
      XCTAssertLessThan(header.frame.minY, app.staticTexts[below].frame.minY, "Postseason above \(below)")
    }
    // CFB's regular season is over locally: no CFB season card or join row.
    XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Season standings are final")).count, 0)
    XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "CFB", "One underdog a week")).count, 0)
    shot("00a-home-postseason-top")
  }

  /// CFB's regular season is over locally: the Games and My Pick tabs open
  /// on the postseason contests, never a week (1.3.9).
  func testCfbGamesAndMyPickShowPostseasonNotWeeks() throws {
    guard mode == "open" else { throw XCTSkip("needs mode=open") }
    app.launch()
    XCTAssertTrue(element("home-fill-bracket").waitForExistence(timeout: 25))
    let weekText = NSPredicate(format: "label CONTAINS %@", "Week 1")

    app.tabBars.buttons["Games"].tap()
    let cfb = app.buttons["CFB"].firstMatch
    if cfb.waitForExistence(timeout: 5) && cfb.isHittable { cfb.tap() }
    XCTAssertTrue(element("cfb-postseason-intro").waitForExistence(timeout: 15), "Games (CFB) opens on the postseason")
    XCTAssertTrue(element("cfb-fill-bracket").waitForExistence(timeout: 10), "the bracket card")
    XCTAssertTrue(element("cfb-fill-cfb-2026-bowl-games").exists || element("cfb-contest-cfb-2026-bowl-games").exists, "Bowl Games")
    XCTAssertEqual(app.staticTexts.matching(weekText).count, 0, "no CFB week on Games")
    shot("13-games-cfb-postseason")

    app.tabBars.buttons["My Pick"].tap()
    XCTAssertTrue(element("cfb-postseason-intro").waitForExistence(timeout: 15), "My Pick (CFB) shows the postseason")
    XCTAssertEqual(app.staticTexts.matching(weekText).count, 0, "no CFB week on My Pick")
    shot("14-mypick-cfb-postseason")
  }

  // MARK: Past seasons (1.3.10)

  /// Needs Scripts/e2e/seed_archive_e2e.sql: the 2026 regular season is
  /// final (rival-1 24, e2e-player 14, rival-2 7; week 2 scoreless, week 6
  /// a tie, no pick in week 7). Reached from the hub, never from Home.
  func testPastSeasonsArchive() throws {
    guard mode == "open" else { throw XCTSkip("needs mode=open") }
    app.launch()
    XCTAssertTrue(element("home-fill-bracket").waitForExistence(timeout: 25))
    XCTAssertFalse(element("past-season-2026").exists, "nothing about the archive on Home")

    app.buttons["All"].firstMatch.tap()
    let season = element("past-season-2026")
    for _ in 0..<5 where !(season.exists && season.isHittable) { app.swipeUp() }
    XCTAssertTrue(season.waitForExistence(timeout: 10), "Past seasons lists 2026")
    tapCard(season, until: element("archive-tabs"))
    XCTAssertTrue(app.navigationBars["2026 CFB Season · Final"].waitForExistence(timeout: 10))

    // Standings: everyone, my row highlighted.
    let me = element("archive-me")
    XCTAssertTrue(me.waitForExistence(timeout: 15))
    XCTAssertTrue(me.label.contains("E2E Player (you)") && me.label.contains("14"), me.label)
    XCTAssertTrue(app.staticTexts["Rival One"].exists)
    shot("15-archive-standings")

    // Per group (the seed puts e2e-player and rival-1 in E2E Crew).
    XCTAssertTrue(element("archive-scope").waitForExistence(timeout: 10), "scope menu for my CFB group")
    element("archive-scope").tap()
    app.buttons["E2E Crew"].firstMatch.tap()
    XCTAssertTrue(element("archive-me").waitForExistence(timeout: 15), "my row in the group board")
    XCTAssertFalse(app.staticTexts["Rival Two"].exists, "only group members")
    shot("15b-archive-standings-group")
    element("archive-scope").tap()
    app.buttons["Everyone"].firstMatch.tap()

    // Weeks: winners, ties, scoreless weeks, my pick.
    app.buttons["Weeks"].tap()
    let w1 = element("archive-week-1")
    XCTAssertTrue(w1.waitForExistence(timeout: 15))
    XCTAssertTrue(w1.label.contains("Rival One"), w1.label)
    XCTAssertTrue(element("archive-week-2").label.contains("Nobody cashed a dog"))
    XCTAssertTrue(element("archive-week-3").label.contains("won, +3.5"), element("archive-week-3").label)
    XCTAssertTrue(element("archive-week-6").label.contains("Tie: E2E Player and Rival Two"))
    shot("16-archive-weeks")
    let w7 = element("archive-week-7")
    for _ in 0..<4 where !w7.isHittable { app.swipeUp() }
    XCTAssertTrue(w7.label.contains("You: No pick"), w7.label)

    // Championship Week: headline + board.
    app.swipeDown(); app.swipeDown()
    app.buttons["Champ Week"].tap()
    XCTAssertTrue(element("archive-cw-headline").waitForExistence(timeout: 15))
    shot("17-archive-championship-week")
  }

  // MARK: Locked

  /// After the lock: results and leaderboard, and no way to edit.
  func testLockedShowsResultsAndRefusesEdits() throws {
    guard mode == "locked" else { throw XCTSkip("needs mode=locked") }
    app.launch()
    let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2026 CFP Bracket")).firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 25))
    XCTAssertFalse(element("home-fill-bracket").exists, "no nudge after the lock")
    tapCard(card, until: element("bracket-stats"))
    XCTAssertTrue(element("bracket-stats").waitForExistence(timeout: 15))
    XCTAssertFalse(element("bracket-lock-bar").exists)
    XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "bracket-team-")).count, 0,
                   "no pick buttons once locked")
    XCTAssertFalse(element("bracket-open-board").exists)
    XCTAssertTrue(element("bracket-result-R1-8v9").waitForExistence(timeout: 10))
    shot("07-locked-my-bracket")
    app.swipeUp()
    shot("08-locked-my-bracket-lower")
    element("bracket-tab-Leaderboard").tap()
    XCTAssertTrue(element("bracket-board-me").waitForExistence(timeout: 10))
    shot("09-locked-leaderboard")
    element("bracket-board-me").tap()
    XCTAssertTrue(app.navigationBars["Your bracket"].waitForExistence(timeout: 10))
    shot("10-locked-entry")
  }
}
