#!/usr/bin/env bash
# Claude Code PreToolUse hook (Bash): Claude's commits must use the agent identity.
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:](])git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit([^A-Za-z0-9_-]|$)' || exit 0
cfg="${CLAUDE_PROJECT_DIR:-.}/.agent-identity"
[ -f "$cfg" ] || exit 0
idval() { sed -n "s/^[[:space:]]*$1=[\"']\{0,1\}\([^\"']*\)[\"']\{0,1\}[[:space:]]*\$/\1/p" "$cfg" | tail -1; }
AGENT_AUTHOR_NAME="$(idval AGENT_AUTHOR_NAME)"; AGENT_AUTHOR_EMAIL="$(idval AGENT_AUTHOR_EMAIL)"
[ -n "$AGENT_AUTHOR_EMAIL" ] || exit 0
# The Claude GitHub Action's git commit takes no --author: its workflow sets GIT_AUTHOR_EMAIL instead.
if ! { printf '%s' "$cmd" | grep -qF -- "$AGENT_AUTHOR_EMAIL" || [ "${GIT_AUTHOR_EMAIL:-}" = "$AGENT_AUTHOR_EMAIL" ]; } \
  || ! printf '%s' "$cmd" | grep -q 'Agent: claude-code/'; then
  echo "BLOCKED: commit as the agent: git commit --author=\"$AGENT_AUTHOR_NAME <$AGENT_AUTHOR_EMAIL>\" with trailers 'Agent: claude-code/<model>', 'Lane: claude', 'Task: <feature>/T<NNN>' (or, for approved planning documents, 'Lane: planning' and 'Approved-by: <Name> <email>'). Use --trailer or the message body." >&2
  exit 2
fi
exit 0
