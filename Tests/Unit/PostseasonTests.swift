import XCTest
@testable import Stupid_Underdog_Pick

/// Offline checks for the postseason release: the context decoder stays
/// compatible with servers that don't send regular_season_over. (The 1.3.7
/// web banner and its dismissal store were removed in 1.3.8.)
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
}
