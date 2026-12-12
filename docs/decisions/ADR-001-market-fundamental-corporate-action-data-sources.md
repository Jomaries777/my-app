# ADR-001: Market, Fundamental & Corporate-Action Data Sources (+ Manual Fallback)

## Status
Accepted

## Context
PSEi Portfolio Advisor scans the 30 PSEi stocks (plus any held non-PSEi or dropped-PSEi Philippine stocks) daily at 6:00 PM PHT on PSE trading days and on manual re-scan. Deterministic buy/hold/sell rules, trailing stops, sector caps, and performance tracking depend on five distinct Philippine market datasets:

1. PSEi 30 constituent list and PSE sector classifications (plus company identifiers for non-PSEi holdings).
2. Daily End-of-Day (EOD) OHLC quotes for all tracked equities and the PSEi benchmark index, plus multi-year historical EOD series for rule backtesting.
3. Quarterly/TTM (or annual-only) financial statement metrics (YoY revenue, latest quarterly/TTM net income, YoY net income/EPS across 2 consecutive quarters, D/E for non-financials, ROE for banks/financials) with structured filing citations.
4. Corporate actions (cash/stock/property dividends, stock splits, and rights offerings) to adjust holdings, buying power, and trailing stops.
5. A reliable manual fallback workflow whenever an automated source fails or lacks coverage.

Commercial financial data APIs with Philippine Stock Exchange (`XPHS`) coverage either exclude PSE EOD prices by default (Twelve Data), omit Philippine fundamentals (Marketstack), or far exceed the project's total operating budget of ≤ PHP 500/month (EODHD EOD + Fundamentals ~\$80/month, FMP Global \$99–\$139/month). Even the cheapest commercial PSE EOD-only plan (Marketstack Basic at \$8.99–\$9.99/month) reaches or exceeds the entire PHP 500/month cap before GCP, Gemini, or email costs.

## Constraining requirements
From `docs/brief.md`:
- **Universe & classifications:** Auto-fetched PSEi 30 list for `BUY` scans; continued tracking of manually entered non-PSEi or dropped-PSEi PH holdings for `HOLD`/`SELL`; PSE sector classifications for the 30% sector cap and bank/financial vs. non-financial fundamental rules; PSEi index EOD series for benchmark comparisons (lines 11, 14–15, 18–19, 23, 30).
- **EOD quotes & history:** EOD quotes only (no intraday), available by 6:00 PM PHT on PSE trading days and callable on demand for manual re-scans; daily OHLC for 14-day ATR, 50/200-day SMAs, 6-month return, 60-day volatility, and highest EOD close since entry; multi-year history for rule backtesting; stale/missing EOD older than last completed PSE trading day flags `STALE_DATA` and blocks `BUY` (lines 11–12, 14, 18–19, 24, 42).
- **Fundamentals & freshness:** Quarterly/TTM (or annual-only) revenue, net income/EPS, D/E, and ROE for 30+ PH companies; data older than 2 quarters (quarterly) or 12 months (annual-only) flags `STALE_DATA` and blocks `BUY` (lines 11–12, 14–15).
- **Corporate actions:** Dividends, stock splits, and rights offerings adjusting holdings, cash, and stops (lines 11, 42).
- **Verifiability:** 100% of recommendations must carry structured dataset-level citations — EOD source/date and filing source/period/date/link for the financial metrics (lines 19, 32).
- **Budget, compliance & daily effort:** ≤ PHP 500/month across all operating costs combined with hard spending caps; ToS-compliant personal, non-redistributed use on Python / GCP Cloud Run; manual fallback when any dataset lacks a viable automated source, keeping daily review ≤ 10 minutes/day with 0 entry effort on no-trade days (lines 29, 35–37, 42).

