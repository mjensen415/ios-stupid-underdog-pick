import Foundation

struct CurrentContext: Codable, Equatable {
  let season: Int
  let week: Int
  /// Admin flag (site_settings regular_season_over_<sport>, server M11):
  /// the regular season is done, e.g. CFB during Championship Week and
  /// bowls. Missing from older servers, so it decodes as false.
  let regularSeasonOver: Bool

  enum CodingKeys: String, CodingKey {
    case season, week
    case regularSeasonOver = "regular_season_over"
  }

  init(season: Int, week: Int, regularSeasonOver: Bool = false) {
    self.season = season
    self.week = week
    self.regularSeasonOver = regularSeasonOver
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    season = try c.decode(Int.self, forKey: .season)
    week = try c.decode(Int.self, forKey: .week)
    regularSeasonOver = (try? c.decodeIfPresent(Bool.self, forKey: .regularSeasonOver)) ?? false
  }
}
