# ADR-003: GCP Packaging, Cloud Run Deployment & Secrets Management

## Status
Accepted

## Context
PSEi Portfolio Advisor is a solo personal Python 3.13 web app managed with `uv` and CI-tested with GitHub Actions (`pytest`, `ruff`, `mypy`), hosted on GCP Cloud Run alongside Cloud Scheduler and Firestore. Because the app serves one user once daily plus a single scheduled scan per PSE trading day, it sits idle > 99% of the time and must stay within the project's strict ≤ PHP 500/month combined budget (preferring \$0/month Always-Free tiers by default).

Several GCP free-tier mechanics constrain region, build, container storage, and secret storage choices:
- **Region & egress:** Both `asia-east1` (Taiwan) and `us-west1` (Oregon) are Cloud Run Tier 1 and Firestore Always-Free regions (whereas `asia-southeast1` Singapore is Cloud Run Tier 2). However, Cloud Run's **1 GB/month free outbound internet egress** and Cloud Storage's **5 GB Always-Free** tier (potentially useful for `ADR-012` historical backtest datasets) apply only to US Always-Free regions (`us-west1`, `us-central1`, `us-east1`). `us-west1` (Oregon) is the closest region to the Philippines that qualifies for strict \$0.00/month across every relevant GCP service.
- **Artifact Registry:** Includes **0.5 GB/month free** across the billing account; without an automated cleanup policy, repeated container deployments accumulate storage fees.
- **Secret Manager:** Includes **6 active secret versions/month free** (both Enabled and Disabled versions count; only Destroyed versions are free), requiring explicit version destruction whenever secrets rotate unless an alternative secret-injection mechanism is used.
- **Lightweight runtime (`ADR-001` & `ADR-002`):** Pure Python HTTP ingestion (no Playwright/Chromium initially, and no paid market-data or news API keys) keeps container images small (~120–160 MB) and limits runtime secrets to 3–4 items (Google auth/session, Gemini API key, outbound email).

## Constraining requirements
From `docs/brief.md`, `pyproject.toml`, `AGENTS.md`, and proposed `ADR-001` / `ADR-002`:
- **Fixed runtime & tooling:** Python 3.13, `uv` (`uv_build`, `uv.lock`), `ruff`, `mypy` (`strict = true`), `pytest`, and GitHub Actions (`pyproject.toml` lines 9, 16–17; `AGENTS.md`).
- **Fixed GCP services:** Cloud Run, Cloud Scheduler (6:00 PM PHT daily scan), and Firestore (`docs/brief.md` lines 10, 12, 36).
- **Solo, scale-to-zero workload:** Single personal user on desktop/mobile browsers plus daily scheduled and manual scans (`docs/brief.md` lines 3, 6, 12).
- **Budget ceiling:** ≤ PHP 500/month across all operating costs combined, free tiers by default with a hard spending cap (`docs/brief.md` line 35).
- **Security & solo maintainability:** Personal portfolio data on a public Cloud Run endpoint requires least-privilege IAM and zero committed credentials, while staying simple enough for a solo developer targeting Q1 2027 (`docs/brief.md` lines 10, 36–38).

## My preferences
- **Familiarity & ops:** New to Docker, `gcloud` CLI, and Terraform/IaC — prioritize the cleanest, lowest-ops approach that AI coding agents maintain reliably.
- **Zero manual cleanup:** Avoid workflows that require manually pruning Artifact Registry images or manually destroying old Secret Manager versions on rotation.
- **Region priority:** Strictly Always-Free Tier 1 region (closest available to the Philippines) to keep GCP at PHP 0/month, accepting ~40–180 ms extra page latency for a once-a-day personal web app.
- **Deploy workflow:** Auto-deploy on push to `main` via GitHub Actions once CI checks pass.

## Options considered

