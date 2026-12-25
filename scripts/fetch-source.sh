#!/usr/bin/env bash
# Get a clean copy of FleetOps into .source/fleetops.
# Settings: FLEETOPS_REPO (folder or git address), FLEETOPS_REF (branch, tag or
# commit), FLEETOPS_ADDON_PATH. The original repository is only read.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

repo="$(setting FLEETOPS_REPO)"
ref="$(setting FLEETOPS_REF main)"
addon="$(setting FLEETOPS_ADDON_PATH custom_addons/fleetops)"
[ -n "$repo" ] || fail "FLEETOPS_REPO is not set."

target="$ROOT/.source/fleetops"
mkdir -p "$ROOT/.source"
fresh="$(mktemp -d "$ROOT/.source/fetch.XXXXXX")"
trap 'rm -rf "${fresh:?}"' EXIT

git clone --quiet --no-checkout "$repo" "$fresh/repo"
# A branch name exists only as origin/<name> in a fresh clone.
commit="$(git -C "$fresh/repo" rev-parse --verify --quiet "origin/$ref^{commit}" ||
    git -C "$fresh/repo" rev-parse --verify --quiet "$ref^{commit}")" ||
    fail "'$ref' was not found in $repo."
git -C "$fresh/repo" checkout --quiet --detach "$commit"
[ -f "$fresh/repo/$addon/__manifest__.py" ] || fail "no Odoo addon at $addon in $repo."

rm -rf "${ROOT:?}/.source/fleetops"
mv "$fresh/repo" "$target"
log "FleetOps $ref ($(git -C "$target" rev-parse --short HEAD)) is in .source/fleetops"
