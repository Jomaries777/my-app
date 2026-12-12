# ADR-007: Budget Hard-Stop & Quota-Enforcement Architecture

## Status
Accepted

## Context
PSEi Portfolio Advisor has a strict **≤ PHP 500/month** operating budget across *all* services combined (GCP, data sources, Gemini API, outbound email), targeting **PHP 0/month** via Always-Free tiers by default (`ADR-001`–`ADR-006`). Because GCP Cloud Billing Budgets only send email notifications by default (they do not halt spending on their own), and because public Cloud Run endpoints, runaway scan loops, Gemini API calls, or email delivery can theoretically exceed free tiers if unguarded, we need a concrete, low-ops enforcement architecture that prevents runaway costs while safely degrading to `UNVERIFIED` (blocking `BUY`) and keeping holdings/stop-loss visibility intact.

Key 2026 GCP & Google AI Studio mechanics shaping this decision:
- **Google AI Studio Free Tier isolation:** A Gemini API key hosted in a separate Google AI Studio project with **no Cloud Billing account linked** cannot accrue charges; hitting RPM/TPM/RPD limits returns `HTTP 429 RESOURCE_EXHAUSTED` (and deprecated/ineligible models return `429` with `limit: 0` or `403`).
- **Free Pub/Sub programmatic billing notifications:** Pub/Sub includes **10 GiB/month Always Free** throughput. Connecting a GCP Cloud Billing Budget to a Pub/Sub topic with an OIDC-authenticated push subscription targeting our existing Cloud Run service (`POST /internal/budget-alert`) requires **zero extra Cloud Functions** and costs \$0/month — noting that GCP Billing publishes status updates multiple times per day even at \$0, so the endpoint must evaluate `costAmount` / `alertThresholdExceeded` before tripping any cutoff.

## Constraining requirements
From `docs/brief.md` and proposed `ADR-001`–`ADR-006`:
- **Hard monthly ceiling:** ≤ PHP 500/month across all operating costs combined (GCP, data APIs, Gemini API, email; free tiers by default) with a hard stop: app call ceilings, free-tier-only Gemini, and billing cutoff → marks `UNVERIFIED` and blocks `BUY` (`docs/brief.md` line 35).
- **Safe degradation on quota hits:** Gemini quota hits or budget circuit-breaks must mark news/status `UNVERIFIED` and block `BUY`, while keeping holdings, stop-losses, and deterministic `SELL` warnings visible (`docs/brief.md` lines 12, 17, 35).
- **Alignment with `ADR-001`–`ADR-006`:** Baseline spend is PHP 0/month (no paid market/news APIs, `us-west1` Always-Free Cloud Run/Firestore/GCS, auto-pruned Artifact Registry, zero Secret Manager); must stay low-ops for a solo developer new to GCP without introducing paid monitoring infrastructure.

