# ADR-006: Firestore Data Model, Historical Recalculation & Local Testing Strategy

## Status
Accepted

## Context
PSEi Portfolio Advisor uses a single Firestore database co-located with Cloud Run in `us-west1` (`ADR-003`) to persist portfolio holdings, buying power, daily equity snapshots, cashflows, manual buy/sell trades, corporate-action adjustments, manual-edit audit logs, market/fundamental/news caches (`ADR-001`, `ADR-002`), daily scan outputs with structured citations, and 30-day browser sessions (`ADR-005`).

Two core engineering pressures shape this design:
1. **Strict Firestore Always-Free bounds:** Firestore's Always-Free tier provides 1 GiB storage, 50,000 reads/day, 20,000 writes/day, 20,000 deletes/day, and 10 GiB/month egress — while managed TTL deletes, Point-in-Time Recovery (PITR), and automated Firestore backups are paid features. Storing fine-grained 1-document-per-day EOD bars across 35+ stocks (~8,750+ reads per 200-day scan) would quickly threaten daily read limits during manual re-scans and dashboard loads, whereas Firestore also enforces a 1 MiB maximum document size and a 500-write transaction/batch cap.
2. **Historical recalculation correctness:** Portfolio updates are incremental (delta-only) with automatic daily carry-forward, yet editing or deleting *any* past trade, cashflow, corporate action, or snapshot must accurately recalculate holdings, buying power, upward-only ratcheting trailing stops, cashflow-adjusted peak equity/drawdown pause state, and realized P&L/DragonFi fees — without silent drift.

## Constraining requirements
From `docs/brief.md`, `pyproject.toml`, and proposed `ADR-001`–`ADR-005`:
- **Portfolio ledger & historical recalculation:** Persist holdings, buying power, daily equity snapshots, cashflows, manual buy/sell trades (with configurable DragonFi fees/taxes), corporate actions (dividends, splits, rights adjusting holdings/cash/stops), and a manual-edit audit log; delta-only carry-forward with 0 entry effort on no-trade days, and editing/deleting past trades/snapshots triggers full historical recalculation (`docs/brief.md` lines 10–11, 18–19, 29–31).
- **Upstream & downstream persistence:** Store PSEi 30 + held non-PSEi universe/sectors/`cmpy_id`, accumulated daily EOD OHLC (~200+ trading days live; full multi-year backtesting addressed in `ADR-012`), quarterly/annual financials with filing citations, manual data overrides (`ADR-001`), configurable news sources/aliases + rolling 7-day normalized news cache + per-source health (`ADR-002`), daily scan outputs with 100% structured citations (`docs/brief.md` lines 19, 32), and 30-day browser `sessions` (`ADR-005`).
- **Firestore Always-Free & platform bounds:** Single database in `us-west1` (`ADR-003`) staying strictly within Always-Free read/write/delete/storage limits; no paid Firestore TTL/PITR/backups; respect 1 MiB/doc and 500-write/batch limits (`docs/brief.md` line 35).
- **Local dev & CI testing:** Compatible with Python 3.13, `uv`, `mypy --strict`, `ruff`, `pytest` (including `pytest-xdist` parallel runs), and GitHub Actions without touching live production Firestore (`pyproject.toml`, `AGENTS.md`).

