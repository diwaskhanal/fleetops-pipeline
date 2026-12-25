#!/usr/bin/env bash
# Restore a backup.
# Usage: restore.sh BACKUP_FOLDER --into NEW_NAME
#        restore.sh BACKUP_FOLDER --replace-live [--drop-old] [--yes]
#
#   --into NEW_NAME   Restore next to the live data, as a new database. Safe.
#   --replace-live    Make the backup the live data. The site is down for a
#                     moment. The data it replaces is kept under another name.
#   --drop-old        With --replace-live: do not keep the replaced data.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

backup="${1:-}"
[ -n "$backup" ] || { usage; exit 1; }
shift
into='' replace=0 drop_old=0
while [ $# -gt 0 ]; do
    case "$1" in
        --into) into="${2:?--into needs a name}"; shift ;;
        --replace-live) replace=1 ;;
        --drop-old) drop_old=1 ;;
        --yes) export ASSUME_YES=1 ;;
        *) usage; exit 1 ;;
    esac
    shift
done
if [ "$replace" = 1 ]; then
    [ -z "$into" ] || fail "use --into or --replace-live, not both."
    into="${LIVE_DB}_restoring_$(date +%Y%m%d%H%M%S)"
fi
[[ "$into" =~ ^[a-z][a-z0-9_]{0,50}$ ]] || fail "give a new name with --into (small letters, numbers and _)."
[ "$into" != "$LIVE_DB" ] || fail "$LIVE_DB is the live database. Use --replace-live for that."

require_setup
[ -f "$backup/SHA256SUMS" ] || fail "$backup is not a finished backup."
backup="$(cd "$backup" && pwd)"
(cd "$backup" && sha256 -c SHA256SUMS >/dev/null) || fail "the backup is damaged: checksums do not match."
[ "$replace" = 0 ] || confirm "Replace the live data with $(basename "$backup")?"
take_lock

dc up -d --wait db >/dev/null
! db_exists "$into" || fail "a database called $into already exists."

files() { app_run --entrypoint bash odoo -c "$1"; }
remove() {
    db_psql -c "DROP DATABASE IF EXISTS \"$1\" WITH (FORCE)" </dev/null
    files "rm -rf '$FILESTORE/${1:?}'" </dev/null
}

restore_all() {
    log "Restoring the database into $into"
    db_psql -c "CREATE DATABASE \"$into\" OWNER odoo TEMPLATE template0 ENCODING 'UTF8'" </dev/null &&
        dc exec -T db pg_restore -U postgres --role=odoo --no-owner --no-acl --no-comments \
            --exit-on-error -d "$into" <"$backup/db.dump" &&
        log "Restoring the uploaded files" &&
        files "mkdir -p '$FILESTORE/$into' && tar -xzf - -C '$FILESTORE/$into'" <"$backup/filestore.tar.gz"
}
if ! restore_all; then
    remove "$into" || true
    fail "the restore failed. The live data was not touched."
fi

if [ "$replace" = 0 ]; then
    log "Done. The restored copy is the database $into"
    exit 0
fi

# Everything is ready under another name. Swapping names takes a second.
kept="${LIVE_DB}_replaced_$(date +%Y%m%d%H%M%S)"
dc stop odoo
db_psql <<SQL
SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname IN ('$LIVE_DB', '$into') \g /dev/null
BEGIN;
ALTER DATABASE "$LIVE_DB" RENAME TO "$kept";
ALTER DATABASE "$into" RENAME TO "$LIVE_DB";
COMMIT;
SQL
files "cd $FILESTORE && { [ ! -d $LIVE_DB ] || mv $LIVE_DB $kept; } && mv $into $LIVE_DB" </dev/null

if [ "$drop_old" = 1 ]; then
    remove "$kept"
else
    log "The replaced data is kept as $kept. It uses disk space until you remove it."
fi
# When a release or rollback called this script, that script starts Odoo.
if [ -z "${APP_IMAGE:-}" ]; then
    dc up -d odoo
    ./scripts/smoke.sh
fi
log "Done. The backup is now the live data."
