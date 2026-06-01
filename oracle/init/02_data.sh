#!/bin/bash
# Seed realistic sample data into Oracle source schema.

ORACLE_USER="${APP_USER:-appuser}"
ORACLE_PWD="${APP_USER_PASSWORD:-AppUser123}"
CONN="${ORACLE_USER}/${ORACLE_PWD}@localhost:1521/XEPDB1"

echo ">>> Seeding sample data..."

sqlplus -s "$CONN" << 'ENDSQL'
SET SERVEROUTPUT ON

-- Departments
INSERT INTO departments (dept_id, dept_name, location) VALUES (10,  'Engineering',   'Montreal');
INSERT INTO departments (dept_id, dept_name, location) VALUES (20,  'Sales',          'Toronto');
INSERT INTO departments (dept_id, dept_name, location) VALUES (30,  'Finance',        'Vancouver');
INSERT INTO departments (dept_id, dept_name, location) VALUES (40,  'HR',             'Montreal');
INSERT INTO departments (dept_id, dept_name, location) VALUES (50,  'Operations',     'Calgary');

-- Employees (Oracle DATE: no time zone, includes time component)
INSERT INTO employees (emp_id, first_name, last_name, email, hire_date, job_title, salary, commission_pct, dept_id)
VALUES (1001, 'Alice',   'Martin',   'alice.martin@corp.com',   TO_DATE('2018-03-15','YYYY-MM-DD'), 'Senior DBA',          95000.00, NULL,  10);

INSERT INTO employees (emp_id, first_name, last_name, email, hire_date, job_title, salary, commission_pct, dept_id)
VALUES (1002, 'Bob',     'Tremblay', 'bob.tremblay@corp.com',   TO_DATE('2019-07-01','YYYY-MM-DD'), 'Database Engineer',   78000.00, NULL,  10);

INSERT INTO employees (emp_id, first_name, last_name, email, hire_date, job_title, salary, commission_pct, dept_id)
VALUES (1003, 'Claire',  'Dupont',   'claire.dupont@corp.com',  TO_DATE('2017-11-20','YYYY-MM-DD'), 'Sales Manager',       85000.00, 0.15,  20);

INSERT INTO employees (emp_id, first_name, last_name, email, hire_date, job_title, salary, commission_pct, dept_id)
VALUES (1004, 'David',   'Roy',      'david.roy@corp.com',      TO_DATE('2020-02-10','YYYY-MM-DD'), 'Sales Representative',55000.00, 0.20,  20);

INSERT INTO employees (emp_id, first_name, last_name, email, hire_date, job_title, salary, commission_pct, dept_id)
VALUES (1005, 'Emma',    'Lefebvre', 'emma.lefebvre@corp.com',  TO_DATE('2016-06-01','YYYY-MM-DD'), 'Finance Director',   110000.00, NULL,  30);

INSERT INTO employees (emp_id, first_name, last_name, email, hire_date, job_title, salary, commission_pct, dept_id)
VALUES (1006, 'Frank',   'Gagnon',   'frank.gagnon@corp.com',   TO_DATE('2021-09-15','YYYY-MM-DD'), 'Accountant',          62000.00, NULL,  30);

INSERT INTO employees (emp_id, first_name, last_name, email, hire_date, job_title, salary, commission_pct, dept_id)
VALUES (1007, 'Grace',   'Bouchard', 'grace.bouchard@corp.com', TO_DATE('2015-04-22','YYYY-MM-DD'), 'HR Manager',          80000.00, NULL,  40);

INSERT INTO employees (emp_id, first_name, last_name, email, hire_date, job_title, salary, commission_pct, dept_id)
VALUES (1008, 'Henri',   'Côté',     'henri.cote@corp.com',     TO_DATE('2022-01-10','YYYY-MM-DD'), 'Junior Developer',    52000.00, NULL,  10);

-- Update department managers
UPDATE departments SET manager_id = 1001 WHERE dept_id = 10;
UPDATE departments SET manager_id = 1003 WHERE dept_id = 20;
UPDATE departments SET manager_id = 1005 WHERE dept_id = 30;
UPDATE departments SET manager_id = 1007 WHERE dept_id = 40;

-- Orders (linked to Sales employees)
INSERT INTO orders (order_id, emp_id, order_date, ship_date, total_amount, status)
VALUES (100001, 1003, TO_DATE('2025-01-10','YYYY-MM-DD'), TO_DATE('2025-01-15','YYYY-MM-DD'), 45200.00, 'DELIVERED');

INSERT INTO orders (order_id, emp_id, order_date, ship_date, total_amount, status)
VALUES (100002, 1004, TO_DATE('2025-02-05','YYYY-MM-DD'), TO_DATE('2025-02-12','YYYY-MM-DD'), 22800.00, 'DELIVERED');

INSERT INTO orders (order_id, emp_id, order_date, ship_date, total_amount, status)
VALUES (100003, 1003, TO_DATE('2025-03-20','YYYY-MM-DD'), TO_DATE('2025-03-28','YYYY-MM-DD'), 67500.00, 'DELIVERED');

INSERT INTO orders (order_id, emp_id, order_date, total_amount, status)
VALUES (100004, 1004, TO_DATE('2025-05-01','YYYY-MM-DD'), 31000.00, 'PROCESSING');

INSERT INTO orders (order_id, emp_id, order_date, total_amount, status)
VALUES (100005, 1003, TO_DATE('2025-05-20','YYYY-MM-DD'), 58300.00, 'PENDING');

COMMIT;

SELECT 'Data seeded OK — departments: ' ||
       (SELECT COUNT(*) FROM departments) || ', employees: ' ||
       (SELECT COUNT(*) FROM employees)   || ', orders: '    ||
       (SELECT COUNT(*) FROM orders)
AS status FROM DUAL;
ENDSQL

echo ">>> Data seed done."
