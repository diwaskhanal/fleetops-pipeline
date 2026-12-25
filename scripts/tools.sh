# shellcheck shell=bash
# shellcheck disable=SC2034  # used by the scripts that load this file
# Checking tools, run as containers so nothing has to be installed.
# The same versions run on your computer and on GitHub.
SHELLCHECK_IMAGE=koalaman/shellcheck:v0.12.0
HADOLINT_IMAGE=hadolint/hadolint:v2.17.0-alpine
ACTIONLINT_IMAGE=rhysd/actionlint:1.7.12
RUFF_IMAGE=ghcr.io/astral-sh/ruff:0.17.8
TRIVY_IMAGE=aquasec/trivy:0.77.0

# Version of a service image, read from compose.yaml so it is written once.
compose_image() { sed -n "s|^ *image: \($1:.*\)|\1|p" "$ROOT/compose.yaml"; }
