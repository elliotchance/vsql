-- # Q103-05: A correlated subquery is evaluated one time for each value of its
-- # outer references. Each test runs a query with the optimization, and again
-- # after SET OPTIMIZATIONS DISABLE. The results are the same.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, g INT);
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, g) VALUES (1, 10, 1), (2, 20, 1), (3, 30, 2), (4, 10, 2), (5, 10, 1), (6, NULL, 2), (7, NULL, 1);
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3), (4, 10), (5, 30);

-- # T has 7 rows, but only 4 values of X (10, 20, 30 and NULL). The subquery
-- # reads the 5 rows of U one time for each value. The work of the subquery is
-- # in the step that evaluates it.
/* extensions V017-01 */
SELECT id FROM t WHERE x > (SELECT COUNT(*) FROM u WHERE u.t_id = t.x);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-05';
SELECT id FROM t WHERE x > (SELECT COUNT(*) FROM u WHERE u.t_id = t.x);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4
-- ID: 5
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 7 ACTUAL_ROWS_READ: 7
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT COUNT(*) FROM U WHERE U.T_ID = T.X) OPTIMIZATIONS: Q103-05 ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 20
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4
-- ID: 5
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 7 ACTUAL_ROWS_READ: 7
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT COUNT(*) FROM U WHERE U.T_ID = T.X) OPTIMIZATIONS: NULL ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 35
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 0

-- # NULL is a value of an outer reference. The rows where X is NULL use the
-- # same result, which is not the result of a different value.
/* extensions V017-01 */
SELECT id, (SELECT COUNT(*) FROM u WHERE u.t_id = t.x OR t.x IS NULL) AS c FROM t;
SELECT step, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-05';
SELECT id, (SELECT COUNT(*) FROM u WHERE u.t_id = t.x OR t.x IS NULL) AS c FROM t;
SELECT step, actual_rows_read FROM vsql.last_explain;
-- ID: 1 C: 1
-- ID: 2 C: 0
-- ID: 3 C: 1
-- ID: 4 C: 1
-- ID: 5 C: 1
-- ID: 6 C: 5
-- ID: 7 C: 5
-- STEP: 1 ACTUAL_ROWS_READ: 7
-- STEP: 2 ACTUAL_ROWS_READ: 20
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 C: 1
-- ID: 2 C: 0
-- ID: 3 C: 1
-- ID: 4 C: 1
-- ID: 5 C: 1
-- ID: 6 C: 5
-- ID: 7 C: 5
-- STEP: 1 ACTUAL_ROWS_READ: 7
-- STEP: 2 ACTUAL_ROWS_READ: 35

-- # The key is all of the outer references: X and G have 6 sets of values.
/* extensions V017-01 */
SELECT id FROM t WHERE g < (SELECT COUNT(*) FROM u WHERE u.t_id = t.x OR u.id = t.g);
SELECT step, optimizations, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-05';
SELECT id FROM t WHERE g < (SELECT COUNT(*) FROM u WHERE u.t_id = t.x OR u.id = t.g);
SELECT step, optimizations, actual_rows_read FROM vsql.last_explain;
-- ID: 1
-- ID: 5
-- STEP: 1 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 7
-- STEP: 2 OPTIMIZATIONS: Q103-05 ACTUAL_ROWS_READ: 30
-- STEP: 3 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 5
-- STEP: 1 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 7
-- STEP: 2 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 35
-- STEP: 3 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 0

-- # A non-deterministic function can have a different value for each row, so
-- # the subquery is evaluated for each row.
SELECT id FROM t WHERE x > (SELECT COUNT(*) FROM u WHERE u.t_id = t.x AND RANDOM() >= 0);
SELECT step, optimizations, actual_rows_read FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4
-- ID: 5
-- STEP: 1 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 7
-- STEP: 2 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 35
-- STEP: 3 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 0

-- # A function that is not deterministic is also evaluated for each row.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL NOT DETERMINISTIC RETURN x;
SELECT id FROM t WHERE x > (SELECT COUNT(*) FROM u WHERE u.t_id = f(t.x));
SELECT step, optimizations, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE FUNCTION 1
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4
-- ID: 5
-- STEP: 1 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 7
-- STEP: 2 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 35
-- STEP: 3 OPTIMIZATIONS: NULL ACTUAL_ROWS_READ: 0

-- # An outer reference in a subquery of the subquery is also part of the key.
/* extensions V017-01 */
SELECT id, (SELECT MAX(t_id) FROM u WHERE EXISTS (SELECT 1 FROM t AS t3 WHERE t3.x = t.x AND t3.id = u.id)) AS c FROM t;
SELECT step, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-05';
SELECT id, (SELECT MAX(t_id) FROM u WHERE EXISTS (SELECT 1 FROM t AS t3 WHERE t3.x = t.x AND t3.id = u.id)) AS c FROM t;
SELECT step, actual_rows_read FROM vsql.last_explain;
-- ID: 1 C: 30
-- ID: 2 C: 1
-- ID: 3 C: 3
-- ID: 4 C: 30
-- ID: 5 C: 30
-- ID: 6 C: NULL
-- ID: 7 C: NULL
-- STEP: 1 ACTUAL_ROWS_READ: 7
-- STEP: 2 ACTUAL_ROWS_READ: 40
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 C: 30
-- ID: 2 C: 1
-- ID: 3 C: 3
-- ID: 4 C: 30
-- ID: 5 C: 30
-- ID: 6 C: NULL
-- ID: 7 C: NULL
-- STEP: 1 ACTUAL_ROWS_READ: 7
-- STEP: 2 ACTUAL_ROWS_READ: 70

-- # An aggregate function of the outer query is a value of its group, so the
-- # subquery is evaluated for each group.
SELECT g, (SELECT COUNT(*) FROM u WHERE u.t_id < MAX(t.x)) AS c FROM t GROUP BY g;
SELECT step, actual_rows_read FROM vsql.last_explain;
-- warning 01003: null value eliminated in set function
-- G: 1 C: 4
-- G: 2 C: 4
-- STEP: 1 ACTUAL_ROWS_READ: 7
-- STEP: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 ACTUAL_ROWS_READ: 10

-- # Each statement evaluates the subquery again.
INSERT INTO u (id, t_id) VALUES (6, 20);
SELECT id FROM t WHERE x > (SELECT COUNT(*) FROM u WHERE u.t_id = t.x) * 15;
INSERT INTO u (id, t_id) VALUES (7, 20);
SELECT id FROM t WHERE x > (SELECT COUNT(*) FROM u WHERE u.t_id = t.x) * 15;
-- msg: INSERT 1
-- ID: 2
-- ID: 3
-- msg: INSERT 1
-- ID: 3

-- # An UPDATE evaluates the subquery for the rows before the change.
UPDATE t SET x = (SELECT SUM(x) FROM t AS t2 WHERE t2.g = t.g) + id;
SELECT id, x FROM t;
-- warning 01003: null value eliminated in set function
-- warning 01003: null value eliminated in set function
-- msg: UPDATE 7
-- ID: 1 X: 41
-- ID: 2 X: 42
-- ID: 3 X: 43
-- ID: 4 X: 44
-- ID: 5 X: 45
-- ID: 6 X: 46
-- ID: 7 X: 47
