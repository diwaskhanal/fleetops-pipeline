#!/usr/bin/env bash
# Run the FleetOps tests inside an image, against a new PostgreSQL that is
# thrown away afterwards. This tests the exact image that would be released.
# Usage: test-addon.sh IMAGE
set -euo pipefail
. "$(dirname "$0")/lib.sh"
. scripts/tools.sh

image="${1:-}"
[ -n "$image" ] || { usage; exit 1; }
mkdir -p reports
report=reports/odoo-tests.log
name="fleetops-test-$$"
password="$(openssl rand -hex 16)"

cleanup() {
    docker rm -fv "$name-db" "$name-odoo" >/dev/null 2>&1 || true
    docker network rm "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker network create "$name" >/dev/null
# The data lives in memory: faster, and nothing to clean up.
docker run -d --name "$name-db" --network "$name" --tmpfs /var/lib/postgresql/data \
    -e POSTGRES_USER=odoo -e POSTGRES_PASSWORD="$password" -e POSTGRES_DB=postgres \
    "$(compose_image postgres)" -c fsync=off -c full_page_writes=off >/dev/null
for _ in $(seq 60); do
    docker exec "$name-db" pg_isready -q -h 127.0.0.1 -U odoo && break
    sleep 1
done

log "Running the FleetOps tests. The full log goes to $report"
# Same database name as the live site: the settings in the image refuse any other
# name, and then every test that opens a page gets "not found".
# payment_demo is for tests that pretend to pay. The live site does not get it.
code=0
docker run --rm --name "$name-odoo" --network "$name" \
    -e PGHOST="$name-db" -e PGPORT=5432 -e PGUSER=odoo -e PGPASSWORD="$password" \
    "$image" odoo --workers=0 -d "$LIVE_DB" -i fleetops,payment_demo \
    --test-tags /fleetops --stop-after-init >"$report" 2>&1 </dev/null || code=$?

grep -E '(FAIL|ERROR): |tests? in .*s, |failed, .* error\(s\) of' "$report" || true
[ "$code" = 0 ] || { tail -n 40 "$report"; fail "Odoo stopped with code $code."; }
# "0 failed" is not enough: it is also what you get when no test ran at all.
grep -Eq ' 0 failed, 0 error\(s\) of [1-9][0-9]* tests' "$report" ||
    fail "tests failed, or no tests were found."
log "All FleetOps tests passed."
