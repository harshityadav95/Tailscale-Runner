# Tailscale Runner Project

## Goal

This project verifies that a GitHub-hosted ARM64 runner can join a private Tailscale network and reach `100.80.20.80` (`skynet-server`) during a GitHub Actions run.

The runner should be temporary, tagged as `tag:ci`, and authenticated without storing a long-lived Tailscale auth key in GitHub.

## Main Files

- `.github/workflows/tailscale-ping.yml`: GitHub Actions workflow.
- `README.md`: short user-facing setup and run instructions.
- `claude.md`: project context and maintenance notes.
- `agents.md`: pointer for coding agents.

## Required Tailscale Setup

The Tailscale policy must define `tag:ci` and allow that tag to reach `100.80.20.80`.

Example tag owner:

```json
"tagOwners": {
  "tag:ci": ["autogroup:admin"]
}
```

If the tailnet uses grants, this works:

```json
"grants": [
  {
    "src": ["tag:ci"],
    "dst": ["100.80.20.80"],
    "ip": ["*"]
  }
]
```

If the tailnet uses legacy ACLs, use:

```json
"acls": [
  {
    "action": "accept",
    "src": ["tag:ci"],
    "dst": ["100.80.20.80:*"]
  }
]
```

## Required Trust Credential

Create a Tailscale trust credential:

```text
Type: OpenID Connect
Description: GitHub Runner
Issuer: GitHub
Issuer URI: https://token.actions.githubusercontent.com
Subject: repo:harshityadav95/Tailscale-Runner:ref:refs/heads/main
Custom claims: empty
Scope: auth_keys
Tag: tag:ci
```

Copy the generated values into GitHub Actions repository secrets:

```text
TS_OAUTH_CLIENT_ID = Tailscale Client ID
TS_AUDIENCE        = Tailscale Audience
```

## Workflow Behavior

The workflow:

1. Starts on `ubuntu-24.04-arm`.
2. Connects to Tailscale with `tailscale/github-action@v4`.
3. Uses `tag:ci`.
4. Uses the action's `ping` input to wait for `100.80.20.80`.
5. Runs `tailscale ping --until-direct=false --c=3 --timeout=10s 100.80.20.80`.
6. Runs `ping -c 4 -W 5 100.80.20.80`.

DERP is acceptable for Tailscale connectivity. Do not require a direct connection unless the project goal changes.

The normal ICMP ping may fail if the server firewall blocks ICMP. In that case, Tailscale is still working if the Tailscale ping passed.

## Getting Started

1. Confirm the Tailscale policy has `tag:ci` and access to `100.80.20.80`.
2. Create the Tailscale OpenID Connect trust credential.
3. Add `TS_OAUTH_CLIENT_ID` and `TS_AUDIENCE` in GitHub repository secrets.
4. Push changes to `main`.
5. Run **Tailscale ARM ping** from GitHub Actions.

## Maintenance Notes

- Keep `permissions.id-token: write` in the workflow. The Tailscale action needs it for GitHub OIDC.
- Keep `permissions.contents: read` as the minimal repository permission.
- If the workflow runs from a branch other than `main`, update the Tailscale trust credential subject to match that branch.
- If the target changes, update both the workflow and docs.
- Avoid reintroducing a local setup shell script unless there is a clear need to automate Tailscale API changes.
