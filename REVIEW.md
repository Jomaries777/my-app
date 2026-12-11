# Review policy

Review every PR in these passes, ranked by severity (critical / major / minor):
1. Spec compliance against specs/<feature>/spec.md, plan.md, tasks.md,
   routing.md; REQ-IDs without tests.
2. Correctness: unhandled errors, edge cases, integration failures.
3. Security: injection, authn/authz gaps, secrets, unsafe deserialization.
4. Constitution violations.
5. Tests weakened, skipped, or deleted.
6. Common AI-generated-code failures: success-path-only error handling,
   subtle bugs (off-by-one, wrong defaults, swallowed exceptions, async races),
   packages or APIs that don't exist, unrequested abstraction.
7. New dependencies: each one exists on PyPI with the expected name (not a
   lookalike), is maintained, and is justified in the PR description.
8. Routing compliance: C3/C4 tasks were committed from the claude lane.

Depth follows risk: C4 and regulated paths get every pass on every file.
Findings inform; they never approve or block on their own.
