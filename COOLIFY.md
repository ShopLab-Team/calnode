# Calnode on Coolify

Coolify builds the [Dockerfile](Dockerfile) from `deploy`. The single `calnode`
service serves the UI and API. Keep one replica on one server. The named volume
`calnode-data` holds SQLite and uploaded files under `/data`.

## First deployment

1. Create a [Git-based Docker Compose application](https://coolify.io/docs/applications/builds/docker-compose)
   from `https://github.com/ShopLab-Team/calnode`. Use a GitHub App connection
   for automatic deploys on pushes to `deploy`, or deploy manually.
2. Select branch `deploy`, base directory `/` and Compose location
   `/docker-compose.yml`. Keep Coolify's managed proxy routing and turn off PR
   previews for this production resource.
3. Point your hostname at the server. Assign `https://book.example.com:3000`
   to the `calnode` service, replacing the example host. The suffix routes
   requests to the internal port. Visitors use normal HTTPS.
4. Set the [environment variables](https://coolify.io/docs/applications/configuration/environment-variables)
   below. Keep secrets available at runtime only. To include the Git revision
   in `/version`, make `SOURCE_COMMIT` available during build under Advanced → Build.

| Variable | Value |
| --- | --- |
| `BASE_URL` | Required. Public HTTPS origin such as `https://book.example.com`, without `:3000` or a trailing slash. |
| `CALNODE_ENCRYPTION_KEY` | Required. Generate once with `openssl rand -hex 32` and reuse on every deploy. |
| `CALNODE_RECOVERY_SECRET` | Recommended from first boot. Run the same command again and store this second value separately. |
| `TRUSTED_PROXY_CIDRS` | Optional. List only trusted proxy addresses or networks for per-client rate limiting. |

Restrict access to the first setup until you create the owner account. Deploy,
wait for `/readyz` to return HTTP 200, then open `/admin/` to complete setup.
Configure email and Google in Settings. Optional Microsoft and Zoom credentials
are listed in [docker-compose.yml](docker-compose.yml).

Before accepting bookings, configure and test [Litestream backups](DEPLOY.md#6-backups-litestream)
or another SQLite-aware backup. Back up uploads separately. Preserve the volume
and keys across deployments. If setup reappears after an update, stop and check
the volume before creating another owner.

## Bringing in upstream changes

1. In the fork, select `main` and use **Sync fork → Update branch**.
2. [Compare main into deploy](https://github.com/ShopLab-Team/calnode/compare/deploy...main?expand=1).
   Check that both sides use `ShopLab-Team/calnode`, with base `deploy` and
   head `main`. Open the PR, review the changes and check your backup.
3. Use **Create a merge commit** to preserve upstream history for the next sync.
   Deploy the merged revision in Coolify if automatic deploys are off.
   Check `/readyz`, `/version` and the existing admin account.

Keep fork-specific work on branches based on `deploy` and target `deploy`
with their PRs. GitHub Actions is disabled in this fork's repository settings.
The upstream workflow files can stay unchanged.
