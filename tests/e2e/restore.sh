#!/usr/bin/env bash
# Real test: data that is deleted from the live site comes back from a backup.
set -euo pipefail
. "$(dirname "$0")/common.sh"

mark="E2E-$(date +%H%M%S)"
copy="e2e_restore_$(date +%s)"
make_marker "$mark"
[ "$(markers "$mark")" = 1 ] || fail "could not make the test vehicle."
backup="$(./scripts/backup.sh)"
sql "DELETE FROM fleetops_vehicle WHERE license_plate = '$mark'"
[ "$(markers "$mark")" = 0 ] || fail "could not delete the test vehicle."

./scripts/restore.sh "$backup" --into "$copy"
[ "$(markers "$mark" "$copy")" = 1 ] || fail "the vehicle is not in the restored database."
[ "$(marker_file "$mark" "$copy")" = "file of $mark" ] || fail "the uploaded file is not restored."
[ "$(markers "$mark")" = 0 ] || fail "the restore changed the live database."
pass "backup restored into the new database $copy, with the deleted vehicle and its file"
sql "DROP DATABASE $copy" postgres
app_run --entrypoint bash odoo -c "rm -rf '$FILESTORE/${copy:?}'" </dev/null

./scripts/restore.sh "$backup" --replace-live --drop-old --yes
[ "$(markers "$mark")" = 1 ] || fail "the vehicle is not back on the live site."
pass "backup made live again, site answers"

./scripts/restore-drill.sh "$backup"
pass "restore drill"
