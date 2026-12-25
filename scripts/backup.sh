#!/usr/bin/env bash
# Back up the database and the uploaded files. Prints the backup folder.
# Usage: backup.sh [--label WORD]
# Old backups are removed after BACKUP_KEEP_DAYS, but the newest 3 always stay.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

label=
case "${1:-}" in
    '') ;;
    --label) label="-${2:?--label needs a word}" ;;
    *) usage; exit 1 ;;
esac

require_setup
# A release that calls this script already holds the lock, and keeps it.
owns_lock=1
[ -z "${FLEETOPS_LOCKED:-}" ] || owns_lock=0
take_lock
umask 077

dir="$(setting BACKUP_DIR ./backups)"
keep_days="$(setting BACKUP_KEEP_DAYS 14)"
mkdir -p "$dir"
dir="$(cd "$dir" && pwd)"
final="$dir/$(date +%Y%m%d-%H%M%S)$label"
part="$final.partial"
# A backup that stops half way leaves nothing behind.
trap 'rm -rf "${part:?}"; [ "$owns_lock" = 0 ] || release_lock' EXIT
mkdir "$part"

# Database first, files second. Odoo only ever adds files, so every file the
# database knows about is there by the time the files are copied.
log "Backing up the database."
dc exec -T db pg_dump -U postgres -Fc "$LIVE_DB" </dev/null >"$part/db.dump"

log "Backing up the uploaded files."
# tar exits with 1 when a file appears while it reads. That is fine here.
app_run --entrypoint bash odoo -c "
    mkdir -p $FILESTORE/$LIVE_DB && cd $FILESTORE/$LIVE_DB
    tar -czf - . || [ \$? -eq 1 ]" </dev/null >"$part/filestore.tar.gz"

# Read both back before calling this a backup.
dc exec -T db pg_restore --list <"$part/db.dump" | grep 'TABLE DATA public fleetops_' >/dev/null ||
    fail "the database dump cannot be read or has no FleetOps tables."
tar -tzf "$part/filestore.tar.gz" >/dev/null || fail "the files archive cannot be read."

current_image >"$part/image.txt"
(cd "$part" && sha256 db.dump filestore.tar.gz image.txt >SHA256SUMS)
mv "$part" "$final"

write_metric fleetops_backup_last_success_timestamp_seconds "$(date +%s)" "When the last good backup finished."
write_metric fleetops_backup_size_bytes "$(($(du -sk "$final" | cut -f1) * 1024))" "Size of the last good backup."

# Folder names start with the date, so sorting by name sorts by age.
find "$dir" -mindepth 1 -maxdepth 1 -type d -name '20*' ! -name '*.partial' | sort -r | tail -n +4 |
    while IFS= read -r old; do
        [ -n "$(find "$old" -maxdepth 0 -mtime +"$keep_days")" ] || continue
        log "Removing old backup $old"
        rm -rf "${old:?}"
    done

log "Backup is ready: $final"
echo "$final"
