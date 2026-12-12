# ADR-013: Staging-to-Production Immutable Digest Promotion

## Status
Accepted (supersedes `ADR-003` Decision item 4 push-to-`main` single-service auto-deploy)

## Context
`ADR-003` originally adopted a single-step GitHub Actions deployment triggered directly on push to `main` after CI passes. Under Delivery Governance `G4` (Release Manager approval of every production release) and `G7` (one immutable container artifact deployed to staging first, smoke-checked, and promoted to production only after explicit Release Manager approval with tested rollback), pushing directly from `main` to production without a staging verification and human promotion checkpoint is insufficient.

Additionally, `Jomaries777/my-app` is currently hosted as a **private repository on GitHub Free** (keeping baseline cost at PHP 0/month). GitHub Free private repositories do not provide native branch protection or GitHub Environment required-reviewer gates without upgrading to GitHub Pro or making the repository public. The promotion design must enforce a real human Release Manager gate at PHP 0/month on GitHub Free while remaining directly compatible with GitHub Environment `production` gates if the repository later becomes public or upgrades to GitHub Pro.

## Constraining requirements
- **G7 (One path to production):** Build one immutable container image (`uv` `Dockerfile`) in GitHub Actions, push it to `us-west1` Artifact Registry, deploy that exact digest (`@sha256:...`) to staging first with a smoke check, promote the identical digest to production only after explicit human Release Manager approval, and maintain a tested Cloud Run traffic revision rollback.
- **Zero extra GCP cost (`ADR-003`, `ADR-007`):** Keep both staging and production scale-to-zero (`min-instances=0`, `max-instances=1`, `timeout=600s` per `ADR-007`/`ADR-008`) in `us-west1` inside GCP Always-Free tiers (PHP 0/month baseline; Artifact Registry automatic cleanup keeping `< 0.5 GB`).
- **Keyless WIF & least-privilege IAM (`ADR-003`):** Authenticate all staging and production deploy/promotion workflows via GitHub Actions Workload Identity Federation scoped to this repository and `main`.

## Decision
Supersede `ADR-003` Decision item 4 with a **two-stage immutable-digest promotion workflow**:

1. **Build & Staging auto-deploy (on push to `main` after CI `quality` passes):**
   - Build the single multi-stage `uv` `Dockerfile` image once in GitHub Actions and push it to `us-west1` Artifact Registry.
   - Capture the immutable image digest (`us-west1-docker.pkg.dev/<project>/<repo>/my-app@sha256:<digest>`).
   - Deploy that exact digest to a scale-to-zero Cloud Run **staging** service (`my-app-staging`, `min-instances=0`, `max-instances=1`, `timeout=600s`, `us-west1`).
   - Run an automated post-deploy smoke check (`GET /health` returning `200 OK`) against staging; fail the workflow if staging does not pass.
2. **Production promotion (explicit human Release Manager gate):**
   - Promote the exact staging-verified `@sha256:<digest>` (never rebuilding) to the production Cloud Run service (`my-app`, `min-instances=0`, `max-instances=1`, `timeout=600s`, `us-west1`) via a dedicated human-triggered `workflow_dispatch` promotion workflow (taking the verified image digest + explicit confirmation input) — and additionally attach a GitHub Environment `production` required-reviewer gate if/when the repository is public or on GitHub Pro.
   - Run a post-promotion `/health` smoke check against production.
3. **Tested Cloud Run revision rollback:**
   - Retain at least the previous healthy Cloud Run revision on production (alongside Artifact Registry's automatic cleanup policy keeping the last 2–3 manifests under 0.5 GB).
   - Provide and test a documented one-command rollback (`gcloud run services update-traffic my-app --region=us-west1 --to-revisions=<previous-revision>=100`) during Phase 4 CI/CD verification.

## Consequences
### Positive
- Satisfies `G4` and `G7` without contradicting `ADR-003` or relying on an informal `ASSUMPTION`.
- Enforces an authentic human Release Manager gate on both GitHub Free private repositories (`workflow_dispatch`) and GitHub Pro/public repositories (GitHub Environment `production`).
- Zero additional GCP cost: a scale-to-zero Cloud Run staging service sitting idle costs PHP 0/month in `us-west1`.

### Negative / Trade-offs
- Adds one extra scale-to-zero Cloud Run service (`my-app-staging`) and a manual promotion step after merging to `main`.
- Requires syncing non-secret runtime config / staging env vars alongside production in the deploy workflow (staging must remain isolated from live production Firestore/email side effects or use a staging namespace/dry-run config as defined in Phase 4).

## Revisit when
- The repository becomes public or upgrades to GitHub Pro (enable native GitHub branch protection on `main` and GitHub Environment `production` required-reviewer protection in addition to `workflow_dispatch`).
- Staging requires a separate GCP project for strict Firestore data isolation rather than a staging service/namespace.
