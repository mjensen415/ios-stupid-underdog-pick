import SwiftUI
import Supabase

/// Home card while the bracket is open and mine isn't finished.
struct FillBracketCard: View {
  let contest: Contest
  let picked: Int

  var body: some View {
    HStack(spacing: BoldTheme.Space.s3) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Fill out your CFP bracket")
          .font(BoldTheme.Fonts.body(17, weight: .bold))
          .foregroundColor(Color(hex: 0xF2EFE3))
          .fixedSize(horizontal: false, vertical: true)
        Text(detail)
          .font(BoldTheme.Fonts.body(13))
          .foregroundColor(Color(hex: 0xF2EFE3).opacity(0.75))
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 8)
      Text(picked == 0 ? "Start" : "Finish")
        .font(BoldTheme.Fonts.body(15, weight: .bold))
        .foregroundColor(BoldTheme.Colors.text)
        .lineLimit(1).fixedSize()
        .padding(.horizontal, 16)
        .frame(minHeight: 40)
        .background(Capsule().fill(BoldTheme.Colors.gold))
    }
    .padding(BoldTheme.Space.cardPad)
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: BoldTheme.Radius.card, style: .continuous).fill(BoldTheme.Colors.text))
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Fill out your CFP bracket. \(detail)")
    .accessibilityHint("Opens the bracket")
  }

  private var detail: String {
    let lock = contest.bracketLockAt.map { BracketLogic.lockShort($0) }
    let progress = picked == 0 ? "11 picks" : "\(picked) of 11 picked"
    return [progress, lock].compactMap { $0 }.joined(separator: " · ")
  }
}

/// A contest opened by id (deep link). Looks it up in get_contests, so drafts
/// and unknown ids get a plain message instead of a broken screen.
struct ContestRouteView: View {
  let contestId: String
  /// Set for website links: opened in Safari if the app can't show the contest.
  var webURL: URL? = nil
  @Environment(\.supabaseClient) private var client
  @Environment(\.openURL) private var openURL
  @State private var contest: Contest?
  @State private var loaded = false

  var body: some View {
    Group {
      if let contest {
        ContestDestination(contest: contest)
      } else if !loaded {
        ProgressView().tint(BoldTheme.Colors.text).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        Text(webURL == nil ? "This contest isn't open right now." : "This contest isn't in the app. It's open in Safari.")
          .font(BoldTheme.Fonts.body(15)).foregroundColor(BoldTheme.Colors.textDim)
          .padding(BoldTheme.Space.margin)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .navigationTitle("Postseason")
      }
    }
    .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
    .task {
      guard contest == nil, let client else { loaded = true; return }
      let all = (try? await ContestsService(client: client).contests()) ?? []
      contest = all.first { $0.id == contestId && $0.isNative }
      loaded = true
      if contest == nil, let webURL { openURL(webURL) }
    }
  }
}
