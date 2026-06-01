-- ================================================================
-- Migration Validation Script
-- Run against PostgreSQL after migration to verify data integrity.
-- Compare results manually (or via dblink) against Oracle source.
-- ================================================================

SET search_path TO appuser, public;

\echo ''
\echo '======================================================='
\echo ' 1. ROW COUNT VALIDATION'
\echo '======================================================='

SELECT
    table_name,
    row_count,
    CASE WHEN row_count > 0 THEN 'OK' ELSE 'WARNING: empty' END AS status
FROM (
    SELECT 'departments'   AS table_name, COUNT(*) AS row_count FROM appuser.departments
    UNION ALL
    SELECT 'employees',   COUNT(*) FROM appuser.employees
    UNION ALL
    SELECT 'orders',      COUNT(*) FROM appuser.orders
    UNION ALL
    SELECT 'salary_history', COUNT(*) FROM appuser.salary_history
) t
ORDER BY table_name;

\echo ''
\echo '======================================================='
\echo ' 2. REFERENTIAL INTEGRITY CHECKS'
\echo '======================================================='

SELECT 'orphaned_employees (no dept)' AS check_name,
       COUNT(*) AS violation_count
  FROM appuser.employees e
  LEFT JOIN appuser.departments d ON e.dept_id = d.dept_id
 WHERE e.dept_id IS NOT NULL AND d.dept_id IS NULL

UNION ALL

SELECT 'orphaned_orders (no emp)',
       COUNT(*)
  FROM appuser.orders o
  LEFT JOIN appuser.employees e ON o.emp_id = e.emp_id
 WHERE e.emp_id IS NULL

UNION ALL

SELECT 'orphaned_salary_history (no emp)',
       COUNT(*)
  FROM appuser.salary_history sh
  LEFT JOIN appuser.employees e ON sh.emp_id = e.emp_id
 WHERE e.emp_id IS NULL;

\echo ''
\echo '======================================================='
\echo ' 3. CONSTRAINT VALIDATION'
\echo '======================================================='

SELECT 'invalid_salary (<= 0)'    AS check_name, COUNT(*) AS violations FROM appuser.employees WHERE salary <= 0
UNION ALL
SELECT 'invalid_emp_status',       COUNT(*) FROM appuser.employees WHERE status NOT IN ('ACTIVE','INACTIVE','LEAVE')
UNION ALL
SELECT 'invalid_order_status',     COUNT(*) FROM appuser.orders WHERE status NOT IN ('PENDING','PROCESSING','SHIPPED','DELIVERED','CANCELLED')
UNION ALL
SELECT 'duplicate_emp_email',      COUNT(*) FROM (
    SELECT email FROM appuser.employees GROUP BY email HAVING COUNT(*) > 1
) dupes;

\echo ''
\echo '======================================================='
\echo ' 4. AGGREGATE DATA COMPARISON (compare vs Oracle source)'
\echo '======================================================='

SELECT
    MIN(salary)::NUMERIC(10,2)                                  AS min_salary,
    MAX(salary)::NUMERIC(10,2)                                  AS max_salary,
    AVG(salary)::NUMERIC(10,2)                                  AS avg_salary,
    SUM(salary)::NUMERIC(12,2)                                  AS total_payroll,
    COUNT(*)                                                    AS total_employees,
    COUNT(*) FILTER (WHERE status = 'ACTIVE')                   AS active_employees,
    COUNT(*) FILTER (WHERE commission_pct IS NOT NULL)          AS commissioned_employees
  FROM appuser.employees;

SELECT
    MIN(total_amount)::NUMERIC(12,2)                            AS min_order,
    MAX(total_amount)::NUMERIC(12,2)                            AS max_order,
    SUM(total_amount)::NUMERIC(14,2)                            AS total_order_value,
    COUNT(*)                                                    AS total_orders,
    COUNT(*) FILTER (WHERE status = 'DELIVERED')                AS delivered_orders
  FROM appuser.orders;

\echo ''
\echo '======================================================='
\echo ' 5. FUNCTION SMOKE TESTS'
\echo '======================================================='

SELECT
    appuser.get_employee_salary(1001)           AS alice_salary,
    appuser.get_dept_headcount(10)              AS eng_headcount,
    appuser.calculate_annual_bonus(1003, 2025)  AS claire_bonus_2025;

\echo ''
\echo '======================================================='
\echo ' 6. TRIGGER VERIFICATION'
\echo '======================================================='

-- Update a salary and verify the trigger wrote to salary_history
BEGIN;

UPDATE appuser.employees
   SET salary = salary + 1000
 WHERE emp_id = 1002;

SELECT 'trigger_fired' AS check_name,
       COUNT(*)        AS history_rows_after_update
  FROM appuser.salary_history
 WHERE emp_id = 1002;

ROLLBACK;

\echo ''
\echo 'Validation complete.'
