#!/usr/bin/env bash
# Put a FleetOps image live. If it does not work, go back by itself.
# Usage: deploy.sh IMAGE
#
# What happens on an update:
#   1. Odoo stops. Visitors see a "back soon" page.
#   2. A backup is taken. Nobody can change data now, so nothing gets lost.
#   3. The new version updates the database, then starts.
#   4. The site is checked through the proxy.
#   5. If step 3 or 4 fails: the backup and the old version are put back.
# Exit code 0 = new version is live. 1 = it is not.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

case "${1:-}" in '' | -h | --help) usage; exit 1 ;; esac
new="$1"
old="$(current_image)"
backup=
changing=0

require_setup
take_lock

reload_configs() {
    # Settings files are mounted into the containers. Tell them to read again.
    dc exec -T caddy caddy reload --config /etc/caddy/Caddyfile </dev/null >/dev/null 2>&1 ||
        { log "Caddy did not accept config/caddy/Caddyfile."; return 1; }
    dc kill -s SIGHUP prometheus alertmanager blackbox-exporter >/dev/null 2>&1 ||
        log "Note: could not reload the monitoring settings."
}

# Any state but "uninstalled" means there is real data here, even when an
# earlier update was cut off half way.
has_fleetops() {
    local state
    state="$(db_psql -d "$LIVE_DB" -c "SELECT state FROM ir_module_module WHERE name = 'fleetops'" \
        </dev/null 2>/dev/null || true)"
    case "$state" in installed | 'to upgrade' | 'to remove') return 0 ;; *) return 1 ;; esac
}

first_install() {
    log "First install. This takes a few minutes."
    app_run odoo odoo --workers=0 --no-http --stop-after-init -i fleetops </dev/null || return 1
    ODOO_ADMIN_PASSWORD="$(setting ODOO_ADMIN_PASSWORD)" PUBLIC_URL="$(setting PUBLIC_URL)" \
        app_run -e ODOO_ADMIN_PASSWORD -e PUBLIC_URL odoo \
        odoo shell --no-http <scripts/first-install.py | grep FIRST_INSTALL_OK >/dev/null || return 1
}

update_database() {
    log "Updating the database."
    app_run odoo odoo --workers=0 --no-http --stop-after-init -u fleetops </dev/null
}

start_and_check() {
    log "Starting $APP_IMAGE"
    dc up -d --remove-orphans || return 1
    reload_configs || return 1
    ./scripts/smoke.sh "${HEALTH_TIMEOUT:-180}"
}

go_back() {
    trap '' INT TERM
    changing=0
    log "RELEASE FAILED. Going back to $old"
    export APP_IMAGE="$old"
    if ./scripts/restore.sh "$backup" --replace-live --drop-old --yes &&
        dc up -d && ./scripts/smoke.sh "${HEALTH_TIMEOUT:-180}"; then
        log "Rolled back. The old version is live again with its data."
        echo "$(date '+%F %T') rolled-back $new -> $old" >>"$STATE_DIR/releases.log"
    else
        log "ROLLBACK ALSO FAILED. The site needs a person. Backup: $backup"
    fi
    exit 1
}

# A release takes the site down on purpose. Do not wake anyone for that. The
# silence ends by itself, so a site that stays down is still reported.
mute_site_alerts() {
    dc exec -T alertmanager amtool --alertmanager.url=http://localhost:9093 silence add \
        'alertname=~"SiteDown|HighErrorRate"' --duration=10m --author=deploy --comment="release $new" \
        </dev/null >/dev/null 2>&1 || log "Note: could not mute the site alerts."
}

docker image inspect "$new" >/dev/null 2>&1 || docker pull "$new" ||
    fail "image $new was not found. Nothing was changed."

export APP_IMAGE="$new"
log "Release $new (now live: ${old:-nothing})"
dc up -d --wait db || fail "the database does not start. Nothing was changed."

if ! has_fleetops; then
    first_install || fail "the first install failed. Fix the problem and run this again."
    start_and_check || fail "the first install does not answer. See the odoo logs: make logs"
else
    [ -n "$old" ] || fail "state/current-image is missing, so there is no way back. Write the name of the running image into it first."
    trap '[ "$changing" = 0 ] || go_back' INT TERM
    mute_site_alerts
    dc stop odoo
    if ! backup="$(APP_IMAGE="$old" ./scripts/backup.sh --label pre-deploy)"; then
        APP_IMAGE="$old" dc up -d odoo
        fail "the backup failed, so the release was stopped. The old version was started again."
    fi
    changing=1
    { update_database && start_and_check; } || go_back
    changing=0
    if [ "$old" != "$new" ]; then
        write_state previous-image "$old"
        write_state previous-backup "$backup"
    fi
fi

write_state current-image "$new"
echo "$(date '+%F %T') live $new" >>"$STATE_DIR/releases.log"
log "Done. $new is live at $(setting PUBLIC_URL)"
