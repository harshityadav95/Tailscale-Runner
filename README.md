# Tailscale Runner

This repository contains a GitHub Actions workflow that starts an ARM64 GitHub-hosted runner, connects it to a Tailscale tailnet, and pings `100.80.20.80`.

Workflow file: `.github/workflows/tailscale-ping.yml`

## What the workflow does

- Runs on GitHub's ARM64 Ubuntu runner: `ubuntu-24.04-arm`.
- Authenticates to Tailscale with workload identity federation.
- Creates an ephemeral Tailscale node tagged as `tag:ci`.
- Uses `tailscale/github-action@v4` with `ping: 100.80.20.80` so the action waits for tailnet connectivity before later steps run.
- Runs `tailscale ping --timeout=10s 100.80.20.80`.
- Runs `ping -c 4 -W 5 100.80.20.80`.

The workflow runs on pushes to `main` and can also be started manually from the GitHub Actions tab with `workflow_dispatch`.

## Required Tailscale setup

1. Create a Tailscale tag for the GitHub runner, for example:

   ```json
   "tagOwners": {
     "tag:ci": ["autogroup:admin"]
   }
   ```

2. Allow the tagged runner to reach `100.80.20.80` in your Tailscale policy. A minimal ACL-style example is:

   ```json
   "acls": [
     {
       "action": "accept",
       "src": ["tag:ci"],
       "dst": ["100.80.20.80:*"]
     }
   ]
   ```

3. Create a Tailscale federated identity for GitHub Actions.

   Recommended settings:

   - Scope: `auth_keys`
   - Tag: `tag:ci`
   - Repository restriction: this GitHub repository

The Tailscale GitHub Action creates an ephemeral node for each workflow run and removes it after the job finishes.

## GitHub secrets to create

Create these as repository secrets in GitHub:

| Secret name | Value |
| --- | --- |
| `TS_OAUTH_CLIENT_ID` | The Tailscale federated identity Client ID. |
| `TS_AUDIENCE` | The Tailscale federated identity Audience. |

Do not commit these values to the repository.

The workflow also requires this permission so GitHub can mint the OIDC token used by Tailscale:

```yaml
permissions:
  id-token: write
  contents: read
```

## Alternative secret-based authentication

Workload identity federation is preferred. If you decide to use an OAuth client instead, keep these repository secrets:

| Secret name | Value |
| --- | --- |
| `TS_OAUTH_CLIENT_ID` | Tailscale OAuth client ID. |
| `TS_OAUTH_SECRET` | Tailscale OAuth client secret. |

Then change the Tailscale step to:

```yaml
- name: Connect to Tailscale
  uses: tailscale/github-action@v4
  with:
    oauth-client-id: ${{ secrets.TS_OAUTH_CLIENT_ID }}
    oauth-secret: ${{ secrets.TS_OAUTH_SECRET }}
    tags: tag:ci
    ping: 100.80.20.80
```

If you use an auth key instead, create a reusable, ephemeral, tagged, and pre-approved key when device approval is enabled. Store it as:

| Secret name | Value |
| --- | --- |
| `TAILSCALE_AUTHKEY` | Tailscale auth key for `tag:ci`. |

Then change the Tailscale step to:

```yaml
- name: Connect to Tailscale
  uses: tailscale/github-action@v4
  with:
    authkey: ${{ secrets.TAILSCALE_AUTHKEY }}
    ping: 100.80.20.80
```

## Notes

- `ubuntu-24.04-arm` is an ARM64 Linux GitHub-hosted runner label. If your GitHub plan or repository cannot use it, replace `runs-on` with your own self-hosted ARM64 runner labels.
- The action's `ping` input checks Tailscale peer connectivity. The final `ping` step checks ICMP from the runner. If Tailscale connects but the ICMP step fails, confirm that `100.80.20.80` responds to ICMP and that your Tailscale policy allows the tagged runner to reach it.
- Tailscale's GitHub Action documentation: https://tailscale.com/docs/integrations/github/github-action
