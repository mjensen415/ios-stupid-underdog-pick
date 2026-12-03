import Foundation
import Supabase

/// One contest screen: games, my state (picks, cap), leaderboard, and the
/// Everyone / group choice. Mirrors web's Contest.tsx.
@MainActor
final class ContestViewModel: ObservableObject {
  let contest: Contest
  private let service: ContestsService
  private let groupsService: GroupsService
  private let userId: UUID?

  @Published var games: [ContestGame] = []
  @Published var gamesLoaded = false
  @Published var state: ContestState?
  @Published var board: [ContestLeaderboardRow] = []
  @Published var boardLoaded = false
  @Published var boardFailed = false
  @Published var groups: [MyGroup] = []
  @Published var groupId: UUID? { didSet { if oldValue != groupId { Task { await reloadForGroup() } } } }
  @Published var busyGame: UUID?
  /// Last failed pick/unpick, shown inline and as an alert.
  @Published var pickError: String?
  @Published var loadError: String?

  init(contest: Contest, client: SupabaseClient, userId: UUID?) {
    self.contest = contest
    self.service = ContestsService(client: client)
    self.groupsService = GroupsService(client: client)
    self.userId = userId
  }

  var signedIn: Bool { userId != nil }
  var me: UUID? { userId }
  var activeGroup: MyGroup? { groups.first { $0.group_id == groupId } }
  var cap: Int { ContestLogic.effectiveCap(state: state, contest: contest) }
  var used: Int { state?.used ?? 0 }
  var picksByGame: [UUID: ContestPick] {
    Dictionary((state?.picks ?? []).map { ($0.game_id, $0) }, uniquingKeysWith: { a, _ in a })
  }

  func rowState(_ g: ContestGame, now: Date = Date()) -> ContestLogic.RowState {
    ContestLogic.rowState(game: g, pick: picksByGame[g.id], used: used, cap: cap,
                          contestOpen: contest.isOpen && signedIn, now: now)
  }

  /// Games grouped by local day, kickoff order.
  var days: [(day: String, games: [ContestGame])] {
    let f = DateFormatter()
    f.dateFormat = "EEEE, MMM d"
    var out: [(String, [ContestGame])] = []
    for g in games {
      let key = g.start_time.map { f.string(from: $0) } ?? "Time TBA"
      if let i = out.firstIndex(where: { $0.0 == key }) { out[i].1.append(g) } else { out.append((key, [g])) }
    }
    return out
  }

  func load() async {
    async let g: Void = loadGames()
    async let s: Void = loadState()
    async let b: Void = loadBoard()
    async let gr: Void = loadGroups()
    _ = await (g, s, b, gr)
  }

  func loadGames() async {
    do {
      games = try await service.games(contestId: contest.id)
      loadError = nil
    } catch {
      if games.isEmpty { loadError = "Couldn't load the games. Pull to try again." }
    }
    gamesLoaded = true
  }

  func loadState() async {
    guard signedIn else { return }
    if let s = try? await service.state(contestId: contest.id, groupId: groupId) { state = s }
  }

  func loadBoard() async {
    do {
      board = try await service.leaderboard(contestId: contest.id, groupId: groupId)
      boardFailed = false
    } catch {
      boardFailed = board.isEmpty
    }
    boardLoaded = true
  }

  func loadGroups() async {
    guard signedIn, let all = try? await groupsService.fetchMyGroups() else { return }
    groups = ContestLogic.eligibleGroups(all)
  }

  private func reloadForGroup() async {
    state = nil
    boardLoaded = false
    async let s: Void = loadState()
    async let b: Void = loadBoard()
    _ = await (s, b)
  }

  func pick(_ game: ContestGame, teamId: UUID) async {
    await run(game.id) { [service, contest, groupId] in
      try await service.addPick(contestId: contest.id, gameId: game.id, teamId: teamId, groupId: groupId)
    }
  }

  func remove(_ game: ContestGame) async {
    await run(game.id) { [service, contest, groupId] in
      try await service.removePick(contestId: contest.id, gameId: game.id, groupId: groupId)
    }
  }

  private func run(_ gameId: UUID, _ op: @escaping () async throws -> ContestState) async {
    busyGame = gameId
    pickError = nil
    do {
      state = try await op()
      Haptics.success()
      await loadBoard()
    } catch {
      pickError = ContestLogic.errorMessage(error)
      Haptics.error()
      // The server said no: refresh what it knows (line moved, kicked off...).
      async let s: Void = loadState()
      async let g: Void = loadGames()
      _ = await (s, g)
    }
    busyGame = nil
  }
}
