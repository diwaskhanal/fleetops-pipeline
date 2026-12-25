#!/usr/bin/env bash
# Real test of a release over SSH, without a real server. A small container
# with an SSH service plays the server: an empty folder with only an .env file.
# It starts its own copy of the stack, so stop the normal one first (make down).
# Also checks HTTPS, with a certificate that Caddy signs itself.
set -euo pipefail
. "$(dirname "$0")/common.sh"

image="$(current_image)"
[ -z "$(dc ps -q)" ] || fail "stop the normal stack first with: make down"

name="fleetops-e2e-server-$$"
# Docker on the host must find the same paths, so the folder is shared as is.
server="$ROOT/.source/e2e-server"
keys="$(mktemp -d)"
[ ! -e "$server" ] || fail "$server is left from an earlier run. Remove it first."
mkdir -p "$server"
on_server() { docker exec "$name" bash -c "cd '$server' && $1"; }

cleanup() {
    on_server 'APP_IMAGE=x docker compose down --volumes' >/dev/null 2>&1 || true
    on_server "find '$server' -mindepth 1 -delete" >/dev/null 2>&1 || true
    docker rm -fv "$name" >/dev/null 2>&1 || true
    docker rmi -f fleetops-e2e:server >/dev/null 2>&1 || true
    rmdir "$server" || true
    rm -rf "${keys:?}"
}
trap cleanup EXIT

docker build -q -t fleetops-e2e:server - >/dev/null <<'DOCKER'
FROM alpine:3.23
RUN apk add --no-cache openssh bash docker-cli docker-cli-compose coreutils findutils tar openssl curl \
 && ssh-keygen -A && passwd -u root && mkdir -p /root/.ssh
CMD ["/usr/sbin/sshd", "-D", "-e", "-o", "PasswordAuthentication=no"]
DOCKER
docker run -d --name "$name" -p 127.0.0.1:2222:22 \
    -v /var/run/docker.sock:/var/run/docker.sock -v "$server:$server" fleetops-e2e:server >/dev/null

ssh-keygen -q -t ed25519 -N '' -f "$keys/key"
docker exec -i "$name" sh -c 'cat >/root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys' <"$keys/key.pub"
# Read the server's own key directly, so nothing is trusted blindly.
echo "[127.0.0.1]:2222 $(docker exec "$name" cat /etc/ssh/ssh_host_ed25519_key.pub)" >"$keys/known_hosts"

export DEPLOY_HOST=127.0.0.1 DEPLOY_PORT=2222 DEPLOY_USER=root DEPLOY_DIR="$server"
export SSH_KEY_FILE="$keys/key" SSH_KNOWN_HOSTS="$keys/known_hosts"

if ./scripts/remote-deploy.sh "$image" 2>/dev/null; then fail "released to a server that was not set up."; fi
pass "a server without .env is refused"

# The one-time setup from the README.
cp -R scripts .env.example "$server/"
on_server 'sed -i "s/^SITE_ADDRESS=.*/SITE_ADDRESS=localhost/" .env.example && ./scripts/setup.sh &&
    echo COMPOSE_PROJECT_NAME=fleetops-e2e-server >>.env' 2>/dev/null

./scripts/remote-deploy.sh "$image"
[ "$(on_server 'cat state/current-image')" = "$image" ] || fail "the release is not recorded."
pass "first release over SSH on an empty server"

code="$(curl -ksS -o /dev/null -w '%{http_code}' "https://localhost:$(setting HTTPS_PORT 8443)/web/login")"
[ "$code" = 200 ] || fail "HTTPS answered $code."
code="$(curl -sS -o /dev/null -w '%{http_code} %{redirect_url}' "http://localhost:$(setting HTTP_PORT 8088)/web/login")"
[ "$code" = "308 https://localhost/web/login" ] || fail "HTTP should send visitors to HTTPS, but answered: $code"
pass "HTTPS works, and HTTP sends visitors to it"

./scripts/remote-deploy.sh "$image" 2>/dev/null
on_server 'ls -d backups/*-pre-deploy' >/dev/null || fail "no backup was made before the second release."
pass "second release over SSH made a backup first"
