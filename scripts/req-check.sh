#!/usr/bin/env bash
# Usage: scripts/req-check.sh specs/<feature>
# Lists REQ-IDs in spec.md that no test or source file references. Exit 1 if any.
set -eu
dir="${1:?usage: req-check.sh specs/<feature>}"
spec="$dir/spec.md"
[ -f "$spec" ] || { echo "REQ: $spec not found" >&2; exit 1; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
grep -oE 'REQ-[0-9]+' "$spec" | sort -u > "$tmp/reqs" || true
{ grep -rhoE 'REQ-[0-9]+' tests src 2>/dev/null || true; } | sort -u > "$tmp/tested"
missing="$(comm -23 "$tmp/reqs" "$tmp/tested")"
total="$(grep -c . "$tmp/reqs" || true)"
if [ -n "$missing" ]; then
  echo "REQ-IDs with no test reference:"; printf '  %s\n' $missing; exit 1
fi
echo "REQ OK: all $total REQ-IDs referenced"
