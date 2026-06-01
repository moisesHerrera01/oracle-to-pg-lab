-- ================================================================
-- Oracle → PostgreSQL Schema Migration
-- Source schema : APPUSER (Oracle XE 21c)
-- Target schema : appuser (PostgreSQL 16)
--
-- Type mapping reference
-- ---------------------------------------------------------------
--  Oracle              PostgreSQL              Notes
--  NUMBER(n)           INTEGER / BIGINT        n <= 9  → integer
--  NUMBER(n,d)         NUMERIC(n,d)            exact decimal
--  VARCHAR2(n)         VARCHAR(n)              same semantics
--  DATE                TIMESTAMP               Oracle DATE stores time too
--  CLOB                TEXT                    unlimited in PG
--  BLOB                BYTEA
--  SYSDATE             NOW() / CURRENT_TIMESTAMP
--  NVL(x,y)            COALESCE(x,y)
--  DECODE(x,a,b,…)     CASE WHEN x=a THEN b … END
--  ROWNUM              LIMIT / ROW_NUMBER() OVER()
--  DUAL                omit (bare SELECT or VALUES)
--  SEQUENCE.NEXTVAL    nextval('seq_name')
--  IDENTITY col (12c+) GENERATED ALWAYS AS IDENTITY  ← same syntax in PG 10+
-- ================================================================

CREATE SCHEMA IF NOT EXISTS appuser;
SET search_path TO appuser, public;

-- ----------------------------------------------------------------
-- SEQUENCES
-- Oracle: CREATE SEQUENCE seq_dept_id START WITH 10 INCREMENT BY 10 NOCACHE
-- PG:     same syntax, NOCACHE → CACHE 1 (PG default)
-- ----------------------------------------------------------------
CREATE SEQUENCE IF NOT EXISTS seq_dept_id
    START WITH  10
    INCREMENT BY 10;

CREATE SEQUENCE IF NOT EXISTS seq_emp_id
    START WITH  1000
    INCREMENT BY 1;

CREATE SEQUENCE IF NOT EXISTS seq_order_id
    START WITH  100000
    INCREMENT BY 1;

-- ----------------------------------------------------------------
-- DEPARTMENTS
-- Oracle DEFAULT seq_dept_id.NEXTVAL  →  DEFAULT nextval('appuser.seq_dept_id')
-- Oracle DATE                         →  TIMESTAMP
-- Oracle SYSDATE                      →  NOW()
-- ----------------------------------------------------------------
CREATE TABLE departments (
    dept_id     INTEGER         NOT NULL DEFAULT nextval('appuser.seq_dept_id'),
    dept_name   VARCHAR(50)     NOT NULL,
    location    VARCHAR(100),
    manager_id  INTEGER,
    created_at  TIMESTAMP       DEFAULT NOW(),
    CONSTRAINT pk_departments PRIMARY KEY (dept_id),
    CONSTRAINT uq_dept_name   UNIQUE (dept_name)
);

-- ----------------------------------------------------------------
-- EMPLOYEES
-- Oracle NUMBER(6)     →  INTEGER
-- Oracle NUMBER(10,2)  →  NUMERIC(10,2)
-- Oracle NUMBER(4,2)   →  NUMERIC(4,2)
-- Oracle DATE          →  TIMESTAMP
-- ----------------------------------------------------------------
CREATE TABLE employees (
    emp_id          INTEGER         NOT NULL DEFAULT nextval('appuser.seq_emp_id'),
    first_name      VARCHAR(50)     NOT NULL,
    last_name       VARCHAR(50)     NOT NULL,
    email           VARCHAR(100)    NOT NULL,
    phone           VARCHAR(20),
    hire_date       TIMESTAMP       NOT NULL,
    job_title       VARCHAR(100)    NOT NULL,
    salary          NUMERIC(10,2)   NOT NULL,
    commission_pct  NUMERIC(4,2),
    dept_id         INTEGER,
    status          VARCHAR(10)     DEFAULT 'ACTIVE',
    CONSTRAINT pk_employees   PRIMARY KEY (emp_id),
    CONSTRAINT uq_emp_email   UNIQUE (email),
    CONSTRAINT fk_emp_dept    FOREIGN KEY (dept_id) REFERENCES appuser.departments(dept_id),
    CONSTRAINT chk_emp_status CHECK (status IN ('ACTIVE','INACTIVE','LEAVE')),
    CONSTRAINT chk_emp_salary CHECK (salary > 0)
);

