#!/usr/bin/env bash
# Check the running site through the proxy, the way a visitor reaches it.
# Usage: smoke.sh [SECONDS]     how long to wait for it to be ready, default 180
set -euo pipefail
. "$(dirname "$0")/lib.sh"

limit="${1:-180}"
site=http://caddy:8081

# Runs inside the odoo container, so a container that is down fails too.
get() { dc exec -T odoo curl -sS -m 20 "$@" </dev/null 2>&1; }

check() {
    problem="health page: the app or its database is not ready"
    get -f "$site/web/health?db_server_status=true" | grep '"pass"' >/dev/null || return 1
    problem="login page: does not show the login form"
    get -f "$site/web/login" | grep 'name="login"' >/dev/null || return 1
    # Answers "please log in" when FleetOps is loaded, "not found" when not.
    problem="FleetOps driver page: is not there"
    get -o /dev/null -w '%{http_code} %{redirect_url}' "$site/fleet/driver" |
        grep '^303 .*/web/login' >/dev/null || return 1
    problem="database page: must be closed, but is open"
    get -o /dev/null -w '%{http_code}' "$site/web/database/manager" | grep '^404$' >/dev/null || return 1
}

end=$(($(date +%s) + limit))
until check; do
    if [ "$(date +%s)" -ge "$end" ]; then
        log "Site check failed. $problem"
        exit 1
    fi
    sleep 3
done
log "Site check passed."
