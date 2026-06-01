#!/bin/bash
# Runs as the oracle OS user inside the gvenzl container.
# Connects as APP_USER to create all DDL objects.

ORACLE_USER="${APP_USER:-appuser}"
ORACLE_PWD="${APP_USER_PASSWORD:-AppUser123}"
CONN="${ORACLE_USER}/${ORACLE_PWD}@localhost:1521/XEPDB1"

echo ">>> Creating schema objects as ${ORACLE_USER}..."

sqlplus -s "$CONN" << 'ENDSQL'
SET SERVEROUTPUT ON
SET ECHO ON

-- ----------------------------------------------------------------
-- SEQUENCES
-- ----------------------------------------------------------------
CREATE SEQUENCE seq_dept_id  START WITH 10  INCREMENT BY 10  NOCACHE;
CREATE SEQUENCE seq_emp_id   START WITH 1000 INCREMENT BY 1  NOCACHE;
CREATE SEQUENCE seq_order_id START WITH 100000 INCREMENT BY 1 NOCACHE;

-- ----------------------------------------------------------------
-- DEPARTMENTS
-- ----------------------------------------------------------------
CREATE TABLE departments (
    dept_id     NUMBER(4)       DEFAULT seq_dept_id.NEXTVAL NOT NULL,
    dept_name   VARCHAR2(50)    NOT NULL,
    location    VARCHAR2(100),
    manager_id  NUMBER(6),
    created_at  DATE            DEFAULT SYSDATE,
    CONSTRAINT pk_departments  PRIMARY KEY (dept_id),
    CONSTRAINT uq_dept_name    UNIQUE (dept_name)
);

COMMENT ON TABLE  departments           IS 'Business departments';
COMMENT ON COLUMN departments.dept_id   IS 'Surrogate PK from seq_dept_id';
COMMENT ON COLUMN departments.manager_id IS 'FK to employees.emp_id (set after employees table)';

-- ----------------------------------------------------------------
-- EMPLOYEES
-- ----------------------------------------------------------------
CREATE TABLE employees (
    emp_id          NUMBER(6)       DEFAULT seq_emp_id.NEXTVAL NOT NULL,
    first_name      VARCHAR2(50)    NOT NULL,
    last_name       VARCHAR2(50)    NOT NULL,
    email           VARCHAR2(100)   NOT NULL,
    phone           VARCHAR2(20),
    hire_date       DATE            NOT NULL,
    job_title       VARCHAR2(100)   NOT NULL,
    salary          NUMBER(10,2)    NOT NULL,
    commission_pct  NUMBER(4,2),        -- NULL means no commission
    dept_id         NUMBER(4),
    status          VARCHAR2(10)    DEFAULT 'ACTIVE',
    CONSTRAINT pk_employees    PRIMARY KEY (emp_id),
    CONSTRAINT uq_emp_email    UNIQUE (email),
    CONSTRAINT fk_emp_dept     FOREIGN KEY (dept_id) REFERENCES departments(dept_id),
    CONSTRAINT chk_emp_status  CHECK (status IN ('ACTIVE','INACTIVE','LEAVE')),
    CONSTRAINT chk_emp_salary  CHECK (salary > 0)
);

-- ----------------------------------------------------------------
-- ORDERS
-- ----------------------------------------------------------------
CREATE TABLE orders (
    order_id        NUMBER(10)      DEFAULT seq_order_id.NEXTVAL NOT NULL,
    emp_id          NUMBER(6)       NOT NULL,
    order_date      DATE            DEFAULT SYSDATE NOT NULL,
    ship_date       DATE,
    total_amount    NUMBER(12,2)    NOT NULL,
    status          VARCHAR2(20)    DEFAULT 'PENDING',
    notes           CLOB,
    CONSTRAINT pk_orders        PRIMARY KEY (order_id),
    CONSTRAINT fk_orders_emp    FOREIGN KEY (emp_id) REFERENCES employees(emp_id),
    CONSTRAINT chk_order_status CHECK (status IN ('PENDING','PROCESSING','SHIPPED','DELIVERED','CANCELLED'))
);

-- ----------------------------------------------------------------
-- SALARY_HISTORY  (IDENTITY column — Oracle 12c+ syntax)
-- ----------------------------------------------------------------
CREATE TABLE salary_history (
    history_id  NUMBER(10)      GENERATED ALWAYS AS IDENTITY,
    emp_id      NUMBER(6)       NOT NULL,
    old_salary  NUMBER(10,2)    NOT NULL,
    new_salary  NUMBER(10,2)    NOT NULL,
    changed_at  DATE            DEFAULT SYSDATE NOT NULL,
    changed_by  VARCHAR2(50),
    reason      VARCHAR2(200),
    CONSTRAINT pk_sal_history   PRIMARY KEY (history_id),
    CONSTRAINT fk_sal_hist_emp  FOREIGN KEY (emp_id) REFERENCES employees(emp_id)
);

-- ----------------------------------------------------------------
-- INDEXES
-- ----------------------------------------------------------------
CREATE INDEX idx_employees_dept      ON employees(dept_id);
CREATE INDEX idx_employees_hire_date ON employees(hire_date);
CREATE INDEX idx_orders_emp          ON orders(emp_id);
CREATE INDEX idx_orders_date         ON orders(order_date);
CREATE INDEX idx_orders_status       ON orders(status);

-- ----------------------------------------------------------------
-- TRIGGER: audit salary changes into salary_history
-- ----------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_salary_change
    AFTER UPDATE OF salary ON employees
    FOR EACH ROW
    WHEN (OLD.salary != NEW.salary)
BEGIN
    INSERT INTO salary_history (emp_id, old_salary, new_salary, changed_by)
    VALUES (
        :NEW.emp_id,
        :OLD.salary,
        :NEW.salary,
        SYS_CONTEXT('USERENV', 'SESSION_USER')
    );
END trg_salary_change;
/

COMMIT;

SELECT 'Schema created OK' AS status FROM DUAL;
ENDSQL

echo ">>> Schema init done."
