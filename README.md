# Oracle → PostgreSQL Migration Lab

Demo lab for a **Database Migration Engineer** position.  
Covers the full lifecycle: schema migration, PL/SQL package conversion, data migration via ora2pg, and validation.

## Stack

| Container | Image | Purpose |
|---|---|---|
| `oracle-source` | `gvenzl/oracle-xe:21-slim` | Oracle 21c XE source database |
| `postgres-target` | `postgres:16-alpine` | PostgreSQL 16 target database |
| `ora2pg` | custom (Debian + OIC + Ora2Pg) | Migration toolbox |

## Repository Layout

```
oracle-to-pg-lab/
├── docker-compose.yml
├── .env                            # credentials (gitignored in prod)
├── oracle/init/
│   ├── 01_schema.sh                # DDL: tables, sequences, indexes, trigger
│   ├── 02_data.sh                  # Sample data seed
│   └── 03_packages.sh              # PL/SQL package pkg_employee_mgmt
├── ora2pg/
│   ├── Dockerfile                  # Debian + Oracle Instant Client + ora2pg
│   └── ora2pg.conf                 # Migration configuration
├── migration/
│   ├── ddl/01_schema_pg.sql        # Manually migrated DDL (annotated)
│   ├── packages/
│   │   └── pkg_employee_mgmt_pg.sql  # PL/SQL → PL/pgSQL (annotated)
│   ├── validation/
│   │   └── validate_migration.sql  # Row counts, FK checks, smoke tests
│   └── output/                     # ora2pg generated files (gitignored)
└── scripts/
    ├── run_migration.sh            # Automated ora2pg pipeline
    └── validate.sh                 # Run validation against PG
```

## Quick Start

```bash
# 1. Start all containers (Oracle takes ~90s to initialize)
docker compose up -d

# 2. Watch Oracle init logs
docker logs -f oracle-source

# 3. Once Oracle is healthy, confirm the source schema
docker exec oracle-source sqlplus -s appuser/AppUser123@localhost:1521/XEPDB1 \
  <<< "SELECT table_name FROM user_tables ORDER BY 1;"

# 4a. Apply manually migrated DDL + package to PostgreSQL
docker exec postgres-target psql -U pguser -d migration_db \
  -f /dev/stdin < migration/ddl/01_schema_pg.sql

docker exec postgres-target psql -U pguser -d migration_db \
  -f /dev/stdin < migration/packages/pkg_employee_mgmt_pg.sql

# 4b. OR run the full ora2pg automated pipeline
docker exec -it ora2pg bash /scripts/run_migration.sh

# 5. Validate
docker exec -it ora2pg bash /scripts/validate.sh
```

## Migration Highlights

### Type Mapping

| Oracle | PostgreSQL | Notes |
|---|---|---|
| `NUMBER(n)` | `INTEGER` / `BIGINT` | n≤9 → integer |
| `NUMBER(n,d)` | `NUMERIC(n,d)` | exact decimal |
| `VARCHAR2(n)` | `VARCHAR(n)` | identical semantics |
| `DATE` | `TIMESTAMP` | Oracle DATE includes time |
| `CLOB` | `TEXT` | unlimited in PG |
| `SYSDATE` | `NOW()` | |
| `NVL(x,y)` | `COALESCE(x,y)` | |
| `DECODE(x,a,b)` | `CASE WHEN x=a THEN b END` | |
| `ROWNUM` | `LIMIT` / `ROW_NUMBER() OVER()` | |
| `DUAL` | omit | bare `SELECT` works in PG |

### Package Conversion Rules

| Oracle construct | PostgreSQL equivalent |
|---|---|
| `PACKAGE` spec + body | Schema-scoped `FUNCTION`s and `PROCEDURE`s |
| Package constants | Local `CONSTANT` declarations per function |
| `%TYPE` anchors | Supported identically in PL/pgSQL |
| `RAISE_APPLICATION_ERROR(-20001, msg)` | `RAISE EXCEPTION msg USING ERRCODE='P0001'` |
| `DBMS_OUTPUT.PUT_LINE(msg)` | `RAISE NOTICE '%', msg` |
| Explicit `CURSOR … FOR … LOOP` | `FOR rec IN (SELECT …) LOOP` |
| `:NEW` / `:OLD` in triggers | `NEW` / `OLD` |
| `SYS_CONTEXT('USERENV','SESSION_USER')` | `current_user` |
| `COMMIT` in procedure | `COMMIT` in procedure (PG 11+) |
| `SELECT INTO STRICT` | Same syntax; raises `NO_DATA_FOUND` / `TOO_MANY_ROWS` |

### Trigger Conversion

Oracle combines trigger logic and firing conditions in one object.  
PostgreSQL splits them:

```sql
-- Oracle (single object)
CREATE OR REPLACE TRIGGER trg_salary_change
    AFTER UPDATE OF salary ON employees
    FOR EACH ROW WHEN (OLD.salary != NEW.salary)
BEGIN
    INSERT INTO salary_history VALUES (:NEW.emp_id, :OLD.salary, :NEW.salary, ...);
END;

-- PostgreSQL (trigger function + trigger)
CREATE OR REPLACE FUNCTION trg_salary_change_fn() RETURNS TRIGGER AS $$
BEGIN
    IF OLD.salary IS DISTINCT FROM NEW.salary THEN  -- handles NULLs safely
        INSERT INTO salary_history VALUES (NEW.emp_id, OLD.salary, NEW.salary, current_user);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_salary_change
    AFTER UPDATE OF salary ON employees
    FOR EACH ROW
    EXECUTE FUNCTION trg_salary_change_fn();
```

## Connecting Manually

```bash
# Oracle source
sqlplus appuser/AppUser123@localhost:1521/XEPDB1

# PostgreSQL target
psql -h localhost -U pguser -d migration_db

# ora2pg shell
docker exec -it ora2pg bash
```

## Notes on ora2pg Dockerfile

The ora2pg container downloads Oracle Instant Client 21.13 from Oracle's CDN.  
If the download URL changes, download manually from:  
<https://www.oracle.com/database/technologies/instant-client/linux-x86-64-downloads.html>

Place the zip files in `./ora2pg/` and update the Dockerfile to use `COPY` instead of `wget`.
