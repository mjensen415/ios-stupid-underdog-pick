import SwiftUI
import Supabase

/// Reads for Past seasons. Existing queries only (see SeasonArchive).
struct SeasonArchiveService {
  let client: SupabaseClient

  /// Archived seasons for a sport, newest first (SeasonArchive.seasons).
  func archivedSeasons(sport: String) async -> [Int] {
    let ctx = try? await ContextService(client: client).getCurrentContext(sport: sport)
    struct Row: Decodable { let season: Int }
    // Global season totals: one row per player per season (dozens a season).
    let rows: [Row] = (try? await client.from("leaderboard_totals").select("season")
      .eq("sport", value: sport).is("group_id", value: nil)
      .order("season", ascending: false).limit(5000)
      .execute().value) ?? []
    return SeasonArchive.seasons(current: ctx?.season, regularSeasonOver: ctx?.regularSeasonOver ?? false,
                                 withStandings: rows.map(\.season))
  }

  func weekRows(season: Int, sport: String) async throws -> [SeasonArchive.WeekRow] {
    try await client.from("leaderboard_week").select("user_id, week, points, win, loss")
      .eq("season", value: season).eq("sport", value: sport).is("group_id", value: nil)
      .limit(5000)
      .execute().value
  }

  func names(_ ids: [UUID]) async -> [UUID: String] {
    guard !ids.isEmpty else { return [:] }
    struct P: Decodable { let user_id: UUID; let display_name: String? }
    let rows: [P] = (try? await client.from("profiles").select("user_id, display_name")
      .in("user_id", values: ids.map(\.uuidString)).execute().value) ?? []
    return Dictionary(rows.map { ($0.user_id, $0.display_name ?? "A player") }, uniquingKeysWith: { a, _ in a })
  }

  /// The season's finished Championship Week contest, if it had one.
  func championshipWeek(season: Int) async -> Contest? {
    (try? await ContestsService(client: client).contests())?
      .first { $0.kind == "championship_week" && $0.season == season && !$0.isOpen }
  }
}

/// Past seasons as a list (contests hub, CFB leaderboard). Data-driven.
struct PastSeasonsList: View {
  var sport = "cfb"
  @Environment(\.supabaseClient) private var client
  @State private var seasons: [Int]?

  var body: some View {
    VStack(alignment: .leading, spacing: BoldTheme.Space.cardGap) {
      if let seasons {
        if seasons.isEmpty {
          Text("No finished seasons yet.").font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
        }
        ForEach(seasons, id: \.self) { s in
          NavigationLink { SeasonArchiveView(sport: sport, season: s) } label: { row(s) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("past-season-\(s)")
        }
      } else {
        ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity).padding(.vertical, 20)
      }
    }
    .task {
      guard seasons == nil, let client else { return }
      seasons = await SeasonArchiveService(client: client).archivedSeasons(sport: sport)
    }
  }

