#!/usr/bin/env bash
# Release an image on a server over SSH. Used by the Deploy workflow, and works
# from any computer. The server does the backup, the check and the rollback, so
# a broken connection cannot leave a release half done.
# Usage: remote-deploy.sh IMAGE
# Settings: DEPLOY_HOST, DEPLOY_USER, DEPLOY_DIR (default /opt/fleetops),
#   DEPLOY_PORT (default 22), SSH_KEY_FILE, SSH_KNOWN_HOSTS (optional file),
#   REGISTRY_USER and REGISTRY_TOKEN (only for a private image)
set -euo pipefail
. "$(dirname "$0")/lib.sh"

image="${1:-}"
[ -n "$image" ] || { usage; exit 1; }
host="${DEPLOY_HOST:-}" user="${DEPLOY_USER:-}" dir="${DEPLOY_DIR:-/opt/fleetops}"
[ -n "$host" ] && [ -n "$user" ] || fail "set DEPLOY_HOST and DEPLOY_USER."
# These end up in a command line on the server, so allow plain names only.
[[ "$image" =~ ^[A-Za-z0-9][A-Za-z0-9._/:@-]*$ ]] || fail "this is not an image name: $image"
[[ "$dir" =~ ^/[A-Za-z0-9._/-]+$ ]] || fail "DEPLOY_DIR must be a full path without spaces."

options=(-p "${DEPLOY_PORT:-22}" -o BatchMode=yes -o StrictHostKeyChecking=yes
    -o ServerAliveInterval=15 -o ServerAliveCountMax=8)
[ -z "${SSH_KEY_FILE:-}" ] || options+=(-i "$SSH_KEY_FILE" -o IdentitiesOnly=yes)
[ -z "${SSH_KNOWN_HOSTS:-}" ] || options+=(-o "UserKnownHostsFile=$SSH_KNOWN_HOSTS")
# shellcheck disable=SC2029  # the values are checked above
on_server() { ssh "${options[@]}" "$user@$host" "$@"; }

on_server "test -f '$dir/.env'" ||
    fail "no $dir/.env on the server. Do the one-time server setup from the README first."

log "Copying the stack files to $host"
tar -czf - compose.yaml config scripts .env.example | on_server "tar -xzf - -C '$dir'"

if [ -n "${REGISTRY_TOKEN:-}" ]; then
    printf '%s' "$REGISTRY_TOKEN" |
        on_server "docker login '${image%%/*}' -u '${REGISTRY_USER:?}' --password-stdin" >/dev/null
fi

log "Releasing $image on $host"
code=0
# nohup and a log file: the release goes on when this connection breaks.
on_server "cd '$dir' && mkdir -p state && nohup ./scripts/deploy.sh '$image' >state/deploy.log 2>&1 </dev/null
    code=\$?; cat state/deploy.log; exit \$code" || code=$?
[ -z "${REGISTRY_TOKEN:-}" ] || on_server "docker logout '${image%%/*}'" >/dev/null || true

[ "$code" = 0 ] || fail "the release did not go live (code $code). The log above says whether the old version is back."
log "Released $image on $host"
