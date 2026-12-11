#!/usr/bin/env bash
# Usage: scripts/lock.sh spec|test on|off|status
#        scripts/lock.sh status
# spec lock: spec artifacts read-only during implementation (tasks.md ticks allowed)
# test lock: tests read-only during a bug fix
# Lock files live in the shared git dir, so they cover every worktree.
set -eu
gitdir="$(git rev-parse --path-format=absolute --git-common-dir)"
show() { if [ -f "$gitdir/$1-lock" ]; then echo "$1 lock: ON"; else echo "$1 lock: off"; fi; }
kind="${1:-status}"; action="${2:-status}"
case "$kind" in
  status) show spec; show test; exit 0 ;;
  spec|test) ;;
  *) echo "usage: scripts/lock.sh spec|test on|off|status" >&2; exit 2 ;;
esac
case "$action" in
  on)     touch "$gitdir/$kind-lock" ;;
  off)    rm -f "$gitdir/$kind-lock" ;;
  status) ;;
  *) echo "usage: scripts/lock.sh spec|test on|off|status" >&2; exit 2 ;;
esac
show "$kind"
