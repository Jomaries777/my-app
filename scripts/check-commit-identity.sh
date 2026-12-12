#!/usr/bin/env bash
# Usage: scripts/check-commit-identity.sh <base-ref> [head-ref]
# CI version of .githooks/commit-msg: checks every non-merge commit in base..head,
# so the rules hold even if a local hook was skipped with --no-verify.
set -u
base="${1:?usage: check-commit-identity.sh <base-ref> [head-ref]}"; head="${2:-HEAD}"
root="$(git rev-parse --show-toplevel)"; cfg="$root/.agent-identity"
[ -f "$cfg" ] || { echo "No .agent-identity file; skipping."; exit 0; }
agent_email="$(sed -n "s/^[[:space:]]*AGENT_AUTHOR_EMAIL=[\"']\{0,1\}\([^\"']*\)[\"']\{0,1\}[[:space:]]*\$/\1/p" "$cfg" | tail -1)"
commits=$(git rev-list --no-merges "$base..$head") || { echo "Invalid commit range: $base..$head"; exit 2; }
fail=0; agents=0; humans=0
for c in $commits; do
  email=$(git log -1 --format='%ae' "$c")
  msgfile=$(mktemp); git log -1 --format='%B' "$c" > "$msgfile"
  files=$(git diff-tree --no-commit-id --name-only -r --root "$c")
  if out=$(GIT_AUTHOR_EMAIL="$email" CHANGED_FILES="$files" bash "$root/.githooks/commit-msg" "$msgfile" 2>&1); then
    if [ -n "$agent_email" ] && [ "$email" = "$agent_email" ]; then agents=$((agents+1)); else humans=$((humans+1)); fi
  else
    echo "$(git log -1 --format='%h %s' "$c"): ${out#BLOCKED (agent identity): }"; fail=1
  fi
  rm -f "$msgfile"
done
echo "Commit identity: $agents agent commit(s), $humans human commit(s)."
exit "$fail"
