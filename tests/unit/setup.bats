#!/usr/bin/env bats
load helper

@test "setup: makes different random passwords in a private file" {
    ./scripts/setup.sh
    [ -z "$(grep CHANGE_ME .env)" ]
    [ "$(grep PASSWORD= .env | cut -d= -f2 | sort -u | wc -l)" -eq 5 ]
    [ -z "$(find .env -perm -040)" ]
}

@test "setup: never overwrites existing settings" {
    echo MINE=1 >.env
    ./scripts/setup.sh
    [ "$(cat .env)" = MINE=1 ]
}

make_repo() {
    git init -q -b main "$1"
    mkdir -p "$1/custom_addons/fleetops"
    echo "{}" >"$1/custom_addons/fleetops/__manifest__.py"
    git -C "$1" add .
    git -C "$1" -c user.name=t -c user.email=t@example.com commit -qm one
}

@test "fetch-source: copies committed files only and leaves the original alone" {
    make_repo "$BATS_TEST_TMPDIR/app"
    echo draft >"$BATS_TEST_TMPDIR/app/custom_addons/fleetops/draft.py"
    before="$(git -C "$BATS_TEST_TMPDIR/app" status --porcelain)"
    FLEETOPS_REPO="$BATS_TEST_TMPDIR/app" ./scripts/fetch-source.sh
    [ -f .source/fleetops/custom_addons/fleetops/__manifest__.py ]
    [ ! -f .source/fleetops/custom_addons/fleetops/draft.py ]
    [ "$(git -C "$BATS_TEST_TMPDIR/app" status --porcelain)" = "$before" ]
}

@test "fetch-source: accepts a tag, and a wrong name keeps the copy we had" {
    make_repo "$BATS_TEST_TMPDIR/app"
    git -C "$BATS_TEST_TMPDIR/app" tag v1
    export FLEETOPS_REPO="$BATS_TEST_TMPDIR/app"
    FLEETOPS_REF=v1 ./scripts/fetch-source.sh
    FLEETOPS_REF=nope run ./scripts/fetch-source.sh
    [ "$status" -eq 1 ]
    says "was not found"
    [ -f .source/fleetops/custom_addons/fleetops/__manifest__.py ]
}
