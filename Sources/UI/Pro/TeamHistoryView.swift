import SwiftUI
import Supabase

// SUP Pro team history (web: /pro/teams and /pro/team/:name). Pro only; for
// everyone else the same teaser as the other Pro tools. Info only, never
// affects entry, scoring, picks or prizes.

private func lineText(_ l: Double?) -> String {
  guard let l else { return "–" }
  return (l > 0 ? "+" : "−") + jsNumber(abs(l))
}

private let shortDate: DateFormatter = {
  let f = DateFormatter()
  f.timeZone = HP.eastern
  f.dateFormat = "MMM d"
  return f
}()

private struct StatTile: View {
  let label: String
  let value: String
  var sub: String? = nil
  var gold = false

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label).font(BoldTheme.Fonts.body(12, weight: .semibold)).foregroundColor(BoldTheme.Colors.textDim)
      Text(value).font(BoldTheme.Fonts.display(26)).foregroundColor(gold ? BoldTheme.Colors.goldDeep : BoldTheme.Colors.text)
      if let sub {
        Text(sub).font(BoldTheme.Fonts.body(11.5)).foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(BoldTheme.Colors.card))
  }
}

// MARK: - Bowl teams list

struct ProTeamsView: View {
  @Environment(\.supabaseClient) private var client
  @EnvironmentObject private var featureFlags: FeatureFlagStore
  @EnvironmentObject private var pro: ProStore

  @State private var games: [HistGame] = []
  @State private var summaries: [String: TeamSummary] = [:]
  @State private var season: Int?
  @State private var loaded = false
  @State private var search = ""
  @State private var allTeams: [String] = []

  private var isPro: Bool { pro.isPro(admin: featureFlags.isAdmin) }

  private var matches: [String] {
    let q = search.trimmingCharacters(in: .whitespaces).lowercased()
    guard q.count >= 2 else { return [] }
    return Array(allTeams.filter { $0.lowercased().contains(q) }.prefix(8))
  }

  var body: some View {
    ZStack {
      BoldTheme.Colors.bgPage.ignoresSafeArea()
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          VStack(alignment: .leading, spacing: 4) {
            Text("SUP Pro · CFB").font(BoldTheme.Fonts.body(13, weight: .semibold)).foregroundColor(BoldTheme.Colors.textDim)
            Text("Team history").font(BoldTheme.Fonts.body(28, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
            Text("Each team's record as an underdog and as a favorite over the last two seasons. A dog scores only by winning outright, so dog records are the ones that matter in SUP.")
              .font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
              .fixedSize(horizontal: false, vertical: true)
          }
          if !isPro {
            ProToolsTeaser()
          } else {
            TextField("Search any team", text: $search)
              .textInputAutocapitalization(.words).autocorrectionDisabled()
              .font(BoldTheme.Fonts.body(15))
              .padding(10)
              .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BoldTheme.Colors.card))
            ForEach(matches, id: \.self) { t in
              NavigationLink { ProTeamView(team: t) } label: {
                Text(t).font(BoldTheme.Fonts.body(15, weight: .semibold)).foregroundColor(BoldTheme.Colors.green)
              }
            }
            if !loaded {
              ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
            } else if games.isEmpty {
              Text("No postseason games yet.").font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
            } else {
              Text("Bowl and Playoff teams").font(BoldTheme.Fonts.body(18, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
              VStack(spacing: 0) {
                ForEach(games) { g in
                  gameRow(g)
                  if g.id != games.last?.id { Divider().overlay(BoldTheme.Colors.border) }
                }
              }
              .padding(.horizontal, BoldTheme.Space.cardPad)
              .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
            }
          }
          Text("Not betting advice. Past records describe past games; they don't predict any single result.")
            .font(BoldTheme.Fonts.body(12)).foregroundColor(BoldTheme.Colors.textDim)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, BoldTheme.Space.margin)
        .padding(.vertical, BoldTheme.Space.s4)
      }
    }
    .navigationTitle("Team history")
    .navigationBarTitleDisplayMode(.inline)
    .task { if isPro && !loaded { await load() } }
  }