## My preferences
- **Local dev & `pytest` testing:** **Zero-dependency fast unit tests + optional Firestore Emulator integration suite** — keep `uv run pytest` pure Python via a Repository protocol + in-memory fake for instant local and PR checks, plus a small Firestore Emulator integration test job in GitHub Actions (and runnable locally via Docker when desired).
- **Backups:** **Automatic rolling JSON backup to free `us-west1` Cloud Storage (5 GB Always Free, auto-pruned after 30 days via GCS lifecycle rule) + in-app JSON export** at PHP 0/month.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. Event-Sourced Ledger + Materialized State + Time-Bucketed Market/News Docs** | Best fit: ledger docs replay deterministically in pure Python into `portfolio_state/current` + yearly `equity_snapshots/{YYYY}`; time-bucketed market/news/scan docs keep daily usage to ~200–400 reads/day (< 1% of free tier) and eliminate trailing-stop/P&L drift on historical edits. | Cleanest mental model: pure Python replay + Pydantic models behind thin repository protocols. | PHP 0/mo (< 1% of Firestore free tier; < 1 MB/mo in `us-west1` GCS backups). | Low: daily scan performs app-side pruning of old `news_cache` & expired `sessions` (no paid TTL); GCS lifecycle policy prunes old backups automatically. | Very high: pure deterministic replay logic is trivial for AI agents to TDD with `pytest` and check with `mypy --strict`. | Low: domain models and replay engine have zero Firestore imports; only the thin adapter uses `google-cloud-firestore`. |
| **B. Fully Normalized Fine-Grained Docs (1 Doc per Bar / Article / Stock-Scan) + Incremental Delta Patching** | Poor free-tier & recalculation fit: 1 doc/day EOD reads (~8,750+ reads/scan) risk the 50k/day free cap, and incremental delta patching across past trade edits, corporate actions, and ratcheting stops is bug-prone. | Traditional relational-like layout, but Firestore quota traps and fragile patch math. | PHP 0/mo normally, higher risk of exceeding 50k reads/day during re-scans. | Medium–High: more composite indexes, higher delete churn for rolling news, harder debugging on state drift. | Medium: high risk of subtle off-by-one or state-drift bugs during incremental historical patching. | Medium: heavier reliance on Firestore queries and composite indexes. |
| **C. Single-Document Portfolio Monolith (`portfolio/ledger`) + Time-Bucketed Market/News Docs** | Good short-term fit, scaling ceiling: trivial 1-doc transactions, but multi-year daily snapshots + audit logs + trades risk eventually hitting Firestore's 1 MiB document ceiling and force full-blob rewrites. | Simplest initial persistence code. | PHP 0/mo (lowest read count). | Low initially, medium later if monolith approaches 1 MiB and requires sharding. | Very high initially; awkward pagination and immutable audit-log appending inside one mutable blob. | Low: plain JSON documents behind repository interface. |

## Decision
Adopt **Option A: Event-Sourced Portfolio Ledger + Materialized State + Time-Bucketed Market/News Documents**, accessed behind typed Python Repository protocols with an in-memory test fake, a CI Firestore Emulator suite, and automatic rolling `us-west1` GCS JSON backups:

1. **Collection & document layout (co-located in `us-west1`):**
   - **Portfolio ledger (source of truth — individual documents):**
     - `trades/{trade_id}` — manual BUY/SELL trades (date, ticker, shares, price, DragonFi fee/tax breakdown, notes, `deleted` / soft-delete or version metadata).
     - `cashflows/{cashflow_id}` — deposits/withdrawals (date, amount, type, notes).
     - `corporate_actions/{action_id}` — dividends, splits, rights offerings (ex-date, record/pay date, type, parameters, source/manual flag).
     - `manual_overrides/{override_id}` — manual EOD/fundamental/corporate-action overrides (`ADR-001`).
     - `audit_log/{event_id}` — append-only immutable log of every manual create/edit/delete/override (`timestamp`, `entity_type`, `entity_id`, `action`, `before`, `after`, `reason`).
   - **Materialized portfolio state & snapshots (derived deterministically from ledger + EOD):**
     - `portfolio_state/current` — current materialized holdings, buying power, per-holding highest EOD close since entry & active ratcheting stop, cashflow-adjusted peak equity, drawdown pause flag, realized P&L/fee totals, and an optimistic concurrency `version` integer.
     - `equity_snapshots/{YYYY}` — 1 document per calendar year containing the ordered daily snapshot map (`YYYY-MM-DD -> {equity, cash, holdings_value, net_cashflow, twr_index, psei_close, drawdown_pct}`), ~25 KB/year (1 read/year for charts!).
   - **Market, fundamental, news & scan caches (time-bucketed / aggregate docs):**
     - `market_eod/{ticker}_{YYYY}` — 1 document per ticker (plus `PSEI`) per year holding daily `{o, h, l, c, v, source, fetched_at}` bars (~15–20 KB/year; 200+ trading days across 35 stocks = ~70 reads total).
     - `fundamentals/{ticker}` — latest 8–12 quarters + annual summaries, unit-normalized metrics, filing source/period/date/URL citations, and applied overrides (~15–20 KB/stock).
     - `news_cache/{YYYY-MM-DD}` — 1 document per day holding deduplicated normalized news/disclosure items (capped snippet/lead length so every daily doc stays well below 250 KB), giving 7 reads per scan for the 7-day window.
     - `scans/{scan_id}` + `scans/latest` — full daily recommendation snapshot (30 PSEi + held non-PSEi stocks, prices, sizing, actions, banners, source health, and 100% structured citations in ~60–150 KB, loading the main UI in 1 read).
     - `config/{doc_id}` — singletons for `universe_psei30`, `news_sources`, `ticker_aliases`, and `settings` (DragonFi fee rates, risk/rebalance parameters, budget ceilings).
     - `sessions/{token_hash}` — 30-day hashed browser session tokens + CSRF tokens (`ADR-005`).
