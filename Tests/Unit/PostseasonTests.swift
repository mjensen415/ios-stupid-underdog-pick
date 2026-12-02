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

  private let key = "dismissedPostseasonContestIds"
  private var saved: Any?

  override func setUp() {
    super.setUp()
    saved = UserDefaults.standard.object(forKey: key)
    UserDefaults.standard.removeObject(forKey: key)
  }

  override func tearDown() {
    if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    super.tearDown()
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
