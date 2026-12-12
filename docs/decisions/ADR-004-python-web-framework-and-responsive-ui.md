# ADR-004: Python Web Framework & Responsive UI Architecture

## Status
Accepted

## Context
PSEi Portfolio Advisor is a personal responsive web app built in Python 3.13 (`uv`, `mypy --strict`, `ruff`, `pytest`) running inside a single slim scale-to-zero Cloud Run container (`ADR-003`). It must serve both:
1. **Interactive browser views** used regularly on both desktop and mobile browsers (daily 30+ stock recommendation table with expandable dataset-level citations, portfolio/trade CRUD and historical recalculation, audit log, manual re-scan controls with freshness/outage banners, responsive charts/dashboard, backtesting views, manual data override forms from `ADR-001`, and a Settings UI for news sources/aliases from `ADR-002`).
2. **Backend HTTP endpoints** for authentication callbacks (`ADR-005`) and machine-authenticated **Cloud Scheduler** daily scan triggers (`ADR-008`), sharing async `httpx` ingestion logic (`ADR-001`, `ADR-002`).

Because the app runs scale-to-zero on Cloud Run and will frequently be switched back and forth on a phone (e.g., placing an order in DragonFi and immediately logging the trade in the web app), stateless HTTP reliability, clean mobile ergonomics, fast cold starts, and strong AI coding-agent testability are critical.

## Constraining requirements
From `docs/brief.md`, `pyproject.toml`, and proposed `ADR-001`–`ADR-003`:
- **Responsive desktop & mobile web UI:** Personal responsive Python web app usable across desktop and mobile browsers (no native mobile apps), keeping daily review ≤ 10 minutes/day with 0 entry effort on no-trade days (`docs/brief.md` lines 3, 26, 29).
- **Rich interactive workflows:** Stock table (30+ tickers with DragonFi order/prices, board-lot sizing, rationale, and structured citations), incremental portfolio/trade/snapshot CRUD + audit log, manual re-scan button + `STALE_DATA`/`UNVERIFIED` banners, embedded responsive charts (`ADR-010`), P&L/fee summaries, backtesting views, manual data overrides (`ADR-001`), and configurable news-source/alias Settings UI (`ADR-002`) (`docs/brief.md` lines 10, 12–13, 19).
- **Auth & Cloud Scheduler separation:** Single-user Google Sign-In for browser routes cleanly separated from Cloud Scheduler HTTP triggers (`docs/brief.md` lines 10, 12).
- **Fixed Python stack & container fit:** Python 3.13, `uv`, `mypy --strict`, `ruff`, `pytest` (`pyproject.toml`); runs in a single slim container in `us-west1` Cloud Run staying well under Artifact Registry's 0.5 GB free tier with PHP 0/month hosting (`ADR-003`, `docs/brief.md` lines 35–36).

## My preferences
- **Familiarity:** Minimal/no prior web framework experience — prioritize the cleanest, lowest-ops stack that AI coding agents build, refactor, and test reliably.
- **Toolchain:** No strong preference between Python-only vs. adding Node.js/JS — optimize for mobile responsiveness, clean auth/Scheduler separation, and overall simplicity.
- **Device usage:** Both desktop and mobile regularly — needs genuinely responsive mobile cards/tables and touch-friendly forms (e.g., logging DragonFi trades on a phone).

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. FastAPI + Jinja2 + HTMX + Tailwind CSS (standalone CLI, zero Node.js)** | Best fit: async-native (`ASGI`/`uvicorn`) for `httpx`, clean browser vs. Cloud Scheduler route separation, `mypy --strict` + Pydantic v2, stateless HTTP (ideal for scale-to-zero Cloud Run & mobile app-switching), crisp desktop tables + mobile cards, trivial chart embedding (`ADR-010`), fast `pytest` testing. | Minimal/none; small, transparent Python + HTML + HTMX surface. | PHP 0/mo (slim container, < 1s cold start). | Lowest: single Python/`uv` toolchain, single `pytest` suite, no Node.js/npm in CI or Docker, stateless server rendering. | Very high: textbook stack for AI agents with strict static typing and direct HTTP/HTML `pytest` assertions. | Low: standard HTML/CSS/HTTP; easy to evolve or add SPA islands later. |
| **B. FastAPI (JSON API) + React / TypeScript SPA (Vite, served by FastAPI)** | Strong UX fit, heavier stack: slickest client-side filtering/sorting and SPA feel, with clean FastAPI backend separation, but adds a full second frontend toolchain (Node/npm/TS/Vite) into a solo Python repo. | Minimal/none; requires maintaining both Python/FastAPI and React/TypeScript/Vite. | PHP 0/mo (slightly larger CI/build step). | Medium–High: two languages, two lockfiles, two lint/type/test pipelines, and keeping Pydantic + TypeScript schemas in sync. | Very high for React/TS code; medium for keeping dual-stack builds, tests, and schemas synchronized. | Low–Medium: standard REST + React, doubled maintenance surface. |
| **C. NiceGUI (Pure-Python UI on FastAPI + Quasar/Vue)** | Mixed fit: 100% Python UI sharing FastAPI underneath for Cloud Scheduler routes, but stateful WebSocket sessions clash with scale-to-zero Cloud Run and mobile browser backgrounding (switching to DragonFi and back drops UI state). | Minimal/none; avoids HTML/CSS but requires NiceGUI/Quasar conventions. | PHP 0/mo (heavier runtime memory/cold start). | Medium: zero JS toolchain, but harder WebSocket debugging, mobile layout tuning, and automated UI testing. | Medium: smaller training corpus and higher risk of Quasar/NiceGUI API hallucinations or rigid mobile layouts. | High: UI tightly coupled to NiceGUI's component runtime. |

