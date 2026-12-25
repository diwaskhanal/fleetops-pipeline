#!/usr/bin/env bash
# Real test: stop the database, see the alert arrive in Alertmanager, start the
# database, see the alert go away. Takes 2 to 6 minutes, because alerts
# wait on purpose before they fire and before they clear.
set -euo pipefail
. "$(dirname "$0")/common.sh"

alertmanager="http://127.0.0.1:$(setting ALERTMANAGER_PORT 9393)"
trap 'dc start db >/dev/null 2>&1' EXIT

active() { # Prints the active alerts, each with its state
    curl -fsS "$alertmanager/api/v2/alerts" | python3 -c '
import json, sys
for a in json.load(sys.stdin):
    print(a["labels"]["alertname"], a["status"]["state"])'
}
wait_for() { # SECONDS COMMAND...
    local end=$(($(date +%s) + $1)); shift
    until "$@"; do [ "$(date +%s)" -lt "$end" ] || return 1; sleep 3; done
}
firing()  { active | grep 'DatabaseDown active' >/dev/null; }
quiet()   { ! active | grep DatabaseDown >/dev/null; }
hidden()  { active | grep 'SiteDown suppressed' >/dev/null; }

log "Stopping the database."
dc stop db >/dev/null 2>&1
began="$(date +%s)"
wait_for 180 firing || fail "DatabaseDown did not fire."
pass "DatabaseDown fired $(($(date +%s) - began)) seconds after the database stopped"
wait_for 60 hidden || fail "SiteDown should be there, but hidden behind DatabaseDown."
pass "SiteDown is hidden, because DatabaseDown already explains it"
log "Starting the database."
dc start db >/dev/null 2>&1
wait_for 420 quiet || fail "the alert did not go away."
./scripts/smoke.sh 60
pass "alert went away and the site answers again"
