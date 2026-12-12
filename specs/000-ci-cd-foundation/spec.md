# Feature Specification: CI/CD Foundation

**Feature Branch**: `000-ci-cd-foundation`

**Created**: 2026-12-12

**Status**: Approved *(Product Owner approved 2026-12-12)*

**Input**: User description: "CI/CD foundation: every pull request is checked, every merge to main is built once and deployed to staging, and every release tag promotes that same artifact to production after human approval, with a rehearsed rollback."

**Accepted Intent**: `intents/000-ci-cd-foundation.md` *(Accepted 2026-12-12; every requirement below traces directly to this intent)*

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Pull Request Quality, Governance, and Security Gating (Priority: P1)

As the solo repository owner and any contributing implementation lane, every pull request targeting `main` must be automatically verified for code quality, specification governance, commit attribution, secret leakage, dependency vulnerabilities, static security issues, and independent advisory review before merge is permitted.

**Why this priority**: No product feature work may begin safely until every pull request is gated by automated quality, governance, and security checks enforced by branch protection on `main`.

**Independent Test**: Open test pull requests against `main` that exercise passing changes and deliberate violations (lint/coverage failure, unrouted task, missing dependency justification, invalid commit trailers, `spike/*` source branch, leaked secret, vulnerable dependency, missing accepted intent, missing task traceability, and governance harness modification) and observe each corresponding check status and merge block directly in the GitHub pull request Checks panel.

**Acceptance Scenarios**:

1. **Given** a pull request targeting `main` with valid formatting, linting, strict typing, and test branch coverage at or above required thresholds (`≥85%` overall and `≥95%` for deterministic domain modules when present), **When** the pull request checks run, **Then** `quality` passes in the GitHub pull request Checks panel. *(Covers REQ-001)*
2. **Given** a pull request targeting `main` that introduces a lint error, format drift, type error, failing test, or branch coverage below threshold, **When** the pull request checks run, **Then** `quality` fails in GitHub and the pull request cannot merge. *(Covers REQ-001, REQ-010)*
3. **Given** a pull request modifying a feature specification with an unrouted task or with all tasks ticked complete while a `REQ-###` lacks test coverage, **When** the pull request checks run, **Then** `spec-checks` fails in GitHub and the pull request cannot merge. *(Covers REQ-002, REQ-010)*
4. **Given** a PR that adds a dependency without a `## New dependencies` section, **When** the checks run, **Then** `new-dependency-justification` fails and the PR can't merge. *(Covers REQ-003, REQ-010)*
5. **Given** a pull request containing a commit authored by the agent identity that omits required attribution trailers (`Agent`, `Lane`, and either a properly routed `Task` or a human `Approved-by` on planning-only paths), or a human-authored commit carrying an `Agent` trailer, **When** the pull request checks run, **Then** `commit-identity` fails in GitHub and the pull request cannot merge. *(Covers REQ-004, REQ-010)*
6. **Given** a pull request opened from a `spike/*` branch targeting `main`, **When** the pull request checks run, **Then** `branch-policy` fails in GitHub and the pull request cannot merge. *(Covers REQ-005, REQ-010)*
7. **Given** a pull request modifying agent, governance, build-gate, or container configuration, **When** the pull request checks run, **Then** `harness-evals` executes automatically in GitHub and blocks merge if any guardrail evaluation fails. *(Covers REQ-006, REQ-010)*
8. **Given** a pull request modifying application or infrastructure code that does not qualify for the Small-Change Exemption and lacks a corresponding accepted intent and feature specification, **When** the pull request checks run, **Then** the `G1` gated-flow check fails in GitHub and the pull request cannot merge. *(Covers REQ-007, REQ-010)*
9. **Given** a pull request outside the Small-Change Exemption whose commits or pull request metadata do not trace to an accepted intent and approved task identifier, **When** the pull request checks run, **Then** the `G3` traceability check fails in GitHub and the pull request cannot merge. *(Covers REQ-008, REQ-010)*
10. **Given** a pull request containing a synthetic secret or credential pattern in its diff, **When** the pull request checks run, **Then** the secret scanning check fails in GitHub and the pull request cannot merge. *(Covers REQ-011, REQ-010)*
11. **Given** a pull request introducing a dependency with a known disallowed vulnerability, **When** the pull request checks run, **Then** the dependency vulnerability audit check fails in GitHub and the pull request cannot merge. *(Covers REQ-012, REQ-010)*
12. **Given** a pull request modifying Python source code, **When** the pull request checks run, **Then** the Python static security analysis check completes in GitHub, uploads results to GitHub Security Code Scanning, and fails the pull request if blocking security alerts are detected. *(Covers REQ-013, REQ-010)*
13. **Given** a pull request ready for review, **When** the independent AI review check runs cleanly, **Then** it posts advisory findings against the repository review checklist on the pull request and exits with a passing status so findings inform the human owner without blocking or approving merge on their own; if the runner, API, or review execution itself errors, the check fails visibly in GitHub. *(Covers REQ-009, REQ-029)*
14. **Given** native branch protection configured on `main`, **When** an agent or unapproved flow attempts to push directly to `main` or merge a pull request with any required check failing or pending, **Then** GitHub rejects the push or disables merging until all required checks pass. *(Covers REQ-010, REQ-030)*

