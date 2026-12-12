# ADR-005: Google Sign-In Mechanism & Session Handling

## Status
Accepted

## Context
PSEi Portfolio Advisor exposes a personal portfolio, trade/cashflow history, audit log, settings, and manual scan triggers on a public Cloud Run `*.run.app` HTTPS URL (`ADR-003`) rendered with FastAPI + Jinja2 + HTMX (`ADR-004`). Before exposing any portfolio data on Cloud Run, we need an authentication and session architecture that:
1. Locks all browser access strictly to **one allowlisted Google email address** (solo personal user).
2. Persists sessions cleanly across **scale-to-zero Cloud Run cold starts** and regular desktop + mobile browser use, with instant global revocation.
3. Cleanly separates human browser sessions from automated **Cloud Scheduler** daily scan triggers (6:00 PM PHT on PSE trading days) without static shared secrets or public bypasses.

Key 2026 GCP findings informing this choice:
- **Google Auth Platform Personal / Testing mode (`openid email profile`):** Basic identity scopes do not require Google app verification and are exempt from the 7-day Testing refresh-token limit; Personal mode on a new GCP project locks OAuth directly to the project creator's Google account without an "unverified app" warning.
- **Direct Cloud Run IAP (GA March 2026, \$0 base fee without a load balancer):** On personal projects without a GCP Organization, IAP still requires manually creating a custom External OAuth client, intercepts standard Cloud Scheduler OIDC tokens (requiring custom IAP programmatic-client auth), and manages its own session cookies instead of app-controlled Firestore sessions.
- **Firebase Auth:** Adds a second console, client-side JS auth SDK (with mobile Safari/ITP `signInWithRedirect` cookie caveats on `*.run.app`), and heavy `firebase-admin` dependency without solving anything plain Google OAuth2 doesn't handle more cleanly for 1 user.

## Constraining requirements
From `docs/brief.md` and proposed `ADR-003`–`ADR-004`:
- **Single-user Google Sign-In allowlist:** Solo personal user only; Google Sign-In (OAuth2 / Firebase Auth) strictly allowlisted to 1 verified Google email address, rejecting all other accounts and unauthenticated requests (`docs/brief.md` lines 6, 10, 26).
- **Scale-to-zero Cloud Run & FastAPI/HTMX fit:** Must survive scale-to-zero cold starts (no in-memory-only sessions), integrate cleanly with FastAPI + Jinja2 + HTMX (`ADR-004`) including CSRF protection and expired-session handling on HTMX partial requests, and keep `pytest` auth testing straightforward (`docs/brief.md` line 10; `ADR-003`, `ADR-004`).
- **Cloud Scheduler separation:** Automated 6:00 PM PHT daily scan requests from Cloud Scheduler must authenticate independently of browser sessions (`docs/brief.md` line 12).
- **Budget, UX & secrets:** PHP 0/month preferred within ≤ PHP 500/month cap; daily review ≤ 10 minutes/day without daily re-login friction; secrets supplied via GitHub Actions Secrets → Cloud Run env vars (`docs/brief.md` lines 29, 35; `ADR-003`).