  private func teamCell(_ t: String) -> some View {
    NavigationLink { ProTeamView(team: t) } label: {
      VStack(alignment: .leading, spacing: 1) {
        Text(t).font(BoldTheme.Fonts.body(15, weight: .semibold)).foregroundColor(BoldTheme.Colors.green)
          .fixedSize(horizontal: false, vertical: true)
        if let s = summaries[t] {
          Text("Dog \(TeamHistory.wl(s.dog.wins, s.dog.losses)) · Fav \(TeamHistory.wl(s.fav.wins, s.fav.losses))")
            .font(BoldTheme.Fonts.body(12)).foregroundColor(BoldTheme.Colors.textDim)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(.plain)
  }

  private func gameRow(_ g: HistGame) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(g.event ?? "Bowl").font(BoldTheme.Fonts.body(13, weight: .semibold)).foregroundColor(BoldTheme.Colors.textDim)
        Spacer()
        Text(shortDate.string(from: g.startTime)).font(BoldTheme.Fonts.mono(11)).foregroundColor(BoldTheme.Colors.textDim)
      }
      HStack(alignment: .top, spacing: 10) {
        teamCell(g.away)
        teamCell(g.home)
      }
      if let s = g.spread, s != 0 {
        Text("Dog: \(s > 0 ? g.home : g.away) +\(jsNumber(abs(s)))")
          .font(BoldTheme.Fonts.body(12.5, weight: .semibold)).foregroundColor(BoldTheme.Colors.goldDeep)
      }
    }
    .padding(.vertical, 10)
  }

  private func load() async {
    defer { loaded = true }
    guard let client, let ctx = try? await ContextService(client: client).getCurrentContext(sport: "cfb") else { return }
    season = ctx.season
    let svc = TeamHistoryService(client: client)
    if let g = try? await svc.postseasonGames(season: ctx.season) {
      games = g
      summaries = (try? await svc.summaries(teams: g.flatMap { [$0.home, $0.away] }, season: ctx.season)) ?? [:]
    }
    struct N: Decodable { let name: String }
    if let data = try? await client.from("teams").select("name").eq("sport", value: "cfb").order("name").execute().data,
       let rows = try? JSONDecoder().decode([N].self, from: data) {
      allTeams = rows.map(\.name)
    }
  }
}

// MARK: - One team

struct ProTeamView: View {
  let team: String
  @Environment(\.supabaseClient) private var client
  @EnvironmentObject private var featureFlags: FeatureFlagStore
  @EnvironmentObject private var pro: ProStore

  @State private var games: [TeamGame] = []
  @State private var info: TeamInfo?
  @State private var season: Int?
  @State private var loaded = false

  private var isPro: Bool { pro.isPro(admin: featureFlags.isAdmin) }

  var body: some View {
    let dog = TeamHistory.roleRecord(games, .dog)
    let fav = TeamHistory.roleRecord(games, .fav)
    let next = games.filter { !$0.game.final && $0.game.startTime > Date() }.sorted { $0.game.startTime < $1.game.startTime }.first
    let seasons: [Int] = season.map { Array(TeamHistoryService.seasons($0).reversed()) } ?? []
    return ZStack {
      BoldTheme.Colors.bgPage.ignoresSafeArea()
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          VStack(alignment: .leading, spacing: 4) {
            Text("SUP Pro · Team").font(BoldTheme.Fonts.body(13, weight: .semibold)).foregroundColor(BoldTheme.Colors.textDim)
            Text(team).font(BoldTheme.Fonts.body(28, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
            if let info, isPro {
              Text([info.conference, info.head_coach].compactMap { $0 }.joined(separator: " · "))
                .font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
            }
          }
          if !isPro {
            ProToolsTeaser()
          } else if !loaded {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
          } else {
            if let n = next { nextCard(n) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
              StatTile(label: "As a dog", value: TeamHistory.wl(dog.wins, dog.losses),
                       sub: dog.games > 0 ? "Model expected \(String(format: "%.1f", dog.expectedWins)) wins" : "No dog games", gold: true)
              StatTile(label: "SUP pts as a dog", value: dog.points > 0 ? "+\(jsNumber(dog.points))" : "0", sub: "If picked every time")
              StatTile(label: "As a favorite", value: TeamHistory.wl(fav.wins, fav.losses), sub: "\(fav.losses) upset loss\(fav.losses == 1 ? "" : "es")")
              StatTile(label: "Big dog (+10 or more)", value: TeamHistory.wl(dog.bigWins, dog.bigGames - dog.bigWins),
                       sub: dog.avgLine.map { "Avg dog line +\(String(format: "%.1f", $0))" })
            }
            Text("Last two seasons, games with a line only. Model expected wins adds up each game's win chance from the spread, so it shows whether this team beats its lines as a dog. Small samples swing a lot.")
              .font(BoldTheme.Fonts.body(12)).foregroundColor(BoldTheme.Colors.textDim)
              .fixedSize(horizontal: false, vertical: true)
            ForEach(seasons, id: \.self) { s in
              let sg = games.filter { $0.game.season == s }
              if !sg.isEmpty { seasonCard(s, sg) }
            }
            if games.isEmpty {
              Text("No games found for \(team).").font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
            }
          }
          Text("Not betting advice. Past records describe past games; they don't predict any single result.")
            .font(BoldTheme.Fonts.body(12)).foregroundColor(BoldTheme.Colors.textDim)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, BoldTheme.Space.margin)
        .padding(.vertical, BoldTheme.Space.s4)
      }
    }
    .navigationTitle(team)
    .navigationBarTitleDisplayMode(.inline)
    .task { if isPro && !loaded { await load() } }
  }

