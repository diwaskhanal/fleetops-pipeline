#!/usr/bin/env bash
# Quick checks of the FleetOps source: Python errors and broken XML.
# These take seconds, so mistakes show before the slow Odoo tests start.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
. scripts/tools.sh

addon=".source/fleetops/$(setting FLEETOPS_ADDON_PATH custom_addons/fleetops)"
[ -d "$addon" ] || fail "no source at $addon. Run ./scripts/fetch-source.sh."

# Only real mistakes: syntax errors, unknown names, broken comparisons.
docker run --rm --network none -v "$ROOT/$addon:/addon:ro" "$RUFF_IMAGE" \
    check --no-cache --isolated --select E9,F63,F7,F82 /addon

python3 - "$addon" <<'PY'
import ast, pathlib, sys
import xml.etree.ElementTree as ET

addon = pathlib.Path(sys.argv[1])
problems = []
xml_files = sorted(addon.rglob("*.xml"))
for path in xml_files:
    try:
        ET.parse(path)
    except ET.ParseError as error:
        problems.append(f"{path}: {error}")
manifest = ast.literal_eval((addon / "__manifest__.py").read_text())
for name in manifest.get("data", []):
    if not (addon / name).is_file():
        problems.append(f"__manifest__.py lists {name}, which does not exist")
print("\n".join(problems) or f"XML and manifest: {len(xml_files)} files are fine")
sys.exit(bool(problems))
PY
