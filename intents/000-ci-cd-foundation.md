# Intent 000: CI/CD Foundation

- **ID:** `000-ci-cd-foundation`
- **Status:** Accepted *(Product Owner approved 2026-12-12)*
- **Risk level:** `higher-risk` *(controls what reaches production, security/supply-chain gates, cloud OIDC auth, and deployment/rollback workflows; C4 infrastructure — Claude lane, conductor mode, every line read by the human)*
- **Roadmap status:** Prerequisite (Phase 4 — mandatory before Feature `001`, not a product roadmap feature)
- **Governing references:** `docs/brief.md`, `docs/decisions/ADR-003-gcp-packaging-cloud-run-and-secrets.md`, `docs/decisions/ADR-013-staging-to-production-digest-promotion.md`, `docs/decisions/ADR-004`–`ADR-012`, `.specify/memory/constitution.md` (`G1`–`G8`), `AGENTS.md`, `REVIEW.md`, `.github/workflows/pr.yml`, `.github/workflows/evals.yml`, `.github/dependabot.yml`, `pyproject.toml`

---

## Problem

No product feature work (`001`–`012`) may start until the CI/CD foundation is built and proven end-to-end. Today the repository has only the bootstrap PR checks in `.github/workflows/pr.yml` (`quality`, `spec-checks`, `new-dependency-justification`, `commit-identity`, `branch-policy`), harness evals in `.github/workflows/evals.yml`, and weekly Dependabot updates in `.github/dependabot.yml`.

Without a complete CI/CD foundation:
- Agent-written code on early features risks merging without automated secret scanning, dependency vulnerability auditing, static security analysis (CodeQL), independent cross-vendor AI review against `REVIEW.md`, or the constitutional `G1`/`G3` intent/spec and traceability checks.
- There is no multi-stage `uv` container build, SBOM, container image scan, or immutable-artifact deployment path to GCP `us-west1` Cloud Run (`ADR-003`, `ADR-013`).
- Production approval gates (`G4`, `G7`) and Cloud Run traffic revision rollback have not been proven or rehearsed before valuable portfolio logic or data exists, and Feature `001` (the walking skeleton) cannot validate its first deploy through the real pipeline.

---

## Proposed outcome

Deliver and prove the mandatory Phase 4 CI/CD pipeline across all four tiers on a **public GitHub repository (`Jomaries777/my-app`, PHP 0/month)**, adapted to our GCP `us-west1` Cloud Run hosting architecture (`ADR-003`, `ADR-013`) with **separate staging and production GCP projects** — provisioning the staging GCP project now and using `my-app-staging` as the **placeholder production target** during Phase 4 until all foundational features are delivered and verified on staging:

### 1. Pull request tier (fast, target < ~10 min)
- Retain the existing setup checks in `.github/workflows/pr.yml`: `quality` (`uv sync --frozen`, `ruff check`, `ruff format --check`, `mypy`, `pytest -q -n auto` with ≥85% overall and ≥95% `src/my_app/domain/` branch coverage), `spec-checks` (`scripts/check-routing.sh`, `scripts/req-check.sh`), `new-dependency-justification`, `commit-identity`, and `branch-policy` (plus `.github/workflows/evals.yml` on harness/workflow/Dockerfile changes).
- Add **secret scanning** (`gitleaks`).
- Add **dependency auditing** (`dependency-review-action` and/or `pip-audit`).
- Add **CodeQL (Python)** static security analysis (native public-repo code scanning + SARIF upload).
- Add **independent AI review against `REVIEW.md`** powered by **Anthropic Claude** using a dedicated, spend-capped CI-only API key (`ANTHROPIC_CI_REVIEW_API_KEY`). Per `REVIEW.md` (*"Findings inform; they never approve or block on their own"*), the job posts advisory findings and exits `0` upon clean completion (failing only on runner/API/script errors).
- Add the two constitutional PR checks marked pending Phase 4 in `.specify/memory/constitution.md`:
  - **`G1` check:** Verify an accepted intent/spec exists before code PRs (honoring Constitution Section 4 small-change exemption).
  - **`G3` check:** Verify commit/PR-to-intent/task traceability.
- Configure **all PR checks above as required checks** via native GitHub branch protection on `main`.

