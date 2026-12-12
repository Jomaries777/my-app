# ADR-012: Historical Backtesting Data Storage & Execution Model

## Status
Accepted

## Context
PSEi Portfolio Advisor includes a historical rule backtesting feature (`docs/brief.md` line 19) to evaluate the deterministic Python trading rules (200-day/50-day SMA trend filter, 6-month risk-adjusted return ranking, `2 × 14-day ATR` stop clamped to `[7%, 10%]` ratcheting upward only, 2% max risk/trade, 15% stock / 30% sector caps, valid PSE board lots, DragonFi buy/sell fees, 8% drawdown pause / 5% resume, overnight gap-down `STOP LIMIT` → next-day EOD `LIMIT` `SELL` at `close × 0.99`, and available financial gates) against the PSEi benchmark — supporting both quick single-configuration checks and multi-parameter grid sweeps (dozens to ~200 parameter combinations) launched directly from desktop and mobile browsers.

Two engineering constraints drive storage and execution design:
1. **Firestore limits vs. `us-west1` Cloud Storage Always Free:** Reading 10 years of daily EOD bars across 30–35 stocks (~90,000 rows) repeatedly from Firestore consumes hundreds of reads per run, and storing full 200-combo equity curves and trade logs risks Firestore's 1 MiB document ceiling. By contrast, storing a single gzipped JSON dataset (~2–4 MB) and sweep artifacts in our already-provisioned Always-Free **`us-west1` Cloud Storage bucket** (`ADR-006`, 5 GB free) takes ~50–100 ms to load with **0 Firestore reads** at **PHP 0/month**.
2. **CPU-bound grid sweeps vs. `max-instances=1` web service:** Unlike `ADR-008`'s short network-bound daily scans, 100–200 combo parameter sweeps are CPU- and memory-bound. Running them inside our `1 vCPU / 512 MiB` (`max-instances=1`) web container risks freezing HTMX progress polls, colliding with 6:00 PM daily scans, or causing OOM crashes — whereas **Cloud Run Jobs** shares the exact same Docker image, provides isolated 1–2 vCPU / 1 GiB RAM execution, and unlocks a **separate 240,000 free vCPU-seconds / 450,000 free GiB-seconds per month** Always-Free compute tier in `us-west1`.

## Constraining requirements
From `docs/brief.md` and proposed `ADR-001`, `ADR-003`, `ADR-004`, `ADR-006`, `ADR-007`, `ADR-010`:
- **Exact shared deterministic rule fidelity:** Backtesting must execute the exact same deterministic Python rules, sizing, DragonFi fees, PSE board lots, ratcheting stops, drawdown pause/resume, and overnight gap-down fill model used in live scans, benchmarked against PSEi (`docs/brief.md` lines 14–15, 18–19, 31).
- **Honest handling of PH data caveats:** Multi-year historical OHLCV is bootstrapped from `yfinance` (`PSEI.PS` + `*.PS` with `repair=True`) and extended forward by daily PSE EOD scrapes (`ADR-001`); historical 7-day news/Gemini classifications do not exist retroactively, and free multi-year PH financials & historical PSEi rosters have gaps/survivorship bias (`docs/brief.md` lines 41–42).
- **Free-tier storage, compute & slim container:** PHP 0/month inside `us-west1` (Firestore Always Free + 5 GB GCS Always Free + Cloud Run Always Free), keeping our slim Python 3.13 / `uv` container well under Artifact Registry's 0.5 GB free tier (`ADR-003`, `ADR-006`, `ADR-007`, `docs/brief.md` line 35).
- **UI & charting integration:** Launched and monitored from FastAPI + Jinja2 + HTMX (`ADR-004`), rendering equity-vs-PSEi and drawdown curves via `ADR-010`'s TradingView Lightweight Charts.

