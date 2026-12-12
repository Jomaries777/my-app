# Constitution Draft: PSEi Portfolio Advisor

This document is the input for `/speckit-constitution`. Every rule is written so a reviewer can check a PR directly against it. Each rule appears in one place only. Agent execution hygiene (commit identity, staging, lock usage, never using `--no-verify`, never pushing, escalation, and asking before adding dependencies) lives in `AGENTS.md` (and lane-specific rules in `CLAUDE.md`) and is referenced rather than repeated here.

---

## 1. Python Stack & Code Quality

Exact tooling and configuration from `pyproject.toml` are fixed and non-negotiable:

1. **Runtime & package management:** Python `>=3.13` (pinned in `.python-version`), managed exclusively with `uv` (`uv_build>=0.13.12,<0.14.0` build backend) and `uv.lock` (`uv sync --frozen` in CI and Docker). Application code lives in `src/my_app/`; tests live in `tests/`.
2. **Linting & formatting:** `ruff` (`target-version = "py313"`, `line-length = 100`, `select = ["E", "F", "W", "I", "B", "UP", "SIM"]`, `extend-exclude = [".specify", ".agents"]`). Both `uv run ruff check .` and `uv run ruff format --check .` must exit `0`.
3. **Strict static typing:** `mypy` with `python_version = "3.13"`, `strict = true`, `files = ["src", "tests"]`. Zero untyped public functions, zero unapproved `# type: ignore` suppressions without an explanatory error code and reason; `uv run mypy` must exit `0`.
4. **Testing & coverage runner:** `pytest` (`testpaths = ["tests"]`, `addopts = "-ra"`), parallelized with `pytest-xdist` (`-n auto`) and measured with `pytest-cov` (`source = ["src"]`, `branch = true`).
   - `ASSUMPTION:` Once Feature 001 (walking skeleton) is merged, enforce a minimum branch/line coverage threshold of **≥ 85%** across `src/my_app/` and **≥ 95%** on deterministic domain modules (trading rules, sizing/DragonFi fees, ledger replay, grounding verifier, budget guard) via `pyproject.toml` / CI.
5. **Dependency approval & justification:** Any PR that modifies `pyproject.toml` or `uv.lock` must follow `AGENTS.md` (human approval + `uv add`, never hand-edit `uv.lock`) and include a `## New dependencies` PR description section naming each package, why it is needed, and its PyPI link (enforced by `.github/workflows/pr.yml` `new-dependency-justification`).

---

## 2. Architecture (Accepted `ADR-001` – `ADR-012`)

Every PR must conform to the accepted ADRs in `docs/decisions/`:

1. **Market, fundamental & corporate-action data (`ADR-001`):**
   - Source PSEi 30 constituents from `frames.pse.com.ph/indices`, company directory/sectors/`cmpy_id`, standardized financial tables, dividends/rights, and filing links from `edge.pse.com.ph`, and multi-year historical EOD backfill/cross-check from `yfinance` (`PSEI.PS`, `*.PS` with `repair=True`).
   - Isolate all upstream fetchers behind typed Python `Protocol` interfaces, apply polite throttling and explicit unit-scaling parsing (PHP vs. thousands/millions/billions), and support audit-logged manual overrides in the UI.
   - No paid market-data APIs and no headless browser (Playwright/Chromium) unless an ADR supersedes `ADR-001`.
2. **News ingestion & outage detection (`ADR-002`):**
   - Use three lightweight adapters (`pse_edge`, `rss`, `google_news_rss` for `en-PH` and `tl`) behind a `NewsSourceAdapter` protocol, backed by a Firestore-configurable source/alias registry (editable in Settings UI) and a rolling 7-day normalized cache with best-effort article lead fetching.
   - Enforce tiered/quorum outage detection: mark news `UNVERIFIED` (blocking `BUY`) if Tier 1 (`pse_edge`) fails or enabled Tier 2 sources drop below quorum; surface a warning banner if a single secondary publisher fails.
3. **GCP packaging, deployment & secrets (`ADR-003`):**
   - Package Python 3.13 / `uv.lock` as a single slim multi-stage `Dockerfile` (non-root user, zero Node.js, < 0.5 GB Artifact Registry storage with automatic cleanup policy) deployed to **`us-west1`**.
   - Run Cloud Run Service scale-to-zero (`min-instances=0`, `max-instances=1`, timeout `600s` per `ADR-007`/`ADR-008`) with least-privilege IAM for Firestore/GCS.
   - Authenticate GitHub Actions via keyless Workload Identity Federation (WIF); inject runtime secrets from GitHub Actions Secrets as Cloud Run env vars. Code must **never** log environment variables, secret strings, cookies, or auth headers.
