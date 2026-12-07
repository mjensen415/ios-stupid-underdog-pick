# Proposal: signed-in web fallback for contest kinds the app can't show

Status: **proposal only. Nothing is built.** Two rules apply:

- Nothing that sends users to the web ships without Matt's sign-off on that exact behavior (Dec 3 2026).
- The brief says to propose the token exchange before building it.

## When it would be used

Only for a contest whose `kind` the app doesn't render natively. As of 1.3.8 (24) the native kinds are `championship_week`, `bowl_season` and `bracket`, so **today no contest would use it**. It's insurance for a future kind that launches mid-season before the app catches up.

The flag defaults to off. With it off, unknown kinds stay hidden, which is the current behavior.

## Flow

1. The user taps an unsupported contest card in the hub.
2. The app calls a new edge function, `web-handoff-create`, using the user's normal JWT. Its body is `{ path: "/contests/<id>" }`.
   - It checks that the path matches `^/contests/[a-z0-9-]{1,64}$`. Anything else is refused.
   - It makes a random 32-byte code and stores only its SHA-256 hash in a new table `web_handoff_codes`, with `user_id`, `path`, `expires_at = now() + 60s` and `used_at`.
   - It returns the code.
3. The app opens an in-app browser (SFSafariViewController) at `https://stupidunderdogpick.com/auth/handoff#code=<code>`.
   - The code is in the URL fragment, so it's never sent to a server, never logged by Vercel and never sent as a Referer.
4. The web page `/auth/handoff` reads the fragment and immediately removes it with `history.replaceState`. It then calls a second edge function, `web-handoff-redeem`, with the code.
   - That function finds the hash and checks it is unused and not expired, then marks it used (single use).
   - It calls `auth.admin.generateLink({ type: "magiclink", email })` for that user. This sends no email.
   - It returns `{ token_hash, path }`.
5. The web page calls `supabase.auth.verifyOtp({ type: "magiclink", token_hash })`. That gives the web origin its own fresh session. The page then opens `path`.

## Why this shape

- **No long-lived tokens in any URL.**
  - The app's access and refresh tokens never leave the app.
  - The URL holds only a 60-second, single-use code, and only in the fragment.
  - The magic-link `token_hash` is single-use and travels in a response body, not a URL.
- **Uses Supabase's own sign-in path (`verifyOtp`)**, not a hand-rolled session. Refresh, expiry and sign-out on the web behave normally.
- **The path is allowlisted to `/contests/*`**, so a stolen code can't send someone anywhere else.

## What it would take

- One migration: the `web_handoff_codes` table. It has RLS on, no client grants, and a cleanup of expired rows.
- Two edge functions:
  - `web-handoff-create` (JWT required);
  - `web-handoff-redeem` (no JWT; rate-limited by IP and code).
- One web page, `/auth/handoff`.
- iOS:
  - a `webFallbackEnabled` flag, default off;
  - an "Open" row for unknown kinds, shown only when the flag is on;
  - an SFSafariViewController sheet.
- Tests:
  - code reuse, expiry and path allowlist (SQL and Deno);
  - the iOS flag defaulting off.

## Decisions for Matt

1. Do you want this at all? With the bracket native, nothing needs it today.
2. If yes: may the app show an "Open" button for unsupported contests while the flag is on? That's a web hand-off under the Dec 3 rule.
3. Should the flag be remote (a `feature_flags` row you can flip) or build-time only? Recommendation: remote, default off.
