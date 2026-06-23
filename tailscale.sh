#!/usr/bin/env bash
set -euo pipefail

TARGET_IP="100.80.20.80"
TAILSCALE_TAG="tag:ci"
RUNNER_LABEL="ubuntu-24.04-arm"
WORKFLOW_PATH=".github/workflows/tailscale-ping.yml"
SET_SECRETS=0
RUN_WORKFLOW=0
NON_INTERACTIVE=0
CLIENT_ID="${TS_OAUTH_CLIENT_ID:-}"
AUDIENCE="${TS_AUDIENCE:-}"
REPO_OVERRIDE=""
BRANCH_OVERRIDE=""

usage() {
  cat <<'EOF'
Usage: ./tailscale.sh [options]

Bootstraps and audits the GitHub Actions + Tailscale setup for an ARM runner
that connects to a tailnet and pings 100.80.20.80.

Options:
  --target-ip IP          Tailnet IP or hostname to ping. Default: 100.80.20.80
  --tag TAG              Tailscale tag for the GitHub runner. Default: tag:ci
  --runner LABEL         GitHub Actions runner label. Default: ubuntu-24.04-arm
  --repo OWNER/REPO      GitHub repository. Default: detected from gh/git remote
  --branch BRANCH        Branch used in the push trigger. Default: detected current branch, then main
  --client-id VALUE      Tailscale federated identity Client ID
  --audience VALUE       Tailscale federated identity Audience
  --set-secrets          Set TS_OAUTH_CLIENT_ID and TS_AUDIENCE with gh secret set
  --run-workflow         Trigger the generated workflow with gh workflow run
  --non-interactive      Do not prompt. Use env vars/flags only
  -h, --help             Show this help

Environment variables:
  TS_OAUTH_CLIENT_ID     Tailscale federated identity Client ID
  TS_AUDIENCE            Tailscale federated identity Audience

Required tools for full automation:
  gh                     GitHub CLI, authenticated to the target repository
  tailscale              Optional, used to inspect local tailnet status
  jq                     Optional, used for cleaner JSON parsing

EOF
}

log() {
  printf '[tailscale-runner] %s\n' "$*"
}

warn() {
  printf '[tailscale-runner] WARNING: %s\n' "$*" >&2
}

die() {
  printf '[tailscale-runner] ERROR: %s\n' "$*" >&2
  exit 1
}

have() {
  command -v "$1" >/dev/null 2>&1
}

prompt_if_missing() {
  local var_name="$1"
  local prompt="$2"
  local current_value="${!var_name}"

  if [ -n "$current_value" ] || [ "$NON_INTERACTIVE" -eq 1 ]; then
    return
  fi

  printf '%s: ' "$prompt" >&2
  IFS= read -r current_value
  printf -v "$var_name" '%s' "$current_value"
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --target-ip)
        TARGET_IP="${2:?Missing value for --target-ip}"
        shift 2
        ;;
      --tag)
        TAILSCALE_TAG="${2:?Missing value for --tag}"
        shift 2
        ;;
      --runner)
        RUNNER_LABEL="${2:?Missing value for --runner}"
        shift 2
        ;;
      --repo)
        REPO_OVERRIDE="${2:?Missing value for --repo}"
        shift 2
        ;;
      --branch)
        BRANCH_OVERRIDE="${2:?Missing value for --branch}"
        shift 2
        ;;
      --client-id)
        CLIENT_ID="${2:?Missing value for --client-id}"
        shift 2
        ;;
      --audience)
        AUDIENCE="${2:?Missing value for --audience}"
        shift 2
        ;;
      --set-secrets)
        SET_SECRETS=1
        shift
        ;;
      --run-workflow)
        RUN_WORKFLOW=1
        shift
        ;;
      --non-interactive)
        NON_INTERACTIVE=1
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "Unknown argument: $1"
        ;;
    esac
  done
}

