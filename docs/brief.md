# Product Brief: PSEi Portfolio Advisor

A personal responsive Python web app (desktop & mobile browsers) that scans the 30 PSEi stocks daily and evaluates the author's portfolio to recommend `BUY`, `HOLD`, or `SELL` actions, valid board-lot sizing, and DragonFi `LIMIT` / `STOP LIMIT` prices.

## Target User & Problem
- **Target user:** Solo personal user (the author only) — a conservative PH stock investor holding positions for **months** and checking once **daily**.
- **Problem:** Manual stock screening and copy-pasting into Gemini is slow and inconsistent; there is no repeatable, grounded way to rank PSEi buys, enforce trailing stops/rebalancing, or measure net returns after DragonFi fees.

## MVP Scope (v1)
- **Auth & persistent portfolio:** Single-user **Google Sign-In** (OAuth2 / Firebase Auth allowlisted to 1 Google email) on Cloud Run. **Firestore** persists holdings, buying power (*available cash for trading*), daily equity snapshots, cashflows, manual buy/sell trades, and a manual-edit audit log. Updates are **incremental (delta-only)** — holdings carry forward automatically, with editing/deletion of past trades/snapshots triggering historical recalculation.
- **Universe & data:** Auto-fetched **PSEi 30** list for new `BUY` scans; manually entered non-PSEi PH holdings and dropped PSEi stocks remain tracked and evaluated for `HOLD`/`SELL` (`NON_PSEI` / `REMOVED_FROM_PSEI`, never `BUY`). Automated fetching for **EOD quotes**, **30-company financial statements**, and **corporate actions** (dividends, splits, rights offerings adjusting holdings, cash, and stops) is gated on an upfront ToS/feasibility spike. **News:** last **7 days** (English + Tagalog) from a configurable source list defaulting to BusinessWorld, Inquirer Business, Philstar Business, Manila Bulletin Business, PSE Edge disclosures, and Google News RSS.
- **Schedule & freshness:** Scheduled scan at **6:00 PM PHT** on PSE trading days (Cloud Scheduler) plus a **full manual re-scan button** anytime (EOD quotes only). Stale/missing EOD prices (older than last completed PSE trading day) or financials (> 2 quarters quarterly / > 12 months annual-only) flag `STALE_DATA` and block `BUY` (holdings remain visible with warnings). News outages or Gemini quota hits mark news `UNVERIFIED` and block `BUY`.
- **Decision rules (deterministic Python; all 30 PSEi stocks shown as `BUY`/`HOLD`/`SELL`):**
  - **`BUY` (non-held PSEi 30):** Passes all gates — Close > 200-day SMA and 50-day SMA > 200-day SMA; YoY revenue > 0%, YoY net income (or EPS) > 0%, D/E ≤ 1.5 (non-financials) or ROE ≥ 10% (banks/financials); News = `CLEAR`. Ranked by 6-month risk-adjusted return (`6-month return ÷ 60-day annualized volatility`).
  - **`SELL` (held):** Stop-loss hit/breached; OR financial deterioration (latest quarterly/TTM net income < 0, YoY net income/EPS down > 20% for 2 consecutive quarters, or D/E > 2.0 / ROE < 8%); OR News = `MATERIAL_NEGATIVE`; OR immediate rebalance trim when a holding exceeds **15%** or a sector exceeds **30%** (trim back to cap in valid board lots).
  - **`HOLD`:** Held stocks not triggering `SELL`, and non-held stocks failing `BUY` (including board-lot downgrades).
