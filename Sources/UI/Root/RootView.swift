import SwiftUI
import UIKit

struct RootView: View {
  @EnvironmentObject var appState: AppState
  @EnvironmentObject var featureFlags: FeatureFlagStore
  @EnvironmentObject var pro: ProStore
  @Environment(\.scenePhase) private var scenePhase
  @State private var showOnboarding = false
  @State private var lastUpdateCheck: Date?
  /// Open postseason contests, for PostseasonBanner (web-only contests).
  @State private var openContestIds: [String] = []
  @State private var showPostseasonBanner = false
  @State private var lastContestCheck: Date?

  /// Any open postseason contest the user hasn't dismissed -> banner.
  /// Launch + foreground, at most every 15 minutes.
  private func checkPostseasonContests(force: Bool = false) async {
    guard let client = appState.client else { return }
    if !force, let last = lastContestCheck, Date().timeIntervalSince(last) < 15 * 60 { return }
    lastContestCheck = Date()
    let ids = await PostseasonContestService(client: client).openContestIds()
    openContestIds = ids
    withAnimation(.easeOut(duration: 0.2)) {
      showPostseasonBanner = PostseasonBannerStore.shouldShow(openIds: ids)
    }
  }

  /// App Store + app_version_config check. Runs on launch and again when
  /// the app returns to the foreground (people leave it open for days),
  /// at most every 6 hours.
  private func checkForUpdate(force: Bool = false) async {
    guard let client = appState.client else { return }
    if !force, let last = lastUpdateCheck, Date().timeIntervalSince(last) < 6 * 3600 { return }
    lastUpdateCheck = Date()
    switch await AppVersionService(client: client).checkForUpdate() {
    case .required(let config):
      appState.updateRequired = config
    case .available(let config):
      appState.updateRequired = nil
      if UpdateBanner.shouldShow(config) { appState.updateAvailable = config }
    case .current:
      appState.updateRequired = nil
      appState.updateAvailable = nil
    }
  }

  // Covers a gap the universal-link handling can't: someone taps an invite
  // link with the app not yet installed, goes to download it separately,
  // and creates a fresh account with no memory of the invite at all --
  // DeepLinkHandler never runs since no URL was ever handed to this app in
  // that flow, unlike the case in-app + already-installed already handles
  // via appState.pendingGroupJoinToken. If the invite web page copies its
  // own URL to the clipboard before sending someone to the App Store (or
  // the person just copied the link themselves to paste into the app),
  // this picks it up the one time it matters -- right as a brand-new
  // account reaches onboarding -- instead of checking on every cold
  // launch, which would otherwise show iOS's "Allow Paste" prompt for
  // completely unrelated clipboard contents on every single app open.
  private func checkPasteboardForPendingInvite() {
    // hasURLs doesn't trigger iOS's "Allow Paste" prompt; reading .string
    // does -- so only read when there's actually a URL to look at.
    guard appState.pendingGroupJoinToken == nil,
          UIPasteboard.general.hasURLs,
          let text = UIPasteboard.general.string,
          let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let token = DeepLinkHandler.groupJoinToken(from: url)
    else { return }
    appState.pendingGroupJoinToken = token
  }

