import Foundation
import Supabase

// Data for SUP Pro team history (web: src/lib/teamHistoryData.ts). Game rows
// are readable by any signed-in player; the Pro gate is in the views.
// Matching is by school name (games.home_team / away_team), because older
// seasons have game rows without team ids.

struct TeamInfo: Decodable, Equatable {
  let name: String
  let conference: String?
  let logo_url: String?
  let head_coach: String?
}

struct TeamHistoryService {
  let client: SupabaseClient

  /// Last season and this one: the seasons SUP has lines for.
  static func seasons(_ season: Int) -> [Int] { [season - 1, season] }

  private struct Row: Decodable {
    let id: UUID
    let season: Int?
    let week: Int?
    let season_type: String?
    let home_team: String?
    let away_team: String?
    let home_points: Int?
    let away_points: Int?
    let latest_spread: Double?
    let closing_spread: Double?
    let start_time: Date
    let status: String?
    let final: Bool?
    let notes: String?

    var hist: HistGame {
      HistGame(id: id.uuidString, season: season ?? 0, week: week ?? 0, postseason: season_type == "postseason",
               home: home_team ?? "", away: away_team ?? "", homePoints: home_points, awayPoints: away_points,
               spread: closing_spread ?? latest_spread, startTime: start_time,
               final: status == "final" || final == true, event: notes)
    }
  }

  private static let cols = "id, season, week, season_type, home_team, away_team, home_points, away_points, latest_spread, closing_spread, start_time, status, final, notes"

  /// PostgREST filter value: double-quoted ("Texas A&M", "Miami (OH)").
  private static func q(_ name: String) -> String {
    "\"" + name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
  }

  private func decoder() -> JSONDecoder {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601withFallback
    return d
  }

  func games(teams: [String], season: Int) async throws -> [HistGame] {
    let uniq = Array(Set(teams.filter { !$0.isEmpty })).sorted()
    guard !uniq.isEmpty else { return [] }
    var seen = Set<UUID>()
    var out: [HistGame] = []
    for start in stride(from: 0, to: uniq.count, by: 40) {
      let list = uniq[start..<min(start + 40, uniq.count)].map(Self.q).joined(separator: ",")
      var from = 0
      while true {
        let data = try await client.from("games").select(Self.cols)
          .eq("sport", value: "cfb").in("season", values: Self.seasons(season))
          .or("home_team.in.(\(list)),away_team.in.(\(list))")
          .order("start_time", ascending: true)
          .range(from: from, to: from + 999)
          .execute().data
        let rows = try decoder().decode([Row].self, from: data)
        for r in rows where seen.insert(r.id).inserted { out.append(r.hist) }
        if rows.count < 1000 { break }
        from += 1000
      }
    }
    return out
  }

  func summaries(teams: [String], season: Int) async throws -> [String: TeamSummary] {
    let g = try await games(teams: teams, season: season)
    var out: [String: TeamSummary] = [:]
    for t in Set(teams) { out[t] = TeamHistory.summarize(t, g) }
    return out
  }

  func info(team: String) async -> TeamInfo? {
    guard let data = try? await client.from("teams").select("name, conference, logo_url, head_coach")
      .eq("sport", value: "cfb").eq("name", value: team).limit(1).execute().data,
      let rows = try? JSONDecoder().decode([TeamInfo].self, from: data) else { return nil }
    return rows.first
  }

  /// The season's postseason games (bowls + CFP), by kickoff.
  func postseasonGames(season: Int) async throws -> [HistGame] {
    let data = try await client.from("games").select(Self.cols)
      .eq("sport", value: "cfb").eq("season", value: season).eq("season_type", value: "postseason")
      .order("start_time", ascending: true)
      .execute().data
    return try decoder().decode([Row].self, from: data).map(\.hist)
  }
}
