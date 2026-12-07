import SwiftUI
import Supabase

/// Postseason hub: open contests first, then this postseason's closed ones.
/// Pushed from Home (no NavigationStack of its own).
struct ContestsHubView: View {
  @Environment(\.supabaseClient) private var client
  @State private var contests: [Contest] = []
  @State private var loaded = false
  @State private var failed = false

  var body: some View {
    let hub = ContestLogic.hub(contests)
    ScrollView {
      VStack(alignment: .leading, spacing: BoldTheme.Space.s3) {
        Text("Same game as the season: pick underdogs, and they have to win outright. You get points equal to the spread when you picked. Each contest has its own leaderboard and doesn't change your season standings.")
          .font(BoldTheme.Fonts.body(14))
          .foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
          // Same cap as the contest screen's intro (AX5 on an SE filled the screen).
          .dynamicTypeSize(...DynamicTypeSize.accessibility1)
          .padding(.bottom, BoldTheme.Space.s2)

        if !loaded {
          ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity).padding(.top, 40)
        } else if failed && contests.isEmpty {
          note("Couldn't load contests. Pull to try again.")
        } else if hub.open.isEmpty && hub.recentlyClosed.isEmpty {
          note("No postseason contests are open yet. Check back soon.")
        } else {
          if !hub.open.isEmpty {
            sectionLabel("Open")
            ForEach(hub.open) { c in row(c) }
          }
          if !hub.recentlyClosed.isEmpty {
            sectionLabel("Finished")
              .padding(.top, hub.open.isEmpty ? 0 : BoldTheme.Space.s3)
            ForEach(hub.recentlyClosed) { c in row(c) }
          }
        }

        // 1.3.10: finished regular seasons (read-only archive).
        sectionLabel("Past seasons")
          .padding(.top, BoldTheme.Space.s3)
        PastSeasonsList(sport: "cfb")
      }
      .padding(.horizontal, BoldTheme.Space.margin)
      .padding(.vertical, BoldTheme.Space.s3)
    }
    .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
    .navigationTitle("Postseason")
    .navigationBarTitleDisplayMode(.large)
    .task { await load() }
    .refreshable { await load() }
  }

  private func load() async {
    guard let client else { return }
    do {
      contests = try await ContestsService(client: client).contests()
      failed = false
    } catch {
      failed = true
    }
    loaded = true
  }

  private func row(_ c: Contest) -> some View {
    NavigationLink {
      ContestDestination(contest: c)
    } label: {
      ContestSummaryRow(contest: c)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("contest-\(c.id)")
  }

  private func sectionLabel(_ s: String) -> some View {
    Text(s.uppercased())
      .font(BoldTheme.TypeRole.label(12))
      .tracking(1)
      .foregroundColor(BoldTheme.Colors.textDim)
      .accessibilityAddTraits(.isHeader)
  }

  private func note(_ s: String) -> some View {
    Text(s).font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
  }
}

/// One contest as a card: name, Open/Final, dates · games · picks.
struct ContestSummaryRow: View {
  let contest: Contest
  /// Home's progress line ("11/11 picked · Locks Fri Dec 18"); the hub uses its own.
  var detailOverride: String? = nil
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    HStack(alignment: .center, spacing: BoldTheme.Space.s3) {
      VStack(alignment: .leading, spacing: 4) {
        Text(contest.name)
          .font(BoldTheme.Fonts.body(17, weight: .bold))
          .foregroundColor(BoldTheme.Colors.text)
          .fixedSize(horizontal: false, vertical: true)
        Text(detail)
          .font(BoldTheme.Fonts.body(13))
          .foregroundColor(BoldTheme.Colors.textDim)
          .fixedSize(horizontal: false, vertical: true)
        // At accessibility sizes the pill goes under the text, or the
        // name breaks mid-word beside it.
        if typeSize.isAccessibilitySize {
          SupPill(text: pillText, kind: acceptingPicks ? .action : .gray).padding(.top, 4)
        }
      }
      Spacer(minLength: 8)
      if !typeSize.isAccessibilitySize {
        SupPill(text: pillText, kind: acceptingPicks ? .action : .gray)
      }
      Image(systemName: "chevron.right")
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(BoldTheme.Colors.textFaint)
        .accessibilityHidden(true)
    }
    .padding(BoldTheme.Space.cardPad)
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.card))
    .overlay(alignment: .leading) {
      if acceptingPicks {
        UnevenRoundedRectangle(topLeadingRadius: BoldTheme.Radius.card, bottomLeadingRadius: BoldTheme.Radius.card, style: .continuous)
          .fill(BoldTheme.Colors.gold).frame(width: 5)
      }
    }
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(contest.name), \(pillText.lowercased()), \(detail)")
    .accessibilityHint("Opens the contest")
  }

  /// A bracket stays "open" on the server after it locks (results still come in).
  private var bracketLocked: Bool { contest.isBracket && (contest.bracketLockAt.map { $0 <= Date() } ?? false) }
  private var acceptingPicks: Bool { contest.isOpen && !bracketLocked }
  private var pillText: String { acceptingPicks ? "Open" : contest.isOpen ? "Locked" : "Final" }

  private var detail: String {
    if let detailOverride { return detailOverride }
    if contest.isBracket {
      // "Locks Fri Dec 18 · 11 picks", "Locked · 11 picks" after the first kickoff.
      let lock = contest.bracketLockAt.map { $0 > Date() ? BracketLogic.lockShort($0) : "Locked" } ?? "Lock time coming soon"
      return contest.isOpen ? "\(lock) · 11 picks" : "11 picks · 1, 2, 4, 8 points"
    }
    let n = contest.game_count
    let picks = contest.default_picks_per_user == 1 ? "1 pick" : "\(contest.default_picks_per_user) picks"
    return "\(ContestLogic.dateRange(contest.first_kickoff, contest.last_kickoff)) · \(n) \(n == 1 ? "game" : "games") · \(picks)"
  }
}

/// Where a contest card goes: the bracket screen or the 1-to-N picks screen.
struct ContestDestination: View {
  let contest: Contest
  var body: some View {
    if contest.isBracket {
      BracketScreen(contest: contest)
    } else {
      ContestDetailView(contest: contest)
    }
  }
}
