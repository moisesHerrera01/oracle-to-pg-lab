#!/bin/bash
# Create Oracle PL/SQL package: pkg_employee_mgmt
# This package will be the reference for the manual PL/pgSQL conversion.

ORACLE_USER="${APP_USER:-appuser}"
ORACLE_PWD="${APP_USER_PASSWORD:-AppUser123}"
CONN="${ORACLE_USER}/${ORACLE_PWD}@localhost:1521/XEPDB1"

echo ">>> Creating Oracle PL/SQL packages..."

sqlplus -s "$CONN" << 'ENDSQL'
SET SERVEROUTPUT ON
SET DEFINE OFF

-- ================================================================
-- PACKAGE SPEC
-- ================================================================
CREATE OR REPLACE PACKAGE pkg_employee_mgmt AS

    -- Package-level constants (no direct equivalent in PG — handled as local constants per function)
    c_max_commission  CONSTANT NUMBER := 0.25;
    c_bonus_rate      CONSTANT NUMBER := 0.10;

    -- Anchor-typed record (Oracle %TYPE / %ROWTYPE)
    TYPE t_emp_summary IS RECORD (
        emp_id      employees.emp_id%TYPE,
        full_name   VARCHAR2(101),
        salary      employees.salary%TYPE,
        dept_name   departments.dept_name%TYPE
    );

    -- Nested table of records
    TYPE t_emp_table IS TABLE OF t_emp_summary;

    -- ---- Functions ----
    FUNCTION get_employee_salary(
        p_emp_id IN employees.emp_id%TYPE
    ) RETURN NUMBER;

    FUNCTION calculate_annual_bonus(
        p_emp_id IN employees.emp_id%TYPE,
        p_year   IN NUMBER DEFAULT EXTRACT(YEAR FROM SYSDATE)
    ) RETURN NUMBER;

    FUNCTION get_dept_headcount(
        p_dept_id IN departments.dept_id%TYPE
    ) RETURN NUMBER;

    -- ---- Procedures ----
    PROCEDURE update_employee_dept(
        p_emp_id   IN employees.emp_id%TYPE,
        p_dept_id  IN departments.dept_id%TYPE
    );

    PROCEDURE process_year_end_bonuses(p_year IN NUMBER);

    PROCEDURE deactivate_employee(
        p_emp_id IN employees.emp_id%TYPE,
        p_reason IN VARCHAR2 DEFAULT NULL
    );

END pkg_employee_mgmt;
/