## My preferences
- **ToS stance:** Pragmatic personal-use mix — prefer official APIs/feeds where feasible, open to widely used unofficial/community sources (e.g., `yfinance`, `GOOGLEFINANCE`, community PSE endpoints) and low-rate parsing of public pages (e.g., PSE Edge disclosures/filings) strictly for personal, non-redistributed use.
- **Automation bias:** Automate everything possible (EOD, financials, corporate actions, PSEi 30 list), accepting occasional parser maintenance, with manual fallback reserved for failures or edge cases.
- **Budget:** Free preferred; willing to spend up to ~PHP 250–450/month only if it meaningfully improves reliability within the ≤ PHP 500/month total cap.
- **Familiarity & vendors:** No prior familiarity with specific market-data APIs or scraping libraries and no vendors to require or avoid; optimize for cleanest overall fit.
- **Runtime footprint:** Prioritize a lightweight HTTP/Python design on Cloud Run; open to a headless browser (Playwright/Chromium) only if truly needed.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. PSE-Direct HTTP (`edge.pse.com.ph` + `frames.pse.com.ph`) + `yfinance` backfill/cross-check** | Best fit: official PH source for PSEi 30, sectors, EOD quotes, standardized financial tables, dividends/rights, and exact filing URLs/dates for 100% citations; `yfinance` bootstraps multi-year backtest history and cross-checks `PSEI.PS`. | Low initially; clean Python `httpx` + HTML/JSON + `yfinance`. | PHP 0/mo. | Medium: lightweight HTTP (no headless browser initially), requires polite throttling, unit-scaling parsing, and occasional parser fixes on markup changes. | High: standard Python HTTP/HTML/JSON parsing with fixture-based tests and public PSE Edge patterns. | Low–Medium: normalized behind internal provider interfaces; PSE Edge is the canonical PH source. |
| **B. `yfinance`-Primary (`*.PS` & `PSEI.PS`) + Minimal PSE Edge supplement** | Partial/risky fit: `.PS` tickers suffer from missing/stale quotes, adjustment gaps, incomplete PH fundamentals lacking official filing links, and HTTP 429 rate limits; still needs PSE Edge for PSEi 30, sectors, rights, and filing citations. | Low initially; simpler wrapper calls but messy anomaly debugging. | PHP 0/mo. | Medium–High: ongoing data-hygiene fixes for Yahoo `NaN`s, flat candles, unadjusted splits, and throttling. | High for boilerplate; lower for diagnosing undocumented Yahoo `.PS` quirks. | Medium: dependent on Yahoo's unofficial, rate-limited backend for core daily signals. |
| **C. Paid EOD API (`Marketstack Basic`) + PSE Edge for PSEi 30, financials & corporate actions** | Strong EOD fit, fails budget cap: clean commercial `XPHS` EOD/splits/dividends API with 10-year history, but still requires PSE Edge for PSEi 30, sectors, PH financials, filing links, and rights offerings. | Low initially; clean REST JSON for EOD + PSE Edge parsers. | ~PHP 510–580/mo (\$8.99–\$9.99/mo), exceeding the ≤ PHP 500/mo total budget. | Low–Medium: stable EOD SLA while still maintaining PSE Edge parsers for non-EOD datasets. | Very high: documented REST JSON + standard Python parsers. | Low–Medium: swappable EOD adapter, tied to recurring paid plan. |

## Decision
Adopt **Option A: PSE-Direct lightweight HTTP ingestion (`edge.pse.com.ph` + `frames.pse.com.ph`) + `yfinance` backfill/cross-check + structured manual fallback**, isolated behind internal Python provider interfaces:

1. **PSEi 30 constituents & sectors:** Fetch the 30 PSEi constituents from `frames.pse.com.ph/indices` (parsing the server-rendered table / embedded hidden-input JSON) and map all listed PH tickers, sectors, subsectors, and internal `cmpy_id` values via `edge.pse.com.ph/companyDirectory/search.ax` (supporting non-PSEi and dropped-PSEi holdings). Cache semi-annually / refresh on demand.
2. **Daily EOD OHLC & PSEi index:** Fetch daily EOD quotes from PSE endpoints (`edge.pse.com.ph` / `frames.pse.com.ph/security/<SYMBOL>` and index summary) and accumulate daily history in our own persistence layer so scans never depend solely on repeated full-history scrapes.
3. **Multi-year historical backfill & index cross-check:** Use `yfinance` (`PSEI.PS` and `*.PS` with `repair=True`, explicit `auto_adjust` handling, and `NaN`/flat-candle validation) to bootstrap the initial ~200+ trading-day window and multi-year backtest series, and to cross-check daily `PSEI.PS` closes.
4. **Financial statements & citations:** Parse standardized annual and quarterly Balance Sheet and Income Statement tables from `edge.pse.com.ph/companyPage/financial_reports_view.do?cmpy_id=<ID>`, explicitly parsing currency/unit multipliers (e.g., raw PHP vs. in thousands/millions/billions), paired with `announcements/search.ax` (`17-Q` / `17-A`) to store exact filing source, period, date, and `openDiscViewer.do?edge_no=...` URL citations. Refresh incrementally only when new financial filings appear.
5. **Corporate actions:** Fetch dividends and rights records from `edge.pse.com.ph/companyPage/dividends_and_rights_list.ax` (strictly filtering `Cash`, `Stock`, and `Property` types) and monitor `announcements/search.ax` disclosures for stock splits and rights offering terms.
6. **Politeness, resilience & verification spike:** Implement randomized request throttling, browser-standard headers, retries/circuit breakers, and fixture-based parser tests. Begin implementation with a short live-endpoint verification spike from Cloud Run to validate response format, EOD OHLC completeness, and IP acceptance; escalate to Playwright/Chromium or a secondary EOD feed only if plain HTTP is blocked.
7. **Manual fallback:** Provide an in-app manual override/entry workflow (recorded in the audit log with explicit source attribution) for PDF-only filings, complex corporate actions (e.g., rights offerings), or temporary parser breakage so `STALE_DATA` can be resolved safely without compromising data integrity.

## Consequences
### Positive
- **PHP 0/month data cost**, preserving the entire PHP 500/month budget ceiling for GCP, email, or unexpected overages.
- **100% verifiable citations** directly anchored to canonical PSE Edge filing dates, periods, and `openDiscViewer.do` URLs.
- **Lightweight Cloud Run footprint** (pure Python `httpx` + HTML/JSON parser + `yfinance`, no headless browser required initially) and no paid market-data API key to manage.
- **Shared infrastructure with `ADR-002`**: PSE Edge `cmpy_id` directory lookup, polite HTTP client, and disclosure fetching directly support PSE Edge news/disclosure ingestion.

### Negative / Trade-offs
- **No formal API SLA or schema contract:** HTML or XHR changes on `edge.pse.com.ph` or `frames.pse.com.ph` will require parser updates and temporary reliance on the manual fallback (blocking `BUY` via `STALE_DATA` until fixed).
- **Parsing edge cases:** Must carefully handle unit-scale labels, mixed dividend types, bank vs. non-financial statement layouts, and PDF-only filings that summary HTML tables omit.
- **Backtest data caveats:** Bootstrapping multi-year history via `yfinance` introduces potential adjustment/gap cleaning work and survivorship-bias limitations that must be documented in `ADR-012`.
- **Personal-use restriction:** PSE website materials are restricted to personal, non-commercial use; this architecture cannot be opened to multi-user or public redistribution without licensing commercial feeds.

## Revisit when
- The live-endpoint verification spike shows that `edge.pse.com.ph` or `frames.pse.com.ph` blocks Cloud Run egress IPs, enforces JS/CAPTCHA challenges requiring Playwright/Chromium, or lacks reliable daily High/Low/Close OHLC fields.
- PSE markup/endpoint breakages occur frequently enough to exceed the ≤ 10 minutes/day operational tolerance or repeatedly block `BUY` scans.
- Multi-year historical `.PS` data from `yfinance` proves too incomplete or inaccurate for meaningful rule backtesting (`ADR-012`).
- The project expands beyond solo personal use (which requires licensed commercial market data) or the monthly budget increases enough to cover a commercial PSE EOD/fundamentals API.