  private func row(_ s: Int) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 4) {
        Text(SeasonArchive.title(season: s, sport: sport))
          .font(BoldTheme.Fonts.body(17, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
          .fixedSize(horizontal: false, vertical: true)
        Text("Final standings, weeks and winners")
          .font(BoldTheme.Fonts.body(13)).foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 8)
      Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
        .foregroundColor(BoldTheme.Colors.textFaint).accessibilityHidden(true)
    }
    .padding(BoldTheme.Space.cardPad)
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

/// "2026 CFB Season · Final": Standings, Weeks, Championship Week. Read-only.
struct SeasonArchiveView: View {
  let sport: String
  let season: Int
  @Environment(\.supabaseClient) private var client
  @EnvironmentObject private var appState: AppState

  private enum Tab: Hashable { case standings, weeks, championship }
  @State private var tab: Tab = .standings

  // Standings
  @State private var groups: [MyGroup] = []
  @State private var scope: String? = nil // nil = everyone, else group slug
  @State private var standings: [Standing] = []
  @State private var standingsLoaded = false
  // Weeks
  @State private var weeks: [SeasonArchive.WeekResult] = []
  @State private var names: [UUID: String] = [:]
  @State private var history: [PickHistoryRow] = []
  @State private var weeksLoaded = false
  // Championship Week
  @State private var cw: Contest?
  @State private var cwRows: [ContestLeaderboardRow] = []
  @State private var cwLine: (title: String, detail: String)?
  @State private var failed = false

  private struct Standing: Identifiable, Equatable {
    let rank: Int, userId: UUID, name: String, points: Double, wins: Int, losses: Int
    var id: UUID { userId }
  }

  private var me: UUID? { appState.session?.user.id }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: BoldTheme.Space.s3) {
        Picker("Section", selection: $tab) {
          Text("Standings").tag(Tab.standings)
          Text("Weeks").tag(Tab.weeks)
          if cw != nil { Text("Champ Week").tag(Tab.championship) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("archive-tabs")

        if failed {
          note("Couldn't load this season. Pull to try again.")
        }
        switch tab {
        case .standings: standingsTab
        case .weeks: weeksTab
        case .championship: championshipTab
        }
      }
      .padding(.horizontal, BoldTheme.Space.margin)
      .padding(.vertical, BoldTheme.Space.s3)
    }
    .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
    .navigationTitle(SeasonArchive.title(season: season, sport: sport))
    .navigationBarTitleDisplayMode(.inline)
    .toolbarBackground(BoldTheme.Colors.bgPage, for: .navigationBar)
    .toolbarBackground(.visible, for: .navigationBar)
    .toolbarColorScheme(.light, for: .navigationBar)
    .task { await loadAll() }
    .refreshable { await loadAll() }
    .onChange(of: scope) { _, _ in Task { await loadStandings() } }
  }

  // MARK: Tabs

  @ViewBuilder private var standingsTab: some View {
    if !groups.isEmpty {
      Menu {
        Button("Everyone") { scope = nil }
        ForEach(groups, id: \.slug) { g in Button(g.name) { scope = g.slug } }
      } label: {
        HStack(spacing: 4) {
          Text(scope.flatMap { s in groups.first { $0.slug == s }?.name } ?? "Everyone")
          Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
        }
        .font(BoldTheme.Fonts.body(14, weight: .semibold))
        .foregroundColor(BoldTheme.Colors.text)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(BoldTheme.Colors.card))
      }
      .accessibilityIdentifier("archive-scope")
    }
    if !standingsLoaded {
      spinner
    } else if standings.isEmpty {
      note("No standings for this season.")
    } else {
      card {
        ForEach(Array(standings.enumerated()), id: \.element.id) { i, r in
          boardRow(rank: r.rank, name: r.name, points: r.points, record: "\(r.wins)-\(r.losses)", isMe: r.userId == me)
          if i < standings.count - 1 { divider }
        }
      }
    }
  }

  @ViewBuilder private var weeksTab: some View {
    if !weeksLoaded {
      spinner
    } else if weeks.isEmpty {
      note("No weekly results for this season.")
    } else {
      card {
        ForEach(Array(weeks.enumerated()), id: \.element.id) { i, w in
          VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
              Text(verbatim: "Week \(formatWeekLabel(w.week))")
                .font(BoldTheme.Fonts.body(15, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
              Spacer()
              if w.top > 0 {
                Text(verbatim: "+\(ContestLogic.fmtLine(w.top))")
                  .font(BoldTheme.Fonts.body(15, weight: .bold)).foregroundColor(BoldTheme.Colors.green)
              }
            }
            Text(SeasonArchive.winnersLabel(w, names: names))
              .font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.text)
              .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "You: \(SeasonArchive.myWeekText(SeasonArchive.myWeek(w.week, history: history)))")
              .font(BoldTheme.Fonts.body(13)).foregroundColor(BoldTheme.Colors.textDim)
              .fixedSize(horizontal: false, vertical: true)
          }
          .padding(.vertical, 10).padding(.horizontal, BoldTheme.Space.cardPad)
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("archive-week-\(w.week)")
          if i < weeks.count - 1 { divider }
        }
      }
    }
  }

  @ViewBuilder private var championshipTab: some View {
    if let line = cwLine {
      VStack(alignment: .leading, spacing: 6) {
        Text(line.title).font(BoldTheme.Fonts.body(20, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
          .fixedSize(horizontal: false, vertical: true)
        Text(line.detail).font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(BoldTheme.Space.cardPad)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("archive-cw-headline")
    }
    if cwRows.isEmpty {
      note("No picks in this contest.")
    } else {
      card {
        ForEach(Array(cwRows.enumerated()), id: \.element.id) { i, r in
          boardRow(rank: r.rank, name: r.display_name, points: r.points, record: "\(r.wins)-\(r.losses)", isMe: r.user_id == me)
          if i < cwRows.count - 1 { divider }
        }
      }
    }
  }

  // MARK: Loading

  private func loadAll() async {
    guard let client else { return }
    failed = false
    if groups.isEmpty, let mine = try? await GroupsService(client: client).fetchMyGroups() {
      groups = mine.filter { $0.my_role != .pending && $0.game_type != .pickems && ($0.sport == .cfb || $0.sport == .both) }
    }
    async let s: Void = loadStandings()
    async let w: Void = loadWeeks()
    async let c: Void = loadChampionship()
    _ = await (s, w, c)
  }

  private func loadStandings() async {
    guard let client else { return }
    do {
      if let slug = scope {
        let res = try await GroupsService(client: client).fetchGroupLeaderboard(slug: slug, scope: "season", season: season, week: nil, sport: sport)
        standings = res.leaderboard.map { Standing(rank: $0.rank, userId: $0.user_id, name: $0.display_name ?? "A player",
                                                   points: $0.points, wins: $0.wins, losses: $0.losses) }
      } else {
        let rows = try await LeaderboardService(client: client).fetchSeasonLeaderboard(season: season, sport: sport)
          .sorted { ($0.seasonPoints ?? 0) > ($1.seasonPoints ?? 0) }
        // Ties share a rank (1, 2, 2, 4).
        var out: [Standing] = []
        for (i, r) in rows.enumerated() {
          let pts = r.seasonPoints ?? 0
          let rank = (i > 0 && out[i - 1].points == pts) ? out[i - 1].rank : i + 1
          out.append(Standing(rank: rank, userId: r.userId, name: r.displayName ?? "A player", points: pts,
                              wins: r.totalWins ?? 0, losses: r.totalLosses ?? 0))
        }
        standings = out
      }
    } catch {
      failed = true
    }
    standingsLoaded = true
  }

  private func loadWeeks() async {
    guard let client else { return }
    let svc = SeasonArchiveService(client: client)
    do {
      let results = SeasonArchive.weekResults(try await svc.weekRows(season: season, sport: sport))
      names = await svc.names(Array(Set(results.flatMap(\.winners))))
      if let me {
        history = (try? await LeaderboardService(client: client).fetchPicksHistory(userId: me, season: season, sport: sport)) ?? []
      }
      weeks = results
    } catch {
      failed = true
    }
    weeksLoaded = true
  }

  private func loadChampionship() async {
    guard let client, sport == "cfb", let contest = await SeasonArchiveService(client: client).championshipWeek(season: season) else { return }
    async let rows = try? ContestsService(client: client).leaderboard(contestId: contest.id, groupId: nil)
    async let games = try? ContestsService(client: client).games(contestId: contest.id)
    cwRows = await rows ?? []
    cwLine = SeasonArchive.winnerLine(cwRows, dogs: SeasonArchive.dogWinners(await games ?? []))
    cw = contest
  }

  // MARK: Pieces

  private func boardRow(rank: Int, name: String, points: Double, record: String, isMe: Bool) -> some View {
    HStack(spacing: 10) {
      Text(verbatim: "\(rank)").font(BoldTheme.Fonts.body(14, weight: .bold))
        .foregroundColor(BoldTheme.Colors.textDim).frame(minWidth: 28, alignment: .leading)
      Text(isMe ? "\(name) (you)" : name)
        .font(BoldTheme.Fonts.body(15, weight: isMe ? .bold : .regular)).foregroundColor(BoldTheme.Colors.text)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 8)
      VStack(alignment: .trailing, spacing: 2) {
        Text(verbatim: ContestLogic.fmtLine(points)).font(BoldTheme.Fonts.body(15, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
        Text(verbatim: record).font(BoldTheme.Fonts.body(12)).foregroundColor(BoldTheme.Colors.textDim)
      }
    }
    .padding(.vertical, 10).padding(.horizontal, BoldTheme.Space.cardPad)
    .background(isMe ? BoldTheme.Colors.gold.opacity(0.25) : Color.clear)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(isMe ? "archive-me" : "archive-row")
  }

  private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(spacing: 0) { content() }
      .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
      .clipShape(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous))
  }

  private var divider: some View { Rectangle().fill(BoldTheme.Colors.border).frame(height: 1) }
  private var spinner: some View { ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity).padding(.top, 30) }
  private func note(_ s: String) -> some View {
    Text(s).font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
  }
}
