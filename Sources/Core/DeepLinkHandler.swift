import Foundation
import Supabase
import UIKit

// Single entry point for every incoming URL: the sup://underdog custom
// scheme (magic-link/OAuth callback) and https universal links (group
// invites). Since Oct 19 2026 the apex stupidunderdogpick.com is canonical
// and www/sup.football 308 to it; Apple won't follow a redirect when it
// fetches apple-app-site-association, so the apex is the registered domain
// that actually works. www stays in the entitlements for old links (harmless
// -- iOS just can't verify it while it redirects). Routing below is by path
// only, so links on either host behave the same.
// Both StupidUnderdogApp.onOpenURL and any future universal-link entry
// point should delegate here rather than re-implementing routing inline.
@MainActor
struct DeepLinkHandler {
  let client: SupabaseClient
  let appState: AppState

  func handle(url: URL) async {
    #if DEBUG
    print("[DeepLink] received URL:", url.absoluteString)
    #endif

    if let token = Self.groupJoinToken(from: url) {
      appState.pendingGroupJoinToken = token
      return
    }

    if let contestId = Self.contestId(from: url) {
      appState.requestedContestWebURL = Self.isWeb(url) ? Self.safariURL(url) : nil
      appState.requestedContestId = contestId
      appState.requestedTab = 0
      return
    }

    // A website link the app doesn't handle: open it in Safari.
    if Self.isWeb(url) {
      if let safari = Self.safariURL(url) { await UIApplication.shared.open(safari) }
      return
    }

    // Otherwise, assume it's an auth callback (magic link / OAuth), the
    // only other kind of URL this app currently registers for.
    do {
      try await client.auth.session(from: url)
      let session = try? await client.auth.session
      // Magic links land here; their identity is "email", same as the web.
      if let user = session?.user { LastLoginStore.remember(user: user) }
      appState.session = session
      #if DEBUG
      print("[DeepLink] session restored via URL:", url.absoluteString)
      #endif
    } catch {
      #if DEBUG
      print("[DeepLink][ERR]", error.localizedDescription)
      #endif
    }
  }

  /// Matches "/groups/join/{token}" on either a universal-link https URL
  /// or a sup://underdog/groups/join/{token} custom-scheme fallback.
  /// Static (doesn't touch self) so RootView's pasteboard-handoff check can
  /// reuse the exact same parsing instead of duplicating it.
  static func groupJoinToken(from url: URL) -> String? {
    let parts = url.pathComponents.filter { $0 != "/" }
    guard let joinIndex = parts.firstIndex(of: "join"),
          parts[safe: joinIndex - 1] == "groups",
          let token = parts[safe: joinIndex + 1],
          !token.isEmpty
    else { return nil }
    return token
  }
}

extension DeepLinkHandler {
  /// A contest link: sup://contests/{id}, sup://underdog/contests/{id}, or
  /// https://stupidunderdogpick.com/contests/{id} (the last one only reaches
  /// the app once the site's apple-app-site-association lists /contests/*).
  /// Ids are slugs like "cfb-2026-cfp-bracket".
  static func isWeb(_ url: URL) -> Bool { url.scheme == "https" || url.scheme == "http" }

  /// The same website link with web=1 added. The site's
  /// apple-app-site-association excludes ?web=1, so iOS opens this in Safari
  /// instead of handing it back to the app.
  static func safariURL(_ url: URL) -> URL? {
    guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
    var items = (c.queryItems ?? []).filter { $0.name != "web" }
    items.append(URLQueryItem(name: "web", value: "1"))
    c.queryItems = items
    return c.url
  }

  static func contestId(from url: URL) -> String? {
    var parts = url.pathComponents.filter { $0 != "/" }
    // In sup://contests/x, "contests" is the host, not a path component.
    if url.scheme != "http" && url.scheme != "https", let host = url.host { parts.insert(host, at: 0) }
    guard let i = parts.firstIndex(of: "contests"), let id = parts[safe: i + 1],
          id.range(of: #"^[a-z0-9][a-z0-9-]{0,63}$"#, options: .regularExpression) != nil
    else { return nil }
    return id
  }
}

private extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