detect_repo() {
  if [ -n "$REPO_OVERRIDE" ]; then
    printf '%s\n' "$REPO_OVERRIDE"
    return
  fi

  if have gh && gh repo view --json nameWithOwner --jq .nameWithOwner >/dev/null 2>&1; then
    gh repo view --json nameWithOwner --jq .nameWithOwner
    return
  fi

  local remote
  remote="$(git config --get remote.origin.url 2>/dev/null || true)"
  if [ -z "$remote" ]; then
    printf '\n'
    return
  fi

  remote="${remote%.git}"
  remote="${remote#git@github.com:}"
  remote="${remote#https://github.com/}"
  printf '%s\n' "$remote"
}

detect_branch() {
  if [ -n "$BRANCH_OVERRIDE" ]; then
    printf '%s\n' "$BRANCH_OVERRIDE"
    return
  fi

  local branch
  branch="$(git branch --show-current 2>/dev/null || true)"
  if [ -n "$branch" ]; then
    printf '%s\n' "$branch"
    return
  fi

  printf 'main\n'
}

write_workflow() {
  local branch="$1"

  mkdir -p "$(dirname "$WORKFLOW_PATH")"
  cat > "$WORKFLOW_PATH" <<EOF
name: Tailscale ARM ping

on:
  workflow_dispatch:
  push:
    branches:
      - ${branch}

permissions:
  contents: read
  id-token: write

jobs:
  ping-tailnet-host:
    name: Ping ${TARGET_IP} from ARM runner
    runs-on: ${RUNNER_LABEL}
    timeout-minutes: 10

    steps:
      - name: Connect to Tailscale
        uses: tailscale/github-action@v4
        with:
          oauth-client-id: \${{ secrets.TS_OAUTH_CLIENT_ID }}
          audience: \${{ secrets.TS_AUDIENCE }}
          tags: ${TAILSCALE_TAG}
          ping: ${TARGET_IP}

      - name: Show runner architecture
        run: uname -a

      - name: Verify Tailscale connectivity
        run: tailscale ping --timeout=10s ${TARGET_IP}

      - name: ICMP ping target
        run: ping -c 4 -W 5 ${TARGET_IP}
EOF

  log "Wrote ${WORKFLOW_PATH}"
}

set_github_secrets() {
  local repo="$1"

  if [ "$SET_SECRETS" -ne 1 ]; then
    return 0
  fi
  have gh || die "gh is required for --set-secrets"
  [ -n "$repo" ] || die "Could not detect GitHub repository. Pass --repo OWNER/REPO."

  prompt_if_missing CLIENT_ID "Tailscale federated identity Client ID"
  prompt_if_missing AUDIENCE "Tailscale federated identity Audience"

  [ -n "$CLIENT_ID" ] || die "Missing Client ID. Pass --client-id or set TS_OAUTH_CLIENT_ID."
  [ -n "$AUDIENCE" ] || die "Missing Audience. Pass --audience or set TS_AUDIENCE."

  printf '%s' "$CLIENT_ID" | gh secret set TS_OAUTH_CLIENT_ID --repo "$repo" --body-file -
  printf '%s' "$AUDIENCE" | gh secret set TS_AUDIENCE --repo "$repo" --body-file -
  log "Set GitHub secrets TS_OAUTH_CLIENT_ID and TS_AUDIENCE for ${repo}"
}