  /// Update + postseason banners, stacked above the app (see body).
  @ViewBuilder private var topBanners: some View {
    let showUpdate = appState.updateAvailable != nil
    let showPostseason = showPostseasonBanner && appState.authChecked
    if showUpdate || showPostseason {
      VStack(spacing: 8) {
        if let config = appState.updateAvailable {
          UpdateBanner(config: config) { appState.updateAvailable = nil }
        }
        if showPostseason {
          PostseasonBanner(
            onOpen: { UIApplication.shared.open(PostseasonBanner.webURL) },
            onDismiss: {
              PostseasonBannerStore.dismiss(openIds: openContestIds)
              withAnimation(.easeOut(duration: 0.2)) { showPostseasonBanner = false }
            }
          )
        }
      }
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity)
      .background(BoldTheme.Colors.bgPage, ignoresSafeAreaEdges: .top)
      .transition(.move(edge: .top).combined(with: .opacity))
    }
  }

  var body: some View {
    // Banners sit IN the layout, stacked above the app, not over it: the
    // screen below starts under the banner's real height, so nothing (e.g.
    // Home's "Picks lock in" line) is covered at any text size. 1.3.7 (20)
    // floated them in an .overlay and covered Home. A .safeAreaInset isn't
    // enough: TabView doesn't pass a parent's inset down to its tabs, so
    // Home's scroll content still started under the banner.
    VStack(spacing: 0) {
      topBanners
      Group {
        if !appState.authChecked {
          // Same look as the app's "Starting…" screen -- holds until the saved
          // session restore finishes instead of flashing AuthView.
          ZStack {
            BoldTheme.Colors.bgPage.ignoresSafeArea()
            ProgressView().tint(BoldTheme.Colors.text)
          }
        } else if appState.session == nil {
          AuthView()
        } else {
          MainTabView()
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .fullScreenCover(isPresented: Binding(
      get: { appState.pendingGroupJoinToken != nil },
      set: { isPresented in if !isPresented { appState.pendingGroupJoinToken = nil } }
    )) {
      if let token = appState.pendingGroupJoinToken {
        GroupJoinByTokenView(token: token)
      }
    }
    .fullScreenCover(isPresented: $showOnboarding) {
      if let client = appState.client {
        OnboardingFlowView(client: client, isPresented: $showOnboarding)
      }
    }
    // Runs once per session appearing (login/logout, not every relaunch
    // with an existing session already restored -- .task(id:) only
    // re-fires when the id itself changes).
    .task(id: appState.session?.user.id) {
      guard let client = appState.client else { return }
      // Flags load for signed-out users too (anon can read them). Not forced:
      // flags aren't per-user, and this task re-runs as soon as the saved
      // session restores. The admin override is re-checked per user anyway.
      await featureFlags.refresh(client: client, userId: appState.session?.user.id)
      // Pro status + free opt-in eligibility (fail closed: not Pro).
      await pro.refresh(client: client, userId: appState.session?.user.id)
      guard appState.session != nil else { return }
      let profile = try? await ProfilesService(client: client).fetchMyProfile()
      let needsOnboarding = profile?.has_onboarded == false
      // Clipboard invite check only for a brand-new account (see
      // checkPasteboardForPendingInvite) -- running it on every launch made
      // iOS show "Allow Paste" to every returning user whenever their
      // clipboard held something.
      if needsOnboarding { checkPasteboardForPendingInvite() }
      // Don't show onboarding in the same tick as a pending invite join --
      // two simultaneous fullScreenCovers on one view isn't reliable in
      // SwiftUI. Let the invite cover show uncontested; the onChange below
      // picks up onboarding once it's dismissed.
      guard appState.pendingGroupJoinToken == nil else { return }
      showOnboarding = needsOnboarding
    }
    .onChange(of: appState.pendingGroupJoinToken) { _, newToken in
      guard newToken == nil, let client = appState.client, appState.session != nil else { return }
      Task {
        let profile = try? await ProfilesService(client: client).fetchMyProfile()
        showOnboarding = profile?.has_onboarded == false
      }
    }
    // Once per launch (not per session id -- this should run even before
    // sign-in, and doesn't need to repeat on logout/login). Soft nudge
    // only: never blocks anything, just offers app_version_config's
    // latest_version if it's ahead of this build and the user hasn't
    // already dismissed that specific version.
    .task { await checkForUpdate(force: true) }
    // client is nil until launch setup finishes; re-run when it appears.
    .task(id: appState.client == nil) { await checkPostseasonContests(force: true) }
    .onChange(of: scenePhase) { _, phase in
      guard phase == .active else { return }
      Task { await checkForUpdate() }
      Task { await checkPostseasonContests() }
      // Cached for 5 minutes, so this only refetches when actually stale.
      if let client = appState.client {
        Task {
          await featureFlags.refresh(client: client, userId: appState.session?.user.id)
          await pro.refresh(client: client, userId: appState.session?.user.id)
        }
      }
    }
    .overlay {
      if let config = appState.updateRequired {
        UpdateRequiredView(config: config) { await checkForUpdate(force: true) }
          .transition(.opacity)
      }
    }
  }
}

struct RootView_Previews: PreviewProvider {
  static var previews: some View {
    RootView().environmentObject(AppState()).environmentObject(FeatureFlagStore()).environmentObject(ProStore())
  }
}