4. **Web framework & responsive UI (`ADR-004`, `ADR-010`):**
   - Build server-rendered stateless HTML with **FastAPI** + **Jinja2** (autoescape enabled; `StrictUndefined` in dev/tests) + vendored **HTMX** + **Tailwind CSS** compiled via standalone CLI (zero Node.js / `package.json`).
   - Render all financial and portfolio time-series charts using vendored **TradingView Lightweight Charts** (~45 KB) fed by typed FastAPI JSON endpoints, cleanly re-initialized on `htmx:afterSwap` and `ResizeObserver`.
5. **Authentication, sessions & internal endpoints (`ADR-005`):**
   - Protect all browser routes with default-deny server-side Google OAuth2/OIDC (`authlib`, `openid email profile` scopes only), strictly enforcing `email_verified is True` and `email.lower() == ALLOWED_EMAIL.lower()`.
   - Persist 30-day sessions in Firestore using SHA-256 hashed opaque tokens (`HttpOnly`, `Secure`, `SameSite=Lax` cookies), per-session CSRF verification on all state-changing browser routes, HTMX `401` + `HX-Redirect: /login` expiry handling, and one-click *"Log out all devices"*.
   - Mount all machine-triggered endpoints under `/internal/*` and authenticate exclusively via Google-signed OIDC ID tokens (`google.oauth2.id_token.verify_oauth2_token`) checking signature, audience, and exact invoker service account (`scheduler-invoker`, `tasks-invoker`, `pubsub-invoker`).
6. **Firestore data model, deterministic replay & GCS backups (`ADR-006`):**
   - Treat `trades`, `cashflows`, `corporate_actions`, `manual_overrides`, and append-only `audit_log` as the source-of-truth ledger; derive `portfolio_state/current` and yearly `equity_snapshots/{YYYY}` exclusively via a pure, deterministic Python replay engine protected by optimistic `version` transactions/batches.
   - Bucket time-series/cache collections (`market_eod/{ticker}_{YYYY}`, `fundamentals/{ticker}`, `news_cache/{YYYY-MM-DD}`, `scans/{scan_id}` + `scans/latest`, `sessions/{token_hash}`) to stay < 1% of Firestore Always-Free quotas and well under 1 MiB/document (asserted in serialization tests).
   - Never enable paid Firestore TTL, PITR, or managed backups; prune expired data app-side during daily scans and export rolling JSON ledger backups to the private `us-west1` GCS bucket (30-day lifecycle auto-delete) plus in-app JSON export.
7. **Budget hard-stop & quota guardrails (`ADR-007`):**
   - Operating costs must remain **≤ PHP 500/month** total (PHP 0/month baseline).
   - Isolate `GEMINI_API_KEY` inside a separate **billing-disabled** Google AI Studio project; enforce Firestore daily/monthly call ceilings (scans, Gemini calls, emails, backtest sweeps) and the OIDC-authenticated `POST /internal/budget-alert` Pub/Sub soft cutoff (≥ 60% budget → `cutoff_active = True`).
   - Any quota exhaustion, ceiling breach, or billing cutoff must fail closed: mark status `UNVERIFIED`, block all `BUY` recommendations, pause automated scans/Gemini/email, and keep holdings, stop-losses, and deterministic `SELL` warnings visible.
8. **Scan execution & fail-safe PSE calendar (`ADR-008`):**
   - Trigger 6:00 PM PHT (`0 18 * * 1-5`, `Asia/Manila`) scheduled scans via Cloud Scheduler and fire-and-forget manual re-scans via Cloud Tasks (`scan-queue`, `dispatchDeadline=600s`, `max_concurrent_dispatches=1`) against `POST /internal/scan`, guarded by a Firestore transactional lease lock (`scan_locks/active`) and `scheduled_email_sent_for_date` idempotency.
   - Compute PSE trading days via `holidays.financial_holidays("XPHS")` overlaid with Firestore `config/pse_calendar_overrides` (1-click Settings UI override) and optional PSE advisory check; never silently infer a holiday from missing EOD prices — fail safe to `STALE_DATA` and block `BUY`.
