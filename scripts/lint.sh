#!/usr/bin/env bash
# Check every file in this project without starting it. Needs only Docker.
# shellcheck disable=SC2329  # the checks are called by name in the loop below
# The checks do not depend on each other, so they run at the same time.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
. scripts/tools.sh

tool() { docker run --rm --network none -v "$ROOT:/project:ro" -w /project "$@"; }

shell_scripts() { tool "$SHELLCHECK_IMAGE" -x -P SCRIPTDIR scripts/*.sh docker/*.sh config/postgres/init/*.sh tests/*/*.sh; }
dockerfile()    { tool "$HADOLINT_IMAGE" hadolint --failure-threshold warning docker/Dockerfile; }
workflows()     { tool "$ACTIONLINT_IMAGE" -color; }
python()        { tool "$RUFF_IMAGE" check --no-cache scripts; }
compose()       { APP_IMAGE=example docker compose --env-file .env.example config --quiet; }
caddy()         { tool -e SITE_ADDRESS=:80 "$(compose_image caddy)" caddy validate --config config/caddy/Caddyfile; }
prometheus()    { tool --entrypoint promtool "$(compose_image prom/prometheus)" check rules config/prometheus/alerts.yml &&
                  tool --entrypoint promtool "$(compose_image prom/prometheus)" check config --syntax-only config/prometheus/prometheus.yml; }
alert_tests()   { tool --entrypoint promtool "$(compose_image prom/prometheus)" test rules config/prometheus/tests/alerts_test.yml config/prometheus/tests/backup_alerts_test.yml; }
alertmanager()  { tool --entrypoint amtool "$(compose_image prom/alertmanager)" check-config config/alertmanager/ui-only.yml config/alertmanager/discord.yml; }
blackbox()      { tool "$(compose_image prom/blackbox-exporter)" --config.file=config/blackbox/blackbox.yml --config.check; }
dashboard()     { python3 -m json.tool config/grafana/dashboards/fleetops.json >/dev/null; }

out="$(mktemp -d)"
trap 'rm -rf "${out:?}"' EXIT
checks="shell_scripts dockerfile workflows python compose caddy prometheus alert_tests alertmanager blackbox dashboard"
for check in $checks; do
    (start=$SECONDS; "$check" >"$out/$check" 2>&1 && echo $((SECONDS - start)) >"$out/$check.ok") &
done
wait

failed=0
for check in $checks; do
    if [ -f "$out/$check.ok" ]; then
        echo "ok      $check ($(cat "$out/$check.ok") s)"
    else
        echo "FAILED  $check"
        sed 's/^/        /' "$out/$check"
        failed=1
    fi
done
exit "$failed"
