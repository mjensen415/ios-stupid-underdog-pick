import XCTest
@testable import Stupid_Underdog_Pick

/// Offline checks for the postseason release (1.3.7): the context decoder
/// stays compatible with servers that don't send regular_season_over, and the
/// contest banner's dismissal is remembered per contest.
final class PostseasonTests: XCTestCase {

  // MARK: CurrentContext

  func testContextWithoutFlagDecodesAsNotOver() throws {
    let ctx = try JSONDecoder().decode(CurrentContext.self, from: Data(#"{"season":2026,"week":13}"#.utf8))
    XCTAssertEqual(ctx, CurrentContext(season: 2026, week: 13, regularSeasonOver: false))
  }

  func testContextWithFlagOn() throws {
    let ctx = try JSONDecoder().decode(CurrentContext.self,
                                       from: Data(#"{"season":2026,"week":13,"regular_season_over":true}"#.utf8))
    XCTAssertTrue(ctx.regularSeasonOver)
  }

  func testContextWithNullOrJunkFlagIsNotOver() throws {
    for body in [#"{"season":2026,"week":13,"regular_season_over":null}"#,
                 #"{"season":2026,"week":13,"regular_season_over":"yes"}"#] {
      let ctx = try JSONDecoder().decode(CurrentContext.self, from: Data(body.utf8))
      XCTAssertFalse(ctx.regularSeasonOver, body)
    }
  }

  func testContextStillRequiresSeasonAndWeek() {
    XCTAssertThrowsError(try JSONDecoder().decode(CurrentContext.self, from: Data(#"{"week":13}"#.utf8)))
  }

  // MARK: PostseasonBannerStore

  // Own throwaway suite, never UserDefaults.standard: in the simulator that
  // is the app's real prefs, and leftover dismissals hid the banner.
  private let suiteName = "PostseasonTests.\(UUID().uuidString)"
  private var original: UserDefaults!

  override func setUp() {
    super.setUp()
    original = PostseasonBannerStore.defaults
    PostseasonBannerStore.defaults = UserDefaults(suiteName: suiteName)!
  }

  override func tearDown() {
    UserDefaults.standard.removePersistentDomain(forName: suiteName)
    PostseasonBannerStore.defaults = original
    super.tearDown()
  }

  func testBannerStoreDoesNotTouchStandardDefaults() {
    let before = UserDefaults.standard.stringArray(forKey: "dismissedPostseasonContestIds")
    PostseasonBannerStore.dismiss(openIds: ["test-only-contest"])
    XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "dismissedPostseasonContestIds"), before)
  }

  func testBannerHiddenWithNoOpenContests() {
    XCTAssertFalse(PostseasonBannerStore.shouldShow(openIds: []))
  }

  func testBannerShowsUntilDismissedThenStaysHidden() {
    let open = ["cfb-2026-championship-week"]
    XCTAssertTrue(PostseasonBannerStore.shouldShow(openIds: open))
    PostseasonBannerStore.dismiss(openIds: open)
    XCTAssertFalse(PostseasonBannerStore.shouldShow(openIds: open))
  }

  func testBannerReappearsWhenANewContestOpens() {
    PostseasonBannerStore.dismiss(openIds: ["cfb-2026-championship-week"])
    XCTAssertTrue(PostseasonBannerStore.shouldShow(openIds: ["cfb-2026-championship-week", "cfb-2026-bowl-games"]))
    PostseasonBannerStore.dismiss(openIds: ["cfb-2026-championship-week", "cfb-2026-bowl-games"])
    XCTAssertFalse(PostseasonBannerStore.shouldShow(openIds: ["cfb-2026-bowl-games"]))
    XCTAssertEqual(PostseasonBannerStore.dismissedIds, ["cfb-2026-championship-week", "cfb-2026-bowl-games"])
  }
}
