# ADR-011: Daily Post-Scan Email Delivery

## Status
Accepted

## Context
PSEi Portfolio Advisor sends a daily post-scan email summary every PSE trading day (~20–22 emails/month) after the 6:00 PM PHT scheduled scan (`ADR-008`) to a single recipient — the solo author — summarizing `SELL` triggers, `BUY` candidates with DragonFi `LIMIT`/`STOP LIMIT` prices and board-lot sizing, held-stock stop-loss levels, any `STALE_DATA` / `UNVERIFIED` / secondary source warnings, and a direct link to the Cloud Run web app.

Because GCP Cloud Run provides no native free outbound email service and blocks outbound TCP port `25` by default, we need an HTTPS REST or TLS SMTP (port 465/587) delivery mechanism that stays at **PHP 0/month** (no credit-card overages), works without requiring a custom domain, keeps personal Gmail account credentials safe under `ADR-003`'s GitHub Secrets → Cloud Run env-var model, and handles transient delivery failures without ever rolling back a completed scan.

## Constraining requirements
From `docs/brief.md` and proposed `ADR-003`, `ADR-007`, `ADR-008`:
- **Volume & recipient:** 1 single recipient (the solo author), sent once every PSE trading day (~20–22 emails/month) (`docs/brief.md` lines 6, 19).
- **Actionable daily summary:** Highlights `SELL` triggers, `BUY` candidates with DragonFi order prices & board-lot sizing, held-stock stops, freshness/outage warnings (`STALE_DATA` / `UNVERIFIED`), and a link to the web app to support the ≤ 10 minutes/day daily review goal (`docs/brief.md` lines 12, 18–19, 29).
- **Cloud Run, secrets & budget:** Must use HTTPS REST or TLS port 465/587 (no port 25), stay PHP 0/month within the ≤ PHP 500/month total budget (`docs/brief.md` line 35), inject credentials via GitHub Secrets → Cloud Run env vars (`ADR-003`), respect `ADR-007`'s call ceilings (≤ 3/day, ≤ 40/month; paused on `cutoff_active`), and obey `ADR-008`'s `scheduled_email_sent_for_date` idempotency guard.
- **Non-blocking reliability:** Email errors must never corrupt or roll back a persisted scan.

## My preferences
- **Sender account & domain:** No prior preference — optimize for **best inbox deliverability, PHP 0/month cost, and fewest moving parts** for 1 recipient without requiring a custom domain.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. Resend HTTPS REST API (`onboarding@resend.dev` → own Resend account email, via `httpx`)** | Best fit: 3,000 free emails/mo (100/day, no credit card), officially supports sending to your own account email with no custom domain, reuses async `httpx` (zero new packages), 30-day delivery logs, and keeps personal Gmail credentials completely out of Cloud Run env vars (`ADR-003`). | None yet; 1 simple `POST https://api.resend.com/emails` call (~25 lines of `httpx`). | PHP 0/mo (no credit card / no overages). | Lowest: 1 free Resend signup + 1 revocable `RESEND_API_KEY` in GitHub Secrets; delivery/bounce logs in Resend dashboard. | Very high: tiny REST JSON call over `httpx`; trivial to mock and test in `pytest`. | Very low: ~25-line `ResendEmailSender` behind `EmailSender` protocol; swappable to SMTP or Brevo in minutes. |
| **B. Gmail SMTP (`smtp.gmail.com:587` STARTTLS + Google App Password via stdlib `smtplib`)** | Good functional fit, wider credential blast radius: 500 emails/day free, zero third-party SaaS, best inbox placement (emailing yourself), but places a full-access Google App Password (SMTP + IMAP, not send-only) in Cloud Run env vars, requires 2SV (blocked under Advanced Protection), breaks on Google password change, and lacks delivery logs. | None yet; ~25 lines of sync stdlib `smtplib` wrapped in `asyncio.to_thread`. | PHP 0/mo. | Low, though App Passwords revoke automatically when changing your Google password and cloud IPs occasionally face SMTP login challenges. | Very high: standard Python `smtplib` + `EmailMessage`. | Very low: standard SMTP behind `EmailSender` interface. |
| **C. Gmail REST API (OAuth2 Refresh Token with `gmail.send` scope)** | Over-complicated for 1 daily email: restricts scope to `gmail.send`, but introduces offline refresh-token storage/rotation (7-day Testing expiry unless Personal mode, revocation on password change). | None yet; noticeably more OAuth2 plumbing than Options A or B. | PHP 0/mo. | Medium: separate OAuth scope consent and refresh-token lifecycle handling. | High, with more auth boilerplate and edge cases to test. | Medium: coupled to Google OAuth2 offline token flow + Gmail API. |

