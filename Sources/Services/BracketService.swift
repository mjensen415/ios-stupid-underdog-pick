import Foundation
import Supabase

/// CFP bracket reads and writes. Same RPCs as web (src/lib/api/bracket.ts);
/// the server enforces the lock, the slot rules and who can see what. No new
/// endpoints.
struct BracketService {
  let client: SupabaseClient

  private struct ContestParam: Encodable { let p_contest_id: String }

  func bracket(contestId: String) async throws -> BracketShell {
    let res = try await client.rpc("get_bracket", params: ContestParam(p_contest_id: contestId)).execute()
    return try ContestsService.decoder().decode(BracketShell.self, from: res.data)
  }

  /// Nil when the user hasn't saved a bracket yet.
  func mine(contestId: String) async throws -> BracketEntry? {
    let res = try await client.rpc("get_my_bracket", params: ContestParam(p_contest_id: contestId)).execute()
    return try Self.decodeEntry(res.data)
  }

  /// Someone else's bracket. The server refuses (BRACKET_HIDDEN_UNTIL_LOCK) before the lock.
  func entry(contestId: String, userId: UUID) async throws -> BracketEntry? {
    struct P: Encodable { let p_contest_id: String; let p_user_id: UUID }
    let res = try await client.rpc("get_bracket_entry", params: P(p_contest_id: contestId, p_user_id: userId)).execute()
    return try Self.decodeEntry(res.data)
  }

  /// Saves whatever is picked (partial brackets are fine) plus the tiebreaker.
  func save(contestId: String, picks: BracketPicks, tiebreak: Int?) async throws -> BracketEntry? {
    struct P: Encodable { let p_contest_id: String; let p_picks: [String: String]; let p_tiebreak: Int? }
    let res = try await client.rpc("save_bracket",
                                   params: P(p_contest_id: contestId, p_picks: BracketLogic.payload(picks), p_tiebreak: tiebreak)).execute()
    return try Self.decodeEntry(res.data)
  }

  func leaderboard(contestId: String, groupId: UUID?) async throws -> [BracketBoardRow] {
    struct P: Encodable { let p_contest_id: String; let p_group_id: UUID? }
    let res = try await client.rpc("get_bracket_leaderboard", params: P(p_contest_id: contestId, p_group_id: groupId)).execute()
    return try ContestsService.decoder().decode([BracketBoardRow].self, from: res.data)
  }

  /// Home city per team ("Austin", from teams.stadium_location), used as the
  /// site of a first-round game (played on the higher seed's campus). Read
  /// from teams because unlined CFP games are hidden from public reads of games.
  func cities(teamIds: [UUID]) async -> [UUID: String] {
    guard !teamIds.isEmpty else { return [:] }
    struct Row: Decodable { let id: UUID; let stadium_location: String? }
    guard let res = try? await client.from("teams").select("id, stadium_location")
      .in("id", values: teamIds.map { $0.uuidString }).execute(),
      let rows = try? JSONDecoder().decode([Row].self, from: res.data)
    else { return [:] }
    var out: [UUID: String] = [:]
    for r in rows {
      let city = (r.stadium_location ?? "").split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
      if !city.isEmpty { out[r.id] = city }
    }
    return out
  }

  /// The RPCs return JSON null when there's no entry.
  static func decodeEntry(_ data: Data) throws -> BracketEntry? {
    let trimmed = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty || trimmed == "null" { return nil }
    return try ContestsService.decoder().decode(BracketEntry.self, from: data)
  }
}
