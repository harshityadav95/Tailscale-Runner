# Tailscale Runner

This repository contains a GitHub Actions workflow that starts an ARM64 GitHub-hosted runner, connects it to a Tailscale tailnet, and pings `100.80.20.80`.

Workflow file: `.github/workflows/tailscale-ping.yml`

Bootstrap script: `tailscale.sh`

## What the workflow does

- Runs on GitHub's ARM64 Ubuntu runner: `ubuntu-24.04-arm`.
- Authenticates to Tailscale with workload identity federation.
- Creates an ephemeral Tailscale node tagged as `tag:ci`.
- Uses `tailscale/github-action@v4` with `ping: 100.80.20.80` so the action waits for tailnet connectivity before later steps run.
- Runs `tailscale ping --timeout=10s 100.80.20.80`.
- Runs `ping -c 4 -W 5 100.80.20.80`.

The workflow runs on pushes to `main` and can also be started manually from the GitHub Actions tab with `workflow_dispatch`.

## Bootstrap script

Run the helper script from the repository root:

```bash
./tailscale.sh
```

The script:

- Regenerates `.github/workflows/tailscale-ping.yml`.
- Detects the GitHub repository and current branch where possible.
- Prints the required Tailscale tag, ACL, federated identity, and GitHub secret setup.
- Lists configured GitHub secret names when `gh` is installed and authenticated.
- Inspects local Tailscale status when the `tailscale` CLI is installed and connected.

To set the GitHub secrets with the GitHub CLI:

```bash
./tailscale.sh --set-secrets --client-id '<client-id>' --audience '<audience>'
```

To use different values:

```bash
./tailscale.sh --target-ip 100.80.20.80 --tag tag:ci --runner ubuntu-24.04-arm
```

## Manual setup

The script can create the workflow file and set GitHub secrets, but the Tailscale admin setup must be done in Tailscale first.

### 1. Confirm the target device

Open the Tailscale admin console and confirm that `100.80.20.80` is the device you want the runner to reach.

For this repo, the local check found:

```text
100.80.20.80    skynet-server
```

Make sure the device is online and can respond to the kind of ping you need. The workflow checks both Tailscale connectivity and normal ICMP ping.

### 2. Add the runner tag

1. Open the Tailscale admin console.
2. Go to **Access controls**.
3. Open the policy file editor.
4. Find the top-level `tagOwners` section.
5. Add `tag:ci` if it does not already exist.

Example:

```json
"tagOwners": {
  "tag:ci": ["autogroup:admin"]
}
```

If your policy already has `tagOwners`, merge the `tag:ci` line into the existing object instead of creating a second `tagOwners` block.

### 3. Allow the runner to reach `100.80.20.80`

In the same Tailscale policy file, add an access rule that allows `tag:ci` to reach the target.

If your policy uses `acls`, add or merge this:

```json
"acls": [
  {
    "action": "accept",
    "src": ["tag:ci"],
    "dst": ["100.80.20.80:*"]
  }
]
```

If your policy already has an `acls` array, add only the object inside the existing array.

After editing the policy:

1. Save the policy.
2. Fix any validation errors shown by Tailscale.
3. Confirm `tag:ci` is allowed to reach `100.80.20.80`.

### 4. Create the federated identity

1. Open the Tailscale admin console.
2. Go to **Settings** or **Access controls** and open **Trust credentials**.
3. Create a new credential.
4. Choose **OpenID Connect**.
5. Choose **GitHub Actions** as the issuer if it is available.
6. Configure the identity for this repository:

   ```text
   Repository: harshityadav95/Tailscale-Runner
   Tag: tag:ci
   Scope: auth_keys
   ```

7. Generate the credential.
8. Copy these two values from Tailscale:

   ```text
   Client ID
   Audience
   ```

The Client ID and Audience are not long-lived secrets like an OAuth secret, but this repo stores them as GitHub repository secrets so the workflow can reference them without hardcoding values.

### 5. Add GitHub repository secrets

Open this repository on GitHub:

```text
https://github.com/harshityadav95/Tailscale-Runner
```

Then:

1. Go to **Settings**.
2. Go to **Secrets and variables**.
3. Go to **Actions**.
4. Click **New repository secret**.
5. Add the two secrets below.

| Secret name | Value |
| --- | --- |
| `TS_OAUTH_CLIENT_ID` | The Tailscale federated identity Client ID. |
| `TS_AUDIENCE` | The Tailscale federated identity Audience. |

Do not commit these values to the repository.

You can also set them with the GitHub CLI:

```bash
./tailscale.sh --set-secrets --client-id '<client-id>' --audience '<audience>'
```

### 6. Confirm workflow permissions

The workflow already includes this permission so GitHub can mint the OIDC token used by Tailscale:

```yaml
permissions:
  id-token: write
  contents: read
```

Do not remove `id-token: write`; workload identity federation needs it.

### 7. Run the workflow

Push the repo to GitHub, then either push to `main` or start the workflow manually:

1. Open the GitHub repository.
2. Go to **Actions**.
3. Select **Tailscale ARM ping**.
4. Click **Run workflow**.

You can also trigger it with the GitHub CLI:

```bash
gh workflow run .github/workflows/tailscale-ping.yml --repo harshityadav95/Tailscale-Runner --ref main
```

Watch the run:

```bash
gh run watch --repo harshityadav95/Tailscale-Runner
```

The Tailscale GitHub Action creates an ephemeral node for each workflow run and removes it after the job finishes.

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
