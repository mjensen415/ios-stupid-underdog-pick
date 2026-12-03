import SwiftUI
import Supabase

/// One postseason contest: Picks (1 to N), My picks, Leaderboard, each for
/// Everyone or one of my groups. Mirrors web's /contests/:id.
struct ContestDetailView: View {
  let contest: Contest
  @EnvironmentObject private var appState: AppState
  @Environment(\.supabaseClient) private var client

  var body: some View {
    if let client {
      ContestDetailContent(vm: ContestViewModel(contest: contest, client: client, userId: appState.session?.user.id))
    } else {
      Text("Missing client")
    }
  }
}

private enum ContestTab: String, CaseIterable, Identifiable {
  case picks = "Picks", mine = "My picks", board = "Leaderboard"
  var id: String { rawValue }
}

private struct ContestDetailContent: View {
  @StateObject var vm: ContestViewModel
  @State private var tab: ContestTab = .picks
  @State private var showError = false

  init(vm: @autoclosure @escaping () -> ContestViewModel) {
    _vm = StateObject(wrappedValue: vm())
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: BoldTheme.Space.s3) {
        Text("Pick underdogs to win outright. You get points equal to the spread when you picked. Each pick locks at its own kickoff. Separate from your season standings.")
          .font(BoldTheme.Fonts.body(14))
          .foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
          // At AX5 on an SE the uncapped intro filled the first screen.
          .dynamicTypeSize(...DynamicTypeSize.accessibility1)

        tabs
        if vm.signedIn && !vm.groups.isEmpty { groupPicker }

        switch tab {
        case .picks: picksTab
        case .mine: myPicksTab
        case .board: boardTab
        }
      }
      .padding(.horizontal, BoldTheme.Space.margin)
      .padding(.vertical, BoldTheme.Space.s3)
    }
    .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
    .navigationTitle(vm.contest.name)
    .navigationBarTitleDisplayMode(.inline)
    .task {
      await vm.load()
      // Scores, kickoffs and standings move during games: refresh every
      // minute while this screen is up (same as web).
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 60_000_000_000)
        guard !Task.isCancelled else { break }
        await vm.load()
      }
    }
    .refreshable { await vm.load() }
    .onChange(of: vm.pickError) { _, e in showError = e != nil }
    .alert("Pick not saved", isPresented: $showError) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(vm.pickError ?? "")
    }
  }

  // MARK: Tabs + group

  private var tabs: some View {
    HStack(spacing: 4) {
      ForEach(ContestTab.allCases) { t in
        Button {
          tab = t
        } label: {
          Text(t.rawValue)
            .font(BoldTheme.Fonts.body(14, weight: tab == t ? .bold : .semibold))
            .lineLimit(1).minimumScaleFactor(0.75)
            .foregroundColor(tab == t ? BoldTheme.Colors.text : BoldTheme.Colors.textDim)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Capsule().fill(tab == t ? BoldTheme.Colors.gold : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == t ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("contest-tab-\(t.rawValue)")
      }
    }
    .padding(4)
    .background(Capsule().fill(BoldTheme.Colors.track))
    // Three tabs in one row: past xxxLarge the labels truncated on an SE.
    // VoiceOver still reads them in full.
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }

  private var groupPicker: some View {
    HStack(spacing: 8) {
      Text(tab == .board ? "Standings for" : "Picks for")
        .font(BoldTheme.Fonts.body(14))
        .foregroundColor(BoldTheme.Colors.textDim)
      Menu {
        Button("Everyone") { vm.groupId = nil }
        ForEach(vm.groups) { g in
          Button(g.name) { vm.groupId = g.group_id }
        }
      } label: {
        HStack(spacing: 4) {
          Text(vm.activeGroup?.name ?? "Everyone").font(BoldTheme.Fonts.body(15, weight: .bold))
          Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
        }
        .foregroundColor(BoldTheme.Colors.text)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Capsule().fill(BoldTheme.Colors.card))
      }
      .accessibilityLabel("\(tab == .board ? "Standings" : "Picks") for \(vm.activeGroup?.name ?? "Everyone")")
      .accessibilityHint("Choose everyone or one of your groups")
    }
  }

  // MARK: Picks

  @ViewBuilder private var picksTab: some View {
    if vm.signedIn { usageCard }
    if let e = vm.pickError {
      Text(e)
        .font(BoldTheme.Fonts.body(14))
        .foregroundColor(BoldTheme.Role.lost)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(BoldTheme.Role.lostTint))
        .accessibilityLabel("Error: \(e)")
    }
    if !vm.contest.isOpen { muted("This contest is closed. Picks are final.") }

    if !vm.gamesLoaded {
      ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity).padding(.top, 24)
    } else if let e = vm.loadError {
      muted(e)
    } else if vm.games.isEmpty {
      muted("Games appear here once their lines are posted.")
    } else {
      ForEach(vm.days, id: \.day) { day in
        Text(day.day)
          .font(BoldTheme.Fonts.body(14, weight: .bold))
          .foregroundColor(BoldTheme.Colors.textDim)
          .padding(.top, BoldTheme.Space.s2)
          .accessibilityAddTraits(.isHeader)
        ForEach(day.games) { g in
          ContestGameRow(game: g, state: vm.rowState(g), busy: vm.busyGame == g.id,
                         onPick: { team in Task { await vm.pick(g, teamId: team) } },
                         onRemove: { Task { await vm.remove(g) } })
        }
      }
    }
    muted("Unused picks score 0. Free to play: no entry fee, no money involved.")
      .padding(.top, BoldTheme.Space.s3)
  }

  private var usageCard: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(vm.state == nil ? "…" : "\(vm.used) of \(vm.cap) \(vm.cap == 1 ? "pick" : "picks") used")
          .font(BoldTheme.Fonts.body(17, weight: .bold))
          .foregroundColor(BoldTheme.Colors.text)
          .accessibilityIdentifier("contest-usage")
        Spacer(minLength: 8)
        HStack(spacing: 4) {
          ForEach(0..<min(vm.cap, 20), id: \.self) { i in
            Circle().fill(i < vm.used ? BoldTheme.Colors.green : BoldTheme.Colors.track)
              .overlay(Circle().strokeBorder(BoldTheme.Colors.border, lineWidth: 1))
              .frame(width: 10, height: 10)
          }
        }
        .accessibilityHidden(true)
      }
      if let g = vm.activeGroup, let s = vm.state {
        Text(s.custom_cap
             ? "\(g.name) has its own pick count, so these picks only count in \(g.name)."
             : "\(g.name) uses your main picks, so picks here count everywhere.")
          .font(BoldTheme.Fonts.body(13))
          .foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(BoldTheme.Space.cardPad)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
  }

  // MARK: My picks

  @ViewBuilder private var myPicksTab: some View {
    let picked = vm.games.filter { vm.picksByGame[$0.id] != nil }
    if !vm.signedIn {
      muted("Sign in to see your picks.")
    } else if vm.state == nil || !vm.gamesLoaded {
      ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity).padding(.top, 24)
    } else if picked.isEmpty {
      muted(vm.contest.isOpen ? "No picks yet. Head to Picks to choose your underdogs." : "You didn't make any picks in this contest.")
    } else {
      let states = picked.map { vm.rowState($0) }
      let points = states.reduce(0.0) { if case .won(let p) = $1 { return $0 + p }; return $0 }
      let won = states.filter { if case .won = $0 { return true }; return false }.count
      let lost = states.filter { $0 == .lost }.count
      HStack(spacing: BoldTheme.Space.s4) {
        stat("Points", ContestLogic.fmtLine(points))
        stat("Won", "\(won)")
        stat("Lost", "\(lost)")
        stat("Pending", "\(picked.count - won - lost)")
      }
      .padding(BoldTheme.Space.cardPad)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
      ForEach(picked) { g in
        ContestGameRow(game: g, state: vm.rowState(g), busy: vm.busyGame == g.id, showDate: true,
                       onPick: { _ in }, onRemove: { Task { await vm.remove(g) } })
      }
    }
  }

  private func stat(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(value).font(BoldTheme.Fonts.display(28)).foregroundColor(BoldTheme.Colors.text)
      Text(label).font(BoldTheme.Fonts.body(12, weight: .semibold)).foregroundColor(BoldTheme.Colors.textDim)
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(label): \(value)")
  }

  // MARK: Leaderboard

  @ViewBuilder private var boardTab: some View {
    if !vm.boardLoaded {
      ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity).padding(.top, 24)
    } else if vm.boardFailed {
      muted("Couldn't load the leaderboard. Pull to try again.")
    } else if vm.board.isEmpty {
      muted(vm.activeGroup.map { "No one in \($0.name) has picked yet." } ?? "No picks yet. Be the first.")
    } else {
      VStack(spacing: 0) {
        HStack {
          Text("#").frame(width: 34, alignment: .leading)
          Text("Player")
          Spacer()
          Text("W–L").lineLimit(1).fixedSize().frame(minWidth: 52, alignment: .trailing)
          Text("Pts").lineLimit(1).fixedSize().frame(minWidth: 52, alignment: .trailing)
        }
        .font(BoldTheme.Fonts.body(12, weight: .semibold))
        .foregroundColor(BoldTheme.Colors.textDim)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .accessibilityHidden(true)
        ForEach(vm.board) { r in
          Divider().overlay(BoldTheme.Colors.border)
          boardRow(r)
        }
      }
      .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
      .clipShape(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous))
      // Four columns: past AX2 on an SE the W-L column wrapped.
      .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
  }

  private func boardRow(_ r: ContestLeaderboardRow) -> some View {
    let isMe = r.user_id == vm.me
    return NavigationLink {
      PublicProfileView(userId: r.user_id)
    } label: {
      HStack(alignment: .firstTextBaseline) {
        Text("\(r.rank)")
          .font(BoldTheme.Fonts.display(20))
          .foregroundColor(r.rank == 1 ? BoldTheme.Colors.goldDeep : r.rank <= 3 ? BoldTheme.Colors.green : BoldTheme.Colors.textDim)
          .frame(width: 34, alignment: .leading)
        VStack(alignment: .leading, spacing: 2) {
          Text(r.display_name + (isMe ? " (you)" : ""))
            .font(BoldTheme.Fonts.body(15, weight: .semibold))
            .foregroundColor(BoldTheme.Colors.text)
            .fixedSize(horizontal: false, vertical: true)
          Text("\(r.picks_used)/\(r.cap) picks\(r.pending > 0 ? " · \(r.pending) pending" : "")")
            .font(BoldTheme.Fonts.body(12))
            .foregroundColor(BoldTheme.Colors.textDim)
        }
        Spacer(minLength: 4)
        Text("\(r.wins)–\(r.losses)")
          .font(BoldTheme.Fonts.mono(13)).foregroundColor(BoldTheme.Colors.textDim)
          .lineLimit(1).fixedSize()
          .frame(minWidth: 52, alignment: .trailing)
        Text(ContestLogic.fmtLine(r.points))
          .font(BoldTheme.Fonts.mono(14, weight: .semibold)).foregroundColor(BoldTheme.Colors.text)
          .lineLimit(1).fixedSize()
          .frame(minWidth: 52, alignment: .trailing)
      }
      .padding(.horizontal, 14).padding(.vertical, 12)
      .frame(minHeight: 44)
      .background(isMe ? BoldTheme.Colors.gold.opacity(0.22) : .clear)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Rank \(r.rank), \(r.display_name)\(isMe ? ", you" : ""), \(r.wins) won, \(r.losses) lost, \(r.pending) pending, \(ContestLogic.fmtLine(r.points)) points")
    .accessibilityIdentifier(isMe ? "contest-board-me" : "contest-board-row")
  }

  private func muted(_ s: String) -> some View {
    Text(s)
      .font(BoldTheme.Fonts.body(14))
      .foregroundColor(BoldTheme.Colors.textDim)
      .fixedSize(horizontal: false, vertical: true)
  }
}

