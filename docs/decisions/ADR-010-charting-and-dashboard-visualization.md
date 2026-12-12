# ADR-010: Charting & Dashboard Visualization Approach

## Status
Accepted

## Context
PSEi Portfolio Advisor includes interactive portfolio and technical visualizations used regularly on both desktop and mobile browsers (`ADR-004`):
1. **Equity vs. PSEi** performance chart (cashflow-adjusted TWR / portfolio equity vs. PSEi benchmark).
2. **Drawdown** chart (highlighting the 8% `BUY`-pause and 5% resume thresholds).
3. **Per-stock technical chart** (daily OHLC candlesticks or close price, 50-day SMA, 200-day SMA, and active ratcheting trailing stop / trigger levels).
4. **Historical backtest curves** (`ADR-012`), reusing the same equity-vs-PSEi and drawdown chart components.

Because the UI is server-rendered with **FastAPI + Jinja2 + HTMX + Tailwind CSS** and zero Node.js/npm build toolchain (`ADR-004`), served from a slim scale-to-zero Cloud Run container (`ADR-003`), the charting approach must be lightweight on mobile bandwidth/egress, survive HTMX partial DOM swaps cleanly, and keep chart data preparation 100% typed and testable in Python (`mypy --strict` + `pytest`).

## Constraining requirements
From `docs/brief.md` and proposed `ADR-003`, `ADR-004`, `ADR-006`:
- **Required charts:** Full charts & dashboard — equity vs. PSEi, drawdown (with 8%/5% thresholds), per-stock price/50-SMA/200-SMA/stop, plus reusable backtest equity/drawdown charts (`docs/brief.md` lines 14, 18–19, 30–31).
- **Responsive desktop & mobile UX:** Crisp and usable via both touch (mobile) and mouse (desktop), supporting fast ≤ 10 minutes/day reviews (`docs/brief.md` lines 3, 29).
- **Stack & zero-Node fit:** Integrates cleanly into FastAPI + Jinja2 + HTMX + Tailwind CSS with no Node.js/npm bundler, properly re-initializing on HTMX partial swaps (`ADR-004`), consuming typed JSON backed by `ADR-006`'s yearly `equity_snapshots/{YYYY}` and `market_eod/{ticker}_{YYYY}` buckets.
- **Budget & egress:** PHP 0/month open-source license, slim static footprint keeping Cloud Run egress negligible (`ADR-003`, `docs/brief.md` line 35).

## My preferences
- **Chart feel & interactivity:** **Financial/broker-style interactive charts** — snappy TradingView/DragonFi feel with pinch-to-zoom, pan, touch/mouse crosshairs, optional OHLC candlesticks, SMAs, and horizontal stop/threshold price lines, powered by a tiny vendored JS library fed by FastAPI JSON.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. TradingView Lightweight Charts (vendored standalone JS, ~45 KB, Apache-2.0)** | Best fit: purpose-built HTML5 Canvas financial engine with native OHLC candlesticks, 50/200-day SMAs, equity-vs-PSEi lines, drawdown area, native `createPriceLine` (stop & 8%/5% thresholds), and 60fps mobile pinch-zoom, pan, and touch crosshair. | Minimal/none; small, focused API wrapped in ~80–100 lines of reusable JS. | PHP 0/mo (~45 KB cached static file; negligible egress). | Lowest: single vendored zero-dependency JS file; simple Apache-2.0 TradingView attribution link. | Very high: small, stable API; FastAPI JSON series endpoints are 100% unit-testable in `pytest` + `mypy --strict`. | Low: plain `{time, value}` / OHLC JSON endpoints; only ~80–100 lines of frontend glue touch the library. |
| **B. Apache ECharts (vendored standalone JS, ~350 KB–1 MB, Apache-2.0)** | Strong fit, heavier payload: supports candlesticks, SMAs, `markLine` thresholds, built-in legends, and multi-pane synced dashboards, but 8–20× larger download and less native mobile financial touch/pan feel. | Minimal/none; larger declarative JSON option schema. | PHP 0/mo (larger initial static transfer). | Low: single vendored JS file, more verbose chart configuration objects. | Very high: large training corpus and declarative config. | Low: JSON endpoints + single frontend JS module. |
| **C. Chart.js + Financial, Zoom & Annotation Plugins (vendored JS, ~150–250 KB, MIT)** | Partial fit: easy for basic line charts, but candlesticks, pinch-zoom/pan, and horizontal price lines require stitching 3–4 community plugins together (with slower v4 maintenance and weaker mobile touch ergonomics). | Minimal/none; finicky multi-plugin wiring. | PHP 0/mo. | Medium: managing version compatibility across 4+ vendored JS files. | High for core Chart.js; medium for multi-plugin v4 quirks. | Low: JSON endpoints + JS glue. |