| Option | Fit with requirements | My familiarity | Cost | Operational burden | AI coding agent fit | Lock-in risk |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **A. Multi-stage `uv` `Dockerfile` (GitHub Actions) + Artifact Registry (auto-cleanup) + Keyless WIF + GCP Secret Manager** | Strong security fit: deterministic Python 3.13 + `uv.lock` container, auto-pruned AR, keyless WIF, `us-west1` free tier, and strongest secret isolation (`--set-secrets`). | New to all; clean `Dockerfile` + GitHub Actions YAML + one-time `gcloud` bootstrap. | PHP 0/mo (if ≤ 6 active secret versions). | Low; AR cleanup is automatic, but Secret Manager requires destroying old versions on rotation to stay under 6 active versions. | Very high: standard `uv` `Dockerfile` + official Google GitHub Actions. | Low: standard OCI container; only WIF + Secret Manager wiring is GCP-specific. |
| **A2. Multi-stage `uv` `Dockerfile` (GitHub Actions) + Artifact Registry (auto-cleanup) + Keyless WIF + GitHub Secrets → Cloud Run Env Vars** | Best zero-maintenance fit: same deterministic `uv` container, auto-pruned AR, keyless WIF, and `us-west1` free tier, with zero Secret Manager version management. Trade-off: secret values appear in Cloud Run revision env vars (acceptable for a strictly solo GCP project). | New to all; simplest GCP footprint (one fewer GCP service to configure). | PHP 0/mo (even past 6 secrets). | Lowest: both AR cleanup (GCP automatic cleanup policy) and secret updates (edit in GitHub Secrets + re-run deploy) require zero manual GCP cleanup. | Very high: standard `uv` `Dockerfile` + GitHub Secrets + Cloud Run `--set-env-vars`. | Very low: standard OCI container + GitHub Secrets; no Secret Manager lock-in. |
| **B. Source-based deploy (`gcloud run deploy --source .` via Cloud Build + Buildpacks) + Keyless WIF + Secret Manager** | Good fit with hidden storage friction: requires cleanup policies on both AR and Cloud Build's auto-created GCS source bucket, and Buildpacks has weaker native `uv.lock` + Python 3.13 ergonomics. | New to all; Buildpacks errors are opaque to debug. | PHP 0/mo (with AR + GCS cleanup). | Low–Medium: extra GCS build bucket and Secret Manager version hygiene. | Medium–High: harder to debug Buildpacks internals than an explicit `Dockerfile`. | Medium: tied to Cloud Build + Buildpacks conventions. |
| **C. Terraform / OpenTofu IaC + Multi-stage `uv` `Dockerfile` + GitHub Secrets → Cloud Run Env Vars** | Strong declarative reproducibility, but unnecessary state/HCL complexity for a 1-service solo app. | New to all; steepest learning curve (HCL, remote state, drift). | PHP 0/mo (in `us-west1`). | High for a solo dev new to IaC (state management, provider upgrades, plan/apply loop). | High for HCL generation; medium for live state-drift handling. | Low–Medium: standard container + IaC inertia. |

## Decision
Adopt **Option A2: Multi-stage `uv` `Dockerfile` built in GitHub Actions + co-located `us-west1` Artifact Registry (automatic cleanup policy) + Keyless Workload Identity Federation (WIF) + GitHub Secrets injected as Cloud Run environment variables**:

1. **GCP region (`us-west1` — Oregon):** Co-locate Cloud Run, Artifact Registry, and Firestore (`ADR-006`) in **`us-west1`** to capture strict **\$0.00/month** Always-Free eligibility across Cloud Run Tier 1 compute, 1 GB/month North America outbound internet egress, Firestore, same-region free image pulls from Artifact Registry, and future 5 GB Cloud Storage Always-Free eligibility (`ADR-012`).
2. **Packaging (multi-stage `uv` `Dockerfile`):** Build a slim, deterministic container using `ghcr.io/astral-sh/uv` + `python:3.13-slim`, running `uv sync --frozen --no-dev` strictly from `uv.lock`, non-root runtime user, and minimal OS packages so each image stays well under ~160 MB.
3. **Artifact Registry with automatic cleanup policy:** Provision a regional Docker repository in `us-west1` and attach an **automatic Artifact Registry Cleanup Policy** once during bootstrap (e.g., keep only the 2 most recent tagged versions and auto-delete older/untagged manifests), keeping storage permanently under the **0.5 GB free tier** with zero manual pruning.
4. **CI/CD & keyless GCP auth (GitHub Actions + WIF) *(deploy trigger superseded by `ADR-013`)*:**
   - *(Superseded by `ADR-013`: pushes to `main` build one immutable digest and auto-deploy to scale-to-zero staging first, promoting that exact digest to production only after explicit human Release Manager approval; `max-instances=1` and `timeout=600s` per `ADR-007`/`ADR-008`.)*
   - Authenticate GitHub Actions to GCP via **Workload Identity Federation (WIF)** scoped strictly to this repository and the `main` branch (no long-lived service-account JSON keys).
   - Build and push the container image on GitHub-hosted Linux runners (with Docker layer caching) and deploy via `gcloud run deploy` using the default managed-TLS `*.run.app` URL, `min-instances=0` (scale-to-zero), `max-instances=1`, `timeout=600s`, and a dedicated least-privilege Cloud Run runtime service account (granting Firestore access via IAM with no static key).
