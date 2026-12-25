#!/usr/bin/env bats
load helper

@test "deploy: first install changes the default admin password and goes live" {
    ./scripts/setup.sh
    run ./scripts/deploy.sh app:1
    [ "$status" -eq 0 ]
    called '-i fleetops'
    called '-e ODOO_ADMIN_PASSWORD'
    [ "$(cat state/current-image)" = app:1 ]
}

@test "deploy: passwords never appear in a docker command" {
    ./scripts/setup.sh
    ./scripts/deploy.sh app:1
    password="$(sed -n 's/^ODOO_ADMIN_PASSWORD=//p' .env)"
    [ -n "$password" ]
    not_called "$password"
}

@test "deploy: an update makes a backup first and remembers the old version" {
    live_server
    run ./scripts/deploy.sh app:2
    [ "$status" -eq 0 ]
    [ "$(cat state/current-image)" = app:2 ]
    [ "$(cat state/previous-image)" = app:1 ]
    [ -f "$(cat state/previous-backup)/db.dump" ]
    backup_line="$(grep -n pg_dump "$FAKE/calls" | head -1 | cut -d: -f1)"
    update_line="$(grep -n -- '-u fleetops' "$FAKE/calls" | head -1 | cut -d: -f1)"
    [ "$backup_line" -lt "$update_line" ]
}

@test "deploy: when the database update fails, the old version comes back" {
    live_server
    run ./scripts/deploy.sh app:bad-update
    [ "$status" -eq 1 ]
    says "Rolled back"
    called 'app:1 | compose --env-file .env exec -T db pg_restore'
    called 'app:1 | compose --env-file .env up -d'
    [ "$(cat state/current-image)" = app:1 ]
    [ ! -d state/lock ]
}

@test "deploy: when the new site does not answer, the old version comes back" {
    live_server
    run ./scripts/deploy.sh app:bad-site
    [ "$status" -eq 1 ]
    says "Rolled back"
    [ "$(cat state/current-image)" = app:1 ]
}

@test "deploy: says so clearly when the rollback fails as well" {
    live_server
    touch "$FAKE/restore-fails"
    run ./scripts/deploy.sh app:bad-update
    [ "$status" -eq 1 ]
    says "ROLLBACK ALSO FAILED"
}

@test "deploy: no backup, no release" {
    live_server
    touch "$FAKE/backup-fails"
    run ./scripts/deploy.sh app:2
    [ "$status" -eq 1 ]
    not_called '-u fleetops'
    called 'app:1 | compose --env-file .env up -d odoo'
    [ "$(cat state/current-image)" = app:1 ]
}

@test "deploy: an image that does not exist changes nothing" {
    live_server
    run ./scripts/deploy.sh missing:1
    [ "$status" -eq 1 ]
    not_called 'compose'
}

@test "deploy: refuses to run twice at the same time" {
    live_server
    mkdir state/lock
    run ./scripts/deploy.sh app:2
    [ "$status" -eq 1 ]
    says "another job is running"
    [ -d state/lock ]
}

@test "deploy: refuses placeholder passwords" {
    cp .env.example .env
    run ./scripts/deploy.sh app:1
    [ "$status" -eq 1 ]
    says CHANGE_ME
}

@test "rollback: goes back to the old version and keeps the data" {
    live_server
    ./scripts/deploy.sh app:2
    : >"$FAKE/calls"
    run ./scripts/rollback.sh --yes
    [ "$status" -eq 0 ]
    [ "$(cat state/current-image)" = app:1 ]
    not_called 'ALTER DATABASE'
}

@test "rollback --with-data: puts the old data back and saves today's data" {
    live_server
    ./scripts/deploy.sh app:2
    : >"$FAKE/calls"
    run ./scripts/rollback.sh --with-data --yes
    [ "$status" -eq 0 ]
    [ "$(cat state/current-image)" = app:1 ]
    called 'ALTER DATABASE'
    ls -d backups/*-pre-rollback
}

@test "rollback: any answer but yes changes nothing" {
    live_server
    ./scripts/deploy.sh app:2
    : >"$FAKE/calls"
    run ./scripts/rollback.sh <<<"no"
    [ "$status" -eq 1 ]
    [ ! -s "$FAKE/calls" ]
    [ "$(cat state/current-image)" = app:2 ]
}

@test "rollback: needs an earlier release" {
    live_server
    run ./scripts/rollback.sh --yes
    [ "$status" -eq 1 ]
    says "no earlier release"
}

@test "remote deploy: refuses image names that could run commands" {
    export DEPLOY_HOST=server.invalid DEPLOY_USER=me
    for name in 'x;reboot' "x'y" 'x y' '$(id)' '-x'; do
        run ./scripts/remote-deploy.sh "$name"
        [ "$status" -eq 1 ]
        says "not an image name"
    done
}
