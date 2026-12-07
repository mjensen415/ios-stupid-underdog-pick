import Foundation
import Supabase

/// The CFP bracket screen: the field, my picks (edited locally until Save),
/// the lock, and the leaderboard for everyone or one of my groups.
@MainActor
final class BracketViewModel: ObservableObject {
  let contest: Contest
  private let service: BracketService
  private let groupsService: GroupsService
  let me: UUID?

  @Published var shell: BracketShell?
  @Published var loaded = false
  @Published var loadError: String?
  /// What the server has for me (nil = no bracket saved yet).
  @Published var saved: BracketEntry?
  /// Picks being edited. Saved with save(); kept on the device until then.
  @Published var picks: BracketPicks = [:] { didSet { storeDraft() } }
  @Published var tiebreak: Int? { didSet { if oldValue != tiebreak { storeDraft() } } }
  /// The picks on screen came from an unsaved draft on this device.
  @Published var restoredDraft = false
  @Published var saving = false
  @Published var saveError: String?
  /// "Bracket saved · 11 of 11 picked" after a save.
  @Published var savedNote: String?
  /// Set when a tap is refused (locked).
  @Published var pickError: String?

  @Published var board: [BracketBoardRow] = []
  @Published var boardLoaded = false
  @Published var boardFailed = false
  @Published var groups: [MyGroup] = []
  @Published var groupId: UUID? { didSet { if oldValue != groupId { Task { await loadBoard() } } } }

  @Published var cities: [UUID: String] = [:]
  @Published var now = Date()

  private let drafts: BracketDraftStore
  /// Set while load/save replace picks and tiebreak together, so the draft
  /// is written once from the final state.
  private var draftSuspended = false

  init(contest: Contest, client: SupabaseClient, userId: UUID?, drafts: BracketDraftStore = BracketDraftStore()) {
    self.contest = contest
    self.service = BracketService(client: client)
    self.groupsService = GroupsService(client: client)
    self.me = userId
    self.drafts = drafts
  }

  // MARK: Derived

  var config: BracketConfig { shell?.config ?? .standard }
  var locked: Bool { BracketLogic.isLocked(shell: shell, now: now) }
  var lockAt: Date? { shell?.lock_at }
  var seeds: [Int: UUID] { Dictionary((shell?.seeds ?? []).map { ($0.seed, $0.team_id) }, uniquingKeysWith: { a, _ in a }) }
  var seedNames: [Int: String] { Dictionary((shell?.seeds ?? []).map { ($0.seed, $0.short) }, uniquingKeysWith: { a, _ in a }) }
  var teams: [UUID: BracketSeed] { Dictionary((shell?.seeds ?? []).map { ($0.team_id, $0) }, uniquingKeysWith: { a, _ in a }) }
  var activeGroup: MyGroup? { groups.first { $0.group_id == groupId } }
  var pickCount: Int { BracketLogic.pickCount(picks) }
  var dirty: Bool {
    !BracketLogic.samePicks(picks, saved?.pickMap ?? [:]) || tiebreak != saved?.tiebreak_points
  }
  var fieldReady: Bool { (shell?.seeds.count ?? 0) == 12 }
  var myRow: BracketBoardRow? { board.first { $0.user_id == me } }

  func result(_ slot: String) -> BracketSlotResult? { shell?.slots.first { $0.slot == slot } }

  func label(_ d: BracketSlotDef) -> String {
    let r = result(d.slot)
    let host = BracketLogic.team(d.a, seeds: seeds, picks: picks)
    return BracketLogic.slotLabel(d, names: seedNames, kickoff: r?.start_time, site: host.flatMap { cities[$0] })
  }

  /// Teams for a card, top row first (official order).
  func sides(_ d: BracketSlotDef, picks p: BracketPicks? = nil) -> [UUID?] {
    BracketLogic.displaySides(d).map { BracketLogic.team($0, seeds: seeds, picks: p ?? picks) }
  }

  /// "Texas over Boise St" for a picked slot.
  func overLine(_ d: BracketSlotDef, picks p: BracketPicks) -> String? {
    guard let w = p[d.slot] else { return nil }
    let (a, b) = BracketLogic.slotTeams(d, seeds: seeds, picks: p)
    let loser = w == a ? b : a
    return "\(name(w)) over \(loser.map(name) ?? "TBD")"
  }

