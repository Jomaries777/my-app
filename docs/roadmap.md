# Roadmap: PSEi Portfolio Advisor

Each roadmap item is a self-contained vertical slice (**API/UI → domain → data**), independently testable via automated tests and scoped to a few days of work at most.

**Prerequisite (NOT a roadmap feature): CI/CD foundation (`000`, Phase 4)** — built before Feature `001` begins. Sets up GCP `us-west1` bootstrap (`ADR-003`), Workload Identity Federation (WIF), Artifact Registry with automatic cleanup, private `us-west1` GCS bucket, multi-stage `uv` `Dockerfile`, GitHub branch protection & real `CODEOWNERS`, and the immutable-digest staging → human-approved production Cloud Run deploy pipeline with tested revision rollback (G7).

No parallel lanes until features 001 and 002 are merged.

---

| # | Feature | One-sentence goal | Dependencies | Expected risk level |
|---|---|---|---|---|
| **001** | Walking Skeleton (`GET /health` & Shell Page) | Prove the full end-to-end FastAPI + Jinja2 + Tailwind CSS + repository health probe (`GET /health`) deployed as one immutable artifact to staging and promoted to production via the CI/CD pipeline (`ADR-003`, `ADR-004`). | None *(requires `000` CI/CD foundation)* | `routine` |
| **002** | Single-User Google Sign-In, Firestore Sessions & `/internal/*` OIDC Guard | Lock down the public Cloud Run app with server-side Google OAuth2 allowlisted to one verified email, 30-day Firestore-backed sessions with CSRF protection and *"Log out all devices"*, plus fail-closed OIDC token verification for `/internal/*` routes (`ADR-005`, `ADR-006`). | `001` | `higher-risk` |
| **003** | Budget Hard-Stop, App Call Ceilings & Pub/Sub Soft Cutoff | Enforce the ≤ PHP 500/month hard cap via Firestore daily/monthly usage counters, the OIDC-authenticated `POST /internal/budget-alert` Pub/Sub webhook, and fail-closed `UNVERIFIED` / `BUY`-block circuit breaking (`ADR-007`). | `002` | `higher-risk` |
| **004** | PSE Market, Fundamental & Corporate-Action Ingestion (+ Manual Overrides) | Implement and live-verify polite `edge.pse.com.ph`, `frames.pse.com.ph`, and `yfinance` backfill adapters storing bucketed EOD/fundamental/corporate-action docs in Firestore alongside audit-logged in-app manual overrides (`ADR-001`, `ADR-006`). | `002` | `higher-risk` |
| **005** | Portfolio Ledger CRUD, Deterministic Replay & Audit Log | Deliver incremental trade, cashflow, and corporate-action CRUD that deterministically replays into `portfolio_state/current` and yearly `equity_snapshots/{YYYY}` with optimistic locking, an append-only audit log, and `us-west1` GCS rolling backups + JSON export (`ADR-006`). | `002`, `004` | `higher-risk` |
| **006** | Deterministic Trading Rules, Risk Sizing & DragonFi Order UI | Deliver the pure-Python `BUY`/`HOLD`/`SELL` engine (SMAs, 6-month risk-adjusted rank, financial gates, `2×ATR` ratcheting stops, 2%/15%/30% caps, PSE ticks/board lots, DragonFi fees, 8%/5% drawdown pause, `STALE_DATA` gate) and responsive stock table with structured citations (`ADR-004`, `ADR-006`). | `004`, `005` | `higher-risk` |
| **007** | Configurable News & PSE Edge Disclosure Pipeline | Ingest rolling 7-day English and Tagalog news/disclosures across the 6 default sources (PSE Edge, direct RSS, Google News RSS with canonical URL decoding and best-effort lead fetch), Settings UI for sources/aliases, and tiered/quorum outage detection → `UNVERIFIED` (`ADR-002`). | `002`, `004` | `higher-risk` |
| **008** | Grounded Gemini News Classification & Citation Verification | Integrate `google-genai` (billing-disabled free tier, 0-article short-circuit, content-hash cache, 5–8 stock micro-batching) with `article_id`-indexed Pydantic schemas and deterministic URL/date/numeric verification to output `CLEAR`, `MATERIAL_NEGATIVE`, or per-stock `UNVERIFIED` (`ADR-009`). | `003`, `006`, `007` | `higher-risk` |
| **009** | Scheduled 6:00 PM PHT Scan, Fire-and-Forget Manual Re-Scan & PSE Calendar | Wire Cloud Scheduler (`0 18 * * 1-5` `Asia/Manila`), Cloud Tasks manual re-scans with HTMX progress polling, Firestore single-flight lease locking, fail-safe `holidays("XPHS")` + Settings holiday overrides (`STALE_DATA`), and daily housekeeping/backup (`ADR-008`). | `003`, `006`, `008` | `higher-risk` |
| **010** | Daily Post-Scan Email Summary | Send scannable HTML + plain-text daily trading-day scan summaries via the Resend HTTPS API (`httpx`) with `scheduled_email_sent_for_date` idempotency, `ADR-007` ceilings, and non-blocking failure warnings (`ADR-011`). | `003`, `009` | `routine` |
| **011** | Interactive Charts, Performance Dashboard & P&L / Fee Analytics | Render responsive TradingView Lightweight Charts (equity vs. PSEi, drawdown with 8%/5% thresholds, per-stock OHLC/SMAs/stop) fed by typed FastAPI JSON endpoints alongside realized P&L, TWR, and DragonFi fee/tax summaries (`ADR-010`). | `005`, `006` | `routine` |
| **012** | Historical Rule Backtesting & Cloud Run Job Parameter Sweeps | Store multi-year EOD/fundamental datasets and 90-day auto-pruned sweep artifacts in `us-west1` GCS, run inline single-config backtests in FastAPI and isolated ≤ 200-combo grid sweeps on the `backtest-worker` Cloud Run Job, and display train/out-of-sample charts with explicit PH caveats (`ADR-012`). | `003`, `006`, `011` | `higher-risk` |

---

### Risk-level notes
- **`routine` (`001`, `010`, `011`):** Low blast radius; standard FastAPI/HTMX/email/chart slices with no auth, capital-sizing, or cost-cutoff risk.
- **`higher-risk` (`002`–`009`, `012`):** Auth/OIDC security boundaries, personal money/sizing/stop-loss math, historical ledger replay, live external scraping, budget hard-stops, LLM grounding verification, and compute-heavy sweeps; receive full `REVIEW.md` passes and `C3`/`C4` tasks routed to the `claude` lane.
- **`regulated` (none):** Per `docs/brief.md`, this is a solo personal-use decision aid with no automated brokerage execution, no multi-user financial advice, and no public market-data redistribution.
