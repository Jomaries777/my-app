#!/usr/bin/env bash
# Usage: scripts/check-routing.sh specs/<feature>
# Fails if any task in tasks.md is unrouted, routed twice, or breaks routing policy.
set -u
dir="${1:?usage: check-routing.sh specs/<feature>}"
[ -f "$dir/tasks.md" ]   || { echo "ROUTING: $dir/tasks.md not found"; exit 1; }
[ -f "$dir/routing.md" ] || { echo "ROUTING: $dir/routing.md not found"; exit 1; }
tasks=$(grep -oE '(^|[^A-Za-z0-9_])T[0-9]{3}([^A-Za-z0-9_]|$)' "$dir/tasks.md" | grep -oE 'T[0-9]{3}' | sort -u)
rows=$(grep -E '^\|[[:space:]]*T[0-9]{3}[[:space:]]*\|' "$dir/routing.md" || true)
fail=0
for t in $tasks; do
  n=$(printf '%s\n' "$rows" | grep -cE "^\|[[:space:]]*$t[[:space:]]*\|")
  [ "$n" -eq 1 ] || { echo "ROUTING: $t appears $n times in routing.md (want 1)"; fail=1; continue; }
  row=$(printf '%s\n' "$rows" | grep -E "^\|[[:space:]]*$t[[:space:]]*\|")
  level=$(printf '%s' "$row" | awk -F'|' '{gsub(/ /,"",$3); print $3}')
  lane=$(printf '%s' "$row" | awk -F'|' '{gsub(/ /,"",$4); print tolower($4)}')
  case "$level" in C1|C2|C3|C4) ;; *) echo "ROUTING: $t has invalid level '$level'"; fail=1;; esac
  case "$lane" in antigravity|claude) ;; *) echo "ROUTING: $t has invalid lane '$lane'"; fail=1;; esac
  if { [ "$level" = C3 ] || [ "$level" = C4 ]; } && [ "$lane" != claude ]; then
    echo "POLICY: $t is $level but routed to $lane (C3/C4 must go to the claude lane)"; fail=1
  fi
done
[ "$fail" -eq 0 ] && echo "Routing OK: $(printf '%s\n' "$tasks" | grep -c .) tasks routed"
exit "$fail"