-- ================================================================
-- PACKAGE BODY
-- ================================================================
CREATE OR REPLACE PACKAGE BODY pkg_employee_mgmt AS

    -- ------------------------------------------------------------
    FUNCTION get_employee_salary(
        p_emp_id IN employees.emp_id%TYPE
    ) RETURN NUMBER IS
        v_salary employees.salary%TYPE;
    BEGIN
        SELECT salary
          INTO v_salary
          FROM employees
         WHERE emp_id = p_emp_id
           AND status = 'ACTIVE';

        RETURN v_salary;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20001, 'Employee not found or inactive: ' || p_emp_id);
        WHEN TOO_MANY_ROWS THEN
            RAISE_APPLICATION_ERROR(-20002, 'Duplicate active records for employee: ' || p_emp_id);
    END get_employee_salary;

    -- ------------------------------------------------------------
    FUNCTION calculate_annual_bonus(
        p_emp_id IN employees.emp_id%TYPE,
        p_year   IN NUMBER DEFAULT EXTRACT(YEAR FROM SYSDATE)
    ) RETURN NUMBER IS
        v_salary        employees.salary%TYPE;
        v_commission    employees.commission_pct%TYPE;
        v_order_total   NUMBER := 0;
        v_bonus         NUMBER := 0;
    BEGIN
        SELECT salary, NVL(commission_pct, 0)
          INTO v_salary, v_commission
          FROM employees
         WHERE emp_id = p_emp_id
           AND status  = 'ACTIVE';

        -- Sum revenue from delivered orders in the given year
        SELECT NVL(SUM(total_amount), 0)
          INTO v_order_total
          FROM orders
         WHERE emp_id = p_emp_id
           AND EXTRACT(YEAR FROM order_date) = p_year
           AND status = 'DELIVERED';

        -- Base bonus: 10% of annual salary (12 months × monthly salary)
        v_bonus := v_salary * 12 * c_bonus_rate;

        -- Variable commission on sales revenue, capped at c_max_commission
        IF v_commission > 0 THEN
            v_bonus := v_bonus + (v_order_total * LEAST(v_commission, c_max_commission));
        END IF;

        RETURN ROUND(v_bonus, 2);
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RETURN 0;
    END calculate_annual_bonus;

    -- ------------------------------------------------------------
    FUNCTION get_dept_headcount(
        p_dept_id IN departments.dept_id%TYPE
    ) RETURN NUMBER IS
        v_count NUMBER;
    BEGIN
        SELECT COUNT(*)
          INTO v_count
          FROM employees
         WHERE dept_id = p_dept_id
           AND status  = 'ACTIVE';

        RETURN v_count;
    END get_dept_headcount;

    -- ------------------------------------------------------------
    PROCEDURE update_employee_dept(
        p_emp_id   IN employees.emp_id%TYPE,
        p_dept_id  IN departments.dept_id%TYPE
    ) IS
        v_dept_exists NUMBER;
        v_emp_exists  NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_dept_exists FROM departments WHERE dept_id = p_dept_id;
        IF v_dept_exists = 0 THEN
            RAISE_APPLICATION_ERROR(-20003, 'Department not found: ' || p_dept_id);
        END IF;

        SELECT COUNT(*) INTO v_emp_exists
          FROM employees WHERE emp_id = p_emp_id AND status = 'ACTIVE';
        IF v_emp_exists = 0 THEN
            RAISE_APPLICATION_ERROR(-20001, 'Active employee not found: ' || p_emp_id);
        END IF;

        UPDATE employees
           SET dept_id = p_dept_id
         WHERE emp_id  = p_emp_id;

        COMMIT;
        DBMS_OUTPUT.PUT_LINE('Employee ' || p_emp_id || ' moved to dept ' || p_dept_id);
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;
    END update_employee_dept;

    -- ------------------------------------------------------------
    PROCEDURE process_year_end_bonuses(p_year IN NUMBER) IS
        -- Explicit cursor — demonstrates Oracle cursor mechanics
        CURSOR c_active_emps IS
            SELECT e.emp_id,
                   e.first_name || ' ' || e.last_name AS full_name,
                   e.salary,
                   d.dept_name
              FROM employees   e
              JOIN departments d ON d.dept_id = e.dept_id
             WHERE e.status = 'ACTIVE'
             ORDER BY d.dept_name, e.emp_id;

        v_bonus        NUMBER;
        v_processed    PLS_INTEGER := 0;
        v_total_payout NUMBER      := 0;
    BEGIN
        DBMS_OUTPUT.PUT_LINE('=== Year-end bonuses: ' || p_year || ' ===');

        FOR rec IN c_active_emps LOOP
            v_bonus := calculate_annual_bonus(rec.emp_id, p_year);

            IF v_bonus > 0 THEN
                DBMS_OUTPUT.PUT_LINE(
                    RPAD(rec.full_name, 25) ||
                    ' dept=' || RPAD(rec.dept_name, 15) ||
                    ' salary=' || TO_CHAR(rec.salary, '999,990.00') ||
                    ' bonus='  || TO_CHAR(v_bonus,    '999,990.00')
                );
                v_processed    := v_processed + 1;
                v_total_payout := v_total_payout + v_bonus;
            END IF;
        END LOOP;

        DBMS_OUTPUT.PUT_LINE('--- Total employees: '  || v_processed);
        DBMS_OUTPUT.PUT_LINE('--- Total payout:     ' || TO_CHAR(v_total_payout, '9,999,990.00'));
        COMMIT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            DBMS_OUTPUT.PUT_LINE('ERROR: ' || SQLERRM);
            RAISE;
    END process_year_end_bonuses;

    -- ------------------------------------------------------------
    PROCEDURE deactivate_employee(
        p_emp_id IN employees.emp_id%TYPE,
        p_reason IN VARCHAR2 DEFAULT NULL
    ) IS
        v_count NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_count
          FROM employees
         WHERE emp_id = p_emp_id AND status = 'ACTIVE';

        IF v_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20001, 'No active employee with ID: ' || p_emp_id);
        END IF;

        UPDATE employees
           SET status = 'INACTIVE'
         WHERE emp_id = p_emp_id;

        -- Audit the deactivation as a salary-to-zero event
        INSERT INTO salary_history (emp_id, old_salary, new_salary, reason)
            SELECT emp_id, salary, 0, NVL(p_reason, 'Employee deactivated')
              FROM employees
             WHERE emp_id = p_emp_id;

        COMMIT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;
    END deactivate_employee;

END pkg_employee_mgmt;
/

SHOW ERRORS PACKAGE BODY pkg_employee_mgmt;

-- Quick smoke test
DECLARE
    v_sal NUMBER;
    v_bonus NUMBER;
BEGIN
    v_sal   := pkg_employee_mgmt.get_employee_salary(1001);
    v_bonus := pkg_employee_mgmt.calculate_annual_bonus(1003, 2025);
    DBMS_OUTPUT.PUT_LINE('Alice salary  : ' || v_sal);
    DBMS_OUTPUT.PUT_LINE('Claire bonus  : ' || v_bonus);
END;
/
ENDSQL

echo ">>> Package creation done."