- **Grounded LLM:** **Gemini free tier** (Google AI Studio) strictly summarizes fetched news and classifies `CLEAR` vs. `MATERIAL_NEGATIVE` against 6 fixed catalysts (profit warning/miss/guidance cut; dividend cut/suspension; SEC/PSE sanction, suspension, or material litigation; restatement/qualified audit/governance fraud; credit downgrade/default; major operational/franchise loss). Sees only fetched headlines/snippets + precomputed numbers, cites exact URLs/dates per claim, and cannot invent/alter numbers.
- **Risk, sizing & DragonFi orders:** Stop-loss = `2 × 14-day ATR ÷ entry price` clamped to `[7%, 10%]`, ratcheting **upward only** (`highest EOD close since entry × (1 − stop_pct)`). Max risk/trade = **2%** of equity; caps = **15%** stock, **30%** PSE sector. If 1 minimum board lot breaches risk, caps, or buying power (including configurable **DragonFi** fees: **0.295%** buy / **0.395%** sell / **0.69%** round-trip), downgrade `BUY` to `HOLD` with reason. Drawdown ≥ **8%** from cashflow-adjusted peak total equity pauses new `BUY`s (resumes < **5%**). Prices snap to PSE ticks: `BUY` = `LIMIT` at EOD close; `SELL` = `LIMIT` at `EOD close × 0.99`; held `HOLD` = `STOP LIMIT` (`trigger = stop`, `limit = trigger × 0.99`); non-held `HOLD` = `N/A`.
- **Outputs, analytics & alerts:** Stock table (ticker, close, freshness, action, order/prices, board-lot shares, PHP cost, stop & max risk, rationale, structured dataset-level citations: EOD source/date, filing source/period/date/link for the 3 financial metrics, news URLs/dates); full **charts & dashboard** (equity vs. PSEi, drawdown, per-stock price/SMA/stop); **realized P&L & DragonFi fee/tax summaries**; **historical rule backtesting**; and a **daily post-scan email summary** every trading day.

## Explicit Non-Goals (v1)
- Automatic broker trade execution or automatic broker portfolio sync/import
- Foreign markets or scanning non-PSEi stocks for new `BUY` candidates
- Real-time intraday price feeds (EOD quotes only)
- Automated paper-trading fill simulator (paper trades are entered manually)
- Multi-user accounts, public distribution, or native iOS/Android mobile apps

## Success Metrics
- **Efficiency:** Daily review takes **≤ 10 minutes/day** (0 entry effort on no-trade days) with zero copy-pasting to Gemini.
- **Performance (6-month manual paper-trading):** Time-weighted net return after DragonFi fees/taxes (from Firestore snapshots & trade log) is **> 0%** and beats the **PSEi price return** over the same 6 months.
- **Risk discipline:** **100%** of `BUY` recommendations keep planned stop-out risk **≤ 2%** of equity; realized losses and drawdown are measured **including** overnight gaps (unfilled gap-down `STOP LIMIT`s trigger next-day EOD `LIMIT` `SELL` at `close × 0.99`), targeting drawdown **≤ 8%**.
- **Verifiability:** **100%** of recommendations carry structured dataset-level source/date citations for price, financial metrics, and news claims.

## Hard Constraints & Target
- **Monthly budget:** **≤ PHP 500/month** across all operating costs combined (GCP, data APIs, Gemini API, email; free tiers by default) with a **hard stop** (app call ceilings, free-tier-only Gemini, billing cutoff -> marks `UNVERIFIED` and blocks `BUY`).
- **Hosting & stack:** **GCP** (Cloud Run, Cloud Scheduler, Firestore); solo developer (**Python**).
- **Compliance:** Personal-use decision aid only; no financial advice or data redistribution.
- **Soft target:** **March 31, 2027** (end of Q1 2027; flex lever if data spike or v1 scope takes longer).

## Key Risks & Remaining Open Question
- **Risks:** Free/low-cost PSE data fragility (EOD, 30-company financials, corporate actions, historical backtest data); solo scope pressure across analytics/backtesting/corporate actions vs. Q1 2027 target; overnight gaps skipping `STOP LIMIT`s; market drawdowns; LLM prompt drift.
- **Open Question (gating spike):** Which ToS-compliant sources within **≤ PHP 500/month** will supply automated EOD quotes, 30-company financials, corporate actions, and backtest history — and if any dataset lacks a compliant automated source within budget, what manual fallback applies?
