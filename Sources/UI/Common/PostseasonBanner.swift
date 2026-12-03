import SwiftUI
import Supabase

// Postseason contests (Championship Week, Bowl Games) are web-only this
// season. While any contest is open, every iOS user sees a dismissible
// nudge to play on the web. Dismissal is remembered per contest
// (UserDefaults), so the banner stays gone until a NEW contest opens.
//
// Data: the public get_contests RPC (anon + authenticated), which only
// returns open/closed contests -- drafts are never visible.

private let dismissedContestsKey = "dismissedPostseasonContestIds"

struct PostseasonContestService {
  let client: SupabaseClient

  struct ContestRow: Decodable {
    let id: String
    let status: String
  }

  /// IDs of contests that are open right now. Empty on any failure: the
  /// banner is a nudge, never worth an error.
  func openContestIds() async -> [String] {
    struct NoParams: Encodable {}
    guard let res = try? await client.rpc("get_contests", params: NoParams()).execute(),
          let rows = try? JSONDecoder().decode([ContestRow].self, from: res.data) else { return [] }
    return rows.filter { $0.status == "open" }.map(\.id)
  }
}

enum PostseasonBannerStore {
  /// Injectable so tests use their own suite: tests that wrote to
  /// UserDefaults.standard left dismissals in the simulator app's prefs and
  /// hid the banner during manual testing (1.3.7).
  static var defaults: UserDefaults = .standard

  static var dismissedIds: Set<String> {
    Set(defaults.stringArray(forKey: dismissedContestsKey) ?? [])
  }

  /// Show when at least one open contest hasn't been dismissed yet.
  static func shouldShow(openIds: [String]) -> Bool {
    !Set(openIds).subtracting(dismissedIds).isEmpty
  }

  static func dismiss(openIds: [String]) {
    defaults.set(Array(dismissedIds.union(openIds)).sorted(), forKey: dismissedContestsKey)
  }
}

struct PostseasonBanner: View {
  let onOpen: () -> Void
  let onDismiss: () -> Void

  /// Apex only -- never app.* (logged-out bounce, see CLAUDE.md).
  static let webURL = URL(string: SiteLinks.baseString)!

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      Image(systemName: "trophy.fill")
        .font(.system(size: 18))
        .foregroundColor(BoldTheme.Colors.goldDeep)

      Button(action: onOpen) {
        HStack(spacing: 8) {
          Text("Postseason contests are live. Make your picks on the web.")
            .font(BoldTheme.Fonts.body(13, weight: .semibold))
            .foregroundColor(BoldTheme.Colors.text)
            .multilineTextAlignment(.leading)
            // No line limit: at large Dynamic Type sizes the banner grows
            // and RootView's safe-area inset pushes the screen down with it.
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 4)
          Image(systemName: "arrow.up.right")
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(BoldTheme.Colors.green)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint("Opens stupidunderdogpick.com in Safari")

      Button(action: onDismiss) {
        Image(systemName: "xmark")
          .font(.system(size: 11, weight: .bold))
          .foregroundColor(BoldTheme.Colors.textFaint)
          .frame(width: 44, height: 44)  // 44pt tap target
          .contentShape(Rectangle())
      }
      .accessibilityLabel("Dismiss")
    }
    .padding(.leading, 14).padding(.trailing, 2).padding(.vertical, 2)
    // Solid backing, same as UpdateBanner.
    .background(BoldTheme.Colors.card)
    .background(BoldTheme.Colors.bgPage)
    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(BoldTheme.Colors.border, lineWidth: 1))
    .clipShape(RoundedRectangle(cornerRadius: 14))
    .padding(.horizontal, 14)
    // Scales with Dynamic Type, capped at AX2: at AX5 on an iPhone SE the
    // uncapped banner took ~40% of the screen above the page.
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
  }
}
