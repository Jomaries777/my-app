#!/usr/bin/env bash
# Usage: scripts/req-check.sh specs/<feature>
# Checks that:
#   1. Every REQ-### in specs/<feature>/spec.md is referenced in tests/.
#   2. Every REQ-### referenced in tests/ exists in a specs/*/spec.md (including target spec).
set -eu
dir="${1:?usage: req-check.sh specs/<feature>}"
spec="$dir/spec.md"
[ -f "$spec" ] || { echo "REQ: $spec not found" >&2; exit 1; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

grep -oE 'REQ-[0-9]+' "$spec" | sort -u > "$tmp/reqs" || true
{
  grep -hoE 'REQ-[0-9]+' "$spec" 2>/dev/null || true
  for s in specs/*/spec.md; do
    [ -f "$s" ] && { grep -hoE 'REQ-[0-9]+' "$s" 2>/dev/null || true; }
  done
} | sort -u > "$tmp/all_reqs"
{ grep -rhoE 'REQ-[0-9]+' tests 2>/dev/null || true; } | sort -u > "$tmp/tested"

missing="$(comm -23 "$tmp/reqs" "$tmp/tested")"
unknown="$(comm -13 "$tmp/all_reqs" "$tmp/tested")"
total="$(grep -c . "$tmp/reqs" || true)"

fail=0
if [ -n "$missing" ]; then
  echo "REQ-IDs in $spec with no test reference in tests/:"
  printf '  %s\n' $missing
  fail=1
fi
if [ -n "$unknown" ]; then
  echo "Unknown REQ-IDs referenced in tests/ (not defined in any specs/*/spec.md):"
  printf '  %s\n' $unknown
  fail=1
fi
[ "$fail" -eq 0 ] || exit 1
echo "REQ OK: all $total REQ-IDs in $spec referenced in tests/ (0 unknown)"
