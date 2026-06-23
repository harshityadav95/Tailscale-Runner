# Tailscale Runner

GitHub Actions workflow that runs on an ARM64 GitHub-hosted runner, joins a Tailscale tailnet, and verifies access to `100.80.20.80`.

Workflow: `.github/workflows/tailscale-ping.yml`

## What It Does

- Runs on `ubuntu-24.04-arm`.
- Authenticates to Tailscale with GitHub OIDC workload identity federation.
- Creates an ephemeral Tailscale node tagged `tag:ci`.
- Checks Tailscale reachability to `100.80.20.80`.
- Runs a normal ICMP ping to `100.80.20.80`.

## Required Setup

In Tailscale:

- Add/confirm `tag:ci` in `tagOwners`.
- Allow `tag:ci` to reach `100.80.20.80`.
- Create a GitHub Actions OpenID Connect trust credential.

Use these trust credential fields:

```text
Description: GitHub Runner
Issuer: GitHub
Issuer URI: https://token.actions.githubusercontent.com
Subject: repo:harshityadav95/Tailscale-Runner:ref:refs/heads/main
Custom claims: empty
Scope: auth_keys
Tag: tag:ci
```

In GitHub repository secrets:

| Secret | Value |
| --- | --- |
| `TS_OAUTH_CLIENT_ID` | Tailscale trust credential Client ID |
| `TS_AUDIENCE` | Tailscale trust credential Audience |

## Run

Push to `main`, or run manually from **GitHub > Actions > Tailscale ARM ping > Run workflow**.

With GitHub CLI:

```bash
gh workflow run .github/workflows/tailscale-ping.yml --repo harshityadav95/Tailscale-Runner --ref main
gh run watch --repo harshityadav95/Tailscale-Runner
```

## Notes

- DERP reachability is valid Tailscale connectivity. The workflow uses `tailscale ping --until-direct=false` so it does not fail only because a direct peer-to-peer path was not established.
- The final `ping -c 4` step can still fail if `skynet-server` blocks ICMP. If Tailscale connectivity passes but ICMP fails, check the server firewall or make the ICMP step diagnostic-only.
- More project details are in `claude.md`.