## My preferences
- **Backtesting workload:** Support both single-run rule validation and **large multi-parameter grid sweeps / optimization** (dozens to ~100–200 rule combinations per run).
- **Execution location:** **100% in the web UI on GCP** — launch sweeps asynchronously from mobile or desktop browsers (fire-and-forget with progress polling), capped cleanly to stay inside `us-west1` Always-Free compute.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. `us-west1` GCS Dataset & Artifact Store + FastAPI Inline Single-Runs + Isolated Cloud Run Job for Grid Sweeps (same Docker image)** | Best fit: single runs return in < 2s inline; 100–200 combo CPU-bound grid sweeps run asynchronously in an isolated Cloud Run Job (1–2 vCPU / 1 GiB RAM) without freezing the web UI or 6 PM daily scans, tapping Cloud Run Jobs' separate 240k free vCPU-sec pool with 0 Firestore reads for EOD bars. | New to Cloud Run Jobs; reuses exact same Docker image and GitHub Secrets env vars (~8 extra lines in `deploy.yml`). | PHP 0/mo (5 GB GCS Always Free + separate 240k vCPU-sec Jobs free tier in `us-west1`). | Low–Medium: adds 1 Cloud Run Job in bootstrap script + 1 `gcloud run jobs deploy` step in GitHub Actions; GCS 90-day lifecycle auto-prunes old sweep artifacts. | Very high: pure-Python shared rule engine + clean CLI entrypoint (`python -m my_app.backtest_worker`) + typed `BacktestRunner` protocol (in-memory fake in `pytest`). | Low: standard Python + gzipped JSON in GCS; only ~35-line `CloudRunJobBacktestRunner` touches GCP Jobs API. |
| **B. `us-west1` GCS Dataset & Artifact Store + Cloud Tasks (`backtest-queue`) → Same Cloud Run Service (`POST /internal/backtest`)** | Good fit, shared-CPU trade-off: keeps strictly 1 Cloud Run deploy target and reuses `ADR-008`'s Cloud Tasks + OIDC pattern, but CPU-bound 100–200 combo sweeps share the `1 vCPU / 512 MiB` (`max-instances=1`) web container, risking sluggish HTMX polls, OOM crashes, or contention with 6 PM scans. | Already using Cloud Tasks in `ADR-008`; zero new GCP service types. | PHP 0/mo (shares Cloud Run Service's 180k free vCPU-sec pool). | Low: 1 deploy target in GitHub Actions, tighter combo caps required to avoid OOM/lag. | Very high: reuses `ADR-008`'s `TaskEnqueuer` pattern. | Low: thin `CloudTasksEnqueuer` adapter + GCS JSON storage. |
| **C. Firestore-Only Historical Storage + Heavy Analytics Stack (`pandas` / `vectorbt`) in Single Cloud Run Service** | Poor fit: repeated multi-year Firestore reads + large sweep blobs stress Firestore free/1 MiB limits, `pandas`/`pyarrow`/`vectorbt` bloats the Docker image near/over Artifact Registry's 0.5 GB free tier, and `vectorbt` duplicates rather than shares live Python rules. | None yet; extra vectorized framework to learn. | Risk of > PHP 0/mo (Artifact Registry > 0.5 GB & higher Firestore/RAM usage). | Medium–High: maintaining two parallel rule implementations invites silent live-vs-backtest divergence. | Medium: vectorized engines often diverge subtly from PSE board-lot, ratcheting-stop, and gap-down rules. | Medium: coupled to third-party backtesting framework. |

## Decision
Adopt **Option A: `us-west1` GCS Dataset & Artifact Store + FastAPI Inline Single-Runs + Isolated Cloud Run Job for Multi-Parameter Grid Sweeps (sharing the same Docker image)**:

1. **Historical dataset & artifact storage (`us-west1` GCS, PHP 0/month):**
   - Reuse the private Always-Free **`us-west1` Cloud Storage bucket** from `ADR-006` (5 GB free) with two structured prefixes:
     - `backtest_data/market_history_v1.json.gz` (~2–4 MB) — consolidated multi-year daily OHLCV, corporate actions (dividends/splits/rights), PSE sector mappings, and available historical fundamentals for tracked stocks + `PSEI`, bootstrapped from `ADR-001`'s `yfinance` backfill and incrementally refreshed during daily scans (or on demand).
     - `backtests/{run_id}/result.json.gz` — full single-run or sweep outputs (parameter grid summary table, per-combo metrics, equity-vs-PSEi & drawdown series for `ADR-010` charts, and full simulated trade/fee logs), governed by an automatic **90-day GCS lifecycle delete rule** (with a `"pinned"` copy/prefix option if the user wants to keep a benchmark run permanently).
   - Store only lightweight metadata, live progress (`queued → running (42/120) → completed/failed`), and top-ranked summary metrics in Firestore (`backtest_runs/{run_id}`, ~10–30 KB each).
2. **Shared deterministic Python simulation engine (zero heavy `pandas`/`vectorbt` bloat):**
   - Keep live daily scans and historical backtests executing the **exact same pure-Python rule, sizing, DragonFi fee, PSE board-lot, ratcheting trailing-stop, drawdown-pause, and overnight gap-down functions**.
   - Precompute per-stock base indicator arrays (50/200-SMA, 14-day ATR, 6-month return, 60-day volatility) once per loaded dataset using pure Python (or optional lightweight `numpy` only if profiling proves necessary and container size remains well below 0.5 GB), allowing each simulation pass to run in milliseconds and keeping the engine 100% unit-testable in `pytest` + `mypy --strict`.