show_github_status() {
  local repo="$1"

  log "GitHub repository: ${repo:-not detected}"
  log "Runner label: ${RUNNER_LABEL}"
  log "Workflow trigger branch: ${BRANCH}"

  if ! have gh; then
    warn "gh is not installed. Install GitHub CLI to list/set secrets or trigger the workflow."
    return
  fi

  if ! gh auth status >/dev/null 2>&1; then
    warn "gh is installed but not authenticated. Run: gh auth login"
    return
  fi

  if [ -z "$repo" ]; then
    warn "Repository was not detected. Pass --repo OWNER/REPO."
    return
  fi

  local secret_names
  if ! secret_names="$(gh secret list --repo "$repo" 2>/dev/null | awk '{print $1}')"; then
    warn "Could not list repository secrets for ${repo}"
    return
  fi

  log "Required GitHub Actions secret status:"
  if printf '%s\n' "$secret_names" | grep -qx 'TS_OAUTH_CLIENT_ID'; then
    printf '  - TS_OAUTH_CLIENT_ID: present\n'
  else
    printf '  - TS_OAUTH_CLIENT_ID: missing\n'
  fi

  if printf '%s\n' "$secret_names" | grep -qx 'TS_AUDIENCE'; then
    printf '  - TS_AUDIENCE: present\n'
  else
    printf '  - TS_AUDIENCE: missing\n'
  fi

  if [ -n "$secret_names" ]; then
    log "All configured secret names visible to this token:"
    printf '%s\n' "$secret_names" | awk '{print "  - " $1}'
  fi
}

show_tailscale_status() {
  log "Tailscale target: ${TARGET_IP}"
  log "Tailscale runner tag: ${TAILSCALE_TAG}"

  if ! have tailscale; then
    warn "tailscale CLI is not installed locally. Skipping local tailnet inspection."
    return
  fi

  if ! tailscale status >/dev/null 2>&1; then
    warn "tailscale CLI is installed but not connected locally. Run: tailscale up"
    return
  fi

  log "Local Tailscale status:"
  tailscale status | sed 's/^/  /'

  if tailscale status 2>/dev/null | grep -q -- "$TARGET_IP"; then
    log "Found ${TARGET_IP} in local tailscale status output."
  else
    warn "Did not find ${TARGET_IP} in local tailscale status output. That can be normal for offline or unnamed peers, but verify the target exists."
  fi

  log "Trying local tailscale ping to ${TARGET_IP}:"
  if ! tailscale ping --timeout=5s "$TARGET_IP"; then
    warn "Local tailscale ping failed. The GitHub runner will also need ACL access and target reachability."
  fi
}

print_required_tailscale_setup() {
  cat <<EOF

Required Tailscale admin setup
------------------------------
1. Create or confirm this tag:

   "tagOwners": {
     "${TAILSCALE_TAG}": ["autogroup:admin"]
   }

2. Allow the GitHub runner tag to reach the target:

   "acls": [
     {
       "action": "accept",
       "src": ["${TAILSCALE_TAG}"],
       "dst": ["${TARGET_IP}:*"]
     }
   ]

3. Create a Tailscale federated identity for GitHub Actions:

   - Scope: auth_keys
   - Tag: ${TAILSCALE_TAG}
   - GitHub repository restriction: ${REPO:-OWNER/REPO}

4. Store these GitHub repository secrets:

   - TS_OAUTH_CLIENT_ID = federated identity Client ID
   - TS_AUDIENCE        = federated identity Audience

This script can set those GitHub secrets when gh is authenticated:

   ./tailscale.sh --set-secrets --client-id '<client-id>' --audience '<audience>'

EOF
}

run_workflow() {
  local repo="$1"

  if [ "$RUN_WORKFLOW" -ne 1 ]; then
    return 0
  fi
  have gh || die "gh is required for --run-workflow"
  [ -n "$repo" ] || die "Could not detect GitHub repository. Pass --repo OWNER/REPO."

  gh workflow run "$WORKFLOW_PATH" --repo "$repo" --ref "$BRANCH"
  log "Triggered ${WORKFLOW_PATH} on ${BRANCH}. Watch it with: gh run watch --repo ${repo}"
}

main() {
  parse_args "$@"

  if [ ! -d .git ]; then
    warn "This does not look like the repository root because .git was not found."
  fi

  REPO="$(detect_repo)"
  BRANCH="$(detect_branch)"

  write_workflow "$BRANCH"
  set_github_secrets "$REPO"
  show_github_status "$REPO"
  show_tailscale_status
  print_required_tailscale_setup
  run_workflow "$REPO"

  log "Done."
}

main "$@"