### 2. Main branch tier (`push` to `main`)
- **Minimal Phase 4 HTTP health target:** Include a tiny, zero-dependency Python stdlib HTTP server (`http.server`) responding `200 OK` on the canonical health endpoint **`GET /health`** (matching `ADR-013` and `docs/roadmap.md`; replaced by FastAPI in Feature `001`) so real Cloud Run deploys, smoke checks, digest promotion, and rollback are proven end-to-end without introducing FastAPI early.
- **Immutable artifact build:** Build a single slim, non-root, multi-stage `uv` container image (`python:3.13-slim`, `uv sync --frozen --no-dev`, zero Node.js per `ADR-003`/`ADR-004`), push it to a single shared **`us-west1` Artifact Registry** (`us-west1-docker.pkg.dev/<staging-project>/<repo>/my-app`) tagged with the commit SHA, and capture its immutable **`@sha256:<digest>`** (`ADR-013`).
- **SBOM:** Generate and attach/store an SBOM for the built container image.
- **Image vulnerability scan:** Scan the built container image and fail **only on fixable `HIGH` or `CRITICAL` vulnerabilities**.
- **Deploy to staging:** Deploy that exact `@sha256:<digest>` to the **staging deploy target: GCP Cloud Run service `my-app-staging` in `us-west1`** inside a **dedicated staging GCP project** (`min-instances=0`, `max-instances=1`, `timeout=600s`, managed TLS `*.run.app` URL per `ADR-003`, `ADR-007`, `ADR-008`, `ADR-013`).
- **Smoke and health checks:** Run automated post-deploy checks (`GET /health` → `200 OK`) against `my-app-staging` and fail the workflow if staging does not pass.

### 3. Release tier (production promotion gate & rehearsed rollback)
- **Promote the exact same artifact:** On **`v*.*.*` tag** push, promote the **exact staging-verified `@sha256:<digest>`** (never rebuilding) into the **GitHub `production` Environment** protected by a **required human reviewer (Release Manager)**, driven entirely by environment-scoped variables (`GCP_PROJECT_ID`, `GCP_WIF_PROVIDER`, `GCP_DEPLOY_SA`, `CLOUD_RUN_SERVICE`):
  - **During Phase 4 & foundational feature development (placeholder target):** Point the `production` Environment at **`my-app-staging` in the staging GCP project** (`us-west1`) so the approval gate, immutable `@sha256:<digest>` promotion, post-deploy `GET /health` check, and rollback are proven end-to-end now at PHP 0/month before provisioning production.
  - **Once foundational features are verified on staging (real production target):** Provision the **separate production GCP project** (`us-west1`, Cloud Run service **`my-app`**, `min-instances=0`, `max-instances=1`, `timeout=600s`, pulling the identical `@sha256:<digest>` via cross-project `roles/artifactregistry.reader` IAM) and repoint the `production` GitHub Environment variables/secrets from `my-app-staging` to `my-app` via a small governed change.
- **Post-deploy checks:** Run automated `GET /health` (`200 OK`) smoke checks against the release target immediately after traffic shifts.
- **`rollback.yml` (rehearsed):** Provide a dedicated `rollback.yml` workflow (requiring `production` Environment approval) that shifts 100% of Cloud Run traffic back to a prior healthy revision (`gcloud run services update-traffic <service> --region=us-west1 --to-revisions=<previous-revision>=100`), verifies `GET /health`, and is **rehearsed end-to-end** before Phase 4 closes.

### 4. Scheduled tier
- Maintain **Dependabot** (`.github/dependabot.yml`) on a weekly schedule for `uv` and `github-actions` dependencies.

### 5. Cloud authentication & two-stage GCP bootstrap (`ADR-003`, `ADR-013`)
- **CI-to-GCP authentication:** All staging deploy, production promotion, and rollback workflows authenticate to GCP exclusively via **keyless OIDC using GCP Workload Identity Federation (WIF)**, using environment-scoped WIF providers and least-privilege deploy service accounts bound strictly to `Jomaries777/my-app` and authorized refs/environments (`staging` vs. `production`).
- **Two-stage, idempotent GCP bootstrap scripts/runbook:** Provide checked-in, human-executed `gcloud` bootstrap scripts separated cleanly by environment:
  1. **Stage 1 — Staging GCP project (executed in Phase 4):** Provision the **staging GCP project** in `us-west1` — shared Artifact Registry repository with automatic cleanup policy (keeping total billing-account storage `< 0.5 GB`), staging WIF pool/provider, least-privilege deploy & runtime service accounts, and Cloud Run service `my-app-staging` — and prove the full PR → `main`/staging → `v*.*.*` release (placeholder target) → `rollback.yml` pipeline end-to-end.
  2. **Stage 2 — Production GCP project (scripted in Phase 4, executed after foundational features are proven on staging):** Provision the **separate production GCP project** in `us-west1` — production WIF pool/provider, least-privilege deploy & runtime service accounts, cross-project `roles/artifactregistry.reader` binding on the shared Artifact Registry for the production Cloud Run service agent, and Cloud Run service `my-app` — then repoint the `production` GitHub Environment to `my-app`.

