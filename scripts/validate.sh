#!/bin/bash
# Run validation script against PostgreSQL target.
# Run inside ora2pg container or any host with psql access.

set -euo pipefail

export PGPASSWORD="${PG_PWD:-PgUser123}"

psql \
    -h "${PG_HOST:-postgres-target}" \
    -U "${PG_USER:-pguser}" \
    -d "${PG_DATABASE:-migration_db}" \
    -f /migration/validation/validate_migration.sql