## My preferences
- **No automatic billing unlink:** Prefer preventive hard caps (`max-instances=1`, API quotas, billing-disabled Gemini project, app call ceilings) plus billing alert emails (25%/50%/80%/100%) rather than an automated billing-unlink kill-switch that could take Cloud Run and Firestore offline.
- **Automatic soft billing cutoff via Pub/Sub push:** Use GCP's free Pub/Sub push directly to our existing Cloud Run app (no extra Cloud Function) to automatically flip into `UNVERIFIED` / block-`BUY` / pause-scans mode if GCP spend ever crosses the cutoff threshold, keeping holdings visible until manually cleared.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. Preventive Caps + Billing-Disabled Gemini + App Ceilings + Soft Billing Cutoff via Pub/Sub Push to Cloud Run** | Best fit: fulfills every brief guardrail (*app call ceilings, free-tier-only Gemini, billing cutoff → `UNVERIFIED` & block `BUY`*), keeps holdings/stops online (no billing unlink), and requires zero extra Cloud Functions. | New to Pub/Sub; reuses the exact same OIDC push-endpoint pattern as Cloud Scheduler (`ADR-005`). | PHP 0/mo (Pub/Sub 10 GiB/mo Always Free). | Low: one Pub/Sub topic + push subscription in the bootstrap script and one small `/internal/budget-alert` FastAPI route; clear soft cutoff in Settings UI once reviewed. | Very high: small pure-Python circuit breaker + webhook handler, 100% unit-testable in `pytest` with sample GCP Billing JSON payloads. | Low: ~40-line GCP Billing webhook adapter; core counters and circuit-breaker logic are pure Python. |
| **B. Preventive Caps + Billing-Disabled Gemini + App Ceilings + Email-Only Billing Alerts (No Pub/Sub)** | Mostly fits, manual billing cutoff: simplest GCP setup, but an unexpected GCP spend spike (e.g., bot traffic/egress) won't automatically trip `UNVERIFIED` or pause scans until you check email and flip a manual pause switch. | Simplest; zero Pub/Sub wiring. | PHP 0/mo. | Lowest: no Pub/Sub topic/subscription or billing webhook endpoint. | Very high: pure Python counters + Settings UI toggle. | Very low: pure app-level guardrails + standard GCP Billing emails. |
| **C. Hard Billing Unlink Kill-Switch (Budget → Pub/Sub → Cloud Function `disableBilling`) + App Ceilings** | Strictest financial ceiling, fails availability UX: stops GCP charges even under severe external floods, but immediately shuts down Cloud Run and Firestore (taking holdings offline instead of showing `UNVERIFIED`), requires high-privilege Billing Manager IAM, and adds a second deployed GCP component. | New to GCP IAM/Billing API; highest misconfiguration/self-lockout risk. | PHP 0/mo (Cloud Functions free tier). | Medium–High: second deployable component, sensitive `roles/billing.projectManager` IAM, and manual recovery steps. | Medium: billing-unlink IAM and Cloud Function wiring are harder to test safely without live GCP side effects. | High: tightly coupled to GCP Cloud Billing API and billing IAM. |

## Decision
Adopt **Option A: Four-Layer PHP 0/month Guardrail Architecture (Billing-Disabled Gemini Project + Preventive GCP Caps + Firestore App Ceilings + Automatic Soft Billing Cutoff via Pub/Sub Push to Cloud Run)**:

1. **Layer 1 — Free-tier-only Gemini isolation (physical \$0 hard cap):**
   - Generate the Gemini API key (`GEMINI_API_KEY`) inside a **separate Google AI Studio project with NO Cloud Billing account attached** so Gemini can never bill a credit card.
   - Make the Gemini model identifier configurable via env/Settings (to adapt quickly if Google deprecates a free-tier model) and treat persistent `429 RESOURCE_EXHAUSTED`, `limit: 0`, or `403` quota errors as an immediate news-stage circuit break → mark news **`UNVERIFIED`** and **block `BUY`**.
2. **Layer 2 — Preventive GCP caps (on the Cloud Run / Firestore project):**
   - Configure Cloud Run with `min-instances=0`, **`max-instances=1`**, bounded CPU/memory (1 vCPU / 512 MiB), and bounded request timeout (300s), capping worst-case compute burn even under unexpected traffic.
   - Rely on `ADR-003` and `ADR-006` storage/quota hygiene: Artifact Registry automatic cleanup policy (keep 2–3 images, < 0.5 GB), `us-west1` GCS 30-day lifecycle auto-delete (< 5 GB), bucketed Firestore layout (< 1% of 50k reads / 20k writes daily free tier), and zero paid Firestore TTL/PITR/backups or Secret Manager versions.
   - Set GCP API quota ceilings (where customizable in Console) and ensure outbound email (`ADR-011`) uses a free-tier-only or non-overage provider/limit.