---

## Affected users and systems

- **Solo human owner (`@Jomaries777`):** Acts distinctly as Product Owner, Tech Lead, Code Owner, and Release Manager; makes `Jomaries777/my-app` public, runs Stage 1 GCP bootstrap now (and Stage 2 once foundational features are ready on staging), configures GitHub branch protection / Environments / secrets / spend-capped Anthropic CI key, reviews every line of this `C4` infrastructure PR, approves releases, and rehearses rollback.
- **Multi-agent workflow (`AGENTS.md`, `CLAUDE.md`, `REVIEW.md`):** Antigravity (`ORCH – Neon planner`, `C1`–`C2` lanes) and Claude Code (`C3`–`C4` implementation and review lanes). Every future feature PR (`001`–`012`) will be gated by this pipeline.
- **GitHub repository & Actions (`Jomaries777/my-app`, public):** Workflows under `.github/workflows/`, Dependabot (`.github/dependabot.yml`), GitHub Environments (`staging`, `production` with required reviewer), environment-scoped secrets/variables, branch protection on `main`, and CodeQL Security tab.
- **GCP `us-west1` infrastructure (`ADR-003`, `ADR-013`):**
  - **Staging GCP project (provisioned in Phase 4):** Shared `us-west1` Artifact Registry (with automatic cleanup policy), staging WIF pool/provider, staging deploy & runtime service accounts, and Cloud Run service `my-app-staging` (also serving as Phase 4's placeholder target for `production` release/rollback rehearsal).
  - **Production GCP project (provisioned via Stage 2 once foundational features are proven on staging):** Production WIF pool/provider, production deploy & runtime service accounts, cross-project Artifact Registry reader binding, and Cloud Run service `my-app`.
- **Container & minimal health boundary:** Root `Dockerfile` (multi-stage `uv` build) and zero-dependency stdlib HTTP `GET /health` responder in `src/my_app/` prior to Feature `001`.

---

## Constraints

- **Workflow hardening (mandatory):**
  - **Minimal permissions:** Every workflow and job declares the narrowest explicit `permissions:` block (`contents: read` by default; `id-token: write` only on OIDC deploy/promotion/rollback jobs; `security-events: write` only on CodeQL/SARIF upload jobs; `pull-requests: write` only on the advisory AI review job).
  - **Pinned Actions:** Every third-party GitHub Action is pinned to a full 40-character commit SHA (no mutable `@v*` or branch refs).
  - **Keyless cloud auth (no long-lived cloud keys):** CI authenticates to both staging and production GCP projects strictly via OIDC / Workload Identity Federation; static GCP service-account JSON keys are forbidden.
  - **Environment-scoped secrets & public-repo hygiene:** All cloud project IDs, WIF provider/SA identifiers, target Cloud Run service names, and runtime secrets are scoped to GitHub Environments (`staging`, `production`) and injected only inside ephemeral runners as Cloud Run env vars (`ADR-003`). Because the repository is public, zero secrets, personal emails, or private identifiers may be committed to Git or logged in workflow output.
  - **Separate API keys with spend limits per vendor:** The Anthropic Claude PR review job uses a dedicated CI-only `ANTHROPIC_CI_REVIEW_API_KEY` with a hard monthly spend limit, completely separate from runtime `GEMINI_API_KEY` (billing-disabled AI Studio project, `ADR-007`) and developer IDE credentials.
- **Agents never handle credentials:** Agents only author workflow YAML, `Dockerfile`, health stub, and bootstrap scripts referencing secret/variable names. Only the human creates API keys, runs live `gcloud` bootstrap/IAM commands, toggles repo visibility/branch protection, or populates GitHub Secrets/Variables.
- **One artifact promoted through every environment (`G7`, `ADR-013`):** The container image is built once on `main`, pushed to the single shared `us-west1` Artifact Registry, deployed to `my-app-staging` by immutable `@sha256:<digest>`, and promoted to the `production` target (`my-app-staging` placeholder initially; `my-app` in the separate production GCP project via cross-project pull IAM once provisioned) using that identical `@sha256:<digest>` — never rebuilt on release.
- **Strict project-level staging isolation:** When production is provisioned in Stage 2, staging (`my-app-staging`) and production (`my-app`) run in separate GCP projects so Firestore, GCS, Cloud Scheduler, Cloud Tasks, and email integrations remain completely isolated at the IAM/project boundary.
- **Budget & Always-Free ceiling (`docs/brief.md`, `ADR-003`, `ADR-007`, `ADR-013`):** Total combined operating cost (including Anthropic CI review spend cap) must remain **≤ PHP 500/month** (PHP 0/month GCP/GitHub baseline). Cloud Run services stay scale-to-zero (`min-instances=0`, `max-instances=1`, `timeout=600s`) in `us-west1`, and the single shared Artifact Registry uses automatic cleanup to stay under the billing account's `0.5 GB` free tier.
- **Governance & safety (`AGENTS.md`, `REVIEW.md`, Constitution `G4`–`G8`):**
  - Infrastructure, pipelines, deployment, and secrets are `C4` (Claude lane, conductor mode, every line read by the human).
  - Separation of duties (`G5`): no agent or bot may push directly to `main`, approve/merge PRs, or approve/promote production releases.
  - All workflow/Dockerfile/harness changes must pass `.github/workflows/evals.yml` (`G8`).
  - Independent AI review findings are strictly advisory (`REVIEW.md`).

---

## Out of scope

Items from the **"Later"** column of the Phase 4 tier table and work deferred past Phase 4:
- **Pull request (Later):** Sharded tests and coverage ratchet as the test suite grows.
- **Main branch (Later):** Integration tests with service containers (specifically the Firestore Emulator contract-test job, introduced with Feature `002` per `ADR-006` and Constitution Section 3) and DAST against staging (deferred until there is a real web application surface to scan).
- **Release (Later):** Progressive delivery (canary or blue/green traffic splitting) and metric-based automatic rollback.
- **Scheduled (Later):** Nightly full test suite and flaky-test report, weekly cross-lane evals (`evals/run.sh`, Step 28 after Feature `001`), and scheduled full CodeQL scans.
- **Live execution of Stage 2 production GCP cutover:** Executing the production GCP project bootstrap and repointing the `production` GitHub Environment from the `my-app-staging` placeholder to real `my-app` is deferred until all foundational features are delivered and verified on staging.
- **Product features & feature-specific GCP services:** FastAPI + Jinja2 + HTMX + Tailwind walking skeleton (`001`), Google OAuth2 / Firestore sessions (`002`), GCP Billing Budget Pub/Sub webhook (`003`), Cloud Scheduler / Cloud Tasks scan orchestration (`009`), Resend email delivery (`010`), and the `backtest-worker` Cloud Run Job deployment step (`012` / `ADR-012`).

---

## Open questions

None — all open questions resolved by the Product Owner:
1. **GitHub visibility & release gate:** Make `Jomaries777/my-app` **public** (PHP 0/month) to unlock native branch protection (required PR checks), native CodeQL (Python), `dependency-review-action`, and native GitHub Environment `production` required-reviewer protection on `v*.*.*` tag releases.
2. **GCP targets & rollout timing:** Provision only the **staging GCP project** (`my-app-staging` + shared `us-west1` Artifact Registry + staging WIF) during Phase 4, pointing the `production` Environment and `rollback.yml` at **`my-app-staging` as the placeholder production target** to prove the approval gate, digest promotion, and rollback now. Execute the Stage 2 bootstrap for the separate production GCP project (`my-app`) and repoint the `production` Environment once foundational features are delivered and verified on staging.
3. **Independent AI PR review:** Use **Anthropic Claude** with a dedicated, spend-capped CI-only API key (`ANTHROPIC_CI_REVIEW_API_KEY`), posting advisory `REVIEW.md` findings and exiting `0` upon clean completion.
4. **Health endpoint & Phase 4 container target:** Standardize on **`GET /health`** (matching `ADR-013` and `docs/roadmap.md`), served by a minimal zero-dependency Python stdlib HTTP server (`http.server`) in Phase 4 until Feature `001` introduces FastAPI.
5. **Staging isolation:** Use a **separate GCP project for staging** for complete IAM/Firestore/GCS isolation, with separate per-project WIF bindings and cross-project `roles/artifactregistry.reader` IAM on the single shared `us-west1` Artifact Registry so production promotes the exact same `@sha256:<digest>` under the 0.5 GB billing-account free tier.
6. **Constitutional `G1` & `G3` PR checks:** Include both the `G1` (accepted intent/spec check) and `G3` (commit/PR-to-intent/task traceability check) automated PR checks in `000-ci-cd-foundation`.
