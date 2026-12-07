import SwiftUI
import Supabase

// CFP bracket, three screens (Matt-approved mockups, Dec 2026):
//   1. Pick by round  2. Review and save  3. After the lock
// Bold look: page #DFE2DB, cards #F7F8F5, ink #0A1A10, gold for picks/CTAs,
// green for links.

private enum BK {
  static let ink = BoldTheme.Colors.text
  static let onInk = Color(hex: 0xF2EFE3)
  static let onInkDim = Color(hex: 0xF2EFE3).opacity(0.72)
  static let red = Color(hex: 0xB42318)
  static func cardBG() -> some View {
    RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card)
  }
  static func inkBG() -> some View {
    RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(ink)
  }
}

/// Entry point from the hub, Home and deep links.
struct BracketScreen: View {
  let contest: Contest
  @EnvironmentObject private var appState: AppState
  @Environment(\.supabaseClient) private var client

  var body: some View {
    if let client {
      BracketContent(vm: BracketViewModel(contest: contest, client: client, userId: appState.session?.user.id))
    } else {
      Text("Missing client")
    }
  }
}

private struct BracketContent: View {
  @StateObject var vm: BracketViewModel
  @State private var round: BracketRound = .r1
  @State private var showReview = false
  @State private var showBoard = false
  @State private var showPickError = false
  @State private var confirmLeave = false
  @Environment(\.dismiss) private var dismiss

  init(vm: @autoclosure @escaping () -> BracketViewModel) {
    _vm = StateObject(wrappedValue: vm())
  }

  private var guardsLeave: Bool { vm.loaded && vm.shell != nil && !vm.locked && vm.dirty }

  var body: some View {
    Group {
      if !vm.loaded {
        ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if vm.shell == nil {
        VStack(spacing: 12) {
          Text(vm.loadError ?? "Couldn't load the bracket.")
            .font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
            .multilineTextAlignment(.center)
          Button("Try again") { Task { await vm.load() } }
            .font(BoldTheme.Fonts.body(15, weight: .bold)).foregroundColor(BoldTheme.Colors.green)
            .frame(minHeight: 44)
        }
        .padding(BoldTheme.Space.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if vm.locked {
        BracketLockedView(vm: vm)
      } else {
        BracketPickView(vm: vm, round: $round, onReview: { showReview = true })
      }
    }
    .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
    .navigationTitle("CFP Bracket")
    .navigationBarTitleDisplayMode(.large)
    .toolbar {
      if vm.loaded && vm.shell != nil && !vm.locked {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Leaderboard") { showBoard = true }
            .font(BoldTheme.Fonts.body(16, weight: .semibold))
            .foregroundColor(BoldTheme.Colors.green)
            .accessibilityIdentifier("bracket-open-board")
        }
      }
    }
    // Leaving with unsaved changes asks first. (They're also kept on the
    // device, so closing the app doesn't lose them.)
    .navigationBarBackButtonHidden(guardsLeave)
    .toolbar {
      if guardsLeave {
        ToolbarItem(placement: .topBarLeading) {
          Button { confirmLeave = true } label: {
            Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
              .foregroundColor(BoldTheme.Colors.text)
              .frame(minWidth: 44, minHeight: 44)
          }
          .accessibilityLabel("Back")
          .accessibilityIdentifier("bracket-back")
        }
      }
    }
    .alert("You have unsaved picks. Save or discard?", isPresented: $confirmLeave) {
      Button("Save") {
        Task {
          await vm.save()
          if vm.saveError == nil { dismiss() } else { showReview = true }
        }
      }
      Button("Discard", role: .destructive) { vm.discard(); dismiss() }
      Button("Keep editing", role: .cancel) {}
    } message: {
      Text("\(vm.pickCount) of \(BracketLogic.slotCount) picked")
    }
    .navigationDestination(isPresented: $showReview) { BracketReviewView(vm: vm) }
    .navigationDestination(isPresented: $showBoard) { BracketBoardScreen(vm: vm) }
    .task {
      await vm.load()
      await vm.loadGroups()
      // Results come in during games; the lock can pass while this is open.
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 60_000_000_000)
        guard !Task.isCancelled else { break }
        await vm.load()
      }
    }
    .refreshable { await vm.load() }
    .onChange(of: vm.pickError) { _, e in showPickError = e != nil }
    .alert("Bracket locked", isPresented: $showPickError) {
      Button("OK", role: .cancel) { vm.pickError = nil }
    } message: {
      Text(vm.pickError ?? "")
    }
  }
}

