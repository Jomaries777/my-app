#!/usr/bin/env bash
# Claude Code PostToolUse hook: ruff-format the Python file that was just edited.
# Never blocks; formatting problems surface later in lint and CI.
file=$(jq -r '.tool_input.file_path // empty')
case "$file" in
  *.py) [ -f "$file" ] && cd "${CLAUDE_PROJECT_DIR:-.}" && uv run --quiet ruff format --quiet "$file" >/dev/null 2>&1 ;;
esac
exit 0
