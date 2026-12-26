# FleetOps pipeline

Everything needed to test, build, release, watch and back up **FleetOps**, a
fleet and delivery app built on Odoo 19. The app itself lives in its own
repository. This one takes a version of it and runs it safely.

What it does:

- **Builds** one image with Odoo, FleetOps and its settings inside.
- **Tests** that exact image: all 202 FleetOps tests on a fresh database, then a scan for known security holes.
- **Releases** with a backup first, a check after, and an automatic way back when the new version does not work.
- **Watches** the site, database, server and backups, with a dashboard and alerts.
- **Backs up** the data, and proves the backups work by restoring them.

![Dashboard](docs/dashboard.png)

*The dashboard after four test releases in a row. The red bars are visitors who
got the "back soon" page, and the alert is real.*

## How it fits together

```mermaid
flowchart LR
    visitor([Visitor]) -->|80 / 443| caddy

    subgraph server [Server, all in Docker]
        caddy[Caddy<br>proxy and HTTPS] --> odoo[Odoo 19<br>+ FleetOps]
        odoo --> db[(PostgreSQL 15)]

        subgraph watch [Monitoring, only from the server itself]
            prometheus[Prometheus] --> grafana[Grafana]
            prometheus --> alertmanager[Alertmanager]
        end

        prometheus -.->|opens the site| caddy
        prometheus -.->|exporters| db
        backup[Backup script] --> db
        backup --> odoo
    end

    subgraph github [GitHub Actions]
        check[Lint and script tests] --> build[Build image] --> test[FleetOps tests] --> scan[Security scan] --> registry[(Image registry)]
    end

    registry -->|Deploy, by hand, over SSH| server
    alertmanager -.->|optional| discord([Discord])
```

## Run it on your computer

You need Docker (with Compose), Git, Make and Python 3, about 8 GB of disk and
3 GB of memory for Docker.

```bash
git clone <this repository> && cd fleetops-pipeline
./scripts/setup.sh     # writes .env with random passwords
make up                # gets FleetOps, builds it, starts everything
```

