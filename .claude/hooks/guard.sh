#!/usr/bin/env bash
# Claude Code PreToolUse hook. Exit 2 = block (stderr is shown to Claude).
input=$(cat)
root="${CLAUDE_PROJECT_DIR:-.}"
lock="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/spec-lock"
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
file=$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')

# 1. Never bypass or switch off the git hooks, and never touch the locks themselves.
if [ -n "$cmd" ] && printf '%s' "$cmd" | grep -qE -- '--no-verify|core\.hooksPath|spec-lock|test-lock|scripts/lock\.sh'; then
  echo "BLOCKED: bypassing git hooks or changing the spec or test lock is not allowed. Ask the human." >&2
  exit 2
fi
# 2. While the spec lock is on, spec artifacts are read-only (tasks.md ticks allowed).
if [ -n "$file" ] && [ -f "$lock" ]; then
  case "$file" in
    */specs/*/tasks.md) ;;
    */specs/*|*/intents/*|*/.specify/memory/constitution.md|*/AGENTS.md|*/CLAUDE.md)
      echo "BLOCKED: $file is locked during implementation. STOP and hand back to the orchestrator." >&2
      exit 2 ;;
  esac
fi
# 3. While the test lock is on (bug fixes), tests are read-only.
if [ -n "$file" ] && [ -f "${lock%/spec-lock}/test-lock" ]; then
  case "$file" in
    */tests/*|*/test/*|*/conftest.py|*/test_*.py|*_test.py)
      echo "BLOCKED: $file is locked during this fix. Fix the code, not the test." >&2
      exit 2 ;;
  esac
fi
# 4. Always protected: lockfiles and generated code.
case "$file" in
  */uv.lock|*/poetry.lock|*/generated/*)
    echo "BLOCKED: $file is generated. Use the package manager or change the source." >&2; exit 2 ;;
esac
exit 0