  func name(_ id: UUID) -> String { teams[id]?.short ?? "TBD" }
  func seedLabel(_ id: UUID) -> String { teams[id].map { "No. \($0.seed) \($0.short)" } ?? "TBD" }

  /// "Texas 27, Boise St 24" once the slot's game is final.
  func finalScore(_ slot: String) -> String? {
    guard let r = result(slot), r.game_status == "final", let a = r.team_a, let b = r.team_b,
          let ap = r.a_points, let bp = r.b_points else { return nil }
    let (w, wp, l, lp) = ap >= bp ? (a, ap, b, bp) : (b, bp, a, ap)
    return "\(name(w)) \(wp), \(name(l)) \(lp)"
  }

  // MARK: Loading

  func load() async {
    do {
      let s = try await service.bracket(contestId: contest.id)
      shell = s
      loadError = nil
      now = Date()
      if let me {
        let mine = try? await service.mine(contestId: contest.id)
        // Don't clobber edits in progress on a background refresh.
        let editing = loaded && dirty
        draftSuspended = true
        saved = mine
        if !editing {
          let start = BracketLogic.startingPicks(saved: mine, draft: drafts.load(userId: me, contestId: contest.id),
                                                 locked: locked, seeds: seeds)
          picks = start.picks
          tiebreak = start.tiebreak
          restoredDraft = start.fromDraft
        }
        draftSuspended = false
        storeDraft()
      }
      if cities.isEmpty {
        let hosts = BracketLogic.slots.filter { $0.round == .r1 }.compactMap { BracketLogic.team($0.a, seeds: seeds, picks: [:]) }
        cities = await service.cities(teamIds: hosts)
      }
    } catch {
      loadError = BracketLogic.errorMessage(error)
    }
    loaded = true
    if locked || boardLoaded { await loadBoard() }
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
    guard me != nil, let all = try? await groupsService.fetchMyGroups() else { return }
    groups = ContestLogic.eligibleGroups(all)
  }

  /// Someone's bracket, read-only (after the lock; the server refuses before).
  func entry(for userId: UUID) async throws -> BracketEntry? {
    try await service.entry(contestId: contest.id, userId: userId)
  }

  // MARK: Editing

  func tap(slot: String, team: UUID) {
    now = Date()
    guard !locked else {
      pickError = BracketLogic.errorMessage("BRACKET_LOCKED")
      return
    }
    picks = BracketLogic.toggle(picks, slot: slot, team: team, seeds: seeds)
    savedNote = nil
    saveError = nil
  }

  /// Throw away unsaved changes: back to the saved bracket.
  func discard() {
    draftSuspended = true
    picks = BracketLogic.cleanPicks(saved?.pickMap ?? [:], seeds: seeds)
    tiebreak = saved?.tiebreak_points
    draftSuspended = false
    restoredDraft = false
    savedNote = nil
    saveError = nil
    storeDraft()
  }

  /// Keep the device copy in step: unsaved changes are stored, anything else
  /// (saved, discarded, locked) clears it.
  private func storeDraft() {
    guard !draftSuspended, let me else { return }
    if !locked && dirty {
      drafts.save(BracketDraft(picks: picks, tiebreak: tiebreak), userId: me, contestId: contest.id)
    } else {
      drafts.clear(userId: me, contestId: contest.id)
    }
  }

  func save() async {
    now = Date()
    guard !locked else {
      saveError = BracketLogic.errorMessage("BRACKET_LOCKED")
      return
    }
    saving = true
    defer { saving = false }
    do {
      let entry = try await service.save(contestId: contest.id, picks: picks, tiebreak: tiebreak)
      draftSuspended = true
      saved = entry
      if let entry {
        picks = BracketLogic.cleanPicks(entry.pickMap, seeds: seeds)
        tiebreak = entry.tiebreak_points
      }
      draftSuspended = false
      restoredDraft = false
      storeDraft()
      saveError = nil
      let n = BracketLogic.pickCount(picks)
      savedNote = "Bracket saved · \(n) of \(BracketLogic.slotCount) picked" + (tiebreak == nil ? " · no tiebreaker yet" : "")
    } catch {
      saveError = BracketLogic.errorMessage(error)
      // A lock or slot error means our copy is stale.
      await load()
    }
  }
}
