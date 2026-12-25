#!/usr/bin/env bash
# Go back to the version that was live before the last release.
# Usage: rollback.sh [--with-data] [--yes]
#
#   (nothing)     Old code, today's data. Use this first: no work is lost.
#   --with-data   Old code and the data from just before the release. Everything
#                 entered since then is taken out. Use this only when the
#                 release damaged data. A backup of today's data is kept.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

with_data=0
for arg in "$@"; do
    case "$arg" in
        --with-data) with_data=1 ;;
        --yes) export ASSUME_YES=1 ;;
        *) usage; exit 1 ;;
    esac
done

require_setup
now="$(current_image)"
old="$(read_state previous-image)"
[ -n "$old" ] || fail "there is no earlier release to go back to."

if [ "$with_data" = 0 ]; then
    confirm "Go back from $now to $old and keep today's data?"
    # The same safe path as any release: backup, update, check, undo on failure.
    exec ./scripts/deploy.sh "$old"
fi

backup="$(read_state previous-backup)"
[ -d "$backup" ] || fail "the backup from before the release is gone: $backup"
confirm "Go back to $old and REMOVE everything entered since $(basename "$backup")?"
take_lock
docker image inspect "$old" >/dev/null 2>&1 || docker pull "$old" || fail "image $old was not found."

dc stop odoo
if ! safety="$(./scripts/backup.sh --label pre-rollback)"; then
    dc up -d odoo
    fail "could not back up today's data, so nothing was changed."
fi
export APP_IMAGE="$old"
./scripts/restore.sh "$backup" --replace-live --drop-old --yes
dc up -d
./scripts/smoke.sh || fail "the old version does not answer. Today's data is safe in $safety"

write_state current-image "$old"
rm -f "${STATE_DIR:?}/previous-image" "${STATE_DIR:?}/previous-backup"
echo "$(date '+%F %T') rolled-back-with-data $now -> $old" >>"$STATE_DIR/releases.log"
log "Done. $old is live. The data from before this rollback is in $safety"
