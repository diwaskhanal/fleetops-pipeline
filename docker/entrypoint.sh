#!/bin/bash
# Reads the database password from a secret file, then hands over to the
# official Odoo entrypoint. The password goes into the environment of this
# process only, never onto a command line where `ps` would show it.
set -euo pipefail

if [[ -n "${DB_PASSWORD_FILE:-}" ]]; then
    PGPASSWORD="$(<"$DB_PASSWORD_FILE")"
    export PGPASSWORD
fi

exec /entrypoint.sh "$@"
