#!/bin/bash
# Full migration pipeline: Oracle → PostgreSQL via ora2pg
# Run this INSIDE the ora2pg container:
#   docker exec -it ora2pg bash /scripts/run_migration.sh
#
# Alternatively, each step can be run individually for debugging.

set -euo pipefail

CONF=/etc/ora2pg/ora2pg.conf
OUT=/output
PGCMD="psql -h ${PG_HOST:-postgres-target} -U ${PG_USER:-pguser} -d ${PG_DATABASE:-migration_db}"

export PGPASSWORD="${PG_PWD:-PgUser123}"

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# ----------------------------------------------------------------
# 1. Schema assessment report
# ----------------------------------------------------------------
log "Step 1/7 — Generating migration assessment report..."
ora2pg --conf "$CONF" --estimate_cost \
       --type TABLE \
       > "$OUT/00_assessment.txt" 2>&1 || true
log "  → $OUT/00_assessment.txt"

# ----------------------------------------------------------------
# 2. Export sequences
# ----------------------------------------------------------------
log "Step 2/7 — Exporting sequences..."
ora2pg --conf "$CONF" --type SEQUENCE --out "$OUT/01_sequences.sql"
log "  → $OUT/01_sequences.sql"

# ----------------------------------------------------------------
# 3. Export tables (DDL only)
# ----------------------------------------------------------------
log "Step 3/7 — Exporting table DDL..."
ora2pg --conf "$CONF" --type TABLE --out "$OUT/02_tables.sql"
log "  → $OUT/02_tables.sql"

# ----------------------------------------------------------------
# 4. Export indexes, constraints, triggers
# ----------------------------------------------------------------
log "Step 4/7 — Exporting indexes, constraints, triggers..."
ora2pg --conf "$CONF" --type INDEX      --out "$OUT/03_indexes.sql"
ora2pg --conf "$CONF" --type CONSTRAINT --out "$OUT/04_constraints.sql"
ora2pg --conf "$CONF" --type TRIGGER    --out "$OUT/05_triggers.sql"

# ----------------------------------------------------------------
# 5. Export package (auto-translated by ora2pg; needs manual review)
# ----------------------------------------------------------------
log "Step 5/7 — Exporting package (auto-translated)..."
ora2pg --conf "$CONF" --type PACKAGE --out "$OUT/06_packages_auto.sql"
log "  ⚠  Review $OUT/06_packages_auto.txt — ora2pg flags constructs needing manual fix"

# ----------------------------------------------------------------
# 6. Export data using COPY format (fastest bulk load)
# ----------------------------------------------------------------
log "Step 6/7 — Exporting data (COPY format)..."
ora2pg --conf "$CONF" --type COPY --out "$OUT/07_data.sql"
log "  → $OUT/07_data.sql"

# ----------------------------------------------------------------
# 7. Apply to PostgreSQL (DDL → triggers → data → manually migrated package)
# ----------------------------------------------------------------
log "Step 7/7 — Applying to PostgreSQL..."

$PGCMD -c "CREATE SCHEMA IF NOT EXISTS appuser;"
$PGCMD -c "SET search_path TO appuser, public;"

for f in \
    "$OUT/01_sequences.sql" \
    "$OUT/02_tables.sql" \
    "$OUT/03_indexes.sql" \
    "$OUT/04_constraints.sql" \
    "$OUT/05_triggers.sql" \
    "$OUT/07_data.sql"
do
    if [[ -s "$f" ]]; then
        log "  Applying $f..."
        $PGCMD -f "$f"
    else
        log "  SKIP (empty): $f"
    fi
done

# Apply the manually migrated package (preferred over auto-translated)
log "  Applying manually migrated package..."
$PGCMD -f /migration/packages/pkg_employee_mgmt_pg.sql

log "Migration complete. Run validate_migration.sql to verify."
