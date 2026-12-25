# Every test gets its own copy of the project and a fake docker.
setup() {
    local source_dir="$BATS_TEST_DIRNAME/../.."
    PROJECT="$BATS_TEST_TMPDIR/project"
    export FAKE="$BATS_TEST_TMPDIR/fake"
    mkdir -p "$PROJECT" "$FAKE"
    cp -R "$source_dir/scripts" "$source_dir/.env.example" "$PROJECT/"
    export PATH="$source_dir/tests/unit/fake:$PATH"
    export HEALTH_TIMEOUT=0
    unset APP_IMAGE FLEETOPS_LOCKED ASSUME_YES
    touch "$FAKE/calls"
    cd "$PROJECT"
}

# A server where version app:1 is live.
live_server() {
    ./scripts/setup.sh 2>/dev/null
    touch "$FAKE/installed"
    echo app:1 >state/current-image
}

called()     { grep -F -- "$1" "$FAKE/calls"; }
not_called() { ! grep -F -- "$1" "$FAKE/calls"; }

# Plain commands, not [[ ]]: bash 3.2 on macOS lets a failed [[ ]] pass.
says()       { grep -F -- "$1" <<<"$output"; }