-- ----------------------------------------------------------------
-- ORDERS
-- Oracle NUMBER(10) →  BIGINT  (>2B potential rows)
-- Oracle CLOB       →  TEXT
-- ----------------------------------------------------------------
CREATE TABLE orders (
    order_id        BIGINT          NOT NULL DEFAULT nextval('appuser.seq_order_id'),
    emp_id          INTEGER         NOT NULL,
    order_date      TIMESTAMP       DEFAULT NOW() NOT NULL,
    ship_date       TIMESTAMP,
    total_amount    NUMERIC(12,2)   NOT NULL,
    status          VARCHAR(20)     DEFAULT 'PENDING',
    notes           TEXT,
    CONSTRAINT pk_orders        PRIMARY KEY (order_id),
    CONSTRAINT fk_orders_emp    FOREIGN KEY (emp_id) REFERENCES appuser.employees(emp_id),
    CONSTRAINT chk_order_status CHECK (status IN ('PENDING','PROCESSING','SHIPPED','DELIVERED','CANCELLED'))
);

-- ----------------------------------------------------------------
-- SALARY_HISTORY
-- Oracle: GENERATED ALWAYS AS IDENTITY  →  same syntax in PG 10+
-- ----------------------------------------------------------------
CREATE TABLE salary_history (
    history_id  BIGINT          GENERATED ALWAYS AS IDENTITY,
    emp_id      INTEGER         NOT NULL,
    old_salary  NUMERIC(10,2)   NOT NULL,
    new_salary  NUMERIC(10,2)   NOT NULL,
    changed_at  TIMESTAMP       DEFAULT NOW() NOT NULL,
    changed_by  VARCHAR(50),
    reason      VARCHAR(200),
    CONSTRAINT pk_sal_history  PRIMARY KEY (history_id),
    CONSTRAINT fk_sal_hist_emp FOREIGN KEY (emp_id) REFERENCES appuser.employees(emp_id)
);

-- ----------------------------------------------------------------
-- INDEXES  (identical logical structure; PG uses B-tree by default)
-- ----------------------------------------------------------------
CREATE INDEX idx_employees_dept       ON appuser.employees(dept_id);
CREATE INDEX idx_employees_hire_date  ON appuser.employees(hire_date);
CREATE INDEX idx_orders_emp           ON appuser.orders(emp_id);
CREATE INDEX idx_orders_date          ON appuser.orders(order_date);
CREATE INDEX idx_orders_status        ON appuser.orders(status);

-- ----------------------------------------------------------------
-- TRIGGER: salary audit
--
-- Oracle trigger syntax:
--   CREATE OR REPLACE TRIGGER trg_salary_change
--       AFTER UPDATE OF salary ON employees
--       FOR EACH ROW
--       WHEN (OLD.salary != NEW.salary)
--   BEGIN ... END;
--
-- PostgreSQL: split into (1) trigger function, (2) trigger definition.
-- The WHEN clause moves into the function body (or stays in CREATE TRIGGER).
-- :NEW → NEW,  :OLD → OLD
-- SYS_CONTEXT('USERENV','SESSION_USER') → current_user
-- ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION appuser.trg_salary_change_fn()
RETURNS TRIGGER AS $$
BEGIN
    -- IS DISTINCT FROM handles NULL comparisons safely
    IF OLD.salary IS DISTINCT FROM NEW.salary THEN
        INSERT INTO appuser.salary_history (emp_id, old_salary, new_salary, changed_by)
        VALUES (NEW.emp_id, OLD.salary, NEW.salary, current_user);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_salary_change
    AFTER UPDATE OF salary ON appuser.employees
    FOR EACH ROW
    EXECUTE FUNCTION appuser.trg_salary_change_fn();
