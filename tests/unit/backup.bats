#!/usr/bin/env bats
load helper

@test "backup: writes a complete, private backup and reports its time" {
    live_server
    output="$(./scripts/backup.sh)"
    [ -f "$output/db.dump" ]
    [ -f "$output/filestore.tar.gz" ]
    [ "$(cat "$output/image.txt")" = app:1 ]
    [ -z "$(find "$output" -perm -004)" ]
    grep -E '^fleetops_backup_last_success_timestamp_seconds [0-9]+$' state/metrics/*.prom
}

@test "backup: a failed backup leaves nothing behind and reports nothing" {
    live_server
    touch "$FAKE/backup-fails"
    run ./scripts/backup.sh
    [ "$status" -ne 0 ]
    [ -z "$(ls backups)" ]
    [ -z "$(ls state/metrics)" ]
    [ ! -d state/lock ]
}

@test "backup: removes old backups, but always keeps the newest 3" {
    live_server
    for day in 01 02 03 04 05; do
        mkdir -p "backups/202001$day-000000"
        touch -t "202001${day}0000" "backups/202001$day-000000"
    done
    mkdir backups/my-own-folder
    touch -t 202001010000 backups/my-own-folder
    ./scripts/backup.sh
    [ ! -d backups/20200101-000000 ]
    [ ! -d backups/20200103-000000 ]
    [ -d backups/20200104-000000 ]
    [ -d backups/20200105-000000 ]
    [ -d backups/my-own-folder ]
}

@test "restore: refuses a damaged backup" {
    live_server
    backup="$(./scripts/backup.sh)"
    echo damage >>"$backup/db.dump"
    : >"$FAKE/calls"
    run ./scripts/restore.sh "$backup" --replace-live --yes
    [ "$status" -eq 1 ]
    says "checksums do not match"
    [ ! -s "$FAKE/calls" ]
}

@test "restore: refuses the live name and strange names" {
    live_server
    backup="$(./scripts/backup.sh)"
    for name in fleet_ops 'x; DROP' '../x' 'x"y' ''; do
        run ./scripts/restore.sh "$backup" --into "$name"
        [ "$status" -ne 0 ]
    done
    not_called 'CREATE DATABASE'
}

@test "restore: when it fails, the live data is not touched" {
    live_server
    backup="$(./scripts/backup.sh)"
    touch "$FAKE/restore-fails"
    run ./scripts/restore.sh "$backup" --replace-live --yes
    [ "$status" -eq 1 ]
    not_called 'ALTER DATABASE'
    not_called 'stop odoo'
}

@test "restore: keeps the replaced data unless told otherwise" {
    live_server
    backup="$(./scripts/backup.sh)"
    : >"$FAKE/calls"
    ./scripts/restore.sh "$backup" --replace-live --yes
    called 'RENAME TO "fleet_ops_replaced_'
    not_called 'DROP DATABASE'
}
