#!/usr/bin/env bash
# Usage: scripts/push-as-agent.sh [gh pr create options...]
#
# Run by the human. Pushes the current branch and opens its pull request as the
# agent GitHub App (the bot in .agent-identity), not as you. GitHub never lets a
# PR's author approve it, so a PR you open yourself can't get the approval that
# the main-protection ruleset requires. A PR the bot opens, you can approve.
#
# With no options the PR is created with --fill (title and body from the commits).
# If the branch already has an open PR, the script only pushes.
#
# One-time setup:
#   1. In the App's settings (GitHub -> Settings -> Developer settings -> GitHub Apps),
#      give it Repository permissions Contents: Read and write, Pull requests:
#      Read and write (and Workflows: Read and write to push .github/workflows/
#      changes), install it on this repository, and generate a private key.
#   2. Keep the key OUTSIDE the repository, for example:
#        mkdir -p ~/.config/my-app && mv ~/Downloads/<app>.*.private-key.pem ~/.config/my-app/agent-app.pem
#        chmod 600 ~/.config/my-app/agent-app.pem
#   3. Create ~/.config/my-app/agent-app.env (or export the same variables):
#        AGENT_APP_ID=<the App ID from the App's settings page>
#        AGENT_APP_KEY=$HOME/.config/my-app/agent-app.pem
#
# The token lasts one hour, is used only for this push and this PR, and is never
# saved: your own git and gh logins are left as they are.
set -euo pipefail

AGENT_APP_ENV="${AGENT_APP_ENV:-$HOME/.config/my-app/agent-app.env}"
GITHUB_API="${GITHUB_API:-https://api.github.com}"

die() { echo "push-as-agent: $*" >&2; exit 1; }

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

# make_jwt <app-id> <private-key.pem>: a 9-minute App JWT (RS256).
make_jwt() {
  local now header payload unsigned sig
  now=$(date +%s)
  header=$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)
  payload=$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' $((now - 60)) $((now + 540)) "$1" | b64url)
  unsigned="$header.$payload"
  sig=$(printf '%s' "$unsigned" | openssl dgst -sha256 -sign "$2" | b64url) \
    || die "could not sign with $2 (is it the App's private key?)"
  printf '%s.%s' "$unsigned" "$sig"
}

# repo_slug <remote-url>: owner/name for an https or ssh github.com URL.
repo_slug() {
  local s="$1"
  case "$s" in
    https://github.com/*) s="${s#https://github.com/}" ;;
    git@github.com:*) s="${s#git@github.com:}" ;;
    ssh://git@github.com/*) s="${s#ssh://git@github.com/}" ;;
    *) die "origin is not a github.com URL: $s" ;;
  esac
  printf '%s' "${s%.git}"
}

api() { # api <method> <path> <bearer> [json-body]
  curl -sS --fail-with-body -X "$1" \
    -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" \
    -H "Authorization: Bearer $3" ${4:+-d "$4"} "$GITHUB_API$2"
}

# Run git with only the agent token as the github.com credential. An empty
# credential.helper resets the helpers from your gitconfig (gh, osxkeychain), so
# nothing reads or stores your own login. The token reaches the helper through
# the environment, not the command line.
# shellcheck disable=SC2016  # $1 and $AGENT_GH_TOKEN expand in the helper, not here
git_as_agent() {
  AGENT_GH_TOKEN="$token" git \
    -c credential.helper= \
    -c credential.https://github.com.helper= \
    -c 'credential.https://github.com.helper=!f() { [ "$1" = get ] && printf "username=x-access-token\npassword=%s\n" "$AGENT_GH_TOKEN"; :; }; f' \
    "$@"
}

main() {
  command -v jq >/dev/null || die "jq is required (brew install jq)"
  command -v gh >/dev/null || die "gh is required (brew install gh)"
  # shellcheck disable=SC1090
  [ -f "$AGENT_APP_ENV" ] && . "$AGENT_APP_ENV"
  [ -n "${AGENT_APP_ID:-}" ] || die "set AGENT_APP_ID in $AGENT_APP_ENV (see the setup notes at the top of $0)"
  [ -n "${AGENT_APP_KEY:-}" ] || die "set AGENT_APP_KEY in $AGENT_APP_ENV"
  [ -r "$AGENT_APP_KEY" ] || die "can't read the private key $AGENT_APP_KEY"
  case "$(cd "$(dirname "$AGENT_APP_KEY")" && pwd)/" in
    "$(git rev-parse --show-toplevel)"/*) die "the private key must live outside the repository" ;;
  esac

  local branch default slug jwt app_slug inst token pr
  branch=$(git symbolic-ref --quiet --short HEAD) || die "not on a branch"
  default=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)
  [ "$branch" != "${default#origin/}" ] && [ "$branch" != main ] \
    || die "never push $branch directly; push a feature branch and open a PR"
  [ "$(git rev-list --count "$default..HEAD")" -gt 0 ] \
    || die "$branch has no commits that aren't on $default yet. Commit your changes first."
  slug=$(repo_slug "$(git remote get-url origin)")

  jwt=$(make_jwt "$AGENT_APP_ID" "$AGENT_APP_KEY")
  app_slug=$(api GET /app "$jwt" 2>/dev/null | jq -r .slug) \
    || die "GitHub rejected App ID $AGENT_APP_ID with key $AGENT_APP_KEY: the ID and key don't belong to the same App"
  inst=$(api GET "/repos/$slug/installation" "$jwt" 2>/dev/null | jq -r .id) \
    || die "the App $app_slug is not installed on $slug. Install it: https://github.com/apps/$app_slug/installations/new"
  token=$(api POST "/app/installations/$inst/access_tokens" "$jwt" \
    "{\"repositories\":[\"${slug#*/}\"]}" | jq -r .token) \
    || die "could not get an installation token for $slug"
  [ -n "$token" ] && [ "$token" != null ] || die "empty installation token"

  echo "Pushing $branch to $slug as the agent App..."
  git_as_agent push -u origin "$branch"

  if pr=$(GH_TOKEN="$token" gh pr view "$branch" --repo "$slug" --json url,state,author \
      --jq 'select(.state == "OPEN") | "\(.url) (opened by \(.author.login))"' 2>/dev/null) && [ -n "$pr" ]; then
    echo "Open PR already exists: $pr"
    case "$pr" in *"[bot]"*|*"(opened by app/"*) ;; *)
      echo "It was opened by a person, who can't approve it. Close it and run this script again to reopen it as the agent." ;;
    esac
    return 0
  fi
  [ $# -gt 0 ] || set -- --fill
  GH_TOKEN="$token" gh pr create --repo "$slug" --head "$branch" "$@"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