---

### User Story 2 - Single Immutable Artifact Build, Supply-Chain Checks, and Staging Deployment (Priority: P1)

As the repository owner, every merge to `main` must build a single minimal, non-root container artifact containing the canonical health endpoint, generate its SBOM, scan the image for fixable high-severity vulnerabilities, deploy that exact immutable digest to the isolated staging service, and automatically verify service health.

**Why this priority**: Building once on `main`, verifying supply-chain hygiene, and automatically proving the exact artifact on staging is the foundation of the one-path-to-production delivery model.

**Independent Test**: Merge a verified commit to `main` and observe in GitHub Actions that one container image is built and pushed once with a recorded `@sha256:<digest>`, an SBOM artifact is generated, the image vulnerability scan passes, staging (`my-app-staging`) updates to that exact digest, and the post-deploy `GET /health` smoke check reports `200 OK`; separately verify failure halts via a vulnerable image test and a failing health endpoint test.

**Acceptance Scenarios**:

1. **Given** a clean commit merged to `main`, **When** the main-branch delivery pipeline runs, **Then** GitHub Actions builds one slim, non-root, zero-Node.js container image containing the minimal `GET /health` service, publishes it once to the shared `us-west1` container registry tagged with the commit SHA, and records its immutable `@sha256:<digest>` in the workflow run output. *(Covers REQ-014, REQ-015)*
2. **Given** a container image built on `main`, **When** supply-chain verification runs, **Then** a machine-readable SBOM is generated and retained or attached to the image/run in GitHub Actions before deployment proceeds. *(Covers REQ-016)*
3. **Given** a container image built on `main` whose vulnerability scan detects a fixable `HIGH` or `CRITICAL` vulnerability, **When** the image scan runs, **Then** the image scan check fails in GitHub Actions and the staging deployment job does not execute. *(Covers REQ-017)*
4. **Given** a container image built on `main` containing only `LOW`, `MEDIUM`, or unfixable vulnerabilities, **When** the image scan runs, **Then** the image scan passes in GitHub Actions and staging deployment proceeds. *(Covers REQ-017)*
5. **Given** an image that passes the SBOM and vulnerability scan gates, **When** the staging deployment job runs, **Then** GitHub Actions deploys that exact `@sha256:<digest>` to `my-app-staging` in the dedicated staging cloud project (`us-west1`, scale-to-zero `min-instances=0`, `max-instances=1`, `timeout=600s`, managed TLS) and records the deployed digest and revision in the run summary. *(Covers REQ-018)*
6. **Given** a newly deployed staging revision serving `GET /health` with `200 OK`, **When** the post-deploy smoke check runs, **Then** the smoke check passes in GitHub Actions and marks the staging deployment successful. *(Covers REQ-014, REQ-019)*
7. **Given** a staging deployment whose service fails to respond `200 OK` on `GET /health` (returns non-200 or times out), **When** the post-deploy smoke check runs, **Then** the smoke check fails in GitHub Actions, the workflow run is marked failed, and the artifact is visibly flagged as unhealthy in GitHub. *(Covers REQ-019)*