5. **Secrets management (GitHub Actions Secrets → Cloud Run env vars):**
   - Store the 3–4 runtime secrets (Google auth/session credentials from `ADR-005`, Gemini API key from `ADR-009`, outbound email credentials from `ADR-011`) in **GitHub Actions Secrets** and inject them into Cloud Run on deploy via `--set-env-vars` / an env-vars file generated only inside the ephemeral runner.
   - Never commit `.env` files or secrets to Git, never log environment variables or config dicts, and keep the GCP project strictly single-owner (no external Viewer IAM bindings).
   - Rotating a secret requires only updating the GitHub Secret and re-running the deploy workflow — zero Secret Manager version cleanup.
6. **One-time GCP bootstrap:** Document and script the initial idempotent `gcloud` setup (APIs enabled, WIF pool/provider, deploy & runtime service accounts, Artifact Registry repo + cleanup policy, Cloud Run service) in a small checked-in bootstrap runbook/script rather than Terraform.

## Consequences
### Positive
- **PHP 0/month GCP baseline** across Cloud Run, Artifact Registry, Firestore, and outbound internet egress (within free quotas), leaving the entire PHP 500/month cap untouched.
- **Zero manual cleanup:** Artifact Registry prunes old images automatically via policy, and GitHub Secrets eliminates Secret Manager version-limit tracking and manual version destruction.
- **Minimal ops & high AI-agent ergonomics:** Standard 20–30 line `uv` `Dockerfile`, keyless OIDC deploy workflow, and reproducible local container runs (`docker build` / `docker run`).
- **Low lock-in:** Standard OCI image + GitHub Secrets can move to another container host easily if needed.

### Negative / Trade-offs
- **Weaker secret isolation than Secret Manager:** Secret values are visible in GCP Cloud Run revision configuration to anyone with Cloud Run Viewer permissions on the GCP project, and secret rotation requires triggering a Cloud Run redeploy.
- **No state-managed IaC:** Initial GCP project, IAM, WIF, and Artifact Registry setup relies on a documented `gcloud` bootstrap script rather than Terraform state; rare infra changes must be applied carefully and kept in sync with the script.
- **Slightly higher latency from PH (~150–180 ms in `us-west1` vs. ~40 ms in `asia-east1`):** Imperceptible for a conservative, once-a-day personal web app, but Firestore's region is permanent once created.

## Revisit when
- Anyone other than the solo author needs GCP project Viewer/Editor access, or secrets need zero-redeploy rotation/audit trails (migrate runtime secrets from GitHub Secrets env vars to GCP Secret Manager `--set-secrets`).
- `ADR-001` or `ADR-002` ever requires adding Playwright/Chromium to the container image (which could push image size above 0.5 GB and require adjusting Artifact Registry cleanup or budgeting ~\$0.05–\$0.10/month for extra storage).
- Page latency from the Philippines to `us-west1` feels noticeably sluggish during interactive use (though note Firestore region is permanent per database; migrating later requires a new project/database).
- Infrastructure grows beyond a single Cloud Run service + Scheduler + Firestore enough to justify adopting Terraform/OpenTofu.