2. **Deterministic historical recalculation & concurrency:**
   - Implement a **pure, side-effect-free Python replay engine** that takes the chronological ledger (`trades`, `cashflows`, `corporate_actions`, `manual_overrides`) + EOD series and deterministically recomputes `portfolio_state/current` and affected `equity_snapshots/{YYYY}`.
   - Wrap every ledger edit/delete + append-only `audit_log` entry + updated materialized state & snapshot write in a Firestore transaction/batch checking `portfolio_state/current.version` (optimistic locking) so concurrent UI edits or a simultaneous scheduled scan cannot leave derived state inconsistent.
   - Guardrails: cap stored news snippet/lead strings per item and enforce document-size assertions in serialization tests so no aggregate document ever approaches Firestore's 1 MiB ceiling.
3. **Free-tier housekeeping & rolling GCS backups (zero paid Firestore features):**
   - Never enable paid Firestore TTL, PITR, or managed Firestore backups. Instead, the daily scheduled scan (`ADR-008`) deletes `news_cache` docs older than 7 days (1 delete/day) and expired `sessions` docs.
   - Provision one private **`us-west1` Cloud Storage bucket** (inside GCP's 5 GB Always-Free tier) with an automatic **30-day GCS object lifecycle delete rule**. On a daily/weekly schedule (after scan or ledger change), export a compact JSON backup of the entire source-of-truth ledger + `config/*` (~< 1 MB) to GCS, and expose an **in-app JSON export button** to download the same snapshot anytime.
4. **Repository abstraction & two-tier testing strategy:**
   - Define typed Python `Protocol` repository interfaces (`PortfolioRepository`, `MarketDataRepository`, `NewsRepository`, `ScanRepository`, `SessionRepository`, `ConfigRepository`) using Pydantic v2 / domain dataclasses.
   - Ship two implementations: `Firestore*Repository` (using `google-cloud-firestore` async client) and `InMemory*Repository` (pure Python).
   - **Default `uv run pytest` (local & PRs):** Runs 100% in-memory with `pytest-xdist` parallel safety, zero Java/Docker dependencies, and millisecond execution.
   - **Firestore Emulator integration suite:** Run a focused suite of repository contract tests (transactions, optimistic locking, round-trip serialization, queries) against the official Google Cloud Firestore Emulator in a dedicated GitHub Actions job (and locally via an optional Docker command).

## Consequences
### Positive
- **< 1% of Firestore Always-Free quotas:** ~200–400 reads/day and ~60–100 writes/day even with daily scans, manual re-scans, and multiple mobile/desktop page loads.
- **Zero historical recalculation drift:** Deterministic pure-Python ledger replay guarantees holdings, buying power, ratcheting trailing stops, peak drawdown, and realized P&L/fees always match the exact trade/cashflow/corporate-action history.
- **Fast, zero-friction TDD & strict typing:** Pure-Python `uv run pytest` runs in seconds without Java/Docker, while the CI Firestore Emulator suite catches real Firestore serialization/transaction issues before deploy.
- **Hands-free PHP 0/month backups:** Rolling `us-west1` GCS JSON backups (auto-pruned at 30 days) plus in-app JSON export protect personal portfolio history with zero paid Firestore features and zero manual cleanup.

### Negative / Trade-offs
- **Full-ledger replay on every trade/cashflow edit:** Editing a trade reads all ledger items and rewrites `portfolio_state/current` + affected `equity_snapshots/{YYYY}` docs (fast for a solo conservative investor with dozens–hundreds of trades, but not designed for high-frequency trading).
- **Two repository implementations to keep in sync:** Both `InMemory*Repository` and `Firestore*Repository` must pass shared contract tests so the fake never diverges from real Firestore semantics.
- **Aggregate document size discipline:** Bucketed documents (`news_cache/{YYYY-MM-DD}`, `scans/{scan_id}`, `market_eod/{ticker}_{YYYY}`) must cap text fields and enforce size tests to stay well under Firestore's 1 MiB limit.

## Revisit when
- Any aggregate/bucketed document (`news_cache`, `scans`, or `equity_snapshots`) exceeds ~500 KB (50% of Firestore's 1 MiB ceiling) and needs finer sharding (e.g., per-stock subcollection under `scans/{scan_id}`).
- Total ledger size grows past several thousand trades/events such that full-ledger replay noticeably slows edit requests or approaches Firestore's 500-write batch limit (at which point yearly checkpoint snapshots can bound replay).
- Daily Firestore read/write usage consistently exceeds 25% of Always-Free limits (12,500 reads/day or 5,000 writes/day).