---

### User Story 3 - Human-Approved Production Release Promotion by Immutable Digest (Priority: P1)

As the Release Manager, pushing a semantic version release tag (`v*.*.*`) must pause for explicit human approval in the GitHub `production` Environment and, once approved, promote the exact staging-verified immutable container digest to the production target without rebuilding, followed by an automated health check.

**Why this priority**: Enforcing a human Release Manager gate and strict digest promotion ensures zero drift between what passed staging and what runs in production.

**Independent Test**: Push a `v*.*.*` tag referencing a staging-verified commit on `main`, observe the workflow pause at the GitHub `production` Environment approval prompt, test both rejecting the approval (confirming zero change) and approving the deployment (confirming the identical `@sha256:<digest>` deploys to the configured target and passes `GET /health`).

**Acceptance Scenarios**:

1. **Given** a `v*.*.*` release tag pushed for a staging-verified commit on `main`, **When** the release workflow starts, **Then** GitHub Actions pauses before deployment in the `production` Environment and requests explicit approval from the required human Release Manager reviewer. *(Covers REQ-020)*
2. **Given** a release workflow paused awaiting `production` Environment approval, **When** the Release Manager rejects the deployment request in GitHub, **Then** the promotion job does not execute, the workflow run terminates as rejected/cancelled, the production target remains untouched on its existing revision, and the rejection is recorded in GitHub's deployment history. *(Covers REQ-020)*
3. **Given** a release workflow paused awaiting `production` Environment approval, **When** the Release Manager approves the deployment in GitHub, **Then** GitHub Actions promotes the exact staging-verified `@sha256:<digest>` (without executing any container build) to the `production` Environment's configured cloud service (`my-app-staging` placeholder during Phase 4; `my-app` in the separate production cloud project once Stage 2 cutover is executed), runs the post-deploy `GET /health` smoke check expecting `200 OK`, and records the promoted digest and healthy revision in the GitHub run summary. *(Covers REQ-019, REQ-020, REQ-021)*
4. **Given** a `v*.*.*` tag pushed for a commit that has no staging-verified immutable digest in the shared registry, **When** the release workflow runs, **Then** the workflow fails visibly in GitHub before attempting any deployment and never rebuilds an unverified image. *(Covers REQ-021)*
5. **Given** an approved release promotion where the target service fails to respond `200 OK` on `GET /health`, **When** the post-deploy smoke check runs, **Then** the release workflow fails visibly in GitHub Actions so the Release Manager is immediately alerted to initiate rollback. *(Covers REQ-019, REQ-021)*

---

### User Story 4 - Rehearsed Traffic-Revision Rollback (Priority: P1)

As the Release Manager, I must be able to trigger a dedicated, human-approved rollback workflow that shifts 100% of traffic on the production target back to a prior healthy revision without rebuilding, verifies health automatically, and is proven end-to-end before Phase 4 closes.

**Why this priority**: A release pipeline is incomplete until recovery from a bad release is fast, deterministic, governed by the same approval gate, and rehearsed before real user data exists.

**Independent Test**: Deploy two consecutive healthy revisions to the release target, trigger the rollback workflow targeting the prior revision, approve the GitHub `production` Environment gate, and observe in GitHub Actions that 100% of traffic shifts to the prior revision without a rebuild and the post-rollback `GET /health` check passes.

**Acceptance Scenarios**:

1. **Given** a release target serving a current revision with a known prior healthy revision retained, **When** the Release Manager triggers the rollback workflow specifying the prior healthy revision, **Then** GitHub Actions pauses at the `production` Environment approval gate requiring explicit human confirmation before shifting traffic. *(Covers REQ-020, REQ-022)*
2. **Given** a triggered rollback workflow approved by the Release Manager in the GitHub `production` Environment, **When** the rollback job executes, **Then** 100% of runtime traffic shifts immediately back to the specified prior revision without rebuilding any container image, the post-rollback `GET /health` smoke check verifies `200 OK`, and the GitHub Actions run completes green recording the restored revision. *(Covers REQ-019, REQ-022)*
3. **Given** a rollback attempt targeting a non-existent revision or resulting in an unhealthy `GET /health` response, **When** the rollback workflow executes, **Then** the workflow fails visibly in GitHub Actions and reports the diagnostic failure status. *(Covers REQ-019, REQ-022)*

---

### User Story 5 - Pipeline Security Hardening, Keyless Cloud Bootstrap, and Scheduled Maintenance (Priority: P2)

As the repository owner operating a public GitHub repository within a strict budget ceiling, all pipeline automation must adhere to strict supply-chain and credential hardening rules, authenticate to cloud projects exclusively via keyless OIDC, separate staging and production cloud bootstrap cleanly into two stages, and receive weekly automated dependency updates.

**Why this priority**: Public repository visibility unlocks native governance features at zero cost, which makes strict workflow hardening, zero static credentials, environment isolation, and ongoing dependency hygiene non-negotiable.

**Independent Test**: Run automated verification checks across all pipeline definitions and inspect GitHub repository settings/logs to confirm explicit minimal permissions, 40-character SHA pinning, keyless OIDC federation, environment-scoped secrets with zero credential leaks, spend-capped vendor-isolated review credentials, two-stage idempotent bootstrap scripts, and active weekly dependency update automation.

**Acceptance Scenarios**:

1. **Given** all CI/CD workflow definitions in the repository, **When** audited by automated checks and human review, **Then** every workflow and job declares an explicit minimal permission block (`contents: read` by default, with elevated scopes restricted solely to jobs that require them) and every third-party automation reference is pinned to a full 40-character commit SHA. *(Covers REQ-025, REQ-026)*
2. **Given** staging deployment, release promotion, and rollback runs in GitHub Actions, **When** cloud authentication executes, **Then** authentication succeeds strictly via short-lived OIDC Workload Identity Federation scoped to this repository and the authorized environment/ref, with zero static cloud service-account keys configured anywhere in GitHub Secrets or the repository. *(Covers REQ-027)*
3. **Given** GitHub `staging` and `production` Environments and all public workflow logs, **When** deployments and checks execute, **Then** cloud identifiers, target service names, and runtime secrets are read solely from environment-scoped configuration inside ephemeral runners, and zero secret values, personal emails, or private credentials appear in Git history or workflow output. *(Covers REQ-028)*
4. **Given** the independent AI review integration and overall pipeline operation, **When** configured by the human owner, **Then** the review job uses a dedicated, spend-capped CI-only API key isolated from runtime and developer credentials, total combined hosting and CI cost remains within the project budget ceiling (`≤ PHP 500/month`, `PHP 0/month` GCP/GitHub baseline), and no agent ever creates, reads, or provisions live credentials. *(Covers REQ-029, REQ-030)*
5. **Given** the repository's scheduled dependency update configuration, **When** the weekly schedule runs in GitHub, **Then** automated pull requests are opened for outdated Python package dependencies and CI automation dependencies, and those PRs pass through the standard PR check suite. *(Covers REQ-023)*
6. **Given** the two-stage idempotent cloud bootstrap runbook/automation, **When** the human owner executes Stage 1 for the staging cloud project (`us-west1`), **Then** the shared container registry (with automatic cleanup keeping storage `< 0.5 GB`), staging OIDC federation, least-privilege service accounts, and `my-app-staging` are provisioned idempotently, while Stage 2 (separate production cloud project, production OIDC federation, cross-project registry read permission, and `my-app`) is prepared and verifiable without requiring live production provisioning until foundational features pass staging. *(Covers REQ-024)*

