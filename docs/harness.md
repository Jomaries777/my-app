# Harness inventory

| Component | What we use | Location | Owner |
|---|---|---|---|
| Rule files | constitution, `AGENTS.md`, `CLAUDE.md` | `.specify/memory/`, repo root | @yourname |
| Skills | Spec Kit (agy) skills, Superpowers, our policy skills | `.agents/skills/`, plugin, `.claude/skills/` | @yourname |
| Agents in Air | Antigravity (ACP), Claude Code (terminal) | `~/.jetbrains/acp.json`, Air **Agents** page | each developer |
| Presets | See "Air presets" below | Air **Manage Presets** | @yourname |
| Routing | rubric (guide Step 18b), `scripts/check-routing.sh` | `scripts/` | @yourname |
| Guardrails | `.githooks/pre-commit`, `.claude/hooks/guard.sh`, CI checks | repo | @yourname |
| Helpers | `scripts/lock.sh`, `scripts/lane.sh`, `scripts/req-check.sh` | `scripts/` | @yourname |
| IDE intelligence | PyCharm's built-in MCP server and live Jupyter kernel | PyCharm | @yourname |
| Observability | usage and cost per lane | metrics stack | @yourname |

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
