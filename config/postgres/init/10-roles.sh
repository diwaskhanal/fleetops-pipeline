#!/bin/bash
# Runs once, when the database volume is empty.
# Odoo gets its own login that owns one database and is not a superuser.
# Monitoring gets a login that can read statistics only.
set -euo pipefail

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" \
    -v odoo_password="$(</run/secrets/odoo_db_password)" \
    -v monitoring_password="$(</run/secrets/monitoring_db_password)" <<'SQL'
CREATE ROLE odoo LOGIN PASSWORD :'odoo_password';
CREATE ROLE monitoring LOGIN PASSWORD :'monitoring_password';
GRANT pg_monitor TO monitoring;
CREATE DATABASE fleet_ops OWNER odoo TEMPLATE template0 ENCODING 'UTF8';
SQL