3. **Layer 3 — App-level call ceilings & deterministic circuit breaker (Firestore):**
   - Track daily (`YYYY-MM-DD`) and monthly (`YYYY-MM`) usage counters plus circuit-breaker state in Firestore (`usage_counters/{period}` and `budget_guard/state`).
   - Enforce configurable ceilings (defaults editable in Settings UI within hard upper bounds):
     - Manual re-scans: **≤ 5/day**, **≤ 60 total scans/month**.
     - Gemini API calls: **≤ 60 calls/day** (well inside free RPD), **≤ 1,500/month**.
     - Outbound emails (`ADR-011`): **≤ 3/day**, **≤ 40/month**.
   - Every scheduled scan, manual re-scan, Gemini call, and outbound email checks the guard *before* executing. Reaching any ceiling (or hitting a Gemini `429` quota exhaustion) trips the circuit breaker: sets scan/news status to **`UNVERIFIED`**, **blocks all `BUY` recommendations**, preserves holdings, stop-losses, and deterministic `SELL` triggers, and surfaces a prominent warning banner in the UI.
4. **Layer 4 — GCP Billing Budget + Free Pub/Sub Soft Cutoff (`POST /internal/budget-alert`):**
   - Configure a GCP Cloud Billing Budget at **PHP 500/month** (or USD 8.50/month) with email alerts at **25%, 50%, 80%, and 100%** AND connect it to a free Pub/Sub topic (`billing-alerts`).
   - Create an OIDC-authenticated Pub/Sub push subscription targeting `POST /internal/budget-alert` on our existing Cloud Run service using a dedicated `pubsub-invoker` service account (verified in FastAPI with the exact same `google-auth` OIDC JWT verifier from `ADR-005`).
   - Because GCP Billing publishes periodic status messages multiple times per day even at \$0, the handler parses the notification JSON, records the latest reported `costAmount`/`budgetAmount` for visibility in Settings, and flips `budget_guard/state.cutoff_active = True` only when `costAmount / budgetAmount >= 0.60` (e.g., ≥ PHP 300 / ~\$5) or `alertThresholdExceeded >= 0.60`.
   - While `cutoff_active` is `True`: scheduled scans, manual re-scans, Gemini calls, and outbound emails are paused; status displays **`UNVERIFIED`** and **`BUY` is blocked**; holdings, stop-losses, and manual portfolio logging remain online until the user inspects the bill and explicitly clears the cutoff in Settings UI (or manually intervenes on the GCP project if the 80%/100% email alert fires).

## Consequences
### Positive
- **PHP 0/month enforcement with zero extra Cloud Functions:** Reuses existing Cloud Run + Firestore + free 10 GiB/month Pub/Sub + OIDC auth (`ADR-005`).
- **Physical impossibility of Gemini overages:** Billing-disabled AI Studio project eliminates LLM cost surprises regardless of code bugs.
- **Availability-preserving fail-closed UX:** Holdings, stop-losses, and `SELL` alerts stay accessible even when the soft budget cutoff trips `UNVERIFIED` and blocks `BUY`.
- **High testability:** Usage ceilings, Gemini `429` handling, and GCP Billing Pub/Sub JSON payload parsing are 100% unit-testable in pure-Python `pytest`.

### Negative / Trade-offs
- **Not a hard GCP billing unlink:** Under an extreme external bot/DDoS flood hitting the public `*.run.app` URL, billing is constrained by `max-instances=1` (and GCP email alerts at 50%/80%/100%) rather than automatically unlinking the billing account.
- **GCP Billing reporting lag:** Cloud Billing Pub/Sub notifications reflect billing export latency (typically hours, not real-time seconds), which is why preventive caps (Layers 1–3) remain the primary real-time defense.
- **Small extra bootstrap config:** Adds 1 Pub/Sub topic, 1 push subscription, 1 `pubsub-invoker` service account, and 1 Cloud Billing Budget to `ADR-003`'s one-time setup runbook.

## Revisit when
- Public bot/scanner traffic against the `*.run.app` URL causes noticeable Cloud Run request or egress charges (consider layering direct Cloud Run IAP from `ADR-005` or adding an emergency hard billing-unlink Cloud Function at 95% of budget).
- Any paid API or paid Gemini tier is ever introduced (requires tightening per-call cost accounting and possibly adding a hard unlink backstop).
- Monthly actual GCP spend ever exceeds PHP 50/month despite staying within expected solo-user traffic.
