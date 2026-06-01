-- ================================================================
-- Oracle Package → PostgreSQL Functions & Procedures
-- Source : APPUSER.PKG_EMPLOYEE_MGMT (Oracle 21c PL/SQL)
-- Target : appuser schema (PostgreSQL 16 PL/pgSQL)
--
-- Key conversion decisions
-- ---------------------------------------------------------------
-- 1. PACKAGES have no direct equivalent in PostgreSQL.
--    Converted to schema-scoped functions and procedures.
--    Call site changes:
--      Oracle: pkg_employee_mgmt.get_employee_salary(1001)
--      PG:     appuser.get_employee_salary(1001)
--
-- 2. Package-level CONSTANTS → local CONSTANT declarations in each
--    function/procedure that uses them.  For shared config a
--    dedicated config table or a single getter function works better
--    at scale; local constants are sufficient for this scope.
--
-- 3. Package-level TYPES (nested tables, records) → either
--    COMPOSITE TYPEs or native PG constructs (RECORD, TABLE OF → SETOF).
--
-- 4. RAISE_APPLICATION_ERROR(-20xxx, msg) → RAISE EXCEPTION msg USING ERRCODE='Pnnnn'
--    Error codes P0001..P0004 are in the "raise_exception" class.
--
-- 5. DBMS_OUTPUT.PUT_LINE → RAISE NOTICE
--
-- 6. NVL(x, y)           → COALESCE(x, y)
--    LEAST(a, b)         → LEAST(a, b)       (same)
--    EXTRACT(YEAR FROM…) → EXTRACT(YEAR FROM…) (same)
--    TO_CHAR / TO_DATE   → TO_CHAR / TO_TIMESTAMP (similar)
--    ROUND(n, d)         → ROUND(n, d)       (same)
--
-- 7. %TYPE anchor types are supported in PL/pgSQL with the same syntax.
--
-- 8. SELECT … INTO STRICT raises NO_DATA_FOUND / TOO_MANY_ROWS automatically.
--    Without STRICT, NO_DATA_FOUND is silently ignored — explicit check needed.
--
-- 9. Explicit CURSOR FOR loop → implicit FOR rec IN (query) LOOP (idiomatic PG).
--
-- 10. COMMIT inside a procedure: PG 11+ allows COMMIT in procedures called via CALL.
--     Functions cannot COMMIT. Callers own the transaction unless the procedure commits.
-- ================================================================

SET search_path TO appuser, public;

-- ================================================================
-- FUNCTION: get_employee_salary
-- ================================================================
CREATE OR REPLACE FUNCTION appuser.get_employee_salary(
    p_emp_id INTEGER
)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE   -- no side effects, same args → same result within a transaction
AS $$
DECLARE
    v_salary employees.salary%TYPE;
BEGIN
    -- SELECT INTO STRICT raises NO_DATA_FOUND / TOO_MANY_ROWS automatically
    SELECT salary
      INTO STRICT v_salary
      FROM employees
     WHERE emp_id = p_emp_id
       AND status = 'ACTIVE';

    RETURN v_salary;

EXCEPTION
    WHEN NO_DATA_FOUND THEN
        -- Oracle: RAISE_APPLICATION_ERROR(-20001, '...')
        RAISE EXCEPTION 'Employee not found or inactive: %', p_emp_id
            USING ERRCODE = 'P0001';
    WHEN TOO_MANY_ROWS THEN
        RAISE EXCEPTION 'Duplicate active records for employee: %', p_emp_id
            USING ERRCODE = 'P0002';
END;
$$;

COMMENT ON FUNCTION appuser.get_employee_salary(INTEGER) IS
    'Returns the salary of an active employee. Raises P0001 if not found.';

-- ================================================================
-- FUNCTION: calculate_annual_bonus
-- ================================================================
CREATE OR REPLACE FUNCTION appuser.calculate_annual_bonus(
    p_emp_id INTEGER,
    p_year   INTEGER DEFAULT EXTRACT(YEAR FROM NOW())::INTEGER
)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    -- Package constants become local constants
    c_max_commission CONSTANT NUMERIC := 0.25;
    c_bonus_rate     CONSTANT NUMERIC := 0.10;

    v_salary        employees.salary%TYPE;
    v_commission    employees.commission_pct%TYPE;
    v_order_total   NUMERIC := 0;
    v_bonus         NUMERIC := 0;
BEGIN
    SELECT salary,
           COALESCE(commission_pct, 0)   -- Oracle: NVL(commission_pct, 0)
      INTO v_salary, v_commission
      FROM employees
     WHERE emp_id = p_emp_id
       AND status = 'ACTIVE';

    IF NOT FOUND THEN
        RETURN 0;
    END IF;

    -- Revenue from delivered orders in the target year
    SELECT COALESCE(SUM(total_amount), 0)  -- Oracle: NVL(SUM(...), 0)
      INTO v_order_total
      FROM orders
     WHERE emp_id = p_emp_id
       AND EXTRACT(YEAR FROM order_date) = p_year
       AND status = 'DELIVERED';

    -- Base bonus: 10% of annual salary
    v_bonus := v_salary * 12 * c_bonus_rate;

    -- Variable commission, capped — LEAST() is identical in both dialects
    IF v_commission > 0 THEN
        v_bonus := v_bonus + (v_order_total * LEAST(v_commission, c_max_commission));
    END IF;

    RETURN ROUND(v_bonus, 2);