## Decision
Adopt **Option A: Resend HTTPS REST API (`onboarding@resend.dev` → author's Resend account email) via our existing async `httpx` client behind a typed `EmailSender` protocol**:

1. **Provider & credentials (least-privilege, zero new dependencies):**
   - Create a free Resend account registered to the author's personal email (`EMAIL_RECIPIENT`, matching `ALLOWED_EMAIL` from `ADR-005`) with no credit card attached (3,000 emails/month, 100/day free cap).
   - Store a single revocable, send-only `RESEND_API_KEY` (plus `EMAIL_FROM`, defaulting to `PSEi Portfolio Advisor <onboarding@resend.dev>`, and `EMAIL_RECIPIENT`) in GitHub Actions Secrets → Cloud Run env vars (`ADR-003`).
   - Implement `ResendEmailSender` (~25 lines) using `httpx.AsyncClient` posting directly to `https://api.resend.com/emails` (zero extra third-party SDK needed) behind an `EmailSender` protocol (with an in-memory `FakeEmailSender` for `pytest` and local dev).
2. **Email content & Jinja2 templates:**
   - Render both **responsive inline-styled HTML** and a **clean plain-text fallback** using Jinja2 (`ADR-004`), containing:
     - Clear scannable subject line indicating date and action summary (e.g., `[PSEi Advisor] 2026-12-14 — 1 SELL, 2 BUY` or `HOLD (No action)` or `WARNING: STALE_DATA/UNVERIFIED`).
     - Prominent warning banner at the top whenever `STALE_DATA`, `UNVERIFIED`, drawdown pause (≥ 8%), or secondary news source warnings are active.
     - Action sections ordered by urgency: **`SELL` alerts** first (reason, DragonFi `LIMIT` price, shares), **`BUY` candidates** (rank, DragonFi `LIMIT` price, board-lot shares, PHP cost, initial stop & ≤ 2% max risk), and **Held `HOLD` summary** (current close vs. ratcheting `STOP LIMIT` trigger/limit).
     - Direct clickable link to the Cloud Run dashboard for full citations, charts, and trade logging (never exposing sensitive account balances if not desired; configurable concise summary).
3. **Budget guardrails, idempotency & non-blocking failure behavior:**
   - Send **only** on scheduled trading-day scans (`ADR-008`) — never on confirmed PSE holidays/weekends and never automatically on manual re-scans.
   - Check `ADR-007`'s `budget_guard/state.cutoff_active` and email ceilings (≤ 3/day, ≤ 40/month) and `ADR-008`'s `scheduled_email_sent_for_date` before sending.
   - Retry transient HTTP 5xx / network errors up to **2 times** with short exponential backoff (e.g., 2s, 5s); never retry 4xx errors.
   - **Non-blocking:** Always persist `scans/{scan_id}` and `scans/latest` *before* attempting email delivery. If email delivery still fails after retries, record `email_status = "failed"` (with error message) on the scan run and display a small UI warning banner — **never** fail or roll back the completed scan.

## Consequences
### Positive
- **PHP 0/month with zero overage risk:** 20–22 emails/month uses < 1% of Resend's 3,000/month free tier with no credit card on file.
- **Minimal credential blast radius:** Only a revocable send-only `RESEND_API_KEY` lives in Cloud Run env vars — personal Gmail passwords/IMAP access are never exposed.
- **Zero new Python dependencies & clean observability:** Reuses `httpx` and `Jinja2`, with 30-day delivery/bounce logs visible in Resend's dashboard and full `pytest` coverage via `FakeEmailSender`.
- **Trivial future upgrade path:** Adding a custom domain later only changes `EMAIL_FROM`, and swapping to Gmail SMTP or Brevo only replaces the ~25-line `EmailSender` adapter.

### Negative / Trade-offs
- **One additional free SaaS account:** Introduces a lightweight dependency on Resend's free tier (though easily swapped behind `EmailSender`).
- **Generic sender address without a domain:** Daily summaries arrive from `PSEi Portfolio Advisor <onboarding@resend.dev>` (may require starring or a 1-time Gmail "Never send to Spam" filter to guarantee primary inbox placement).
- **Strictly 1 recipient without a custom domain:** Resend's `onboarding@resend.dev` sender rejects any recipient other than the Resend account email (a perfect fit for a solo personal app, requiring domain verification if another recipient is ever added).

## Revisit when
- Resend discontinues or restricts `onboarding@resend.dev` personal-email sending or its free tier (swap `EmailSender` adapter to Brevo's free HTTPS API or a dedicated bot Gmail SMTP account).
- Daily summaries repeatedly land in Gmail Promotions/Spam despite a Gmail filter (verify a custom domain in Resend or switch to a dedicated Gmail sender).
- You decide to add a custom domain for the web app and email sender, or want to copy a second recipient email address.
