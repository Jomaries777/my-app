#!/usr/bin/env bash
# Claude Code PreToolUse hook. Exit 2 = block (stderr is shown to Claude).
input="$(cat)"
root="${CLAUDE_PROJECT_DIR:-.}"
lock="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/spec-lock"
cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty')"
file="$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')"

# 1. Never bypass or switch off git hooks, push directly to main, or touch locks.
if [ -n "$cmd" ]; then
  if printf '%s' "$cmd" | grep -qE -- '--no-verify|core\.hooksPath|GIT_CONFIG|spec-lock|test-lock|scripts/lock\.sh'; then
    echo "BLOCKED: bypassing git hooks or changing the spec or test lock is not allowed. Ask the human." >&2
    exit 2
  fi
  if python3 - "$cmd" <<'PY'
import shlex
import sys

cmd = sys.argv[1]
try:
    tokens = shlex.split(cmd)
except ValueError:
    tokens = cmd.split()

# Split compound commands on shell operators.
segments: list[list[str]] = [[]]
for tok in tokens:
    if tok in {"&&", "||", ";", "|"}:
        segments.append([])
    else:
        segments[-1].append(tok)

for seg in segments:
    if not seg:
        continue
    # Strip leading env var assignments (KEY=VAL).
    i = 0
    while i < len(seg) and "=" in seg[i] and not seg[i].startswith("-"):
        i += 1
    seg = seg[i:]
    if not seg or seg[0] != "git":
        continue
    # Locate git subcommand skipping global flags like -C <dir>, -c <k=v>.
    j = 1
    while j < len(seg):
        t = seg[j]
        if t in {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}:
            if t == "-c" and j + 1 < len(seg) and "hookspath" in seg[j + 1].lower():
                sys.exit(0)  # match -> block
            j += 2
            continue
        if t.startswith("-c") and "hookspath" in t.lower():
            sys.exit(0)  # match -> block
        if t.startswith("-"):
            j += 1
            continue
        break
    if j >= len(seg):
        continue
    sub = seg[j]
    args = seg[j + 1 :]
    if sub == "commit":
        k = 0
        while k < len(args):
            a = args[k]
            if a == "--":
                break
            if a in {"-m", "-F", "-C", "-c", "-t", "-u", "--message", "--file", "--author", "--date"}:
                k += 2
                continue
            if a == "--no-verify":
                sys.exit(0)  # match -> block
            if a.startswith("-") and not a.startswith("--"):
                # Short flag cluster (e.g. -n, -an, -nm); stop inspecting cluster at 'm'/'F'/'C'/'c'/'t'
                for ch in a[1:]:
                    if ch == "n":
                        sys.exit(0)  # match -> block
                    if ch in {"m", "F", "C", "c", "t"}:
                        break
            k += 1
    elif sub == "push":
        for a in args:
            if a == "main" or a.endswith(":main") or a == "refs/heads/main" or a.endswith(":refs/heads/main"):
                sys.exit(0)  # match -> block

sys.exit(1)  # safe
PY
  then
    echo "BLOCKED: git commit -n/--no-verify, hooksPath overrides, and direct pushes to main are not allowed." >&2
    exit 2
  fi
fi

# 1b. Never change the git identity (agents commit only with --author from .agent-identity).
#     Reading it (git config --get user.email) is fine; setting it is not.
if [ -n "$cmd" ] && printf '%s' "$cmd" | grep -qE -- \
  'config([[:space:]]+--(global|local|worktree|system))?[[:space:]]+user\.(name|email)[[:space:]]+[^-[:space:];&|]|-c[[:space:]]*user\.(name|email)=|GIT_(AUTHOR|COMMITTER)_(NAME|EMAIL)='; then
  echo "BLOCKED: agents never change the git identity. Commit with --author from .agent-identity (see AGENTS.md, Commit identity)." >&2
  exit 2
fi

# 1c. Harness files are changed by the human only (hooks, hook settings, identity, locks).
case "$file" in
  */.githooks/*|.githooks/*|*/.claude/hooks/*|.claude/hooks/*|*/.claude/settings.json|.claude/settings.json|*/.agent-identity|.agent-identity|*/scripts/lock.sh|scripts/lock.sh)
    echo "BLOCKED: $file is part of the agent harness. Ask the human to change it." >&2; exit 2 ;;
esac

# 2. While the spec lock is on, spec/governance/enforcement artifacts are read-only (tasks.md ticks allowed).
if [ -n "$file" ] && [ -f "$lock" ]; then
  case "$file" in
    */specs/*/tasks.md|specs/*/tasks.md) ;;
    */specs/*|specs/*|*/intents/*|intents/*|*/.specify/*|.specify/*|*/AGENTS.md|AGENTS.md|*/CLAUDE.md|CLAUDE.md|*/REVIEW.md|REVIEW.md|*/scripts/*|scripts/*|*/.githooks/*|.githooks/*|*/.claude/*|.claude/*|*/.github/*|.github/*|*/evals/*|evals/*|*/pyproject.toml|pyproject.toml)
      echo "BLOCKED: $file is locked during implementation. STOP and hand back to the orchestrator." >&2
      exit 2 ;;
  esac
fi

# 3. While the test lock is on (bug fixes), tests are read-only.
if [ -n "$file" ] && [ -f "${lock%/spec-lock}/test-lock" ]; then
  case "$file" in
    */tests/*|tests/*|*/test/*|test/*|*/conftest.py|conftest.py|*/test_*.py|test_*.py|*_test.py)
      echo "BLOCKED: $file is locked during this fix. Fix the code, not the test." >&2
      exit 2 ;;
  esac
fi

# 4. Always protected: lockfiles and generated code.
case "$file" in
  */uv.lock|uv.lock|*/poetry.lock|poetry.lock|*/generated/*|generated/*)
    echo "BLOCKED: $file is generated. Use the package manager or change the source." >&2; exit 2 ;;
esac
exit 0