END;
$$;

-- ================================================================
-- FUNCTION: get_dept_headcount
-- ================================================================
CREATE OR REPLACE FUNCTION appuser.get_dept_headcount(
    p_dept_id INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT COUNT(*)
      INTO v_count
      FROM employees
     WHERE dept_id = p_dept_id
       AND status  = 'ACTIVE';

    RETURN v_count;
END;
$$;

-- ================================================================
-- PROCEDURE: update_employee_dept
-- Oracle: COMMIT inside procedure + ROLLBACK on OTHERS
-- PG:     COMMIT is allowed in procedures (PG 11+).
--         Exception block re-raises; caller rollback is implicit
--         unless the procedure itself commits.
-- ================================================================
CREATE OR REPLACE PROCEDURE appuser.update_employee_dept(
    p_emp_id  INTEGER,
    p_dept_id INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_dept_exists INTEGER;
    v_emp_exists  INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_dept_exists
      FROM departments WHERE dept_id = p_dept_id;

    IF v_dept_exists = 0 THEN
        RAISE EXCEPTION 'Department not found: %', p_dept_id
            USING ERRCODE = 'P0003';
    END IF;

    SELECT COUNT(*) INTO v_emp_exists
      FROM employees WHERE emp_id = p_emp_id AND status = 'ACTIVE';

    IF v_emp_exists = 0 THEN
        RAISE EXCEPTION 'Active employee not found: %', p_emp_id
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE employees
       SET dept_id = p_dept_id
     WHERE emp_id  = p_emp_id;

    -- Oracle: DBMS_OUTPUT.PUT_LINE → RAISE NOTICE
    RAISE NOTICE 'Employee % moved to department %', p_emp_id, p_dept_id;

EXCEPTION
    WHEN OTHERS THEN
        RAISE;   -- re-raise; caller's transaction will roll back
END;
$$;

-- ================================================================
-- PROCEDURE: process_year_end_bonuses
--
-- Oracle: Explicit CURSOR with FOR loop
-- PG:     Implicit FOR rec IN (SELECT ...) LOOP  — idiomatic and equivalent.
--         No need for OPEN/FETCH/CLOSE.
--
-- Oracle RPAD / TO_CHAR formatting → kept as-is (identical in PG).
-- ================================================================
CREATE OR REPLACE PROCEDURE appuser.process_year_end_bonuses(
    p_year INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    rec            RECORD;
    v_bonus        NUMERIC;
    v_processed    INTEGER := 0;
    v_total_payout NUMERIC := 0;
BEGIN
    RAISE NOTICE '=== Year-end bonuses: % ===', p_year;

    -- Oracle explicit cursor → PG implicit FOR loop
    FOR rec IN (
        SELECT e.emp_id,
               e.first_name || ' ' || e.last_name AS full_name,
               e.salary,
               d.dept_name
          FROM employees   e
          JOIN departments d ON d.dept_id = e.dept_id
         WHERE e.status = 'ACTIVE'
         ORDER BY d.dept_name, e.emp_id
    )
    LOOP
        v_bonus := appuser.calculate_annual_bonus(rec.emp_id, p_year);

        IF v_bonus > 0 THEN
            RAISE NOTICE '%-25s dept=%-15s salary=% bonus=%',
                rec.full_name,
                rec.dept_name,
                TO_CHAR(rec.salary, 'FM999,990.00'),
                TO_CHAR(v_bonus,    'FM999,990.00');

            v_processed    := v_processed + 1;
            v_total_payout := v_total_payout + v_bonus;
        END IF;
    END LOOP;

    RAISE NOTICE '--- Total employees: %',  v_processed;
    RAISE NOTICE '--- Total payout:    %',  TO_CHAR(v_total_payout, 'FM9,999,990.00');

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'ERROR in process_year_end_bonuses: %', SQLERRM;
        RAISE;
END;
$$;

-- ================================================================
-- PROCEDURE: deactivate_employee
-- Oracle NVL → COALESCE
-- ================================================================
CREATE OR REPLACE PROCEDURE appuser.deactivate_employee(
    p_emp_id INTEGER,
    p_reason VARCHAR DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_count
      FROM employees
     WHERE emp_id = p_emp_id AND status = 'ACTIVE';

    IF v_count = 0 THEN
        RAISE EXCEPTION 'No active employee with ID: %', p_emp_id
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE employees
       SET status = 'INACTIVE'
     WHERE emp_id = p_emp_id;

    INSERT INTO salary_history (emp_id, old_salary, new_salary, reason)
        SELECT emp_id,
               salary,
               0,
               COALESCE(p_reason, 'Employee deactivated')  -- Oracle: NVL(p_reason, ...)
          FROM employees
         WHERE emp_id = p_emp_id;

EXCEPTION
    WHEN OTHERS THEN
        RAISE;
END;
$$;

-- ================================================================
-- Smoke test
-- ================================================================
DO $$
DECLARE
    v_sal   NUMERIC;
    v_bonus NUMERIC;
BEGIN
    v_sal   := appuser.get_employee_salary(1001);
    v_bonus := appuser.calculate_annual_bonus(1003, 2025);
    RAISE NOTICE 'Smoke test — Alice salary: %, Claire 2025 bonus: %', v_sal, v_bonus;
END;
$$;