## My preferences
- **Session handling:** **Firestore-backed sessions (~14–30 days)** so desktop & mobile browsers stay signed in with a one-click *"Log out all devices"* revocation button (1 Firestore read per request is negligible vs. 50,000/day free reads).
- **Provider neutrality:** No prior preference between Google OAuth2, Firebase Auth, or Cloud Run IAP — optimize for cleanest PHP 0/month integration with FastAPI + HTMX + Firestore sessions + Cloud Scheduler.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. Direct Google OAuth2 / OIDC in FastAPI (`authlib`) + Firestore-Backed Sessions (30-day) + Cloud Scheduler OIDC JWT Verification** | Best fit: 100% server-side Google Sign-In allowlisted to 1 verified email, Firestore-backed 30-day sessions with *"Log out all devices"*, clean HTMX `HX-Redirect` + CSRF, and standard Cloud Scheduler OIDC ID token auth. Zero client JS auth SDK. | None yet; ~150 lines of standard FastAPI + `authlib` + `google-auth`. | PHP 0/mo (negligible Firestore reads vs. 50,000/day free). | Low: one-time Google OAuth Client ID setup, 2 OAuth secrets in GitHub Secrets, identical flow on `localhost` and Cloud Run, easy `pytest` overrides. | Very high: standard OAuth2/OIDC + FastAPI dependency injection + `google-auth` verification, easily unit-tested. | Very low: standards-based OIDC + Firestore session repo; no Firebase or IAP coupling. |
| **B. Direct Cloud Run IAP (no load balancer) + IAP JWT Header Verification + Custom IAP Auth for Cloud Scheduler** | Partial fit: blocks traffic at Google's edge, but IAP owns session cookies (no app-controlled 30-day Firestore session / *"Log out all devices"*), still needs manual External OAuth setup on personal projects, and complicates Cloud Scheduler OIDC + HTMX session expiry. | None yet; trickier personal-project IAP + Scheduler programmatic-auth wiring. | PHP 0/mo (GA direct Cloud Run IAP has \$0 base fee). | Medium: extra IAM/IAP roles, custom IAP OAuth binding (to avoid HTTP 502), custom Scheduler JWT config, and local IAP header mocking. | Medium: newer (GA 2026) personal-project IAP setup and Scheduler interaction are more error-prone for AI agents. | High: auth, sessions, and Scheduler calls coupled to GCP IAP edge proxy. |
| **C. Firebase Auth (Google JS SDK + `firebase-admin`) + Firestore-Backed Sessions + Cloud Scheduler OIDC** | Good functional fit, unnecessary overhead: adds Firebase Console, client-side JS SDK (with mobile redirect cookie quirks on `*.run.app`), and heavy `firebase-admin` dependency with no benefit over Option A for 1 user. | None yet; extra Firebase Console + client JS auth flow. | PHP 0/mo (50,000 MAU free). | Medium: two consoles (GCP + Firebase), client JS + Python split, mobile redirect quirks, larger container image. | High, but split JS + Python auth has more moving parts and harder `pytest` coverage than Option A. | Medium–High: coupled to Firebase Auth SDK and project config. |

## Decision
Adopt **Option A: Direct server-side Google OAuth2 / OIDC in FastAPI (`authlib`) + Firestore-backed 30-day sessions + Cloud Scheduler OIDC ID token verification**:

