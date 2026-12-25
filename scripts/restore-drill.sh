#!/usr/bin/env bash
# Prove that a backup works: restore it into a new database, open it with Odoo,
# check every uploaded file, then remove the copy. The live site keeps running.
# Usage: restore-drill.sh [BACKUP_FOLDER]     default: the newest backup
set -euo pipefail
. "$(dirname "$0")/lib.sh"

require_setup
backup="${1:-}"
if [ -z "$backup" ]; then
    backup="$(find "$(setting BACKUP_DIR ./backups)" -mindepth 1 -maxdepth 1 -type d -name '20*' ! -name '*.partial' | sort | tail -n 1)"
    [ -n "$backup" ] || fail "there is no backup yet. Run ./scripts/backup.sh."
fi

copy="restore_drill_$(date +%Y%m%d%H%M%S)"
take_lock
cleanup() {
    db_psql -c "DROP DATABASE IF EXISTS \"$copy\" WITH (FORCE)" </dev/null || true
    app_run --entrypoint bash odoo -c "rm -rf '$FILESTORE/${copy:?}'" </dev/null || true
    release_lock
}
trap cleanup EXIT

started="$(date +%s)"
./scripts/restore.sh "$backup" --into "$copy"
log "Opening the copy with Odoo."
result="$(app_run odoo odoo shell --no-http --log-level=warn -d "$copy" <scripts/check-restored.py)" || true
echo "$result" | grep '^restored' || true
echo "$result" | grep RESTORE_OK >/dev/null || fail "the restored copy has problems: $result"

write_metric fleetops_restore_drill_last_success_timestamp_seconds "$(date +%s)" "When a backup was last test-restored."
log "Drill passed in $(($(date +%s) - started)) seconds: $(basename "$backup")"
