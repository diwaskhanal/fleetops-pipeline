#!/usr/bin/env bash
# Build the FleetOps image and print its name.
# Usage: build.sh [NAME]     NAME defaults to "fleetops"
# The tag is <FleetOps commit>-<pipeline commit>, so it says exactly what is
# inside. "-dirty" is added when this folder has changes that are not committed.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

name="${1:-fleetops}"
[ -d .source/fleetops ] || ./scripts/fetch-source.sh

addon="$(setting FLEETOPS_ADDON_PATH custom_addons/fleetops)"
revision="$(git -C .source/fleetops rev-parse --short=10 HEAD)"
pipeline="$(git rev-parse --short=10 HEAD 2>/dev/null || echo nocommit)"
[ -z "$(git status --porcelain -- docker config/odoo .dockerignore)" ] || pipeline="$pipeline-dirty"

image="$name:$revision-$pipeline"
log "Building $image"
docker build --quiet --file docker/Dockerfile \
    --build-arg ADDON_PATH="$addon" --build-arg ADDON_REVISION="$revision" \
    --tag "$image" . >/dev/null
echo "$image"
