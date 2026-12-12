# ADR-008: Scheduled & Manual Scan Execution + PSE Trading-Day Calendar

## Status
Accepted

## Context
PSEi Portfolio Advisor runs two types of end-of-day (EOD) scans across the 30 PSEi stocks plus any manually tracked non-PSEi or dropped-PSEi holdings:
1. **Scheduled daily scan** at **6:00 PM PHT (`Asia/Manila`)** on PSE trading days via **Cloud Scheduler**, which also triggers the daily post-scan email summary (`ADR-011`) and daily free-tier housekeeping (deleting `news_cache` > 7 days, expired `sessions`, and rolling JSON backup to `us-west1` GCS per `ADR-006`).
2. **Manual re-scan** triggered anytime from the responsive FastAPI/HTMX UI (`ADR-004`).

Because polite HTTP ingestion across PSE Edge, `frames.pse.com.ph`, direct RSS feeds, Google News RSS (`ADR-001`, `ADR-002`), and batched Gemini classification (`ADR-009`) takes roughly **45–180 seconds**, execution design must handle three specific realities:
- **Cloud Run CPU throttling:** Under Cloud Run's free-tier-friendly request-based billing (`ADR-003`, `ADR-007`), CPU is throttled outside active HTTP requests, meaning naive `FastAPI BackgroundTasks` after an HTTP `202` response can stall or be killed mid-scan. Meanwhile, a single Cloud Run container (`max-instances=1`) supports concurrent `async` HTTP requests, so an active async scan request does not block simultaneous HTMX status polls.
- **Fire-and-forget mobile UX:** When triggering a manual re-scan from a phone, the user should be able to lock the screen or switch to DragonFi without canceling the scan, while seeing live step-by-step progress if they keep the tab open.
- **Philippine holiday & sudden closure realities:** Regular and Islamic Philippine/PSE holidays are declared via Presidential Proclamations (and well tracked by `vacanza/holidays`'s `XPHS` calendar), but sudden typhoon signals or Malacañang work suspensions cannot be predicted statically and must never silently disguise a real PSE Edge scraper outage as a market holiday.

## Constraining requirements
From `docs/brief.md` and proposed `ADR-001`–`ADR-007`:
- **Schedule & manual re-scan:** Scheduled scan at 6:00 PM PHT on PSE trading days (Cloud Scheduler) plus a full manual re-scan button anytime (EOD quotes only), sending a daily post-scan email summary every trading day (`docs/brief.md` lines 12, 19).
- **Freshness & `STALE_DATA` gate:** EOD prices older than the last completed PSE trading day (or stale financials) must flag `STALE_DATA` and block `BUY` while keeping holdings visible with warnings (`docs/brief.md` line 12).
- **Cloud Run, auth & budget alignment:** Single `us-west1` Cloud Run service with `min-instances=0`, `max-instances=1`, PHP 0/month preferred within ≤ PHP 500/month cap (`docs/brief.md` lines 35–36; `ADR-003`, `ADR-007`); Google-signed OIDC ID token auth on `/internal/*` (`ADR-005`); respects `ADR-007`'s call ceilings and `cutoff_active` circuit breaker; runs `ADR-006`'s daily cleanup and GCS backup.
- **Concurrency & idempotency:** Overlapping scheduled/manual triggers or GCP retries must never corrupt state or send duplicate daily emails.

## My preferences
- **Manual re-scan UX:** **Fire-and-forget in the background** — clicking "Re-scan" starts a background execution and returns immediately (safe to lock phone / close tab), while the page polls live progress if left open.
- **Sudden PH closures (typhoons / proclamations):** **Fail-safe (`STALE_DATA` unless explicitly confirmed closed)** — combine a PH/PSE calendar library + optional PSE advisory check + a 1-click *"Mark date as PSE non-trading day"* override in Settings so a real PSE scraper outage is never silently treated as a holiday.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. Cloud Tasks (manual re-scans) + Cloud Scheduler (6 PM PHT) → Single Cloud Run Service (`POST /internal/scan`, OIDC)** | Best fit: true fire-and-forget manual re-scans (returns immediately; safe to close phone tab), active HTTP request keeps Cloud Run CPU allocated (10–15 min timeout), HTMX polls live progress from Firestore, and only 1 Cloud Run deployment target in GitHub Actions. | New to Cloud Tasks; small 1-queue bootstrap setup, reuses exact OIDC verifier from `ADR-005`/`ADR-007`. | PHP 0/mo (1M free Cloud Tasks ops + 3 free Scheduler jobs + Cloud Run free tier). | Low: 1 Cloud Tasks queue + 1 Cloud Scheduler job; GitHub Actions deploys only 1 Cloud Run service/env-var set. | Very high: thin `TaskEnqueuer` protocol (in-memory fake in `pytest`/local dev, Cloud Tasks in prod) keeps all scan/lock/calendar logic 100% pure-Python testable. | Low: ~30-line `CloudTasksEnqueuer` adapter; scan pipeline, Firestore lease lock, and `holidays("XPHS")` calendar are standard Python. |
| **B. Cloud Run Jobs (same Docker image, CLI entrypoint) triggered by Cloud Scheduler & FastAPI (`run_job` API)** | Strong fit, extra deploy surface: true fire-and-forget batch execution isolated from web request timeouts (> 30 min capable) and decoupled from web server crashes. | New to Cloud Run Jobs; adds a second Cloud Run resource and Jobs Admin API trigger from FastAPI. | PHP 0/mo (240k free vCPU-sec/mo for Jobs in `us-west1`). | Medium: GitHub Actions must deploy and sync GitHub Secrets env vars to two targets (Service + Job) on every push to `main`, plus ~5–15s extra cold-start when launching a job container. | High for CLI code; slightly more CI/infra boilerplate and Jobs Admin API mocking. | Medium: tied to Cloud Run Jobs lifecycle and GCP Jobs Admin API. |
| **C. Single Cloud Run Service + FastAPI `BackgroundTasks` (with `--no-cpu-throttling`)** | Poor reliability & free-tier risk: Cloud Run can still terminate instances with no active HTTP request mid-scan, and `--no-cpu-throttling` switches to instance-based billing (consuming free compute while idle). | Simplest conceptually; hidden serverless lifecycle trap. | PHP 0/mo at tiny traffic, higher risk of burning free compute when idle. | Low setup, Medium debugging (silent mid-scan kills on scale-down/restarts). | High for FastAPI code; poor for catching Cloud Run lifecycle bugs in local tests. | Low in code, brittle on serverless runtimes. |

## Decision
Adopt **Option A: Cloud Tasks (for manual re-scans) + Cloud Scheduler (6:00 PM PHT Mon–Fri) targeting our single Cloud Run Service (`POST /internal/scan`, OIDC-authenticated)**, paired with a **Firestore transactional single-flight lease lock** and a **fail-safe `holidays("XPHS")` + Firestore override PSE trading-day calendar**:

1. **Invocation & timeouts (single Cloud Run service):**
   - Raise the Cloud Run service request timeout to **`600s` (10 minutes)** (plenty for a 1–3 minute 30-stock scan while keeping worst-case cost bounded under `ADR-007`).
   - **Scheduled scan (Cloud Scheduler):** Provision 1 Cloud Scheduler job (`0 18 * * 1-5`, timezone `Asia/Manila`, attempt deadline `600s`, max retry `1` with backoff) calling `POST /internal/scan` with `{"trigger": "scheduled"}` and a Google-signed OIDC ID token for `scheduler-invoker` (`ADR-005`).
   - **Manual re-scan (Cloud Tasks):** Provision 1 Cloud Tasks queue (`scan-queue` in `us-west1`, `max_concurrent_dispatches=1`, `max_attempts=2`, `dispatchDeadline=600s`, queue-level OIDC token for `tasks-invoker`). Clicking **"Re-scan"** in the UI validates auth/CSRF + `ADR-007` ceilings/cutoff, creates a `scan_runs/{run_id}` document (`status="queued"`), enqueues the Cloud Task (`{"trigger": "manual", "run_id": ...}`), and immediately returns an HTMX progress widget (`HTTP 202`) that polls `GET /scans/runs/{run_id}` every 3 seconds if the browser stays open — while completing cleanly in the background if the user locks their phone or closes the tab.
   - Verify both `scheduler-invoker` and `tasks-invoker` OIDC tokens via `ADR-005`'s shared `google-auth` OIDC dependency (and isolate task creation behind a typed `TaskEnqueuer` protocol with an in-memory/local fake for `pytest` and `localhost`).
2. **Concurrency, single-flight locking & idempotency:**
   - Before starting work, `POST /internal/scan` acquires a **Firestore transactional lease lock** (`scan_locks/active` storing `run_id`, `trigger`, `acquired_at`, and `expires_at = now + 10 min`).
   - If another active (non-expired) scan already holds the lock: return `200 OK` with `"already_running"` (so Cloud Scheduler / Cloud Tasks do not retry-storm), attaching the caller to the in-progress `run_id` status.
   - Track progress stages (`queued → fetching_eod → fetching_fundamentals → fetching_news → scoring → persisting → completed/failed`) on `scan_runs/{run_id}` and release the lock in a `finally` block.
   - **Idempotency:** Record `scheduled_email_sent_for_date` (keyed by `YYYY-MM-DD` PHT) in Firestore so Cloud Scheduler retries or manual re-scans never send duplicate daily summary emails; manual re-scans update `scans/latest` and the UI without re-sending the daily scheduled email (unless explicitly requested).
   - Scheduled trading-day scans also execute `ADR-006`'s daily housekeeping (pruning `news_cache` > 7 days and expired `sessions`, plus exporting the rolling JSON ledger backup to `us-west1` GCS).
3. **Fail-safe PSE trading-day calendar & `STALE_DATA` freshness check:**
   - Compute base PSE non-trading days using lightweight pure-Python **`holidays.financial_holidays("XPHS")`** (weekends + Philippine/PSE regular, special, and Islamic holidays, refreshed naturally via `uv` dependency updates).
   - Overlay a Firestore **`config/pse_calendar_overrides`** document (`extra_holidays: list[date]` for surprise typhoon/Malacañang closures and `extra_trading_days: list[date]` if a holiday is ever rescinded), editable via a **1-click *"Mark date as PSE non-trading day"* button** in the Settings UI (logged to `audit_log`).
   - Optionally check PSE's published Exchange Notices/advisories during the 6:00 PM PHT run for an explicit current-day trading suspension notice; **never** silently infer a holiday solely from missing EOD prices.
   - **Behavior at 6:00 PM PHT:**
     - If today (in `Asia/Manila`) is a confirmed non-trading day (weekend, `holidays("XPHS")`, Firestore override, or confirmed PSE suspension notice): log a `skipped_non_trading_day` run and exit cleanly without sending a daily email.
     - Otherwise, compute `last_completed_pse_trading_day` (today after market close on trading days, or the most recent prior trading day before close / on weekends-holidays). If fetched EOD quotes are older than `last_completed_pse_trading_day`, fail safe: flag **`STALE_DATA`**, block **`BUY`**, keep holdings/stops visible with a prominent banner (and quick link to mark today as a PSE holiday if a surprise typhoon closed the exchange).

## Consequences
### Positive
- **PHP 0/month orchestration:** Well inside Cloud Scheduler (3 free jobs/month), Cloud Tasks (1M free ops/month), and Cloud Run Always-Free tiers.
- **Mobile-friendly fire-and-forget UX without duplicating deployments:** Users can trigger a manual re-scan on mobile and lock their phone immediately, while GitHub Actions deploys only **one** Cloud Run service and env-var set (`ADR-003`).
- **Fail-safe data integrity:** Single-flight Firestore lease locking prevents overlapping writes/duplicate emails, and failing safe to `STALE_DATA` ensures a PSE Edge outage is never mistaken for a typhoon holiday.
- **Fast local testing:** `holidays("XPHS")` is pure Python (zero `pandas` bloat), and the `TaskEnqueuer` protocol keeps scan orchestration, locking, and calendar edge cases 100% unit-testable in `uv run pytest`.

### Negative / Trade-offs
- **10–30 minute execution ceiling:** Cloud Tasks HTTP targets cap at 30 minutes (`600s` configured here), unlike Cloud Run Jobs which can run for hours — fine for 30-stock daily scans, though long multi-year backtests (`ADR-012`) must be assessed separately.
- **One extra GCP queue in bootstrap:** `ADR-003`'s one-time bootstrap runbook adds 1 Cloud Tasks queue, 1 `tasks-invoker` service account, and 1 Cloud Scheduler job (and raises Cloud Run timeout from `300s` to `600s`).
- **Manual 1-click confirmation on unannounced typhoon closures:** If PSE suspends trading unexpectedly and no automated advisory is parsed, the 6:00 PM scan conservatively flags `STALE_DATA` until the user clicks *"Mark date as PSE non-trading day"* (intentional fail-safe trade-off).

## Revisit when
- A full 30+ stock scan routinely approaches or exceeds ~6–7 minutes (nearing the `600s` timeout) or memory pressure requires isolating batch scans from web traffic (migrate scan execution to a **Cloud Run Job** sharing the same container image).
- `holidays` (`XPHS`) lags behind official Philippine Presidential Proclamations frequently enough to require fetching PSE's annual holiday circular directly on startup/yearly refresh.
- Heavy historical rule backtesting (`ADR-012`) requires long-running (> 10 min) asynchronous jobs that exceed Cloud Tasks HTTP limits.
