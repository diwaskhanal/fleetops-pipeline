# shellcheck shell=bash
# For the end-to-end tests. They use the real running stack, so start it first
# with "make up". Do not run them on a server that people use.
. "$(dirname "${BASH_SOURCE[0]}")/../../scripts/lib.sh"
require_setup
[ -n "$(current_image)" ] || fail "nothing is running. Start with: make up"
case "$(setting PUBLIC_BIND)" in 127.0.0.1) ;; *) fail "these tests are for a local stack only." ;; esac

pass() { printf 'PASS  %s\n' "$*"; }
sql()  { db_psql -d "${2:-$LIVE_DB}" -c "$1" </dev/null; }

# Save a vehicle with an uploaded file, the kind of data that must survive.
make_marker() {
    app_run odoo odoo shell --no-http --log-level=error >/dev/null <<PY
vehicle = env["fleetops.vehicle"].create({
    "name": "$1", "license_plate": "$1", "vehicle_type": "truck",
    "max_weight_capacity": 1000, "fuel_efficiency": 8,
    "daily_rate": 100, "hourly_rate": 10})
env["ir.attachment"].create({
    "name": "$1.txt", "raw": b"file of $1",
    "res_model": "fleetops.vehicle", "res_id": vehicle.id})
env.cr.commit()
PY
}
markers() { sql "SELECT count(*) FROM fleetops_vehicle WHERE license_plate = '$1'" "${2:-}"; }
marker_file() { # Content of the uploaded file, read from disk.
    local db="${2:-$LIVE_DB}" path
    path="$(sql "SELECT store_fname FROM ir_attachment WHERE name = '$1.txt'" "$db")"
    dc exec -T odoo cat "$FILESTORE/$db/$path" </dev/null
}
