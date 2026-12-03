import SwiftUI

@main
struct StupidUnderdogApp: App {
  @StateObject private var appState = AppState()
  @StateObject private var featureFlags = FeatureFlagStore()
  @StateObject private var pro = ProStore()
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

  var body: some Scene {
    WindowGroup {
      Group {
        if let e = appState.startupError {
          VStack(spacing: 12) {
            Text("Couldn't start").font(BoldTheme.Fonts.body(24, weight: .bold)).foregroundColor(BoldTheme.Colors.text)
            Text(e.localizedDescription).multilineTextAlignment(.center).foregroundColor(BoldTheme.Colors.textDim)
            Text("Check SUPABASE_URL / SUPABASE_ANON_KEY in Info.plist.").font(BoldTheme.Fonts.code(11)).foregroundColor(BoldTheme.Colors.textDim)
          }
          .padding()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(BoldTheme.Colors.bgPage.ignoresSafeArea())
        } else if let client = appState.client {
          RootView()
            .environmentObject(appState)
            .environmentObject(featureFlags)
            .environmentObject(pro)
            .environment(\.supabaseClient, client)
        } else {
          ZStack {
            BoldTheme.Colors.bgPage.ignoresSafeArea()
            ProgressView("Starting…").tint(BoldTheme.Colors.text).foregroundColor(BoldTheme.Colors.textDim)
          }
        }
      }
      .task {
        // Create client and attempt session restore
        do {
#if DEBUG
          let env = ProcessInfo.processInfo.environment
          let supKeys = env.keys.filter { $0.uppercased().contains("SUPABASE") }.sorted()
          print("[Config][ENV] SUP keys visible at runtime:", supKeys)
          for k in supKeys {
            let val = env[k] ?? ""
            let redacted = val.count > 12 ? String(val.prefix(6)) + "…" + String(val.suffix(4)) : val
            print("[Config][ENV] \(k) = \(redacted)")
          }
#endif
          let c = try SupabaseClientProvider.makeClient()
          appState.client = c
          #if DEBUG
          if let urlStr = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String {
            let redacted = urlStr.replacingOccurrences(of: "https://", with: "https://…")
            print("[Config] SUPABASE_URL =", redacted)
          } else {
            print("[Config][WARN] SUPABASE_URL missing")
          }
          if let keyStr = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String {
            print("[Config] SUPABASE_ANON_KEY present =", !keyStr.isEmpty)
          } else {
            print("[Config][WARN] SUPABASE_ANON_KEY missing")
          }
          print("[Config] client OK")
          #endif
          #if DEBUG
          // UI tests only: sign a seeded test account into a LOCAL Supabase
          // (SUPABASE_URL env on localhost). Never runs against production.
          if let email = env["SUP_UITEST_EMAIL"], let password = env["SUP_UITEST_PASSWORD"],
             let host = URL(string: env["SUPABASE_URL"] ?? "")?.host, ["127.0.0.1", "localhost"].contains(host) {
            try? await c.auth.signOut()
            do { _ = try await c.auth.signIn(email: email, password: password) }
            catch { print("[UITest] local sign-in failed:", error) }
          }
          #endif
          // Try to fetch existing session
          do {
            let current = try await c.auth.session
            appState.session = current
            #if DEBUG
            print("[Auth] session restored =", current.user.id.uuidString)
            #endif
          } catch {
            #if DEBUG
            print("[Auth] no existing session:", error.localizedDescription)
            #endif
          }
          appState.authChecked = true
        } catch {
          appState.startupError = error
        }
      }
      .onOpenURL { url in
        Task { [weak appState] in
          guard let appState, let client = appState.client else {
            #if DEBUG
            print("[DeepLink][ERR] no client when handling URL")
            #endif
            return
          }
          await DeepLinkHandler(client: client, appState: appState).handle(url: url)
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: .apnsDeviceTokenReceived)) { note in
        guard let client = appState.client, appState.session != nil,
              let token = note.userInfo?["token"] as? String else { return }
        Task { try? await PushService(client: client).registerDeviceToken(token) }
      }
      // Frost's palette is fixed hardcoded hex values, not adaptive system
      // colors -- system Dark Mode still darkens materials like
      // .ultraThinMaterial (GlassCard) while text stays hardcoded for a
      // light background, producing near-invisible low-contrast text.
      // Force light appearance until Frost gets a real dark variant.
      .preferredColorScheme(.light)
    }
  }
}