FleetOps itself comes from [its own repository](https://github.com/diwaskhanal/fleetops). To use your own copy, a
folder or a Git address, change `FLEETOPS_REPO` in `.env` before `make up`.

The first start takes a few minutes. Then open:

| What | Address | Login |
|---|---|---|
| FleetOps | http://localhost:8088 | `admin`, `ODOO_ADMIN_PASSWORD` from `.env` |
| Grafana | http://localhost:3300 | `admin`, `GRAFANA_ADMIN_PASSWORD` from `.env` |
| Prometheus | http://localhost:9390 | none |
| Alertmanager | http://localhost:9393 | none |

`make` lists the other commands. `make down` stops everything and keeps the data.

## How each part works

### Image

[docker/Dockerfile](docker/Dockerfile) adds the FleetOps code and settings to
the official Odoo image, which is pinned to one exact version. It runs as a
normal user that cannot change the code, and has a health check. The tag is
`<FleetOps commit>-<pipeline commit>`, so you always know what is running.

The code is **not** in the usual `/mnt/extra-addons`. The official image makes
that folder a volume, and Docker can then keep serving old code after an update.

### Source

`FLEETOPS_REPO` and `FLEETOPS_REF` in `.env` say where FleetOps comes from: a
folder or a Git address, and a branch, tag or commit. Only committed files are
used, and the original is never changed.

### Stack

[compose.yaml](compose.yaml) starts ten containers. Only Caddy can be reached
from outside. The database is on a closed network. The monitoring pages listen
on `127.0.0.1`. Odoo uses a database login that is not a superuser, and the
page for managing databases is blocked. Passwords come from `.env` and are given
to containers as files.

### Release and rollback

```bash
./scripts/deploy.sh IMAGE
```

1. Odoo stops. Visitors see a "back soon" page.
2. A backup is taken. Nobody can change data now, so nothing is lost later.
3. The new version updates the database and starts.
4. The script opens the health page, the login page and a FleetOps page through the proxy.
5. If step 3 or 4 fails, the backup and the old version are put back.

If you find a problem later, go back by hand:

```bash
./scripts/rollback.sh                # old code, today's data
./scripts/rollback.sh --with-data    # old code and old data, if the release damaged data
```

### Backup and restore

```bash
./scripts/backup.sh                                # database and uploaded files
./scripts/restore-drill.sh                         # prove that the newest backup works
./scripts/restore.sh backups/NAME --into test_copy # restore next to the live data
./scripts/restore.sh backups/NAME --replace-live   # make it the live data
```

The drill restores into a new database, opens it with Odoo, compares every
uploaded file with its checksum, and removes the copy. Backups older than 14
days are removed, but the newest 3 always stay.

### Monitoring

The dashboard loads by itself. Alerts are in
[alerts.yml](config/prometheus/alerts.yml):

| Alert | When |
|---|---|
| SiteDown | the health or login page fails for 1 minute |
| DatabaseDown | PostgreSQL cannot be reached for 1 minute |
| HighErrorRate | more than 5% of visitor requests fail |
| DiskNearlyFull | less than 15% of the disk is free |
| BackupTooOld / BackupMissing | no good backup for 26 hours, or none at all |
| RestoreNotTested | a restore drill was done, but not in the last 35 days |
| SiteSlow, MemoryLow, DatabaseConnectionsHigh, MonitoringTargetDown, ContainerNumbersMissing | early warnings |

A release mutes SiteDown and HighErrorRate for 10 minutes, because it takes the
site down on purpose.

To get alerts in Discord, set `ALERT_WEBHOOK_URL` and
`ALERTMANAGER_CONFIG=discord.yml` in `.env`, then release again.

### GitHub Actions

[ci.yml](.github/workflows/ci.yml) runs on every change. It publishes the image
from `main` only, and it publishes the same image that was tested. It also runs
every Monday to catch new security holes. Set the repository variable
`FLEETOPS_REPO` (`owner/name`) to switch on the image part. A private FleetOps
repository also needs the secret `FLEETOPS_TOKEN`.

[deploy.yml](.github/workflows/deploy.yml) is started by hand and does nothing
until `DEPLOY_ENABLED` is `true`. The list of settings is at the top of the file.

The workflows only call the scripts in this repository, so the same checks run
on your computer.

## Put it on a server

1. Install Docker on a Linux server and point your domain at it. Open ports 80 and 443.
2. Make a user that may use Docker. That user has full control of the server, so give it its own SSH key.
3. Copy `scripts/` and `.env.example` to `/opt/fleetops` and run `./scripts/setup.sh`.
4. In `.env` set `SITE_ADDRESS` to the domain, `PUBLIC_URL` to `https://` plus the domain, `PUBLIC_BIND=0.0.0.0`, `HTTP_PORT=80` and `HTTPS_PORT=443`.
5. Fill in the settings listed in `deploy.yml`, set `DEPLOY_ENABLED` to `true`, and run the Deploy workflow.
6. Add a daily backup and a monthly drill with `crontab -e`:

```cron
15 2 * * * cd /opt/fleetops && ./scripts/backup.sh >>state/backup.log 2>&1
15 4 1 * * cd /opt/fleetops && ./scripts/restore-drill.sh >>state/drill.log 2>&1
```

7. **Copy the backups to another place**, for example with `rsync` from another machine. A backup on the same server is lost together with the server.

To see Grafana from your computer: `ssh -L 3300:127.0.0.1:3300 USER@SERVER`.

## Tests

```bash
make lint         # all files, and the alert rules with made-up numbers
make test         # the scripts, with a fake docker
make test-addon   # the FleetOps tests, on a throwaway database
make scan         # known security holes in the image

# With the real stack running. Local use only.
./tests/e2e/restore.sh        # delete data, get it back from a backup
./tests/e2e/bad-release.sh    # two broken releases, both undone
./tests/e2e/rollback.sh       # go back by hand, with and without the data
./tests/e2e/alert.sh          # stop the database, see the alert come and go
./tests/e2e/remote-deploy.sh  # release over SSH to a pretend server (make down first)
```

[docs/test-results.md](docs/test-results.md) shows what was run, and what has
not been proven yet.

## Known limits

- **Short downtime.** The site is offline during a release while the backup and update run. Avoiding that needs a second Odoo server and careful database changes.
- **One server.** If the machine breaks, the site is down until you restore on a new one.
- **A daily backup can lose a day of work.** Continuous database archiving would make that minutes.
- **Automatic rollback covers the app, its settings and its data**, not changes to Caddy, Compose or monitoring files. For those, run Deploy from an older commit.
- **The scan stops only for critical holes that have a fix.** Others are listed in the report.
- **If the whole server is down, no alert is sent**, because the alerts run on it. Use a free outside check as well.
- **No sign-up rate limit** in the proxy. FleetOps has public sign-up pages.
- **cAdvisor needs wide access to the server** to read container numbers. Remove it if you do not need them.