// MARK: - Shared pieces

/// "Locks Fri, Dec 18 · 5:00 PM" with a gold countdown, on ink.
struct BracketLockBar: View {
  let lockAt: Date?
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    // At accessibility sizes the line and countdown stack, so the line isn't
    // squeezed into a one-word-per-line column that fills the screen.
    let layout = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
      : AnyLayout(HStackLayout(spacing: 10))
    return TimelineView(.periodic(from: .now, by: 1)) { ctx in
      layout {
        Image(systemName: "lock.fill").font(.system(size: 13, weight: .bold)).foregroundColor(BK.onInkDim)
          .accessibilityHidden(true)
        Text(lockAt.map { BracketLogic.lockLine($0) } ?? "Lock time coming soon")
          .font(BoldTheme.Fonts.body(15, weight: .semibold))
          .foregroundColor(BK.onInk)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 6)
        if let c = BracketLogic.countdown(to: lockAt, now: ctx.date) {
          Text(c)
            .font(BoldTheme.Fonts.mono(15, weight: .semibold))
            .foregroundColor(BoldTheme.Colors.gold)
            .lineLimit(1).fixedSize()
            .accessibilityLabel("\(c.replacingOccurrences(of: "D", with: " days").replacingOccurrences(of: "H", with: " hours").replacingOccurrences(of: "M", with: " minutes").replacingOccurrences(of: "S", with: " seconds")) left")
        }
      }
      .padding(.horizontal, 14).padding(.vertical, 12)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .background(BK.inkBG())
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("bracket-lock-bar")
    }
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
  }
}