9. **Grounded Gemini classification (`ADR-009`):**
   - Use the official `google-genai` SDK behind a typed `NewsClassifier` protocol with configurable primary/fallback free-tier models, `temperature=0.0`, versioned prompts (`PROMPT_VERSION`), and Google Search / web tools disabled.
   - Never send personal portfolio holdings, cash, or trade sizes to Gemini Free Tier — prompts contain only public news/disclosures and public precomputed stock metrics.
   - Conserve quota via 0-article deterministic `CLEAR` short-circuit (when news quorum passed), Firestore content-hash caching (bypassable via *"Force refresh news AI"*), and 5–8 stock micro-batching.
   - Enforce Pydantic JSON Schema (`response_json_schema`) with `article_id`-indexed citations hydrated deterministically from Firestore plus deterministic catalyst-invariant and normalized numeric grounding checks; retry failing stocks once individually before marking only that stock `UNVERIFIED`.
10. **Daily email delivery (`ADR-011`):**
    - Send daily trading-day HTML + plain-text summaries via Resend HTTPS REST API (`httpx`, zero extra SDK) behind an `EmailSender` protocol using a revocable send-only `RESEND_API_KEY`.
    - Persist scans *before* sending email; email errors retry at most twice and fail non-blockingly (log + UI warning banner, never rolling back a scan).
11. **Historical backtesting (`ADR-012`):**
    - Store multi-year historical bundles and sweep artifacts (90-day GCS lifecycle) in `us-west1` GCS with lightweight summary/progress docs in Firestore (`backtest_runs/{run_id}`).
    - Execute single-configuration backtests inline in FastAPI (< 2s) and multi-parameter grid sweeps (≤ 200 combos/job) on an isolated **Cloud Run Job** (`backtest-worker`, sharing the same Docker image) using the **exact same pure-Python rule/sizing/fee/gap-down engine** as live scans.
    - Every backtest/sweep UI view and artifact must display survivorship-bias, no-retroactive-news, and fundamental-coverage disclaimers plus an in-sample/out-of-sample split for sweeps.
12. **Deterministic domain purity:**
    - Trading rules (`BUY`/`HOLD`/`SELL`), DragonFi fee math (`0.295%` buy / `0.395%` sell), PSE tick/board-lot snapping, ratcheting trailing stops (`[7%, 10%]`), drawdown pause/resume (`8%`/`5%`), overnight gap-down fills, ledger replay, and citation/numeric verifiers must live in pure, side-effect-free Python modules with zero network, Firestore, or FastAPI imports.

---

## 3. Testing Requirements

1. **Acceptance coverage:** Every acceptance scenario in `specs/<feature>/spec.md` must have at least one automated `pytest` test before the feature PR is ready for merge.
2. **REQ-ID traceability in tests:** Every `REQ-###` identifier in `specs/<feature>/spec.md` must appear in the test function name or docstring of the test(s) that verify it (verified by `scripts/req-check.sh`).
3. **TDD for domain logic:** All deterministic domain modules (Section 2.12) must be developed test-first (failing test written before production code), covering boundary cases (PSE tick boundaries, minimum board-lot downgrades, exact 15%/30% cap trims, 8%/5% drawdown hysteresis, overnight gap-down fills, stock splits/dividends/rights, unit-scale multipliers, Tagalog/English numeric normalization).
4. **Two-tier persistence testing (`ADR-006`):**
   - Default `uv run pytest -q -n auto` must run 100% pure-Python using typed `InMemory*` fakes and HTTP fixtures — zero live network calls, zero Java/Docker dependencies, and safe under `pytest-xdist`.
   - Repository contract tests must run against the official **Firestore Emulator** in CI once Firestore repositories are introduced (`Feature 002+`), ensuring `InMemory*` and `Firestore*` implementations never diverge.
5. **Security & template safety tests:** Every protected browser route must have tests asserting `401`/redirect when unauthenticated, `403` for non-allowlisted emails, and rejection on missing/invalid CSRF tokens; every `/internal/*` route must assert rejection on missing/invalid/wrong-audience/wrong-SA OIDC tokens; all HTML routes must render under Jinja2 `StrictUndefined`.
6. **External parser & prompt fixtures:** Every PSE Edge / `frames.pse.com.ph` / RSS / Google News parser and Gemini grounding verifier must be tested against saved anonymized HTML/XML/JSON fixtures (including malformed/empty/paywalled inputs and English + Tagalog catalyst/noise cases).

---

