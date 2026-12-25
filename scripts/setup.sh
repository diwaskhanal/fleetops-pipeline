#!/usr/bin/env bash
# Create .env with random passwords. Never overwrites an existing .env.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

mkdir -p "$STATE_DIR/metrics"
if [ -f "$ENV_FILE" ]; then
    log "$ENV_FILE already exists, left as it is."
    exit 0
fi

umask 077
while IFS= read -r line; do
    case "$line" in
        *=CHANGE_ME) printf '%s=%s\n' "${line%%=*}" "$(openssl rand -hex 24)" ;;
        *) printf '%s\n' "$line" ;;
    esac
done <.env.example >"$ENV_FILE"
log "Wrote $ENV_FILE with random passwords. Look inside it for the logins."
