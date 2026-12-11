#!/usr/bin/env bash
# Usage: scripts/lane.sh add    <feature-branch> ag|claude
#        scripts/lane.sh merge  <feature-branch> ag|claude   (run in dependency order)
#        scripts/lane.sh remove <feature-branch> ag|claude
#        scripts/lane.sh list
# Parallel lanes only after features 001 and 002 are merged (guide Step 20b).
set -eu
usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
cmd="${1:-}"
common="$(git rev-parse --path-format=absolute --git-common-dir)"
main_root="$(dirname "$common")"
app="$(basename "$main_root")"
[ "$cmd" = list ] && { git worktree list; exit 0; }
feature="${2:-}"; lane="${3:-}"
[ -n "$feature" ] || usage
case "$lane" in ag|claude) ;; *) usage ;; esac
branch="$feature-$lane"
wt="$(dirname "$main_root")/$app-$lane"
case "$cmd" in
  add)
    git rev-parse --verify --quiet "refs/heads/$feature" >/dev/null || { echo "No branch $feature" >&2; exit 1; }
    git worktree add "$wt" -b "$branch" "$feature"
    echo "Lane '$lane' ready at $wt (branch $branch). Open it as its own project in PyCharm." ;;
  merge)
    cd "$main_root"
    git diff --quiet && git diff --cached --quiet || { echo "Working tree not clean in $main_root" >&2; exit 1; }
    git checkout "$feature"
    git merge --no-ff -m "merge lane $lane into $feature" "$branch"
    tasks="specs/$feature/tasks.md"
    if [ -f "$tasks" ]; then
      left=$(grep -cE '^[[:space:]]*- \[ \]' "$tasks" || true)
      echo "Unticked tasks left in $tasks: $left"
    fi ;;
  remove)
    git worktree remove "$wt"
    git branch -d "$branch" 2>/dev/null || echo "Kept branch $branch (not fully merged)" ;;
  *) usage ;;
esac