---

### Edge Cases

- **Small-Change Exemption boundary**: When a pull request modifies fewer than 3 non-generated files, ≤ 50 non-blank lines, zero dependency files, and zero protected governance/security/domain paths, `G1` and `G3` checks must recognize the exemption rather than blocking valid trivial fixes, while still rejecting any exempt-sized PR that touches protected paths or splits a feature across PRs.
- **Unfinished draft specification PRs**: When a pull request adds or updates a feature specification whose tasks are not yet all ticked complete, `spec-checks` must validate routing consistency without failing prematurely on missing test references for unbuilt tasks.
- **Concurrent runs on the same pull request or branch**: When new commits are pushed to an open pull request while a previous PR check run is still in progress, superseded PR runs should cancel cleanly so feedback stays fast without stale status checks blocking merge; main-branch deployment and release promotion runs must not corrupt an in-flight deployment.
- **Independent AI review API outage or spend-cap exhaustion**: When the external AI review API is unreachable, rate-limited, or its monthly spend cap is exhausted, the review check must fail visibly as an execution error rather than silently skipping or falsely reporting "no findings", while never leaking the API key in logs.
- **Re-tagging or rolling back across multiple releases**: When a `v*.*.*` tag is pushed for an older commit whose digest was already pruned by registry cleanup or never built on `main`, release promotion must fail clearly with an actionable message rather than triggering a rebuild.
- **Stage 2 cutover readiness**: When transitioning from the Phase 4 placeholder target (`my-app-staging`) to the separate production cloud project (`my-app`), switching only environment-scoped configuration in the GitHub `production` Environment must direct release promotion and rollback to `my-app` with zero workflow logic changes.
- **Unfixable vs. fixable container CVEs**: When the base OS or runtime contains an unfixable `HIGH` or `CRITICAL` CVE (no upstream patched version exists), the container image scan must not halt delivery indefinitely, while still failing immediately on any fixable `HIGH` or `CRITICAL` vulnerability.

## Requirements *(mandatory)*

### Functional Requirements

#### Pull Request Tier (Checks, Governance & Security Scans)

- **REQ-001**: The PR pipeline MUST run an automated `quality` check on every pull request targeting `main` (and on pushes to `main`) verifying locked dependency synchronization, linting, formatting compliance, strict static type checking, and automated tests enforcing `≥85%` overall branch coverage and `≥95%` branch coverage on deterministic domain modules once present. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1)*
- **REQ-002**: The PR pipeline MUST run an automated `spec-checks` check on pull requests modifying feature specifications, verifying that every task is routed exactly once per complexity policy and, once all tasks are ticked complete, verifying that every `REQ-###` in the specification is referenced by automated tests with zero unknown requirement references. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1)*
- **REQ-003**: The PR pipeline MUST run an automated `new-dependency-justification` check on every pull request modifying project dependency manifests or lockfiles, failing the check unless the pull request description contains a `## New dependencies` section documenting each added package, why it is needed, and its package registry link. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1)*
- **REQ-004**: The PR pipeline MUST run an automated `commit-identity` check on every pull request verifying every non-merge commit enforces valid author identity and attribution trailers (`Agent`, `Lane`, and either a properly routed `Task` for implementation commits or a human `Approved-by` restricted to planning paths for planning commits, plus rejecting human-authored commits that include an `Agent` trailer). *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1)*
- **REQ-005**: The PR pipeline MUST run an automated `branch-policy` check blocking any pull request from a `spike/*` branch targeting the default branch (`main`). *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1)*
- **REQ-006**: The PR pipeline MUST run an automated `harness-evals` check whenever a pull request or push to `main` modifies agent, governance, build-gate, or container configuration, failing if any deterministic harness guardrail evaluation fails. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1, Constraints)*
- **REQ-007**: The PR pipeline MUST run an automated `G1` gated-flow check verifying that pull requests introducing production or infrastructure changes reference an accepted intent and feature specification unless all objective criteria of the Constitution Section 4 Small-Change Exemption are met. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1, Open questions #6)*
- **REQ-008**: The PR pipeline MUST run an automated `G3` traceability check verifying that pull request commits and metadata trace end-to-end to an accepted intent and approved task identifiers unless the Small-Change Exemption applies. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1, Open questions #6)*
- **REQ-009**: The PR pipeline MUST run an independent cross-vendor AI review check (using Anthropic Claude) evaluating pull request diffs against the repository review checklist, posting advisory findings on the pull request and exiting cleanly (`0`) upon successful review completion so findings inform without blocking or approving merge on their own, while failing only on runner, API, or execution errors. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1, Constraints, Open questions #3)*
- **REQ-010**: The public GitHub repository MUST enforce native branch protection on `main` requiring all PR checks (`REQ-001`–`REQ-009` and `REQ-011`–`REQ-013`, honoring path-triggered applicability where defined) to pass before merge and preventing direct unreviewed pushes to `main`. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1, Open questions #1)*
- **REQ-011**: The PR pipeline MUST run an automated secret scanning check on every pull request and fail the check if any committed secret, token, or credential pattern is detected. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1)*
- **REQ-012**: The PR pipeline MUST run an automated dependency vulnerability audit check on pull requests and fail the check if disallowed known vulnerabilities are introduced in project dependencies. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1)*
- **REQ-013**: The PR pipeline MUST run automated Python static security analysis on pull requests and upload results to GitHub's native Code Scanning security view, failing on blocking security findings. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1, Open questions #1)*