## 4. Spec-First Change Rule & Small-Change Exemption

1. **Spec-first default:** Every behavioral change follows the gated Spec Kit workflow: `intents/` → `specs/<feature>/spec.md` → `plan.md` → `tasks.md` + `routing.md` → implementation → `/speckit-converge` → cross-vendor review → merge.
2. **Small-change exemption:** A change may bypass creating a new `specs/<feature>/` folder **only if ALL of the following hold**:
   - Estimated and actual effort is **under 30 minutes**, **and**
   - It modifies **fewer than 3 files** (excluding `tests/` regression additions only if total touched files remain < 3; `ASSUMPTION:` count all non-generated files in the diff toward the < 3 file cap), **and**
   - It does **not** alter public/internal HTTP contracts, authentication/CSRF/OIDC boundaries, trading/sizing/fee/stop math, budget/quota guardrails, Firestore schemas, or agent/harness configuration files.
   - Exempt changes must still obey G6 (failing test first for bug fixes), pass all CI checks (`quality`), and receive human CODEOWNERS approval (G4).

---

## 5. Living Specs

Long-lived system contracts that span multiple roadmap features must be maintained as **living specs** updated in the same PR whenever their behavior changes (so current truth never has to be reconstructed from older feature specs):

- `ASSUMPTION:` Living specs live in `docs/specs/` (created as each area is first implemented) and are referenced by feature `spec.md` files.

Areas requiring living specs:
1. **Trading rules, risk sizing, PSE ticks/board lots & DragonFi fee math** (covers `brief.md` deterministic rules and `ADR-012` shared backtest engine).
2. **Portfolio ledger, corporate-action adjustments & historical recalculation** (`ADR-006`).
3. **Authentication, sessions, CSRF & `/internal/*` OIDC security boundary** (`ADR-005`).
4. **Data ingestion contracts, citation schemas & `STALE_DATA` / `UNVERIFIED` state machine** (`ADR-001`, `ADR-002`, `ADR-008`, `ADR-009`).
5. **Budget ceilings, billing cutoff & quota circuit-breaker rules** (`ADR-007`).

---

## 6. Multi-Agent Orchestration & Routing

Executor behavioral rules (commit identity, staging, spec/test locks, never bypassing hooks, never pushing, stopping after two verification failures, and asking before adding dependencies) are defined in `AGENTS.md` (and `CLAUDE.md` for Claude Code) and apply to every agent.

1. **Orchestration:** **Neon** (Antigravity orchestrator preset `ORCH – Neon planner` in `docs/harness.md`) owns Phase 0, Spec Kit specification/planning/tasking/routing, `/speckit-converge`, and escalation triage.
2. **Task & lane discipline:** Executors implement strictly from `specs/<feature>/tasks.md` and `specs/<feature>/routing.md`. Every `T###` task must appear exactly once in `routing.md` with a complexity level (`C1`–`C4`) and lane (`antigravity` or `claude`).
3. **Complexity routing policy:** All **`C3` and `C4`** tasks (e.g., auth/OIDC security boundaries, deterministic financial/replay math, Firestore transactions, Gemini grounding verifier, budget hard-stop logic) **must** be routed to **Claude Code (`claude` lane)** (`scripts/check-routing.sh`). `C1` and `C2` tasks go to `antigravity` (with `claude` allowed for `C2` overflow).
4. **Cross-vendor review:** Every non-trivial PR is reviewed in a fresh session by the **other vendor** against `REVIEW.md` (Antigravity-authored work reviewed by Claude Code `REVIEW – Claude goldfish`; Claude Code-authored work reviewed by Antigravity/Neon). Review findings inform the human approver and never approve or merge on their own.

---

## 7. Delivery Governance (from Anthropic's AI-Native SDLC Playbook)

`ASSUMPTION:` Because this is a solo personal project (`docs/brief.md` line 6), the solo author serves as Product Owner, Tech Lead, Code Owner, and Release Manager, exercising each approval as a distinct explicit human checkpoint (and replacing the placeholder `@yourname` in `.github/CODEOWNERS` with their actual GitHub username during Phase 4).

- **G1 — Gated flow:** No `plan.md` is written without an accepted intent (`intents/`) and `spec.md`; no production code is written without approved `tasks.md` and `routing.md` (except qualifying Section 4 small changes).
  - **Enforced by:** `scripts/check-routing.sh` in `.github/workflows/pr.yml` (`spec-checks` job), human approvals via `.github/CODEOWNERS` on `/intents/` and `/specs/`, and `spec-lock` in `.githooks/pre-commit` + `.claude/hooks/guard.sh`; automated CI check verifying accepted intent/spec status before code PRs (pending: CI/CD foundation, Phase 4).

