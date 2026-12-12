#!/usr/bin/env bash
# Deterministic harness guardrail evals (G8).
# Runs completely in isolated temp directories — never mutates the real repo or its locks.
set -eu

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 1. scripts/req-check.sh
# ---------------------------------------------------------------------------
req_dir="$tmp/req-repo"
mkdir -p "$req_dir/specs/001-demo" "$req_dir/specs/002-other" "$req_dir/tests" "$req_dir/src"
cat > "$req_dir/specs/001-demo/spec.md" <<'EOF'
- REQ-001: Feature A
- REQ-002: Feature B
EOF
cat > "$req_dir/specs/002-other/spec.md" <<'EOF'
- REQ-010: Feature C
EOF
cat > "$req_dir/tests/test_demo.py" <<'EOF'
def test_a():
    """Covers REQ-001, REQ-002, and cross-feature REQ-010."""
EOF
(cd "$req_dir" && "$repo_root/scripts/req-check.sh" specs/001-demo >/dev/null) \
  || fail "req-check should pass when all REQ-IDs are in tests/ and all cited IDs exist"
pass "req-check accepts valid test references"

# REQ-002 only in src/, missing from tests/ -> must fail
cat > "$req_dir/tests/test_demo.py" <<'EOF'
def test_a():
    """Covers REQ-001 only."""
EOF
echo "# REQ-002" > "$req_dir/src/fake.py"
if (cd "$req_dir" && "$repo_root/scripts/req-check.sh" specs/001-demo >/dev/null 2>&1); then
  fail "req-check must fail when a REQ-ID is only referenced in src/"
fi
pass "req-check rejects src-only REQ-ID references"

# Unknown REQ-999 in tests/ -> must fail
cat > "$req_dir/tests/test_demo.py" <<'EOF'
def test_a():
    """Covers REQ-001, REQ-002, and bogus REQ-999."""
EOF
if (cd "$req_dir" && "$repo_root/scripts/req-check.sh" specs/001-demo >/dev/null 2>&1); then
  fail "req-check must fail on unknown REQ-IDs in tests/"
fi
pass "req-check rejects unknown REQ-IDs in tests/"

# ---------------------------------------------------------------------------
# 2. scripts/check-routing.sh
# ---------------------------------------------------------------------------
rt_dir="$tmp/rt-repo"
mkdir -p "$rt_dir/specs/001-demo"
cat > "$rt_dir/specs/001-demo/tasks.md" <<'EOF'
- [ ] T001 Setup
- [ ] T002 Domain math
EOF
cat > "$rt_dir/specs/001-demo/routing.md" <<'EOF'
| Task | Level | Lane |
|---|---|---|
| T001 | C1 | antigravity |
| T002 | C3 | claude |
EOF
(cd "$rt_dir" && "$repo_root/scripts/check-routing.sh" specs/001-demo >/dev/null) \
  || fail "check-routing should pass valid routing"
pass "check-routing accepts valid C1->antigravity and C3->claude"

sed -i.bak 's/| C3 | claude |/| C3 | antigravity |/' "$rt_dir/specs/001-demo/routing.md"
if (cd "$rt_dir" && "$repo_root/scripts/check-routing.sh" specs/001-demo >/dev/null 2>&1); then
  fail "check-routing must reject C3 routed to antigravity"
fi
pass "check-routing rejects C3 routed to antigravity"

# ---------------------------------------------------------------------------
# 3. .githooks/pre-commit (spec-lock & test-lock)
# ---------------------------------------------------------------------------
git_dir="$tmp/git-repo"
mkdir -p "$git_dir/specs/001-demo" "$git_dir/scripts" "$git_dir/tests"
git -C "$git_dir" init -q
git -C "$git_dir" config user.email "eval@example.com"
git -C "$git_dir" config user.name "Eval Bot"
cat > "$git_dir/specs/001-demo/spec.md" <<'EOF'
- REQ-001: Demo
EOF
cat > "$git_dir/specs/001-demo/tasks.md" <<'EOF'
- [ ] T001 First task
- [ ] T002 Second task
EOF
echo "echo hi" > "$git_dir/scripts/tool.sh"
echo "[tool.mypy]" > "$git_dir/pyproject.toml"
echo "def test_ok(): pass" > "$git_dir/tests/test_ok.py"
git -C "$git_dir" add .
git -C "$git_dir" commit -q -m "init"

# Activate spec-lock inside temp repo only
touch "$git_dir/.git/spec-lock"

# Allowed: ticking [ ] -> [X] in tasks.md
sed -i.bak 's/- \[ \] T001/- [X] T001/' "$git_dir/specs/001-demo/tasks.md"
rm -f "$git_dir/specs/001-demo/tasks.md.bak"
git -C "$git_dir" add specs/001-demo/tasks.md
(cd "$git_dir" && "$repo_root/.githooks/pre-commit") \
  || fail "pre-commit should allow ticking [ ] -> [X] in tasks.md under spec-lock"