#### Main Branch Tier (Artifact Build, Supply Chain & Staging Deploy)

- **REQ-014**: The application MUST include a minimal, zero-dependency Python standard-library HTTP service responding `200 OK` on the canonical `GET /health` endpoint during Phase 4 so real container builds, staging deploys, smoke checks, digest promotion, and rollback are proven end-to-end before Feature `001` introduces the full web framework. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §2, Open questions #4)*
- **REQ-015**: On every push/merge to `main`, the delivery pipeline MUST build a single slim, non-root, multi-stage Python container image (locked production-only dependencies, zero Node.js), push it once to the single shared `us-west1` container registry tagged with the commit SHA, and capture its immutable `@sha256:<digest>`. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §2, Constraints)*
- **REQ-016**: For every container image built on `main`, the delivery pipeline MUST generate and store or attach a machine-readable Software Bill of Materials (SBOM) linked to that build artifact. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §2)*
- **REQ-017**: Before deploying any built container image, the delivery pipeline MUST scan the image for vulnerabilities and fail the pipeline if and only if fixable `HIGH` or `CRITICAL` vulnerabilities are found, preventing deployment of vulnerable images to staging. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §2)*
- **REQ-018**: After the image passes SBOM generation and vulnerability scanning, the delivery pipeline MUST deploy that exact `@sha256:<digest>` to the staging cloud runtime service (`my-app-staging` in `us-west1` inside the dedicated staging cloud project, configured with `min-instances=0`, `max-instances=1`, `timeout=600s`, and managed TLS). *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §2, Constraints)*
- **REQ-019**: Immediately after every staging deployment, release promotion, and rollback traffic shift, the pipeline MUST run an automated smoke check issuing `GET /health` against the deployed service URL and expecting `200 OK`, failing the workflow run if the health check does not pass. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §2, §3)*

#### Release Tier (Production Gate, Digest Promotion & Rollback)