  private func nextCard(_ n: TeamGame) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(n.game.event ?? (n.game.postseason ? "Bowl game" : "Next game"))
        .font(BoldTheme.Fonts.body(16, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
      Text("\(n.home ? "vs" : "@") \(n.opp) · \(shortDate.string(from: n.game.startTime))")
        .font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
      if n.role == .dog, let p = n.dogWinProb {
        Text("\(team) \(lineText(n.line)), the dog. Model win chance \(Int((p * 100).rounded()))%.")
          .font(BoldTheme.Fonts.body(14, weight: .semibold)).foregroundColor(BoldTheme.Colors.goldDeep)
      } else if n.role == .fav, let l = n.line {
        Text("\(team) favored by \(jsNumber(-l)). \(n.opp) is the dog.").font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.text)
      } else {
        Text("No line yet.").font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(BoldTheme.Space.cardPad)
    .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
  }

  private func seasonCard(_ s: Int, _ sg: [TeamGame]) -> some View {
    let o = TeamHistory.overall(sg)
    let d = TeamHistory.roleRecord(sg, .dog)
    return VStack(alignment: .leading, spacing: 0) {
      Text("\(String(s)) · \(TeamHistory.wl(o.wins, o.losses)) overall · \(TeamHistory.wl(d.wins, d.losses)) as a dog")
        .font(BoldTheme.Fonts.body(15, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
        .padding(.vertical, 10)
      ForEach(sg) { g in
        Divider().overlay(BoldTheme.Colors.border)
        HStack(spacing: 8) {
          VStack(alignment: .leading, spacing: 1) {
            Text("\(g.home ? "vs" : "@") \(g.opp)").font(BoldTheme.Fonts.body(14, weight: .semibold)).foregroundColor(BoldTheme.Colors.text)
            Text("\(g.game.postseason ? (g.game.event ?? "Bowl") : "Wk \(g.game.week)") · \(shortDate.string(from: g.game.startTime))")
              .font(BoldTheme.Fonts.body(11.5)).foregroundColor(BoldTheme.Colors.textDim)
          }
          Spacer(minLength: 4)
          Text(lineText(g.line)).font(BoldTheme.Fonts.mono(12, weight: g.role == .dog ? .bold : .regular))
            .foregroundColor(g.role == .dog ? BoldTheme.Colors.goldDeep : BoldTheme.Colors.text)
            .frame(minWidth: 44, alignment: .trailing)
          Text(g.result.map { "\($0) \(g.pf ?? 0)–\(g.pa ?? 0)" } ?? (g.game.startTime > Date() ? "Upcoming" : "No result")).font(BoldTheme.Fonts.mono(12))
            .foregroundColor(g.result == "W" ? BoldTheme.Colors.green : BoldTheme.Colors.textDim)
            .frame(minWidth: 64, alignment: .trailing)
          Text(g.supPts > 0 ? "+\(jsNumber(g.supPts))" : "–").font(BoldTheme.Fonts.mono(12, weight: .bold))
            .foregroundColor(g.supPts > 0 ? BoldTheme.Colors.green : BoldTheme.Colors.textDim)
            .frame(minWidth: 36, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
      }
    }
    .padding(.horizontal, BoldTheme.Space.cardPad)
    .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
  }

  private func load() async {
    defer { loaded = true }
    guard let client, let ctx = try? await ContextService(client: client).getCurrentContext(sport: "cfb") else { return }
    season = ctx.season
    let svc = TeamHistoryService(client: client)
    async let i = svc.info(team: team)
    async let g = svc.games(teams: [team], season: ctx.season)
    info = await i
    games = TeamHistory.teamGames(team, (try? await g) ?? [])
  }
}