- **G2 — Fixed scope:** Implementation never expands or alters scope; any discovered scope or requirement change stops implementation, hands back to Neon, and flows back through `spec.md` → `plan.md` → `tasks.md` + `routing.md` before coding resumes.
  - **Enforced by:** `spec-lock` in `.githooks/pre-commit` and `.claude/hooks/guard.sh` (blocks edits to `specs/*` except `tasks.md` ticks, `intents/`, `.specify/memory/constitution.md`, `AGENTS.md`, and `CLAUDE.md` while locked), plus cross-vendor Spec Compliance Pass 1 in `REVIEW.md`.

- **G3 — Traceability:** Every behavior change traces end-to-end: `intent → REQ-ID → task (T###) → commit → PR`.
  - **Enforced by:** `scripts/req-check.sh` in `.github/workflows/pr.yml` (`spec-checks` job, checking every `REQ-###` in `spec.md` is referenced in `tests/` or `src/`), plus PR template / commit-to-intent/task traceability check in CI (pending: CI/CD foundation, Phase 4).

- **G4 — Human approvals:** The product owner accepts intents and specs; the tech lead approves plans and routing; a code owner approves every merge to `main`; the release manager approves every production release.
  - **Enforced by:** `.github/CODEOWNERS` + GitHub branch protection requiring code-owner review on `main` (pending: GitHub repository protection setup, Phase 4) and GitHub Environment `production` required-reviewer approval gate (pending: CI/CD foundation, Phase 4).

- **G5 — Separation of duties:** No agent, bot, or automated identity may approve PRs, merge to `main`, promote to production, or bypass branch protection or git hooks.
  - **Enforced by:** `.claude/hooks/guard.sh` (blocks `--no-verify`, `core.hooksPath`, and lock tampering), `REVIEW.md` (advisory-only reviews), and GitHub branch protection + Environment rules restricting approvals/merges/releases strictly to the human repository owner (pending: GitHub repository protection & CI/CD foundation, Phase 4).

- **G6 — Tests first:** Every bug fix starts with a failing automated regression test before touching production code; tests are never weakened, skipped, or deleted to make a change pass.
  - **Enforced by:** `test-lock` in `.githooks/pre-commit` and `.claude/hooks/guard.sh` (blocks editing `tests/`, `conftest.py`, `test_*.py`, `*_test.py` while active during a fix), `.github/workflows/pr.yml` (`quality` job running `uv run pytest -q -n auto --cov --cov-report=term-missing`), and `REVIEW.md` Pass 5 (*"Tests weakened, skipped, or deleted"*).

- **G7 — One path to production:** Every change ships exclusively through the CI/CD pipeline as one immutable container artifact (`uv` `Dockerfile` image digest in `us-west1` Artifact Registry), deployed to staging first, promoted to production only after release-manager approval, with a tested rollback (Cloud Run traffic revision rollback).
  - `ASSUMPTION:` Refines `ADR-003`'s initial push-to-`main` auto-deploy into auto-deploying the built digest to a scale-to-zero Cloud Run staging service/revision first and promoting that exact immutable digest to production only after human release-manager approval in GitHub Actions (keeping GCP spend at PHP 0/month in `us-west1`).
  - **Enforced by:** GitHub Actions staging→production deploy workflow with immutable image digest promotion, smoke-check gate on staging, GitHub Environment `production` manual approval, and documented/tested Cloud Run revision rollback (pending: CI/CD foundation, Phase 4).

- **G8 — Enforced, not just written:** Every constitutional invariant that must always hold is backed by an automated hook, script, or CI check; any change to agent configuration (`AGENTS.md`, `CLAUDE.md`, `REVIEW.md`, `.specify/memory/constitution.md`, `.agents/skills/`, `.claude/`, `.githooks/`, `scripts/`, routing rubric) must pass the eval suite in `evals/`.
  - **Enforced by:** `.github/CODEOWNERS` on all harness/governance paths, `.githooks/pre-commit`, `.claude/hooks/guard.sh`, `.github/workflows/pr.yml` (`quality`, `spec-checks`, `new-dependency-justification`), and automated `evals/` CI workflow on agent-config changes (pending: Step 28).