- **REQ-020**: All production release promotions and rollbacks MUST be gated by the GitHub `production` Environment configured with a required human Release Manager reviewer so no deployment or traffic shift executes without explicit human approval, and rejecting the prompt halts the run with zero changes to the target service. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §3, Constraints, Open questions #1)*
- **REQ-021**: On every `v*.*.*` release tag push, after `production` Environment approval (`REQ-020`), the release pipeline MUST promote the exact staging-verified `@sha256:<digest>` (never rebuilding the container image) to the target defined solely by `production` Environment configuration (`my-app-staging` placeholder during Phase 4; `my-app` in the separate production cloud project once Stage 2 cutover is executed) and verify `GET /health` (`REQ-019`). *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §3, Constraints, Open questions #2)*
- **REQ-022**: The pipeline MUST provide a dedicated rollback workflow gated by `production` Environment approval (`REQ-020`) that shifts 100% of runtime traffic on the release target back to a specified prior healthy revision without rebuilding, runs a post-rollback `GET /health` verification (`REQ-019`), and is rehearsed end-to-end before Phase 4 closes. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §3, Open questions #2)*

#### Scheduled Tier & Two-Stage Cloud Bootstrap

- **REQ-023**: The repository MUST maintain weekly automated dependency update pull requests covering both Python package dependencies and CI workflow automation dependencies. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §4)*
- **REQ-024**: The repository MUST provide checked-in, human-executed, idempotent cloud bootstrap automation cleanly separated into two stages: Stage 1 provisioning the staging cloud project in `us-west1` (shared container registry with automatic cleanup keeping storage `< 0.5 GB`, staging OIDC federation, least-privilege deploy and runtime service accounts, and `my-app-staging`) for execution in Phase 4, and Stage 2 provisioning the separate production cloud project in `us-west1` (production OIDC federation, least-privilege deploy and runtime service accounts, cross-project registry read binding for promoting the identical digest, and `my-app`) for execution after foundational features are verified on staging. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §5, Constraints, Open questions #2, #5)*

### Hardening & Governance Requirements

