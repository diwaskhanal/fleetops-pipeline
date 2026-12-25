#!/usr/bin/env bash
# Real test of going back by hand after a release that seemed fine.
# Plain rollback keeps new data. --with-data takes it out, but saves it first.
set -euo pipefail
. "$(dirname "$0")/common.sh"

first="$(current_image)"
second=fleetops-e2e:second
trap 'docker rmi -f "$second" >/dev/null 2>&1 || true' EXIT
printf 'FROM %s\nLABEL e2e=second\n' "$first" | docker build -q -t "$second" - >/dev/null

./scripts/deploy.sh "$second"
mark="KEEP-$(date +%H%M%S)"
make_marker "$mark"
./scripts/rollback.sh --yes
[ "$(current_image)" = "$first" ] || fail "the old version is not live."
[ "$(markers "$mark")" = 1 ] || fail "the plain rollback lost new data."
pass "plain rollback: old version, new data kept"

./scripts/deploy.sh "$second"
gone="GONE-$(date +%H%M%S)"
make_marker "$gone"
./scripts/rollback.sh --with-data --yes
[ "$(current_image)" = "$first" ] || fail "the old version is not live."
[ "$(markers "$gone")" = 0 ] || fail "data from after the release is still there."
[ "$(markers "$mark")" = 1 ] || fail "data from before the release was lost."
safety="$(find "$(setting BACKUP_DIR ./backups)" -maxdepth 1 -name '*-pre-rollback' | sort | tail -n 1)"
dc exec -T db pg_restore -a -t fleetops_vehicle -f - <"$safety/db.dump" | grep "$gone" >/dev/null ||
    fail "the removed data is not in the safety backup."
pass "rollback with data: old version and old data, newer data saved in a backup"
