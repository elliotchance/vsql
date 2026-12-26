-- # Q104: Functions (see docs/query-optimizations.rst). Each test runs a query
-- # with the optimization, and again after SET OPTIMIZATIONS DISABLE, to show
-- # what it changes in the plan that runs. The results are the same.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 10, 'a'), (4, NULL, NULL);
CREATE FUNCTION twice(n INT) RETURNS INT CONTAINS SQL DETERMINISTIC RETURN n * 2;
CREATE FUNCTION thrice(n INT) RETURNS INT CONTAINS SQL NOT DETERMINISTIC RETURN n * 3;

-- # Q104-01 keeps the results of a DETERMINISTIC function for the values of
-- # its arguments. A function that isn't DETERMINISTIC is calculated for each
-- # row.
/* extensions V017-01 */
SELECT id FROM t WHERE twice(x) = 20;
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT id FROM t WHERE thrice(x) = 30;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q104-01';
SELECT id FROM t WHERE twice(x) = 20;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where TWICE(X) = 20 OPTIMIZATIONS: Q104-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where THRICE(X) = 30 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where TWICE(X) = 20 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # A NULL is a value of an argument, and the results are the same in each
-- # part of the query.
SELECT id, twice(x) AS a, twice(x) + 1 AS b FROM t ORDER BY twice(x), id;
-- ID: 4 A: NULL B: NULL
-- ID: 1 A: 20 B: 21
-- ID: 3 A: 20 B: 21
-- ID: 2 A: 40 B: 41

-- # A result that adds a warning isn't kept, so each row adds the warning.
CREATE FUNCTION cut(s VARCHAR(10)) RETURNS VARCHAR(1) CONTAINS SQL DETERMINISTIC RETURN CAST(s || 'z' AS VARCHAR(1));
SELECT id, cut(y) AS c FROM t WHERE id IN (1, 3);
-- msg: CREATE FUNCTION 1
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- ID: 1 C: a
-- ID: 3 C: a

-- # An error of the function is raised for the row that has it.
CREATE FUNCTION inverse(n INT) RETURNS INT CONTAINS SQL DETERMINISTIC RETURN 100 / (n - 20);
SELECT inverse(x) AS i FROM t WHERE id IN (1, 3);
SELECT inverse(x) AS i FROM t;
-- msg: CREATE FUNCTION 1
-- I: -10
-- I: -10
-- error 22012: division by zero

-- # Q104-01 also keeps the results of a DETERMINISTIC function of
-- # create_function.
/* external_function CREATE FUNCTION nulls(a INT) RETURNS INT NO SQL DETERMINISTIC LANGUAGE C EXTERNAL */
SELECT id FROM t WHERE nulls(x) = 1;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 4
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NULLS(X) = 1 OPTIMIZATIONS: Q104-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
