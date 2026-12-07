import Foundation
import SwiftUI
import Supabase

@MainActor
final class AppState: ObservableObject {
  @Published var client: SupabaseClient?
  @Published var session: Session?
  /// False until launch's saved-session restore has finished. RootView
  /// waits on it so returning users don't see the sign-in screen flash
  /// before their session loads.
  @Published var authChecked = false
  @Published var startupError: Error?
  /// Set by DeepLinkHandler when a /groups/join/:token link (universal or
  /// custom-scheme) is opened. Consumed by RootView's full-screen cover,
  /// which works regardless of whether the user is signed in yet.
  @Published var pendingGroupJoinToken: String?
  /// Set by DeepLinkHandler for sup://contests/{id} (or /contests/{id} on the
  /// site). HomeView switches to Home, pushes the contest, then clears it.
  @Published var requestedContestId: String?
  /// For an https contest link: where to send it in Safari if the app can't
  /// open that contest (see DeepLinkHandler.safariURL).
  @Published var requestedContestWebURL: URL?
  /// Set by HomeView's card CTAs to request MainTabView switch to a given
  /// tab index (e.g. "Make Your Pick" -> Games tab). MainTabView consumes
  /// and resets it -- same request/consume pattern as pendingGroupJoinToken.
  @Published var requestedTab: Int?
  /// Set alongside requestedTab when Home's CTA is tapped, so the Games tab
  /// lands on whichever sport was selected on Home instead of always
  /// resetting to CFB. GamesView consumes and resets it, same pattern.
  @Published var requestedSport: String?

  /// Which contest the user last chose via the "Switch Game" sheet (or a
  /// Home/Games entry point that implies one) -- CFB Underdog, Pro Ball
  /// Underdog, and Pickems are separate contests with separate groups, so
  /// Groups needs to know which one is "current" to show the right list,
  /// and to keep showing it if the user leaves and comes back. Persisted
  /// (not just a one-shot request/consume flag like requestedTab) since
  /// Groups can be visited long after the switch happened.
  @Published var currentGame: CurrentGame = .cfb

  /// CFB's regular-season-over flag (M11). On: no CFB weeks on the main
  /// screens; Games and My Pick show the postseason instead (1.3.9).
  /// Nil until loaded (Home's load or the Games tab sets it).
  @Published var cfbRegularSeasonOver: Bool?

  func loadCfbSeasonFlag() async {
    guard let client else { return }
    if let ctx = try? await ContextService(client: client).getCurrentContext(sport: "cfb") {
      cfbRegularSeasonOver = ctx.regularSeasonOver
    } else if cfbRegularSeasonOver == nil {
      // Unknown: fall back to the weekly screens rather than spin forever.
      cfbRegularSeasonOver = false
    }
  }

  /// Set once per session by RootView's launch check (app_version_config)
  /// when the App Store has a newer build than this one. Nil means either
  /// no check has completed yet or the app is current -- UpdateBanner
  /// treats both the same (don't show).
  @Published var updateAvailable: AppVersionConfig?
  /// Set when this build is below app_version_config.min_supported_version
  /// -- RootView covers the app with a non-dismissible "Update required".
  @Published var updateRequired: AppVersionConfig?

  /// Route to whichever Underdog Pick sport, updating currentGame so Groups
  /// reflects it. Single place every CFB/Pro Ball entry point should funnel
  /// through instead of setting requestedSport/requestedTab directly.
  func goToUnderdog(sport: String, tab: Int = 1) {
    hpSport = nil
    currentGame = sport == "nfl" ? .nfl : .cfb
    requestedSport = sport
    requestedTab = tab
  }

  /// Route to Pickems, updating currentGame so Groups reflects it, and
  /// requesting the Games tab -- MainTabView's Games slot now renders
  /// PickemsView whenever currentGame is .pickems, the same way it renders
  /// GamesView for .cfb/.nfl, so this is the single place every Pickems
  /// entry point should funnel through instead of juggling a separate
  /// push flag. Harmless no-op if already on the Games tab.
  func goToPickems() {
    currentGame = .pickems
    requestedTab = 1
  }

  /// Hoops / Pucks (pro basketball / pro hockey) groups. Separate products
  /// with their own groups, so they don't change `currentGame` (CFB / Pro
  /// Ball / Pickems) -- like the web, where picking one navigates to its own
  /// page. Non-nil means the Games tab shows that sport's page.
  @Published var hpSport: HpSport?

  /// A specific game to scroll to on Games (live ticker tap). GamesView
  /// switches to its week if needed, scrolls, then clears it.
  struct GameRequest: Equatable { let id: UUID; let sport: String; let week: Int? }
  @Published var requestedGame: GameRequest?

  func goToHoopsPucks(_ sport: HpSport) {
    hpSport = sport
    requestedTab = 1
  }
}

enum CurrentGame: String {
  case cfb
  case nfl
  case pickems
}

private struct SupabaseClientKey: EnvironmentKey {
  static var defaultValue: SupabaseClient? = nil
}
extension EnvironmentValues {
  var supabaseClient: SupabaseClient? {
    get { self[SupabaseClientKey.self] }
    set { self[SupabaseClientKey.self] = newValue }
  }
}

