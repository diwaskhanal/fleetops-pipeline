#!/usr/bin/env bash
# Real test: two broken releases must both be undone without losing data.
#   1. The database update crashes.
#   2. The update works and changes the database, but the login page crashes.
set -euo pipefail
. "$(dirname "$0")/common.sh"

good="$(current_image)"
mark="REL-$(date +%H%M%S)"
trap 'docker rmi -f fleetops-e2e:update-crash fleetops-e2e:login-crash >/dev/null 2>&1 || true' EXIT

broken_image() { # TAG, Python code on stdin
    local code
    code="$(base64 | tr -d '\n')"
    docker build -q -t "fleetops-e2e:$1" - >/dev/null <<DOCKER
FROM $good
USER root
RUN echo $code | base64 -d >/opt/fleetops/addons/fleetops/models/e2e_broken.py \
 && echo 'from . import e2e_broken' >>/opt/fleetops/addons/fleetops/models/__init__.py
USER odoo
DOCKER
}

must_roll_back() { # IMAGE
    if HEALTH_TIMEOUT=45 ./scripts/deploy.sh "$1"; then fail "the broken release $1 went live."; fi
    [ "$(current_image)" = "$good" ] || fail "the recorded version is wrong."
    running="$(docker inspect -f '{{.Config.Image}}' "$(dc ps -q odoo)")"
    [ "$running" = "$good" ] || fail "$running is running instead of $good."
    ./scripts/smoke.sh 30 || fail "the site does not answer after the rollback."
    [ "$(markers "$mark")" = 1 ] || fail "data was lost."
    [ "$(marker_file "$mark")" = "file of $mark" ] || fail "an uploaded file was lost."
}

make_marker "$mark"

broken_image update-crash <<'PY'
raise RuntimeError("e2e: this release cannot even load")
PY
must_roll_back fleetops-e2e:update-crash
pass "release that crashes during the update was undone"

broken_image login-crash <<'PY'
from odoo import fields, http, models
from odoo.addons.web.controllers.home import Home


class Vehicle(models.Model):
    _inherit = "fleetops.vehicle"
    e2e_new_column = fields.Char(default="added by the broken release")


class BrokenLogin(Home):
    @http.route()
    def web_login(self, *args, **kwargs):
        raise RuntimeError("e2e: login page is broken")
PY
must_roll_back fleetops-e2e:login-crash
[ "$(sql "SELECT count(*) FROM information_schema.columns WHERE column_name = 'e2e_new_column'")" = 0 ] ||
    fail "the database still has the change made by the broken release."
pass "release with a broken login page was undone, database change included"
