import SwiftUI
import Supabase

/// Open postseason contests plus my progress in each: the shared source for
/// Home's Postseason section and the CFB Games / My Pick tabs once the CFB
/// regular season is over (1.3.9).
@MainActor
final class PostseasonStore: ObservableObject {
  @Published private(set) var open: [Contest] = []
  /// Finished contests from this postseason (Championship Week, Final).
  @Published private(set) var finished: [Contest] = []
  @Published private(set) var progress: [String: HomePostseason.Progress] = [:]
  @Published private(set) var loaded = false
  @Published private(set) var failed = false

  var items: [HomePostseason.Item] { HomePostseason.items(open, progress: progress) }

  func load(client: SupabaseClient, userId: UUID?) async {
    guard let all = try? await ContestsService(client: client).contests() else {
      failed = open.isEmpty
      loaded = true
      return
    }
    let hub = ContestLogic.hub(all)
    var next: [String: HomePostseason.Progress] = [:]
    await withTaskGroup(of: (String, HomePostseason.Progress?).self) { group in
      for c in HomePostseason.ordered(hub.open) {
        group.addTask { (c.id, await Self.progress(for: c, client: client, userId: userId)) }
      }
      for await (id, p) in group { if let p { next[id] = p } }
    }
    progress = next
    open = hub.open
    finished = hub.recentlyClosed
    failed = false
    loaded = true
  }

  /// Nil if my entry didn't load: the bracket then still shows the nudge.
  nonisolated static func progress(for c: Contest, client: SupabaseClient, userId: UUID?) async -> HomePostseason.Progress? {
    let now = Date()
    if c.isBracket {
      // No bracket yet is nil; a failed call returns nil Progress instead.
      let mine: BracketEntry?
      do { mine = try await BracketService(client: client).mine(contestId: c.id) } catch { return nil }
      let picks = mine?.pickMap ?? [:]
      var p = HomePostseason.Progress(picked: BracketLogic.pickCount(picks), total: BracketLogic.slotCount,
                                      complete: BracketLogic.isComplete(picks, tiebreak: mine?.tiebreak_points))
      if let lock = c.bracketLockAt, lock <= now, let userId,
         let board = try? await BracketService(client: client).leaderboard(contestId: c.id, groupId: nil),
         let me = board.first(where: { $0.user_id == userId }) {
        p.points = Double(me.points); p.rank = me.rank; p.of = board.count
      }
      return p
    }
    guard let state = try? await ContestsService(client: client).state(contestId: c.id, groupId: nil) else { return nil }
    var p = HomePostseason.Progress(picked: state.used, total: state.cap, complete: state.used >= state.cap)
    if let first = c.first_kickoff, first <= now, let userId,
       let board = try? await ContestsService(client: client).leaderboard(contestId: c.id, groupId: nil),
       let me = board.first(where: { $0.user_id == userId }) {
      p.points = me.points; p.rank = me.rank; p.of = board.count
    }
    return p
  }
}

/// One entry per open contest: the dark fill card or the progress row.
/// `idPrefix` keeps UI-test ids distinct per screen ("home", "cfb").
struct PostseasonEntriesList: View {
  let items: [HomePostseason.Item]
  var idPrefix = "home"

