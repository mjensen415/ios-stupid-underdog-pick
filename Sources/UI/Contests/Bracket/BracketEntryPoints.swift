import SwiftUI
import Supabase

/// Home's dark card while a contest still needs your picks: "Fill out your
/// CFP bracket" or "Make your 10 bowl picks" (HomePostseason decides).
struct PostseasonFillCard: View {
  let title: String
  let detail: String
  /// Some picks made: the button reads "Finish" instead of "Start".
  let started: Bool
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    // At accessibility sizes the button goes under the text, or long words
    // ("bracket") get clipped beside it.
    let layout = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: BoldTheme.Space.s3))
      : AnyLayout(HStackLayout(spacing: BoldTheme.Space.s3))
    layout {
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(BoldTheme.Fonts.body(17, weight: .bold))
          .foregroundColor(Color(hex: 0xF2EFE3))
          .fixedSize(horizontal: false, vertical: true)
        if !detail.isEmpty {
          Text(detail)
            .font(BoldTheme.Fonts.body(13))
            .foregroundColor(Color(hex: 0xF2EFE3).opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
      Text(started ? "Finish" : "Start")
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
    .accessibilityLabel(detail.isEmpty ? title : "\(title). \(detail)")
    .accessibilityHint("Opens the contest")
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