## Decision
Adopt **Option A: FastAPI + Jinja2 + HTMX + Tailwind CSS (compiled via the standalone Tailwind CLI, zero Node.js/npm)**:

1. **Web framework (`FastAPI` + `uvicorn`):**
   - Use **FastAPI** (with Pydantic v2 models and strict `mypy` annotations) served by `uvicorn` inside the single Cloud Run container (`ADR-003`).
   - Organize clean router separation: authenticated browser HTML/HTMX routes, JSON endpoints for chart/dashboard data (`ADR-010`), `/healthz` health check, and machine-authenticated internal routes for Cloud Scheduler (`ADR-008`).
   - Share `async def` handlers directly with `httpx` ingestion clients (`ADR-001`, `ADR-002`) and test end-to-end HTTP/HTML/auth behavior cleanly with `pytest` + `httpx.AsyncClient` / `TestClient`.
2. **Server-rendered UI (`Jinja2` + `HTMX`):**
   - Render semantic, stateless HTML pages with **Jinja2** templates so scale-to-zero Cloud Run cold starts and mobile app-switching (e.g., between DragonFi and the browser) never lose session/UI state.
   - Use **HTMX** (pinned/vendored static JS file — no CDN runtime flakiness or Node bundler) for smooth partial-page updates: triggering and polling manual re-scans, expanding structured citation drawers, submitting inline trade/snapshot/override/settings edits, and filtering/sorting the 30-stock table.
   - Allow minimal, isolated vanilla JS (or Alpine.js if needed) strictly for purely local UI affordances (e.g., mobile nav drawer toggle, copying DragonFi order prices to clipboard) and chart initialization (`ADR-010`).
3. **Responsive styling (`Tailwind CSS` via standalone CLI):**
   - Compile static CSS using the standalone **Tailwind CSS CLI** (e.g., invoked via `pytailwindcss` or pinned binary during dev/Docker build stage) — **zero Node.js or `package.json`** in the repo or runtime container.
   - Design mobile-first responsive views: full structured tables on desktop (`md+`) paired with compact, scannable cards and touch-friendly forms on mobile viewports.
4. **Security defaults:**
   - Enable Jinja2 autoescaping globally, set strict security headers, and enforce CSRF protection on all state-changing browser `POST`/`PUT`/`DELETE` routes (coordinated with session auth in `ADR-005`).

## Consequences
### Positive
- **Single-language Python repo & slim container:** Keeps `uv`, `ruff`, `mypy --strict`, and `pytest` as the sole toolchain with fast Docker builds well under Artifact Registry's 0.5 GB free tier.
- **Stateless Cloud Run & mobile reliability:** Zero WebSocket disconnect issues when Cloud Run scales to zero or when switching between mobile browser tabs and DragonFi.
- **High AI coding-agent velocity & verifiability:** FastAPI + Jinja2 + HTMX + Tailwind produces clean, readable diffs that are directly testable with `pytest` without spinning up a headless browser for every route test.
- **Clean boundaries for downstream ADRs:** Naturally fits server-side session auth (`ADR-005`), Cloud Scheduler OIDC endpoints (`ADR-008`), and embedded responsive charts fed by FastAPI JSON endpoints (`ADR-010`).

### Negative / Trade-offs
- **Less instantaneous client-side UI state than a React SPA:** Server-driven interactions (table sorts/filters, backtest reruns) incur a lightweight ~150–180 ms round-trip to `us-west1` (unless supplemented by small vanilla JS snippets).
- **Small template/CSS maintenance surface:** Unlike pure-Python UI frameworks, views live in Jinja2 HTML templates with Tailwind utility classes and a compiled CSS build step.
- **No static type checking inside Jinja2 templates:** While FastAPI route handlers and view-model dataclasses/Pydantic schemas are checked by `mypy --strict`, template variable mismatches must be caught by `pytest` route rendering tests (using Jinja2 `StrictUndefined` in tests/dev to fail loudly).

## Revisit when
- Interactive workflows (such as complex multi-parameter backtesting dashboards or heavy client-side portfolio modeling) outgrow HTMX partials and small JS snippets enough to justify introducing a React/TypeScript SPA frontend.
- HTMX round-trip latency to `us-west1` feels sluggish for frequent interactive filtering/sorting on mobile.
- Template/UI complexity grows to a point where end-to-end browser testing (e.g., Playwright in CI) becomes necessary alongside `pytest` HTTP tests.