3. **Dual execution paths (instant inline single-runs + isolated Cloud Run Job sweeps):**
   - **Single-configuration run (1 combo):** Executed synchronously inside FastAPI (< 2 seconds in memory from cached GCS dataset), returning immediate `ADR-010` Lightweight Charts + metrics + trade log without Cloud Run Job cold-start delay.
   - **Multi-parameter grid sweep (2–200 combos):** Web UI validates auth/CSRF and `ADR-007` daily sweep ceilings (default: **≤ 200 combos/job**, **≤ 5 sweep jobs/day**, paused when `cutoff_active == True`), creates `backtest_runs/{run_id}` (`status="queued"`), and triggers a **Cloud Run Job** (`backtest-worker`, configured with `1–2 vCPU`, `1 GiB RAM`, `timeout=900s`, `max-retries=0`, using the **exact same Docker image** with entrypoint `python -m my_app.backtest_worker --run-id <RUN_ID>`) via a typed `BacktestRunner` protocol (`CloudRunJobBacktestRunner` in prod; `InMemoryBacktestRunner` in `pytest` and local dev).
   - The browser returns immediately (fire-and-forget, safe to lock phone) and HTMX polls `GET /backtests/{run_id}/status` while the job updates Firestore progress every N combos and writes the final gzipped artifact to GCS.
4. **Scientific guardrails & transparent PH caveats:**
   - Every backtest and sweep report must prominently display explicit caveats: (a) **Survivorship bias** (current PSEi 30 roster applied historically unless historical membership dates are supplied), (b) **No retroactive news/Gemini gate** (historical `News = CLEAR` assumed by default, with optional stress-test shock scenarios), and (c) **Historical fundamental coverage window** (showing clearly which years had quarterly financial gates active vs. price/risk-rules-only).
   - For multi-parameter sweeps, require and display an automatic **in-sample (train) vs. out-of-sample (validation) split** (e.g., 70% / 30% chronological split) alongside Sharpe/CAGR/Max-Drawdown/DragonFi-fee drag so parameter overfitting is immediately visible.

## Consequences
### Positive
- **PHP 0/month with generous isolated compute:** Uses 0 Firestore reads for historical EOD bars, < 1% of `us-west1` GCS's 5 GB Always-Free storage (auto-pruned at 90 days), and taps Cloud Run Jobs' **separate** 240,000 free vCPU-sec/month tier.
- **Zero interference with live app & daily scans:** Heavy 100–200 combo CPU-bound sweeps never lag mobile HTMX views or threaten OOM/contention on the `max-instances=1` web service or 6:00 PM scheduled scan.
- **100% live-vs-backtest rule fidelity:** Single shared pure-Python rule engine eliminates divergence between backtested assumptions and live DragonFi recommendations, with fast deterministic `pytest` coverage.
- **Instant single-run UX + mobile-safe sweeps:** Quick tweaks return in < 2s inline, while full optimization sweeps run safely in the background and render seamlessly on `ADR-010` TradingView Lightweight Charts.

### Negative / Trade-offs
- **Second Cloud Run deployment target:** `ADR-003`'s bootstrap script and GitHub Actions `deploy.yml` add 1 companion Cloud Run Job (`gcloud run jobs deploy`, ~8 lines reusing the same built image and env-vars file) plus `roles/run.developer` IAM for the web service to trigger job executions.
- **~5–15 second cold start on sweep jobs:** Launching a fresh Cloud Run Job container adds a brief startup delay before combo `1/N` begins (not incurred for inline single-runs).
- **PH historical data limitations remain fundamental:** Free `yfinance` historical `.PS` series still require repair/cleaning (`ADR-001`) and suffer from survivorship bias and missing historical news/early-year fundamentals; backtests serve as sanity checks and sensitivity studies rather than guaranteed live-return forecasts.

## Revisit when
- Grid sweeps routinely exceed 200 combinations or ~10 minutes per job (consider parallelizing via Cloud Run Job `task_count > 1` sharding across parameter chunks or running ultra-large sweeps locally via the same CLI module).
- Pure-Python sweep loops prove too slow for 200 combos over 10 years (profile first and add lightweight `numpy` if Docker image size stays comfortably under Artifact Registry's 0.5 GB free tier).
- A clean, affordable historical point-in-time PSE constituent + fundamental dataset becomes available within budget to eliminate survivorship bias.
