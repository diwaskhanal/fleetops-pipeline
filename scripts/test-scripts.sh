#!/usr/bin/env bash
# Test the scripts with a fake docker. Nothing real is started or changed.
# bats runs on this computer, not in a container, so the scripts are tested
# with the bash that will run them (on macOS that is the old version 3.2).
set -euo pipefail
. "$(dirname "$0")/lib.sh"

commit=eb7f42f8d608ac693d7a4b67474f6714ea68cfc5 # v1.14.0
bats="$ROOT/.source/bats"
if [ "$(git -C "$bats" rev-parse HEAD 2>/dev/null)" != "$commit" ]; then
    rm -rf "${ROOT:?}/.source/bats"
    git init -q "$bats"
    git -C "$bats" fetch -q --depth 1 https://github.com/bats-core/bats-core "$commit"
    git -C "$bats" checkout -q FETCH_HEAD
fi

# The files do not depend on each other, so run them at the same time.
out="$(mktemp -d)"
trap 'rm -rf "${out:?}"' EXIT
pids=
for file in tests/unit/*.bats; do
    "$bats/bin/bats" "$file" >"$out/$(basename "$file")" 2>&1 &
    pids="$pids $!"
done
code=0
for pid in $pids; do wait "$pid" || code=1; done
cat "$out"/*
exit "$code"
