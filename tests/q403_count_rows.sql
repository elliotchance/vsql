-- # Q403: Count without rows (see docs/query-optimizations-q4xx.rst). Each test
-- # runs a query with the optimization, and again after SET OPTIMIZATIONS
-- # DISABLE, to show what it changes in the plan that runs. The results are
-- # the same.
/* setup */
/* generate big 2000: id serial primary key, a unique index, b range 1 100 index, c range 1 10, nn range 1 20 nulls 50 index */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, NULL, 'b'), (3, 30, 'c');
CREATE TABLE none_yet (id INT PRIMARY KEY);

-- # Q403-01 counts the rows of the table, and does not read them.
/* extensions V017-01 */
SELECT COUNT(*) AS c FROM big;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q403-01';
SELECT COUNT(*) AS c FROM big;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- C: 2000
-- STEP: 1 DESCRIPTION: Count the rows of BIG OPTIMIZATIONS: Q403-01 ACTUAL_ROWS: 2000 ACTUAL_ROWS_READ: 2000
-- STEP: 2 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate C from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- C: 2000
-- STEP: 1 DESCRIPTION: Read all of BIG OPTIMIZATIONS: NULL ACTUAL_ROWS: 2000 ACTUAL_ROWS_READ: 2000
-- STEP: 2 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate C from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # EXPLAIN shows the step that counts.
/* extensions V001-01 */
EXPLAIN SELECT COUNT(*) FROM t;
SELECT step, description, optimizations FROM EXPLAIN('SELECT COUNT(*) FROM t');
-- STEP: 1 DESCRIPTION: Count the rows of T
-- STEP: 2 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2
-- STEP: 1 DESCRIPTION: Count the rows of T OPTIMIZATIONS: Q403-01
-- STEP: 2 DESCRIPTION: Calculate COUNT(*) for all of the rows of step 1 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2 OPTIMIZATIONS: NULL

-- # A table without rows has 0 rows.
SELECT COUNT(*) AS c FROM none_yet;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
-- C: 0
-- STEP: 1 DESCRIPTION: Count the rows of NONE_YET ACTUAL_ROWS: 0

-- # The same COUNT(*) can be more than one time, in an expression, in HAVING
-- # and in ORDER BY. A FETCH FIRST is after it.
/* extensions V202-01 V202-03 */
SELECT COUNT(*) AS a, COUNT(*) + 1 AS b, count(*) * COUNT(*) AS c FROM t;
SELECT step, optimizations FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c FROM t HAVING COUNT(*) > 2 ORDER BY COUNT(*) FETCH FIRST 1 ROW ONLY;
SELECT step, optimizations FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c FROM t HAVING COUNT(*) > 3;
SELECT COUNT(*) AS c FROM none_yet HAVING COUNT(*) > 0;
-- A: 3 B: 4 C: 9
-- STEP: 1 OPTIMIZATIONS: Q403-01
-- C: 3
-- STEP: 1 OPTIMIZATIONS: Q403-01

-- # Only the rows that the transaction can see are counted: not a deleted row,
-- # an updated row only one time, and the rows that the transaction inserted
-- # before it commits.
DELETE FROM t WHERE id = 1;
UPDATE t SET x = 1;
START TRANSACTION;
INSERT INTO t (id, x, y) VALUES (4, 40, 'd'), (5, 50, 'e');
SELECT COUNT(*) AS c FROM t;
SELECT step, optimizations FROM vsql.last_explain WHERE step = 1;
ROLLBACK;
SELECT COUNT(*) AS c FROM t;
-- msg: DELETE 1
-- msg: UPDATE 2
-- msg: START TRANSACTION
-- msg: INSERT 2
-- C: 4
-- STEP: 1 OPTIMIZATIONS: Q403-01
-- msg: ROLLBACK
-- C: 2

-- # A plan that vsql kept counts the rows again.
SELECT COUNT(*) AS c FROM t;
INSERT INTO t (id, x, y) VALUES (4, 40, 'd');
SELECT COUNT(*) AS c FROM t;
SELECT step, optimizations FROM vsql.last_explain WHERE step = 1;
-- C: 3
-- msg: INSERT 1
-- C: 4
-- STEP: 1 OPTIMIZATIONS: Q403-01, Q501-01

-- # A subquery can count the rows, and the select list can have a subquery
-- # that does not use a column of the table.
/* extensions V201-01 */
SELECT id, (SELECT COUNT(*) FROM big) AS c FROM t;
SELECT COUNT(*) AS c, (SELECT 1) AS s FROM t;
SELECT step, optimizations FROM vsql.last_explain WHERE step = 1;
-- ID: 1 C: 2000
-- ID: 2 C: 2000
-- ID: 3 C: 2000
-- C: 3 S: 1
-- STEP: 1 OPTIMIZATIONS: Q403-01

-- # The rows are read when the query needs more than their number: a column,
-- # a FILTER, another aggregate function (also in ORDER BY), a WHERE, a GROUP
-- # BY or a correlation name.
/* extensions V202-03 */
SELECT COUNT(x) AS c FROM t;
SELECT description FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) FILTER (WHERE x > 10) AS c FROM t;
SELECT description FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) FILTER (WHERE 1 = 2) AS c FROM t;
SELECT description FROM vsql.last_explain WHERE step = 1;
SELECT 1 AS c FROM t HAVING 1 = 1;
SELECT description FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c, MIN(id) AS m FROM t;
SELECT description FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c, SUM(1) AS s FROM t;
SELECT description FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c FROM t ORDER BY SUM(x);
SELECT description FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c FROM t WHERE x > 10;
SELECT description FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c FROM t GROUP BY y;
SELECT description FROM vsql.last_explain WHERE step = 1;
SELECT COUNT(*) AS c FROM t AS u;
SELECT description FROM vsql.last_explain WHERE step = 1;
-- warning 01003: null value eliminated in set function
-- C: 2
-- DESCRIPTION: Read all of T
-- C: 1
-- DESCRIPTION: Read all of T
-- C: 0
-- DESCRIPTION: Read all of T
-- C: 1
-- DESCRIPTION: Read all of T
-- C: 3 M: 1
-- DESCRIPTION: Read all of T
-- C: 3 S: 3
-- DESCRIPTION: Read all of T
-- warning 01003: null value eliminated in set function
-- C: 3
-- DESCRIPTION: Read all of T
-- C: 1
-- DESCRIPTION: Read all of T
-- C: 1
-- C: 1
-- C: 1
-- DESCRIPTION: Read all of T
-- C: 3
-- DESCRIPTION: Read all of T