  var body: some View {
    VStack(spacing: BoldTheme.Space.cardGap) {
      ForEach(items) { item in
        switch item {
        case let .fill(c, title, detail, started):
          NavigationLink { ContestDestination(contest: c) } label: {
            PostseasonFillCard(title: title, detail: detail, started: started)
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier(c.isBracket ? "\(idPrefix)-fill-bracket" : "\(idPrefix)-fill-\(c.id)")
        case let .row(c, detail):
          NavigationLink { ContestDestination(contest: c) } label: {
            ContestSummaryRow(contest: c, detailOverride: detail)
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("\(idPrefix)-contest-\(c.id)")
        }
      }
    }
  }
}

/// CFB in the Games and My Pick tabs once the regular season is over: the
/// postseason contests instead of the last week's slate (no week numbers).
/// The regular season moves to "Past seasons" in 1.3.10.
struct CfbPostseasonContent: View {
  @ObservedObject var store: PostseasonStore

  var body: some View {
    VStack(alignment: .leading, spacing: BoldTheme.Space.cardGap) {
      Text("The regular season is over. Play the postseason contests here: pick underdogs, and they have to win outright.")
        .font(BoldTheme.Fonts.body(14))
        .foregroundColor(BoldTheme.Colors.textDim)
        .fixedSize(horizontal: false, vertical: true)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityIdentifier("cfb-postseason-intro")
      if !store.loaded {
        ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity).padding(.top, 40)
      } else if store.failed {
        Text("Couldn't load contests. Pull to try again.")
          .font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
      } else if store.items.isEmpty && store.finished.isEmpty {
        Text("No postseason contests are open yet. Check back soon.")
          .font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
      } else {
        if !store.items.isEmpty {
          label("Open")
          PostseasonEntriesList(items: store.items, idPrefix: "cfb")
        }
        if !store.finished.isEmpty {
          label("Finished").padding(.top, BoldTheme.Space.s2)
          ForEach(store.finished) { c in
            NavigationLink { ContestDestination(contest: c) } label: { ContestSummaryRow(contest: c) }
              .buttonStyle(.plain)
              .accessibilityIdentifier("cfb-contest-\(c.id)")
          }
        }
      }
    }
  }

  private func label(_ s: String) -> some View {
    Text(s.uppercased())
      .font(BoldTheme.TypeRole.label(12))
      .tracking(1)
      .foregroundColor(BoldTheme.Colors.textDim)
      .accessibilityAddTraits(.isHeader)
  }
}

/// The Games tab for CFB after its regular season: switcher + postseason.
struct CfbPostseasonGamesView: View {
  @EnvironmentObject private var appState: AppState
  @Environment(\.supabaseClient) private var client
  @StateObject private var store = PostseasonStore()

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: BoldTheme.Space.s3) {
          Text("Postseason")
            .font(BoldTheme.Fonts.body(28, weight: .bold))
            .foregroundColor(BoldTheme.Colors.text)
            .accessibilityAddTraits(.isHeader)
          GameSwitcher()
          CfbPostseasonContent(store: store)
        }
        .padding(.horizontal, BoldTheme.Space.margin)
        .padding(.top, BoldTheme.Space.s2)
        .padding(.bottom, BoldTheme.Space.s6)
      }
      .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
      .navigationBarHidden(true)
      .safeAreaInset(edge: .top, spacing: 0) {
        Color.clear.frame(height: 0)
          .background(BoldTheme.Colors.bgPage.opacity(0.94), ignoresSafeAreaEdges: .top)
      }
      .refreshable { await reload() }
      // onAppear: coming back from a contest refreshes the progress rows.
      .onAppear {
        consumeHandOffs()
        Task { await reload() }
      }
      .onChange(of: appState.requestedSport) { _, _ in consumeHandOffs() }
      .onChange(of: appState.requestedGame) { _, _ in consumeHandOffs() }
    }
  }

  /// CFB hand-offs (Home, live ticker) land here; clear them so the weekly
  /// Games screen doesn't pick them up later when switching sport.
  private func consumeHandOffs() {
    if appState.requestedSport == "cfb" { appState.requestedSport = nil }
    if appState.requestedGame?.sport == "cfb" { appState.requestedGame = nil }
  }

  private func reload() async {
    guard let client else { return }
    await store.load(client: client, userId: appState.session?.user.id)
  }
}

/// CFB leaderboards once the regular season is over: the postseason contest
/// boards by default, the regular season's final standings under
/// "Past seasons" (no weekly board, so no week numbers).
struct CfbAfterSeasonBoards: View {
  let groupSlug: String?
  @EnvironmentObject private var appState: AppState
  @Environment(\.supabaseClient) private var client
  @StateObject private var store = PostseasonStore()
  @State private var selection = 0 // 0 postseason, 1 past seasons

  var body: some View {
    VStack(spacing: 0) {
      Picker("Board", selection: $selection) {
        Text("Postseason").tag(0)
        Text("Past seasons").tag(1)
      }
      .pickerStyle(.segmented)
      .padding(.horizontal)
      .accessibilityIdentifier("cfb-boards-picker")

      if selection == 0 {
        ScrollView {
          CfbPostseasonContent(store: store)
            .padding(.horizontal)
            .padding(.vertical, BoldTheme.Space.s3)
        }
        .refreshable { await reload() }
        .task { await reload() }
      } else {
        // Finished seasons (1.3.10 archive): pick one to open it.
        ScrollView {
          PastSeasonsList(sport: "cfb")
            .padding(.horizontal)
            .padding(.vertical, BoldTheme.Space.s3)
        }
      }
    }
  }

  private func reload() async {
    guard let client else { return }
    await store.load(client: client, userId: appState.session?.user.id)
  }
}
