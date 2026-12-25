# shellcheck shell=bash
# shellcheck disable=SC2034  # these values are used by the scripts that load this file
# Shared helpers. Loaded by the other scripts, not run directly.
# Works with bash 3.2, the version that ships with macOS.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

ENV_FILE="${ENV_FILE:-.env}"
STATE_DIR="${STATE_DIR:-$ROOT/state}"
LIVE_DB=fleet_ops
FILESTORE=/var/lib/odoo/filestore

log()  { printf '%s %s\n' "$(date +%H:%M:%S)" "$*" >&2; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# Print the leading comment block of a script as its help text.
usage() { awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"; }

# Read one setting. A real environment variable wins over the .env file.
setting() { # NAME [DEFAULT]
    local name="$1" value="${!1:-}"
    if [ -z "$value" ] && [ -f "$ENV_FILE" ]; then
        value="$(sed -n "s/^${name}=//p" "$ENV_FILE" | tail -n 1)"
    fi
    printf '%s' "${value:-${2:-}}"
}

read_state() { cat "$STATE_DIR/$1" 2>/dev/null || true; }
write_state() { # NAME VALUE. Written in one move, so never half a file.
    mkdir -p "$STATE_DIR"
    printf '%s\n' "$2" >"$STATE_DIR/$1.tmp" && mv "$STATE_DIR/$1.tmp" "$STATE_DIR/$1"
}

current_image() { read_state current-image; }

require_setup() {
    [ -f "$ENV_FILE" ] || fail "no $ENV_FILE file. Run ./scripts/setup.sh first."
    ! grep -q '=CHANGE_ME' "$ENV_FILE" || fail "$ENV_FILE still has CHANGE_ME values."
    # Docker would create this folder as root if it did not exist.
    mkdir -p "$STATE_DIR/metrics"
}

# docker compose, always with the right settings and the current release.
dc() {
    APP_IMAGE="${APP_IMAGE:-$(current_image)}" \
        docker compose --env-file "$ENV_FILE" "$@"
}

# Run SQL as the database superuser. Reads SQL from stdin or -c.
db_psql() { dc exec -T db psql -v ON_ERROR_STOP=1 -U postgres -X -q -At "$@"; }

db_exists() { [ "$(db_psql -c "SELECT 1 FROM pg_database WHERE datname = '$1'" </dev/null)" = 1 ]; }

# Run a one-off command in the app image, next to the running app.
app_run() { dc run --rm --no-deps -T "$@"; }

release_lock() { rm -f "${STATE_DIR:?}/lock/owner"; rmdir "${STATE_DIR:?}/lock" 2>/dev/null || true; }

# Only one deploy, rollback, backup or restore at a time. Scripts that call
# each other share the lock through FLEETOPS_LOCKED.
take_lock() {
    [ -z "${FLEETOPS_LOCKED:-}" ] || return 0
    mkdir -p "$STATE_DIR"
    if ! mkdir "$STATE_DIR/lock" 2>/dev/null; then
        fail "another job is running: $(read_state lock/owner).
If that job is gone (for example the server restarted), check the site, then
remove the folder $STATE_DIR/lock and try again."
    fi
    printf '%s, process %s, started %s\n' "$(basename "$0")" "$$" "$(date)" >"$STATE_DIR/lock/owner"
    export FLEETOPS_LOCKED=1
    trap release_lock EXIT
}

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

# A number for Prometheus, picked up by node-exporter.
write_metric() { # NAME VALUE HELP
    local file="$STATE_DIR/metrics/$1.prom"
    mkdir -p "$STATE_DIR/metrics"
    printf '# HELP %s %s\n# TYPE %s gauge\n%s %s\n' "$1" "$3" "$1" "$1" "$2" >"$file.tmp"
    chmod 644 "$file.tmp"
    mv "$file.tmp" "$file"
}

confirm() { # QUESTION. Skipped when ASSUME_YES=1.
    [ "${ASSUME_YES:-0}" != 1 ] || return 0
    local answer
    printf '%s Type "yes" to go on: ' "$1" >&2
    read -r answer || true
    [ "$answer" = yes ] || fail "stopped, nothing was changed."
}