## Decision
Adopt **Option A: TradingView Lightweight Charts (vendored standalone Apache-2.0 JS, ~45 KB) fed by typed FastAPI JSON endpoints**, paired with zero-JS Tailwind visualizers for simple portfolio breakdowns:

1. **Vendored static asset (zero Node.js / zero CDN flakiness):**
   - Pin and vendor the standalone `lightweight-charts.standalone.production.js` (~45 KB gzipped) alongside HTMX under FastAPI's static assets with long-lived immutable cache headers (`Cache-Control: public, max-age=31536000, immutable` with versioned filename) so mobile/desktop browsers download it once.
   - Include the required Apache-2.0 TradingView attribution link subtly in the chart footer.
2. **Typed FastAPI JSON chart endpoints (100% `pytest` & `mypy --strict` verified):**
   - `GET /api/charts/portfolio` (accepting range `1M | 3M | 6M | YTD | 1Y | ALL`) — computes and returns normalized `{time: "YYYY-MM-DD", value: float}` series for **Portfolio TWR vs. PSEi** (rebased to 100 at range start) and **Drawdown %** directly from `ADR-006`'s yearly `equity_snapshots/{YYYY}` documents.
   - `GET /api/charts/stock/{ticker}` (accepting range `6M | 1Y | 2Y | ALL`) — returns daily OHLC bars (`{time, open, high, low, close}`), precomputed **50-day SMA** and **200-day SMA** series, and active **ratcheting trailing stop / trigger / limit** price levels from `market_eod/{ticker}_{YYYY}` + `portfolio_state/current`.
   - Reuse the exact same equity-vs-PSEi and drawdown JSON schema for backtest charts (`ADR-012`).
3. **Reusable vanilla-JS chart controller (~80–100 lines) for HTMX & mobile responsiveness:**
   - Mount charts declaratively via `data-chart-type` and `data-chart-url` attributes on container divs.
   - Listen to `DOMContentLoaded` and `htmx:afterSwap` (and clean up previous chart instances on `htmx:beforeCleanupElement` to prevent memory leaks when opening/closing stock drawers or switching date ranges).
   - Attach a `ResizeObserver` to auto-resize canvas width cleanly on desktop resizes and mobile portrait/landscape rotations.
   - Subscribe to Lightweight Charts' `subscribeCrosshairMove` event to render live numeric readouts (Date, Close/OHLC, 50-SMA, 200-SMA, Stop, or Portfolio vs. PSEi % / Drawdown %) inside a crisp Tailwind legend header above each chart.
   - Draw horizontal `createPriceLine` overlays for active trailing stops on stock charts and the **-8% pause / -5% resume** thresholds on the drawdown chart.
4. **Simple non-time-series breakdowns:**
   - Render sector exposure (vs. 30% cap), single-stock weights (vs. 15% cap), and realized P&L / DragonFi fee summaries using pure server-rendered Tailwind horizontal bars and responsive cards/tables (zero extra chart libraries needed).

## Consequences
### Positive
- **PHP 0/month & negligible Cloud Run egress:** ~45 KB vendored zero-dependency JS file cached immutably by browsers, with zero Node.js/npm build complexity.
- **Native TradingView/DragonFi mobile UX:** Smooth 60fps HTML5 Canvas pinch-to-zoom, pan, touch crosshairs, OHLC candlesticks, SMAs, and horizontal stop-loss lines on both phones and desktops.
- **Clean HTMX & Python testability:** All financial series math (TWR rebasing, drawdown, 50/200-day SMAs, trailing-stop levels) stays in pure, `mypy --strict`-checked Python endpoints tested via `pytest`.
- **Reusable for `ADR-012`:** Historical backtesting reuses the exact same frontend chart controller and JSON contract.

### Negative / Trade-offs
- **Minimal built-in chart chrome:** Interactive crosshair legends and toggle switches (e.g., Candlestick vs. Line, range buttons) require ~80–100 lines of custom vanilla JS + Tailwind markup rather than coming built into the library.
- **Time-series focus only:** Lightweight Charts does not provide pie, donut, or categorical bar charts (covered cleanly by server-rendered Tailwind bars/tables for our v1 scope).
- **Apache-2.0 attribution requirement:** Requires displaying a small TradingView attribution link alongside charts.

## Revisit when
- Dashboard requirements expand to rich non-time-series analytical visuals (e.g., correlation heatmaps, scatter plots, or stacked multi-pane attribution charts) where Apache ECharts becomes worthwhile.
- Syncing multiple stacked chart panes with complex custom overlays outgrows our small vanilla-JS Lightweight Charts controller.
