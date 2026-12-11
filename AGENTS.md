# Agent rules (all agents)

## Commands
- Install: `uv sync` · Test: `uv run pytest -q` · Lint: `uv run ruff check .`
- Format: `uv run ruff format .` · Types: `uv run mypy`
- Python 3.13, managed with uv. Code lives in `src/my_app/`, tests in `tests/`.

## Spec Kit multi-agent rules
- specs/<feature>/tasks.md is the ONLY task list; routing.md says who does what.
- Only implement tasks routed to YOUR lane in routing.md. Never touch other lanes' tasks.
- Never edit spec.md, plan.md, routing.md, intents/ or the constitution while implementing.
- Write the test first. Run the tests and type checks before marking a task [X].
- Reference the REQ-ID(s) a test covers in the test name or docstring.
- If a task fails verification twice, needs a design decision, or conflicts with
  spec.md: STOP and report "ESCALATE: <task> <reason>". Do not improvise.
- Never use `git commit --no-verify`, change git hook settings, or run scripts/lock.sh.
- Any new dependency: stop and ask. Use `uv add`; never edit uv.lock by hand.

## Known mistakes (add a line when an agent repeats a mistake)
- ...