- **REQ-025**: Every CI/CD workflow and job MUST declare the narrowest explicit permission set required (`contents: read` by default; elevated permissions such as OIDC token issuance, security-event upload, or pull request commenting granted solely to the individual jobs that need them). *(Traces to: `intents/000-ci-cd-foundation.md` — Constraints)*
- **REQ-026**: Every third-party CI automation dependency MUST be pinned to a full, immutable 40-character commit SHA (mutable version tags or branch references are forbidden). *(Traces to: `intents/000-ci-cd-foundation.md` — Constraints)*
- **REQ-027**: All staging deployment, release promotion, and rollback jobs MUST authenticate to cloud infrastructure exclusively via keyless OIDC Workload Identity Federation bound strictly to this repository and authorized environments/refs; static cloud service-account keys are strictly forbidden. *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §5, Constraints)*
- **REQ-028**: All cloud project identifiers, identity federation identifiers, deploy service account identifiers, target service names, and runtime secrets MUST be scoped to GitHub Environments (`staging` vs. `production`) and injected only inside ephemeral runners; because the repository is public, zero secrets, personal emails, or private credentials may be committed to Git or printed in workflow logs. *(Traces to: `intents/000-ci-cd-foundation.md` — Constraints)*
- **REQ-029**: The independent AI review check MUST use a dedicated, monthly spend-capped CI-only API key strictly isolated from application runtime API keys and developer IDE credentials, and the combined pipeline and hosting setup MUST remain within the project budget ceiling (`≤ PHP 500/month` total; `PHP 0/month` GCP/GitHub baseline). *(Traces to: `intents/000-ci-cd-foundation.md` — Proposed outcome §1, Constraints, Open questions #3)*
- **REQ-030**: Separation of duties (`G5`) and agent credential boundaries MUST be upheld end-to-end: agents only author pipeline configuration, container definitions, minimal health code, and bootstrap scripts referencing variable/secret names, and never create, read, or handle live credentials, toggle repository/branch protections, push directly to `main`, merge pull requests, or approve/execute production releases. *(Traces to: `intents/000-ci-cd-foundation.md` — Constraints)*

### Key Entities

- **Pull Request Gate Suite**: The collection of required automated checks (`quality`, `spec-checks`, `new-dependency-justification`, `commit-identity`, `branch-policy`, `harness-evals`, `G1` check, `G3` check, secret scanning, dependency vulnerability audit, Python static security analysis, and independent advisory AI review) evaluated against every pull request targeting `main`.
- **Immutable Container Artifact**: A single non-root, slim container image built once per `main` merge, identified uniquely by its registry path and `@sha256:<digest>`, accompanied by its SBOM and image vulnerability scan verdict.
- **Deployment Environment (`staging` / `production`)**: A GitHub Environment holding environment-scoped cloud project, OIDC federation, service-account, and target service configuration; `production` additionally enforces a required human Release Manager reviewer gate.
- **Release Tag (`v*.*.*`)**: A semantic version Git tag referencing a staging-verified commit on `main` that triggers human-gated immutable-digest promotion without rebuilding.
- **Cloud Runtime Revision**: A versioned deployment instance of a cloud service (`my-app-staging` or `my-app`) receiving 0%–100% traffic, enabling deterministic instant rollback to a prior healthy revision.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of pull requests targeting `main` automatically execute all applicable required quality, governance, security, and advisory review checks, completing typical pull request runs in under 10 minutes.
- **SC-002**: 100% of deliberate policy and security violation test cases (missing dependency justification, invalid commit identity, `spike/*` merge, leaked secret, vulnerable dependency, missing accepted intent, missing traceability, or failing quality/harness gate) are blocked from merging by GitHub branch protection with zero manual intervention.
- **SC-003**: 100% of merges to `main` produce exactly one immutable container image digest (`@sha256:<digest>`), one associated SBOM, one image vulnerability scan verdict, one staging deployment using that exact digest, and one automated `GET /health` smoke-check verdict.
- **SC-004**: 100% of production release promotions triggered by `v*.*.*` tags pause for human Release Manager approval, deploy the exact staging-verified `@sha256:<digest>` with zero image rebuilds, and leave the target untouched whenever approval is rejected.
- **SC-005**: The rehearsed rollback workflow restores 100% of traffic to a prior healthy revision and verifies `GET /health` returning `200 OK` in under 3 minutes after human approval, proven end-to-end before Phase 4 closes.
- **SC-006**: 100% of CI/CD workflow definitions pass automated hardening verification: zero overly broad permissions, zero unpinned third-party automation references (100% 40-character commit SHAs), zero static cloud keys, and zero leaked secrets or private credentials in Git history or public workflow logs.
- **SC-007**: Total monthly hosting and CI/CD operating cost stays within `≤ PHP 500/month` (`PHP 0/month` GCP/GitHub baseline) with shared container registry storage maintained below `0.5 GB` via automated cleanup.

## Assumptions

- The solo human owner (`@Jomaries777`) performs all privileged human checkpoints and live administrative setup: toggling repository visibility to public, executing Stage 1 cloud bootstrap, creating the spend-capped CI review API key, configuring GitHub branch protection, GitHub Environments (`staging`, `production` with required reviewer), and environment-scoped secrets/variables, approving releases, and rehearsing rollback.
- During Phase 4 and foundational feature delivery, the GitHub `production` Environment points at `my-app-staging` in the staging cloud project as the placeholder production target so the full approval gate, immutable-digest promotion, health verification, and rollback flow are proven end-to-end at `PHP 0/month` before Stage 2 provisions the separate production cloud project (`my-app`).
- Native GitHub branch protection, native Code Scanning, dependency vulnerability review, and GitHub Environment required-reviewer protection are available at `PHP 0/month` because the repository is public.
- Staging and production cloud projects remain strictly isolated at the cloud project/IAM boundary once Stage 2 is executed, sharing only read-only pull access to the single `us-west1` container registry so both environments run the exact same `@sha256:<digest>` under the billing account's `0.5 GB` free-tier storage limit.
- Deferred capabilities from the accepted intent's Out of Scope section (sharded PR tests, coverage ratchet, Firestore Emulator contract tests introduced in Feature `002`, staging DAST, canary/blue-green progressive delivery, metric-based auto-rollback, nightly test suites, live Stage 2 production cutover, and product feature services `001`–`012`) are intentionally excluded from this specification.
