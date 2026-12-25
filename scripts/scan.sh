#!/usr/bin/env bash
# Look for known security holes in an image, and for passwords left inside it.
# Usage: scan.sh IMAGE
# Fails on CRITICAL holes that already have a fix. The full list of HIGH and
# CRITICAL ones is written to reports/. Accepted ones go in .trivyignore with a
# reason and an end date.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
. scripts/tools.sh

image="${1:-}"
[ -n "$image" ] || { usage; exit 1; }
mkdir -p reports .source/trivy-cache

trivy() {
    docker run --rm -v /var/run/docker.sock:/var/run/docker.sock:ro \
        -v "$ROOT/.source/trivy-cache:/root/.cache" -v "$ROOT/reports:/reports" \
        -v "$ROOT/.trivyignore:/.trivyignore:ro" "$TRIVY_IMAGE" image --quiet "$@" "$image"
}

trivy --scanners vuln,secret --severity HIGH,CRITICAL --format json --output /reports/scan.json
python3 - <<'PY'
import json
from collections import Counter

results = json.load(open("reports/scan.json")).get("Results", [])
found = [v for r in results for v in r.get("Vulnerabilities", [])]
secrets = [s for r in results for s in r.get("Secrets", [])]
for level in ("CRITICAL", "HIGH"):
    of_level = [v for v in found if v["Severity"] == level]
    fixable = sum(bool(v.get("FixedVersion")) for v in of_level)
    print(f"{level}: {len(of_level)} found, {fixable} have a fix")
print(f"Secrets: {len(secrets)}")
PY
trivy --scanners vuln,secret --severity CRITICAL --ignore-unfixed --exit-code 1 --format table ||
    fail "the scan found problems that must be fixed first."
log "Scan passed."