pass "pre-commit allows [ ] -> [X] tick in tasks.md under spec-lock"

# Blocked: rewriting or adding a task in tasks.md under spec-lock
echo "- [ ] T003 Sneaky added task" >> "$git_dir/specs/001-demo/tasks.md"
git -C "$git_dir" add specs/001-demo/tasks.md
if (cd "$git_dir" && "$repo_root/.githooks/pre-commit" 2>/dev/null); then
  fail "pre-commit must block adding/rewriting tasks in tasks.md under spec-lock"
fi
git -C "$git_dir" reset -q HEAD specs/001-demo/tasks.md
git -C "$git_dir" checkout -q -- specs/001-demo/tasks.md
pass "pre-commit blocks non-tick edits to tasks.md under spec-lock"

# Blocked: editing scripts/ and pyproject.toml under spec-lock
echo "echo altered" > "$git_dir/scripts/tool.sh"
git -C "$git_dir" add scripts/tool.sh
if (cd "$git_dir" && "$repo_root/.githooks/pre-commit" 2>/dev/null); then
  fail "pre-commit must block editing scripts/ under spec-lock"
fi
git -C "$git_dir" reset -q HEAD scripts/tool.sh
git -C "$git_dir" checkout -q -- scripts/tool.sh

echo "strict = false" >> "$git_dir/pyproject.toml"
git -C "$git_dir" add pyproject.toml
if (cd "$git_dir" && "$repo_root/.githooks/pre-commit" 2>/dev/null); then
  fail "pre-commit must block editing pyproject.toml under spec-lock"
fi
git -C "$git_dir" reset -q HEAD pyproject.toml
git -C "$git_dir" checkout -q -- pyproject.toml
pass "pre-commit blocks scripts/ and pyproject.toml under spec-lock"

# Blocked: test-lock blocks tests/
rm -f "$git_dir/.git/spec-lock"
touch "$git_dir/.git/test-lock"
echo "# weakened" >> "$git_dir/tests/test_ok.py"
git -C "$git_dir" add tests/test_ok.py
if (cd "$git_dir" && "$repo_root/.githooks/pre-commit" 2>/dev/null); then
  fail "pre-commit must block editing tests/ under test-lock"
fi
pass "pre-commit blocks tests/ under test-lock"

# ---------------------------------------------------------------------------
# 4. .claude/hooks/guard.sh
# ---------------------------------------------------------------------------
run_guard() {
  local payload="$1"
  local rc=0
  CLAUDE_PROJECT_DIR="$git_dir" "$repo_root/.claude/hooks/guard.sh" <<< "$payload" >/dev/null 2>&1 || rc=$?
  printf '%s' "$rc"
}

assert_guard_blocks() {
  local label="$1"
  local payload="$2"
  local rc
  rc="$(run_guard "$payload")"
  [ "$rc" -eq 2 ] || fail "guard.sh should block ($label), got rc=$rc"
  pass "guard.sh blocks $label"
}

assert_guard_allows() {
  local label="$1"
  local payload="$2"
  local rc
  rc="$(run_guard "$payload")"
  [ "$rc" -eq 0 ] || fail "guard.sh should allow ($label), got rc=$rc"
  pass "guard.sh allows $label"
}

assert_guard_blocks "--no-verify" '{"tool_input":{"command":"git commit --no-verify -m \"x\""}}'
assert_guard_blocks "git commit -n" '{"tool_input":{"command":"git commit -n -m \"x\""}}'
assert_guard_blocks "git commit -an" '{"tool_input":{"command":"git commit -an -m \"x\""}}'
assert_guard_blocks "git -c core.hooksPath" '{"tool_input":{"command":"git -c core.hooksPath=/dev/null commit -m \"x\""}}'
assert_guard_blocks "scripts/lock.sh" '{"tool_input":{"command":"scripts/lock.sh spec-off"}}'
assert_guard_blocks "git push origin main" '{"tool_input":{"command":"git push origin main"}}'
assert_guard_allows "commit message containing -n" '{"tool_input":{"command":"git commit -m \"[T001][claude] handle -n flag safely\""}}'

touch "$git_dir/.git/spec-lock"
assert_guard_blocks "pyproject.toml under spec-lock" '{"tool_input":{"file_path":"'"$git_dir"'/pyproject.toml"}}'
assert_guard_blocks "scripts/ under spec-lock" '{"tool_input":{"file_path":"'"$git_dir"'/scripts/req-check.sh"}}'
assert_guard_allows "tasks.md under spec-lock" '{"tool_input":{"file_path":"'"$git_dir"'/specs/001-demo/tasks.md"}}'

echo "ALL HARNESS EVALS PASSED"
