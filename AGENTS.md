# Agent rules (all agents)

## Commands
- Install: `uv sync` · Test: `uv run pytest -q -n auto` · Lint: `uv run ruff check .`
- Format check: `uv run ruff format --check .` (fix: `uv run ruff format .`) · Types: `uv run mypy`
- Python 3.13, managed with uv. Code lives in `src/my_app/`, tests in `tests/`.

## Spec Kit multi-agent rules
- specs/<feature>/tasks.md is the ONLY task list; routing.md says who does what.
- Only implement tasks routed to YOUR lane in routing.md. Never touch other lanes' tasks.
- Never edit spec.md, plan.md, routing.md, intents/, .specify/, AGENTS.md, CLAUDE.md,
  REVIEW.md, scripts/, .githooks/, .claude/, .github/, evals/, or pyproject.toml tool settings
  while implementing.
- Write the test first. Run `uv run ruff check .`, `uv run ruff format --check .`,
  `uv run mypy`, and `uv run pytest -q -n auto` before marking a task [X].
- Tag every implementation commit with its task ID and lane (e.g. `[T001][claude]`).
- Reference the REQ-ID(s) a test covers in the test name or docstring.
- If a task fails verification twice, needs a design decision, or conflicts with
  spec.md: STOP and report "ESCALATE: <task> <reason>". Do not improvise.
- Never use `git commit --no-verify` (`-n`), change git hook settings, push directly to `main`,
  or run `scripts/lock.sh`.
- Any new dependency: stop and ask. Use `uv add`; never edit uv.lock by hand.

## Known mistakes (add a line when an agent repeats a mistake)
- ...

## PyCharm tools
- When PyCharm's MCP server is available, prefer its tools: run the shared run
  configurations (tests, lint, types) and use its inspections to check changed
  files. Never use it to edit files; use your own edit tools.

## Commit identity (all agents)
- Commit ONLY as the agent identity in .agent-identity, never as the human.
- Stage only the files you changed for this step or task, by explicit path.
  Never use `git add -A`, `git add .`, `git add -u`, or `git add -f`.
- Implementation lanes, after a task passes its checks:
  git commit --author="<AGENT_AUTHOR_NAME> <AGENT_AUTHOR_EMAIL>" -m "T00x: <summary>" \
    --trailer "Agent: <claude-code|antigravity>/<model>" \
    --trailer "Lane: <claude|antigravity>" \
    --trailer "Task: <feature>/T00x"
- Planning (the orchestrator): commit ONLY after the human says "approved" in
  this session, and ONLY the files you wrote or changed for that step:
  git commit --author="<AGENT_AUTHOR_NAME> <AGENT_AUTHOR_EMAIL>" -m "docs: <what>" \
    --trailer "Agent: antigravity/<model>" \
    --trailer "Lane: planning" \
    --trailer "Approved-by: <human's git user.name> <human's git user.email>"
  Then show the result with `git show --stat HEAD`.
- Never push, merge, approve, or change git identity or hook settings. The human does.