// MARK: - Game row

struct ContestGameRow: View {
  let game: ContestGame
  let state: ContestLogic.RowState
  let busy: Bool
  /// Rows outside the day-grouped Picks list (My picks) show the date too.
  var showDate = false
  let onPick: (UUID) -> Void
  let onRemove: () -> Void

  private var dog: ContestLogic.Underdog? {
    switch state {
    case .open(let d), .capReached(let d): return d
    case .picked(let d), .locked(let d): return d
    default:
      return ContestLogic.underdog(homeTeamId: game.home_team_id, awayTeamId: game.away_team_id, spread: game.latest_spread)
    }
  }

  private var isPicked: Bool {
    switch state {
    case .picked, .locked, .won, .lost: return true
    default: return false
    }
  }

  var body: some View {
    let homeIsDog = dog?.homeIsDog ?? false
    let showScore = game.isFinal || game.status != "scheduled"
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(header)
          .font(BoldTheme.Fonts.body(12, weight: .semibold))
          .foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 6)
        if game.is_cfp {
          Text("CFP").font(BoldTheme.TypeRole.label(11)).tracking(1).foregroundColor(BoldTheme.Colors.goldDeep)
        }
      }
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .center, spacing: 10) {
          teams(homeIsDog: homeIsDog, showScore: showScore)
          action.layoutPriority(1)
        }
        VStack(alignment: .leading, spacing: 10) {
          teams(homeIsDog: homeIsDog, showScore: showScore)
          action
        }
      }
    }
    .padding(.horizontal, 14).padding(.vertical, 12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(BoldTheme.Colors.card))
    .overlay(alignment: .leading) {
      if isPicked {
        UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14, style: .continuous)
          .fill(BoldTheme.Colors.green).frame(width: 4)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("contest-game-\(game.awayLabel)-\(game.homeLabel)")
    // Grows with Dynamic Type up to AX3; past that a single row no longer
    // fit on an SE screen.
    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
  }

  private var header: String {
    let time = game.start_time.map {
      showDate ? $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
               : $0.formatted(date: .omitted, time: .shortened)
    } ?? "Time TBA"
    if let n = game.notes, !n.isEmpty { return "\(n) · \(time)" }
    return time
  }

  private func teams(homeIsDog: Bool, showScore: Bool) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      teamLine(label: "DOG", home: homeIsDog, line: dog.map { "+\(ContestLogic.fmtLine($0.points))" }, strong: true, showScore: showScore)
      teamLine(label: "FAV", home: !homeIsDog, line: dog.map { "-\(ContestLogic.fmtLine($0.points))" }, strong: false, showScore: showScore)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(teamsA11y(homeIsDog: homeIsDog, showScore: showScore))
  }

  private func teamsA11y(homeIsDog: Bool, showScore: Bool) -> String {
    let dogName = homeIsDog ? game.homeLabel : game.awayLabel
    let favName = homeIsDog ? game.awayLabel : game.homeLabel
    var s = dog.map { "Underdog \(dogName) plus \(ContestLogic.fmtLine($0.points)), favorite \(favName)" }
      ?? "\(game.awayLabel) at \(game.homeLabel), no line yet"
    if showScore, let hp = game.home_points, let ap = game.away_points {
      s += ". Score \(game.awayLabel) \(ap), \(game.homeLabel) \(hp)"
    }
    if let t = game.start_time { s += ". Kickoff \(t.formatted(date: .abbreviated, time: .shortened))" }
    return s
  }

  private func teamLine(label: String, home: Bool, line: String?, strong: Bool, showScore: Bool) -> some View {
    let name = home ? game.homeLabel : game.awayLabel
    let logo = home ? game.home_logo_url : game.away_logo_url
    let pts = home ? game.home_points : game.away_points
    return HStack(spacing: 8) {
      RetryingAsyncImage(url: logo.flatMap(URL.init(string:))) { img in
        img.resizable().scaledToFit()
      } placeholder: {
        Circle().fill(BoldTheme.Colors.track)
      }
      .frame(width: 26, height: 26)
      Text(label).font(BoldTheme.TypeRole.label(10)).foregroundColor(BoldTheme.Colors.textDim)
        .lineLimit(1).fixedSize()
        .frame(minWidth: 30, alignment: .leading)
      Text(name)
        .font(BoldTheme.Fonts.body(15, weight: strong ? .bold : .medium))
        .foregroundColor(BoldTheme.Colors.text)
        .fixedSize(horizontal: false, vertical: true)
      if let line {
        Text(line).font(BoldTheme.Fonts.display(19)).foregroundColor(BoldTheme.Colors.text)
      }
      Spacer(minLength: 0)
      if showScore, let pts {
        Text("\(pts)").font(BoldTheme.Fonts.mono(14)).foregroundColor(BoldTheme.Colors.text)
      }
    }
  }

  @ViewBuilder private var action: some View {
    switch state {
    case .open(let d), .capReached(let d):
      let enabled: Bool = { if case .open = state { return true }; return false }()
      let dogName = d.homeIsDog ? game.homeLabel : game.awayLabel
      Button {
        onPick(d.teamId)
      } label: {
        Text(busy ? "…" : "Pick \(dogName) +\(ContestLogic.fmtLine(d.points))")
          .font(BoldTheme.Fonts.body(14, weight: .bold))
          .foregroundColor(BoldTheme.Colors.text)
          .lineLimit(2).multilineTextAlignment(.center)
          .padding(.horizontal, 14)
          .frame(minWidth: 44, minHeight: 44)
          .background(Capsule().fill(BoldTheme.Colors.gold))
          .opacity(enabled ? 1 : 0.45)
      }
      .buttonStyle(.plain)
      .disabled(!enabled || busy)
      .accessibilityLabel("Pick \(dogName) plus \(ContestLogic.fmtLine(d.points))")
      .accessibilityHint(enabled ? "" : "No picks left. Remove a pick that hasn't kicked off to pick this game.")
      .accessibilityIdentifier("pick-button")
    case .picked:
      HStack(spacing: 6) {
        statusPill("Picked", systemImage: "checkmark", fg: BoldTheme.Colors.green, bg: BoldTheme.Role.wonTint)
        Button(action: onRemove) {
          Text(busy ? "…" : "Remove")
            .font(BoldTheme.Fonts.body(13, weight: .bold))
            .foregroundColor(BoldTheme.Colors.text)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .overlay(Capsule().strokeBorder(BoldTheme.Colors.text, lineWidth: 1.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel("Remove pick")
        .accessibilityIdentifier("remove-button")
      }
    case .locked:
      statusPill("Locked", systemImage: "lock.fill", fg: .white, bg: BoldTheme.Colors.green)
        .accessibilityLabel("Your pick, locked")
    case .won(let p):
      statusPill("Won +\(ContestLogic.fmtLine(p))", systemImage: nil, fg: .white, bg: BoldTheme.Colors.green)
        .accessibilityLabel("Your pick won, plus \(ContestLogic.fmtLine(p)) points")
    case .lost:
      statusPill("No points", systemImage: nil, fg: BoldTheme.Role.lost, bg: BoldTheme.Role.lostTint)
        .accessibilityLabel("Your pick lost, no points")
    case .started(let final):
      statusPill(final ? "Final" : "Started", systemImage: nil, fg: BoldTheme.Colors.textDim, bg: BoldTheme.Colors.track)
    case .noLine:
      statusPill("Line soon", systemImage: nil, fg: BoldTheme.Colors.textDim, bg: BoldTheme.Colors.track)
    }
  }

  private func statusPill(_ text: String, systemImage: String?, fg: Color, bg: Color) -> some View {
    HStack(spacing: 4) {
      if let systemImage { Image(systemName: systemImage).font(.system(size: 11, weight: .bold)) }
      Text(text).font(BoldTheme.Fonts.body(13, weight: .bold)).lineLimit(1)
    }
    .foregroundColor(fg)
    .padding(.horizontal, 10).padding(.vertical, 6)
    .background(Capsule().fill(bg))
    .fixedSize()
    .accessibilityIdentifier("status-\(text)")
  }
}