private struct TeamLogo: View {
  let url: String?
  var size: CGFloat = 28
  var body: some View {
    RetryingAsyncImage(url: url.flatMap(URL.init(string:))) { img in
      img.resizable().scaledToFit()
    } placeholder: {
      Circle().fill(BoldTheme.Colors.track)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

// MARK: - 1. Pick by round

private struct BracketPickView: View {
  @ObservedObject var vm: BracketViewModel
  @Binding var round: BracketRound
  let onReview: () -> Void

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: BoldTheme.Space.s3) {
          Color.clear.frame(height: 0).id("top")
          BracketLockBar(lockAt: vm.lockAt)
          if vm.restoredDraft && vm.dirty {
            Text("Unsaved picks restored. Save your bracket to keep them.")
              .font(BoldTheme.Fonts.body(14, weight: .semibold))
              .foregroundColor(BoldTheme.Colors.text)
              .fixedSize(horizontal: false, vertical: true)
              .padding(.horizontal, 12).padding(.vertical, 10)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.inner, style: .continuous).fill(BoldTheme.Colors.gold.opacity(0.35)))
              .accessibilityIdentifier("bracket-unsaved-note")
          }
          segments
          Text(BracketLogic.roundCaption(round, config: vm.config))
            .font(BoldTheme.Fonts.body(14))
            .foregroundColor(BoldTheme.Colors.textDim)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("bracket-round-caption")
          if round == .r1, let byes = BracketLogic.byesLine(vm.seedNames) {
            Text(byes)
              .font(BoldTheme.TypeRole.label(12))
              .tracking(0.5)
              .foregroundColor(BoldTheme.Colors.text)
              .fixedSize(horizontal: false, vertical: true)
              .padding(.horizontal, 12).padding(.vertical, 10)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.inner, style: .continuous).fill(BoldTheme.Colors.track))
              .accessibilityLabel(byes.replacingOccurrences(of: "BYES:", with: "Byes:"))
              .accessibilityIdentifier("bracket-byes")
          }
          if !vm.fieldReady {
            Text("The playoff field isn't set yet. Check back once the seeds are in.")
              .font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
          } else {
            ForEach(BracketLogic.displaySlots(round)) { d in
              BracketGameCard(vm: vm, def: d)
            }
          }
        }
        .padding(.horizontal, BoldTheme.Space.margin)
        .padding(.vertical, BoldTheme.Space.s3)
      }
      .safeAreaInset(edge: .bottom) { bottomBar(proxy) }
    }
  }

  private var segments: some View {
    HStack(spacing: 4) {
      ForEach(BracketRound.allCases) { r in
        let p = BracketLogic.roundProgress(r, picks: vm.picks)
        Button { round = r } label: {
          VStack(spacing: 1) {
            Text(r.short)
              .font(BoldTheme.Fonts.body(14, weight: round == r ? .bold : .semibold))
              .lineLimit(1).minimumScaleFactor(0.7)
            Text("\(p.picked)/\(p.total)")
              .font(BoldTheme.Fonts.mono(11, weight: .semibold))
              .lineLimit(1)
          }
          .foregroundColor(round == r ? BoldTheme.Colors.text : BoldTheme.Colors.textDim)
          .frame(maxWidth: .infinity, minHeight: 48)
          .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(round == r ? BoldTheme.Colors.gold : .clear))
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(r.title), \(p.picked) of \(p.total) picked")
        .accessibilityAddTraits(round == r ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("bracket-round-\(r.rawValue)")
      }
    }
    .padding(4)
    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BoldTheme.Colors.track))
    // Four segments in a row: past xxxLarge the labels truncate on an SE.
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }

  private func bottomBar(_ proxy: ScrollViewProxy) -> some View {
    HStack(spacing: 12) {
      Text("\(vm.pickCount) of \(BracketLogic.slotCount) picked")
        .font(BoldTheme.Fonts.body(15, weight: .semibold))
        .foregroundColor(BoldTheme.Colors.text)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("bracket-pick-count")
      Spacer(minLength: 8)
      Button {
        if let n = round.next {
          round = n
          withAnimation { proxy.scrollTo("top", anchor: .top) }
        } else {
          onReview()
        }
      } label: {
        Text(round == .f ? "Review bracket" : "Next round")
          .font(BoldTheme.Fonts.body(16, weight: .bold))
          .foregroundColor(BoldTheme.Colors.text)
          .lineLimit(1).fixedSize()
          .padding(.horizontal, 20)
          .frame(minHeight: 48)
          .background(Capsule().fill(BoldTheme.Colors.gold))
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(round == .f ? "bracket-review" : "bracket-next-round")
    }
    .padding(.horizontal, BoldTheme.Space.margin)
    .padding(.vertical, 10)
    .background(BoldTheme.Colors.card.ignoresSafeArea(edges: .bottom))
    .overlay(alignment: .top) { Divider().overlay(BoldTheme.Colors.border) }
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
  }
}

private struct BracketGameCard: View {
  @ObservedObject var vm: BracketViewModel
  let def: BracketSlotDef
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(vm.label(def))
        .font(BoldTheme.Fonts.body(12, weight: .semibold))
        .foregroundColor(BoldTheme.Colors.textDim)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(Array(vm.sides(def).enumerated()), id: \.offset) { _, team in
        if let team, let seed = vm.teams[team] {
          row(team: team, seed: seed)
        } else {
          Text("Pick the earlier round first")
            .font(BoldTheme.Fonts.body(14))
            .foregroundColor(BoldTheme.Colors.textDim)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: BoldTheme.Radius.inner, style: .continuous)
              .strokeBorder(BoldTheme.Colors.border, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            .accessibilityIdentifier("bracket-empty-\(def.slot)")
        }
      }
    }
    .padding(12)
    .background(BK.cardBG())
    .accessibilityElement(children: .contain)
  }

  private func row(team: UUID, seed: BracketSeed) -> some View {
    let picked = vm.picks[def.slot] == team
    return Button { vm.tap(slot: def.slot, team: team) } label: {
      HStack(spacing: 10) {
        Text("\(seed.seed)")
          .font(BoldTheme.Fonts.mono(13, weight: .semibold))
          .foregroundColor(BoldTheme.Colors.textDim)
          .frame(minWidth: 20, alignment: .trailing)
        TeamLogo(url: seed.logo_url)
        Text(seed.short)
          .font(BoldTheme.Fonts.body(17, weight: picked ? .bold : .medium))
          .foregroundColor(BoldTheme.Colors.text)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 6)
        if picked {
          // At accessibility sizes the word tag squeezes the team name until it
          // breaks mid-word; a check keeps the row readable.
          if typeSize.isAccessibilitySize {
            Image(systemName: "checkmark.circle.fill")
              .font(.system(size: 22, weight: .bold))
              .foregroundColor(BK.ink)
          } else {
            Text("Picked")
              .font(BoldTheme.TypeRole.label(11))
              .foregroundColor(BoldTheme.Colors.gold)
              .padding(.horizontal, 8).padding(.vertical, 3)
              .background(Capsule().fill(BK.ink))
          }
        }
      }
      .padding(.horizontal, 12).padding(.vertical, 8)
      .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.inner, style: .continuous)
        .fill(picked ? BoldTheme.Colors.gold : BoldTheme.Colors.bgPage.opacity(0.6)))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(seed.short), seed \(seed.seed), \(picked ? "picked" : "not picked")")
    .accessibilityHint(picked ? "Double-tap to remove this pick" : "Double-tap to pick \(seed.short)")
    .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    .accessibilityIdentifier("bracket-team-\(def.slot)-\(seed.seed)")
  }
}