1. **Google Sign-In (server-side OIDC with PKCE & state):**
   - Configure a Google Auth Platform OAuth 2.0 Web Client (**Personal mode** on a fresh GCP project, or **External Testing mode** with only the author's `@gmail.com` listed as Test User), requesting strictly `openid email profile` scopes (no Google verification needed, no 7-day expiry).
   - Implement `/auth/login`, `/auth/callback`, `/auth/logout`, and `/auth/logout-all` in FastAPI using `authlib` (with OIDC ID-token validation, PKCE, and signed short-lived `state`/`nonce` cookie).
   - Enforce strict allowlisting on callback: verify `email_verified is True` and `email.lower() == ALLOWED_EMAIL.lower()` (configured via env var); reject all other accounts with `HTTP 403`.
2. **Firestore-backed sessions (30-day + *"Log out all devices"*):**
   - On successful login, generate a cryptographically random opaque session token (256 bits), store its SHA-256 hash (never the raw token) in Firestore's `sessions` collection (`token_hash`, `email`, `csrf_token`, `created_at`, `expires_at` = +30 days, `last_seen_at`, `user_agent`), and set an `HttpOnly`, `Secure`, `SameSite=Lax` cookie (`__Host-session` on HTTPS).
   - **Logout & global revocation:** `/auth/logout` deletes the current session document and clears the cookie; ***"Log out all devices"*** (`/auth/logout-all`) deletes all documents in `sessions` and clears the cookie. Expired sessions are rejected on lookup and lazily cleaned up (avoiding Firestore TTL charges since Firestore TTL deletes are outside the free tier per `ADR-003` research).
   - **HTMX & CSRF handling:** Use default-deny route protection (only `/login`, `/auth/login`, `/auth/callback`, `/healthz`, static CSS/JS, and `/internal/*` bypass browser session checks). When an HTMX request (`HX-Request: true`) hits an expired/missing session, return `401` with `HX-Redirect: /login` so the full page redirects cleanly. Require a per-session CSRF token (verified on form field or `X-CSRF-Token` header, alongside `Origin`/`Sec-Fetch-Site` checks) on all state-changing browser `POST`/`PUT`/`DELETE` routes.
3. **Cloud Scheduler separation (Google-signed OIDC ID token):**
   - Mount internal scheduled-job routes under `/internal/*` (e.g., `POST /internal/scan`), completely separate from browser session middleware.
   - Configure Cloud Scheduler (`ADR-008`) to call `/internal/*` with an **OIDC token** issued for a dedicated `scheduler-invoker` service account (`audience` = Cloud Run service URL).
   - Verify the `Authorization: Bearer <jwt>` header in FastAPI using `google.oauth2.id_token.verify_oauth2_token`, strictly asserting valid Google signature, `aud == CLOUD_RUN_URL`, `email_verified is True`, and `email == SCHEDULER_SERVICE_ACCOUNT_EMAIL`. Reject missing/invalid tokens with `401`/`403`.
4. **Secrets & local testing:**
   - Supply `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `OAUTH_STATE_SECRET`, `ALLOWED_EMAIL`, `CLOUD_RUN_URL`, and `SCHEDULER_SERVICE_ACCOUNT_EMAIL` via GitHub Actions Secrets → Cloud Run env vars (`ADR-003`).
   - Support real Google Sign-In on `http://localhost:8000` (authorized redirect URI) and clean FastAPI dependency overrides in `pytest` (including mandatory fail-closed tests for every protected browser and `/internal/*` route).

## Consequences
### Positive
- **PHP 0/month** with zero Firebase project overhead, zero client-side auth JS SDK, and zero mobile Safari/Chrome third-party cookie redirect issues.
- **App-controlled 30-day sessions & instant global logout:** Survives Cloud Run scale-to-zero seamlessly while letting you revoke all desktop/mobile sessions with one click.
- **Clean Cloud Scheduler separation:** Keyless Google-signed OIDC ID tokens authenticate scheduled scans independently of human sessions, with no static bearer secret to rotate or leak.
- **High testability & low lock-in:** Pure server-side Python with FastAPI dependency injection makes fail-closed `pytest` verification straightforward.

### Negative / Trade-offs
- **In-app auth boundary (not edge-blocked by IAP):** Public internet traffic can reach Cloud Run before FastAPI rejects it; requires disciplined default-deny router wiring and automated `pytest` coverage ensuring no protected route is accidentally left unguarded.
- **One Firestore read per authenticated page request:** Negligible for a solo user (~20–100 reads/day vs. 50,000/day free), and expired sessions require lazy/periodic app-side deletion rather than paid Firestore TTL.
- **Manual OAuth client creation once in GCP Console:** Google Cloud requires creating the OAuth consent screen and Web Client ID in the Console for non-organization projects.

## Revisit when
- You want edge-level Google authentication in front of Cloud Run (e.g., if public bot traffic or DDoS hits Cloud Run free-tier request quotas) — direct Cloud Run IAP can be layered on once Cloud Scheduler programmatic-client auth is wired.
- The app ever expands beyond 1 solo user (e.g., multi-user accounts or RBAC), which would warrant multi-user identity management or Firebase Auth.
- Firestore read volume from session checks ever becomes non-trivial (unlikely for solo use; could be replaced with signed cookies + a single `session_epoch` revocation counter).
