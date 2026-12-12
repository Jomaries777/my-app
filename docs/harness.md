# Harness inventory

| Component | What we use | Location | Owner |
|---|---|---|---|
| Rule files | constitution, `AGENTS.md`, `CLAUDE.md` | `.specify/memory/`, repo root | @Jomaries777 |
| Skills | Spec Kit (agy) skills, Superpowers, our policy skills | `.agents/skills/`, plugin, `.claude/skills/` | @Jomaries777 |
| Agents in Air | Antigravity (ACP), Claude Code (terminal) | `~/.jetbrains/acp.json`, Air **Agents** page | each developer |
| Cloud agent | Claude Code GitHub Action (`@claude`; opens PRs as claude[bot]) | `.github/workflows/claude.yml`, secret `CLAUDE_CODE_OAUTH_TOKEN` | @Jomaries777 |
| Presets | See "Air presets" below | Air **Manage Presets** | @Jomaries777 |
| Routing | rubric (guide Step 18b), `scripts/check-routing.sh` | `scripts/` | @Jomaries777 |
| Guardrails | `.githooks/pre-commit`, `.claude/hooks/guard.sh`, CI checks | repo | @Jomaries777 |
| Helpers | `scripts/lock.sh`, `scripts/lane.sh`, `scripts/req-check.sh`, `scripts/push-as-agent.sh` (human pushes and opens PRs as the agent App) | `scripts/` | @Jomaries777 |
| IDE intelligence | PyCharm's built-in MCP server and live Jupyter kernel | PyCharm | @Jomaries777 |
| Observability | usage and cost per lane | metrics stack | @Jomaries777 |

## Pinned versions

| Tool | Version |
|---|---|
| Python | 3.13 |
| Spec Kit (`specify-cli`) | v1.5.0 (integration: agy) |
| Superpowers | `superpowers@claude-plugins-official` |
| Type checker | mypy (strict) |

## Air presets (create in Manage Presets)

| Preset name | Agent | Model / thinking | Used for |
|---|---|---|---|
| `ORCH – Neon planner` | Antigravity | Orchestrator (Neon), or Gemini 4 Neon at High/Extra | Phase 0, Spec Kit pipeline, routing, converge |
| `AG – C1 Hydrogen` | Antigravity | Gemini 4 Hydrogen, Low–Medium | C1 tasks |
| `AG – C2 Orchestrator` | Antigravity | Orchestrator (Neon) | C2 tasks |
| `CC – C2 Sonnet` | Claude Code | Sonnet | C2 overflow |
| `CC – C3/C4 Opus` | Claude Code | Opus | C3 and C4 tasks |
| `REVIEW – Claude goldfish` | Claude Code | Opus, fresh session | Cross-vendor reviews |

## New clone checklist

```bash
git config core.hooksPath .githooks   # every clone, once
uv sync
scripts/lock.sh status
```