// MARK: - 2. Review and save

private struct BracketReviewView: View {
  @ObservedObject var vm: BracketViewModel
  @Environment(\.dismiss) private var dismiss
  @State private var tiebreakText = ""
  @FocusState private var tiebreakFocused: Bool

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: BoldTheme.Space.s3) {
        championCard
        half("TOP HALF", BracketLogic.topHalf)
        half("BOTTOM HALF", BracketLogic.bottomHalf)
        Text("Points if it all hits: \(BracketLogic.maxPoints(vm.picks, config: vm.config))")
          .font(BoldTheme.Fonts.body(16, weight: .bold))
          .foregroundColor(BoldTheme.Colors.text)
          .accessibilityIdentifier("bracket-max-points")
        Text("You can change picks until the first kickoff\(vm.lockAt.map { ", \(BracketLogic.lockLong($0))" } ?? ""). Other brackets stay hidden until then.")
          .font(BoldTheme.Fonts.body(14))
          .foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
        if vm.pickCount < BracketLogic.slotCount || vm.tiebreak == nil {
          Text(missingLine)
            .font(BoldTheme.Fonts.body(14, weight: .semibold))
            .foregroundColor(BoldTheme.Colors.goldDeep)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("bracket-missing")
        }
        if let e = vm.saveError {
          Text(e).font(BoldTheme.Fonts.body(14, weight: .semibold)).foregroundColor(BK.red)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("bracket-save-error")
        } else if let n = vm.savedNote {
          Label(n, systemImage: "checkmark.circle.fill")
            .font(BoldTheme.Fonts.body(14, weight: .semibold)).foregroundColor(BoldTheme.Colors.green)
            .accessibilityIdentifier("bracket-saved")
        }
        saveButton
      }
      .padding(.horizontal, BoldTheme.Space.margin)
      .padding(.vertical, BoldTheme.Space.s3)
    }
    .scrollDismissesKeyboard(.interactively)
    .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
    .navigationTitle("Your bracket")
    .navigationBarTitleDisplayMode(.large)
    .navigationBarBackButtonHidden(true)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button { dismiss() } label: {
          HStack(spacing: 4) {
            Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold))
            Text("Edit picks")
          }
          .foregroundColor(BoldTheme.Colors.green)
          .frame(minHeight: 44)
        }
        .accessibilityLabel("Edit picks")
        .accessibilityIdentifier("bracket-edit-picks")
      }
      ToolbarItem(placement: .topBarTrailing) {
        Text("\(vm.pickCount) of \(BracketLogic.slotCount) picked")
          .font(BoldTheme.Fonts.body(14, weight: .semibold))
          .foregroundColor(BoldTheme.Colors.textDim)
      }
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("Done") { tiebreakFocused = false }
      }
    }
    .onAppear { tiebreakText = vm.tiebreak.map(String.init) ?? "" }
    .onChange(of: tiebreakText) { _, t in
      let digits = t.filter(\.isNumber)
      if digits != t { tiebreakText = digits }
      vm.tiebreak = Int(digits.prefix(3))
      vm.savedNote = nil
    }
  }

  private var missingLine: String {
    var parts: [String] = []
    let left = BracketLogic.slotCount - vm.pickCount
    if left > 0 { parts.append("\(left) pick\(left == 1 ? "" : "s") left") }
    if vm.tiebreak == nil { parts.append("no tiebreaker yet") }
    return "You can save now and finish later: " + parts.joined(separator: ", ") + "."
  }

  @ViewBuilder private var championCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("YOUR NATIONAL CHAMPION")
        .font(BoldTheme.TypeRole.label(12)).tracking(1)
        .foregroundColor(BK.onInkDim)
      if let def = BracketLogic.def("F"), let champ = vm.picks["F"], let seed = vm.teams[champ] {
        let (a, b) = BracketLogic.slotTeams(def, seeds: vm.seeds, picks: vm.picks)
        let other = champ == a ? b : a
        HStack(spacing: 12) {
          TeamLogo(url: seed.logo_url, size: 48)
          Text("No. \(seed.seed) \(seed.short)")
            .font(BoldTheme.Fonts.display(40))
            .foregroundColor(BoldTheme.Colors.gold)
            .fixedSize(horizontal: false, vertical: true)
        }
        Text(["over \(other.map(vm.seedLabel) ?? "TBD")",
              BracketLogic.titleGameLine(season: vm.contest.season, kickoff: vm.result("F")?.start_time)]
          .compactMap { $0 }.joined(separator: " · "))
          .font(BoldTheme.Fonts.body(15))
          .foregroundColor(BK.onInk)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        Text("No champion picked yet. Pick the title game on the Title round.")
          .font(BoldTheme.Fonts.body(15)).foregroundColor(BK.onInk)
          .fixedSize(horizontal: false, vertical: true)
      }
      Divider().overlay(BK.onInkDim.opacity(0.4))
      Text("Tiebreaker: total points in the title game")
        .font(BoldTheme.Fonts.body(14, weight: .semibold))
        .foregroundColor(BK.onInk)
        .fixedSize(horizontal: false, vertical: true)
      TextField("", text: $tiebreakText, prompt: Text("e.g. 52").foregroundColor(BoldTheme.Colors.textFaint))
        .keyboardType(.numberPad)
        .focused($tiebreakFocused)
        .font(BoldTheme.Fonts.mono(20, weight: .semibold))
        .foregroundColor(BoldTheme.Colors.text)
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BoldTheme.Colors.card))
        .accessibilityLabel("Tiebreaker, total points in the title game")
        .accessibilityIdentifier("bracket-tiebreak")
    }
    .padding(BoldTheme.Space.cardPad)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(BK.inkBG())
    // .contain first: an identifier on a plain stack overrides its children's (the tiebreak field's).
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("bracket-champion-card")
  }

  private func half(_ title: String, _ slots: [String]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(BoldTheme.TypeRole.label(12)).tracking(1).foregroundColor(BoldTheme.Colors.textDim)
        .accessibilityAddTraits(.isHeader)
      ForEach(slots, id: \.self) { s in
        if let d = BracketLogic.def(s) {
          let line = vm.overLine(d, picks: vm.picks)
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(d.round.tag)
              .font(BoldTheme.Fonts.mono(12, weight: .semibold))
              .foregroundColor(BoldTheme.Colors.textDim)
              .frame(minWidth: 26, alignment: .leading)
            Text(line ?? "Not picked yet")
              .font(BoldTheme.Fonts.body(15, weight: d.round == .sf ? .bold : .regular))
              .foregroundColor(line == nil ? BoldTheme.Colors.textDim : BoldTheme.Colors.text)
              .fixedSize(horizontal: false, vertical: true)
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
    .padding(BoldTheme.Space.cardPad)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(BK.cardBG())
  }

  private var saveButton: some View {
    Button {
      tiebreakFocused = false
      Task { await vm.save() }
    } label: {
      HStack {
        if vm.saving { ProgressView().tint(BoldTheme.Colors.text) }
        Text(vm.saving ? "Saving…" : "Save bracket")
      }
      .font(BoldTheme.Fonts.body(17, weight: .bold))
      .foregroundColor(BoldTheme.Colors.text)
      .frame(maxWidth: .infinity, minHeight: 52)
      .background(Capsule().fill(BoldTheme.Colors.gold))
    }
    .buttonStyle(.plain)
    .disabled(vm.saving || vm.pickCount == 0 && vm.tiebreak == nil)
    .accessibilityIdentifier("bracket-save")
  }
}

// MARK: - 3. After the lock

private enum LockedTab: String, CaseIterable, Identifiable {
  case mine = "My bracket", board = "Leaderboard"
  var id: String { rawValue }
}

private struct BracketLockedView: View {
  @ObservedObject var vm: BracketViewModel
  @State private var tab: LockedTab = .mine

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: BoldTheme.Space.s3) {
        stats
        tabs
        switch tab {
        case .mine: mine
        case .board:
          if !vm.groups.isEmpty { BracketGroupPicker(vm: vm) }
          BracketBoardList(vm: vm, limit: nil)
        }
      }
      .padding(.horizontal, BoldTheme.Space.margin)
      .padding(.vertical, BoldTheme.Space.s3)
    }
  }

  private var stats: some View {
    let row = vm.myRow
    return HStack(alignment: .top, spacing: 8) {
      stat("POINTS", "\(vm.saved?.points ?? row?.points ?? 0)")
      stat("STILL POSSIBLE", row.map { "\($0.max_possible)" } ?? "–")
      stat("RANK", row.map { "\($0.rank) of \(vm.board.count)" } ?? "–")
    }
    .padding(BoldTheme.Space.cardPad)
    .frame(maxWidth: .infinity)
    .background(BK.inkBG())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("bracket-stats")
  }

  private func stat(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(BoldTheme.TypeRole.label(11)).tracking(0.8).foregroundColor(BK.onInkDim)
        .lineLimit(2).minimumScaleFactor(0.8)
      Text(value).font(BoldTheme.Fonts.display(30)).foregroundColor(BoldTheme.Colors.gold)
        .lineLimit(1).minimumScaleFactor(0.6)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var tabs: some View {
    HStack(spacing: 4) {
      ForEach(LockedTab.allCases) { t in
        Button { tab = t } label: {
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
        .accessibilityIdentifier("bracket-tab-\(t.rawValue)")
      }
    }
    .padding(4)
    .background(Capsule().fill(BoldTheme.Colors.track))
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }

  @ViewBuilder private var mine: some View {
    if let entry = vm.saved, !entry.picks.isEmpty {
      if let f = entry.picks.first(where: { $0.slot == "F" }), let status = BracketLogic.championStatus(entry) {
        HStack(spacing: 12) {
          TeamLogo(url: vm.teams[f.team_id]?.logo_url, size: 36)
          VStack(alignment: .leading, spacing: 2) {
            Text("YOUR CHAMPION").font(BoldTheme.TypeRole.label(11)).tracking(0.8).foregroundColor(BoldTheme.Colors.textDim)
            Text("\(vm.seedLabel(f.team_id)) \(status)")
              .font(BoldTheme.Fonts.body(16, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .padding(BoldTheme.Space.cardPad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BK.cardBG())
        .overlay(alignment: .leading) {
          UnevenRoundedRectangle(topLeadingRadius: BoldTheme.Radius.card, bottomLeadingRadius: BoldTheme.Radius.card, style: .continuous)
            .fill(BoldTheme.Colors.gold).frame(width: 5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bracket-still-alive")
      }
      BracketResults(vm: vm, entry: entry)
    } else {
      Text("You didn't fill out a bracket this time. You can still follow the leaderboard.")
        .font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
        .fixedSize(horizontal: false, vertical: true)
    }
    if !vm.board.isEmpty {
      HStack {
        Text("LEADERBOARD").font(BoldTheme.TypeRole.label(12)).tracking(1).foregroundColor(BoldTheme.Colors.textDim)
        Spacer()
        Button("See all") { tab = .board }
          .font(BoldTheme.Fonts.body(15, weight: .semibold)).foregroundColor(BoldTheme.Colors.green)
          .frame(minHeight: 44)
      }
      .padding(.top, 4)
      BracketBoardList(vm: vm, limit: 5)
    }
  }
}

/// Picks by round with results: green check +points, red X 0, or pending.
private struct BracketResults: View {
  @ObservedObject var vm: BracketViewModel
  let entry: BracketEntry

  var body: some View {
    let bySlot = Dictionary(entry.picks.map { ($0.slot, $0) }, uniquingKeysWith: { a, _ in a })
    ForEach(BracketRound.allCases) { r in
      let defs = BracketLogic.displaySlots(r).filter { bySlot[$0.slot] != nil }
      if !defs.isEmpty {
        VStack(alignment: .leading, spacing: 0) {
          Text("\(r.title.uppercased()) · \(vm.config.points(r)) \(vm.config.points(r) == 1 ? "PT" : "PTS")")
            .font(BoldTheme.TypeRole.label(12)).tracking(1).foregroundColor(BoldTheme.Colors.textDim)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
          ForEach(defs) { d in
            if let p = bySlot[d.slot] { resultRow(d, p) }
          }
        }
        .padding(BoldTheme.Space.cardPad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BK.cardBG())
      }
    }
  }

  private func resultRow(_ d: BracketSlotDef, _ p: BracketEntry.Pick) -> some View {
    let res = BracketLogic.result(p)
    let (icon, color, pts, word): (String, Color, String, String) = {
      switch res {
      case .correct(let n): return ("checkmark.circle.fill", BoldTheme.Colors.green, "+\(n)", "correct, \(n) points")
      case .wrong: return ("xmark.circle.fill", BK.red, "0", "wrong, no points")
      case .eliminated: return ("xmark.circle", BK.red, "0", "team already out, no points")
      case .pending: return ("clock", BoldTheme.Colors.textDim, "–", "pending")
      }
    }()
    let score = vm.finalScore(d.slot)
    return HStack(alignment: .top, spacing: 10) {
      Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundColor(color)
        .frame(width: 22)
      VStack(alignment: .leading, spacing: 2) {
        Text(vm.seedLabel(p.team_id))
          .font(BoldTheme.Fonts.body(15, weight: .semibold)).foregroundColor(BoldTheme.Colors.text)
        if let score {
          Text("Final: \(score)").font(BoldTheme.Fonts.body(13)).foregroundColor(BoldTheme.Colors.textDim)
        }
      }
      Spacer(minLength: 6)
      Text(pts).font(BoldTheme.Fonts.mono(14, weight: .semibold)).foregroundColor(color)
    }
    .padding(.vertical, 8)
    .frame(minHeight: 44)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(d.round.title), \(vm.seedLabel(p.team_id)), \(word)\(score.map { ", final \($0)" } ?? "")")
    .accessibilityIdentifier("bracket-result-\(d.slot)")
  }
}

// MARK: - Leaderboard

private struct BracketGroupPicker: View {
  @ObservedObject var vm: BracketViewModel
  var body: some View {
    HStack(spacing: 8) {
      Text("Standings for").font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
      Menu {
        Button("Everyone") { vm.groupId = nil }
        ForEach(vm.groups) { g in Button(g.name) { vm.groupId = g.group_id } }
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
      .accessibilityLabel("Standings for \(vm.activeGroup?.name ?? "Everyone")")
      .accessibilityHint("Choose everyone or one of your groups")
    }
  }
}

/// Before the lock: the board from the nav bar, with a note that brackets stay hidden.
private struct BracketBoardScreen: View {
  @ObservedObject var vm: BracketViewModel
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: BoldTheme.Space.s3) {
        Text("Other brackets show up once the playoff kicks off. Points start with the first round.")
          .font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
        if !vm.groups.isEmpty { BracketGroupPicker(vm: vm) }
        BracketBoardList(vm: vm, limit: nil)
      }
      .padding(.horizontal, BoldTheme.Space.margin)
      .padding(.vertical, BoldTheme.Space.s3)
    }
    .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
    .navigationTitle("Leaderboard")
    .navigationBarTitleDisplayMode(.inline)
    .task { await vm.loadBoard() }
    .refreshable { await vm.loadBoard() }
  }
}

private struct BracketBoardList: View {
  @ObservedObject var vm: BracketViewModel
  let limit: Int?

  var body: some View {
    if !vm.boardLoaded {
      ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity).padding(.top, 24)
        .task { await vm.loadBoard() }
    } else if vm.boardFailed {
      note("Couldn't load the leaderboard. Pull to try again.")
    } else if vm.board.isEmpty {
      note(vm.activeGroup.map { "No one in \($0.name) has a bracket yet." } ?? "No brackets yet. Be the first.")
    } else {
      let rows = limit.map { Array(vm.board.prefix($0)) } ?? vm.board
      // Keep me visible in a short list even when I'm not near the top.
      let extra = limit != nil && vm.myRow != nil && !rows.contains { $0.user_id == vm.me } ? vm.myRow : nil
      VStack(spacing: 0) {
        ForEach(rows) { r in
          if r.id != rows.first?.id { Divider().overlay(BoldTheme.Colors.border) }
          boardRow(r)
        }
        if let extra {
          Divider().overlay(BoldTheme.Colors.border)
          boardRow(extra)
        }
      }
      .background(BK.cardBG())
      .clipShape(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous))
      .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
  }

  private func note(_ s: String) -> some View {
    Text(s).font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
      .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private func boardRow(_ r: BracketBoardRow) -> some View {
    let isMe = r.user_id == vm.me
    let content = HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text("\(r.rank)")
        .font(BoldTheme.Fonts.display(20))
        .foregroundColor(r.rank == 1 ? BoldTheme.Colors.goldDeep : BoldTheme.Colors.textDim)
        .frame(width: 34, alignment: .leading)
      VStack(alignment: .leading, spacing: 2) {
        Text(isMe ? "You" : r.display_name)
          .font(BoldTheme.Fonts.body(15, weight: .semibold))
          .foregroundColor(BoldTheme.Colors.text)
          .fixedSize(horizontal: false, vertical: true)
        Text(detail(r))
          .font(BoldTheme.Fonts.body(12)).foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 4)
      Text("\(r.points)")
        .font(BoldTheme.Fonts.mono(15, weight: .semibold)).foregroundColor(BoldTheme.Colors.text)
        .lineLimit(1).fixedSize()
    }
    .padding(.horizontal, 14).padding(.vertical, 12)
    .frame(minHeight: 44)
    .background(isMe ? BoldTheme.Colors.gold.opacity(0.28) : .clear)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Rank \(r.rank), \(isMe ? "you" : r.display_name), \(r.points) points, \(detail(r))")
    .accessibilityIdentifier(isMe ? "bracket-board-me" : "bracket-board-row")

    if vm.locked {
      NavigationLink { BracketEntryView(vm: vm, userId: r.user_id, name: isMe ? "Your bracket" : r.display_name) } label: { content }
        .buttonStyle(.plain)
        .accessibilityHint("Shows this bracket")
    } else {
      content
    }
  }

  private func detail(_ r: BracketBoardRow) -> String {
    var parts = ["\(r.correct) correct"]
    if vm.locked { parts.append("\(r.max_possible) possible") }
    if let c = r.champion_team_id, vm.locked { parts.append("champ \(vm.name(c))") }
    if r.picks_made < BracketLogic.slotCount { parts.append("\(r.picks_made)/\(BracketLogic.slotCount) picked") }
    return parts.joined(separator: " · ")
  }
}

/// Someone's bracket, read-only.
private struct BracketEntryView: View {
  @ObservedObject var vm: BracketViewModel
  let userId: UUID
  let name: String
  @State private var entry: BracketEntry?
  @State private var loaded = false
  @State private var error: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: BoldTheme.Space.s3) {
        if !loaded {
          ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity).padding(.top, 24)
        } else if let error {
          Text(error).font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
        } else if let entry {
          HStack {
            Text("\(entry.points) points").font(BoldTheme.Fonts.display(30)).foregroundColor(BoldTheme.Colors.text)
            Spacer()
            if let t = entry.tiebreak_points {
              Text("Tiebreaker: \(t)").font(BoldTheme.Fonts.body(14)).foregroundColor(BoldTheme.Colors.textDim)
            }
          }
          BracketResults(vm: vm, entry: entry)
        } else {
          Text("No bracket.").font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
        }
      }
      .padding(.horizontal, BoldTheme.Space.margin)
      .padding(.vertical, BoldTheme.Space.s3)
    }
    .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
    .navigationTitle(name)
    .navigationBarTitleDisplayMode(.inline)
    .task {
      do { entry = try await vm.entry(for: userId) } catch { self.error = BracketLogic.errorMessage(error) }
      loaded = true
    }
  }
}
