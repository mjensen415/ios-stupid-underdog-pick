import Foundation
import Supabase

/// Postseason contest reads and writes. Same calls as web
/// (src/lib/api/contests.ts); every write is an RPC that enforces the rules
/// server-side. No new endpoints.
struct ContestsService {
  let client: SupabaseClient

  static func decoder() -> JSONDecoder {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .contestDates
    return d
  }

  func contests() async throws -> [Contest] {
    struct NoParams: Encodable {}
    let res = try await client.rpc("get_contests", params: NoParams()).execute()
    return try Self.decoder().decode([Contest].self, from: res.data)
  }

  /// The contest's games with names, logos and lines, in kickoff order.
  func games(contestId: String) async throws -> [ContestGame] {
    struct Link: Decodable { let game_id: UUID; let is_cfp: Bool }
    let linksRes = try await client.from("contest_games").select("game_id, is_cfp")
      .eq("contest_id", value: contestId).execute()
    let links = try JSONDecoder().decode([Link].self, from: linksRes.data)
    guard !links.isEmpty else { return [] }
    let ids = links.map { $0.game_id.uuidString }
    let cfp = Dictionary(links.map { ($0.game_id, $0.is_cfp) }, uniquingKeysWith: { a, _ in a })

    async let namedRes = client.from("v_games_named")
      .select("id, start_time, status, home_team_id, away_team_id, home_name, away_name, home_short, away_short, home_logo_url, away_logo_url, latest_spread, closing_spread, home_points, away_points, picks_locked")
      .in("id", values: ids).execute()
    // notes (the bowl name) isn't on v_games_named.
    async let notesRes = client.from("games").select("id, notes").in("id", values: ids).execute()

    struct Note: Decodable { let id: UUID; let notes: String? }
    var games = try Self.decoder().decode([ContestGame].self, from: try await namedRes.data)
    let notes = Dictionary((try JSONDecoder().decode([Note].self, from: try await notesRes.data)).map { ($0.id, $0.notes) },
                           uniquingKeysWith: { a, _ in a })
    for i in games.indices {
      games[i].notes = notes[games[i].id] ?? nil
      games[i].is_cfp = cfp[games[i].id] ?? false
    }
    return games.sorted { ($0.start_time ?? .distantFuture) < ($1.start_time ?? .distantFuture) }
  }

  func state(contestId: String, groupId: UUID?) async throws -> ContestState {
    struct P: Encodable { let p_contest_id: String; let p_group_id: UUID? }
    let res = try await client.rpc("get_contest_state", params: P(p_contest_id: contestId, p_group_id: groupId)).execute()
    return try Self.decoder().decode(ContestState.self, from: res.data)
  }

  func addPick(contestId: String, gameId: UUID, teamId: UUID, groupId: UUID?) async throws -> ContestState {
    struct P: Encodable { let p_contest_id: String; let p_game_id: UUID; let p_team_id: UUID; let p_group_id: UUID? }
    let res = try await client.rpc("contest_add_pick",
                                   params: P(p_contest_id: contestId, p_game_id: gameId, p_team_id: teamId, p_group_id: groupId)).execute()
    return try Self.decoder().decode(ContestState.self, from: res.data)
  }

  func removePick(contestId: String, gameId: UUID, groupId: UUID?) async throws -> ContestState {
    struct P: Encodable { let p_contest_id: String; let p_game_id: UUID; let p_group_id: UUID? }
    let res = try await client.rpc("contest_remove_pick",
                                   params: P(p_contest_id: contestId, p_game_id: gameId, p_group_id: groupId)).execute()
    return try Self.decoder().decode(ContestState.self, from: res.data)
  }

  func leaderboard(contestId: String, groupId: UUID?) async throws -> [ContestLeaderboardRow] {
    struct P: Encodable { let p_contest_id: String; let p_group_id: UUID? }
    let res = try await client.rpc("get_contest_leaderboard", params: P(p_contest_id: contestId, p_group_id: groupId)).execute()
    return try Self.decoder().decode([ContestLeaderboardRow].self, from: res.data)
  }
}

extension JSONDecoder.DateDecodingStrategy {
  /// Postgres timestamptz as PostgREST sends it: ISO 8601 with or without
  /// fractional seconds ("2026-12-05T17:00:00+00:00", "...:00.123+00:00").
  static var contestDates: JSONDecoder.DateDecodingStrategy {
    .custom { decoder in
      let c = try decoder.singleValueContainer()
      let s = try c.decode(String.self)
      if let d = ContestDates.parse(s) { return d }
      throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported date: \(s)")
    }
  }
}

enum ContestDates {
  /// ISO 8601 with no, 3 or 6 fractional digits (Postgres sends microseconds:
  /// "2026-11-27T17:25:30.342296+00:00"), or Postgres' space-separated form.
  static func parse(_ s: String) -> Date? {
    var t = s.replacingOccurrences(of: " ", with: "T")
    // Trim fractional seconds to milliseconds: ISO8601DateFormatter only
    // takes 3 digits.
    if let dot = t.firstIndex(of: ".") {
      let digits = t[t.index(after: dot)...].prefix { $0.isNumber }
      let end = t.index(dot, offsetBy: digits.count + 1)
      t.replaceSubrange(dot..<end, with: "." + String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0))
    }
    // "+00" -> "+00:00"
    if let r = t.range(of: #"[+-]\d{2}$"#, options: .regularExpression) { t.replaceSubrange(r, with: t[r] + ":00") }
    let plain = ISO8601DateFormatter()
    if let d = plain.date(from: t) { return d }
    let frac = ISO8601DateFormatter()
    frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return frac.date(from: t)
  }
}
