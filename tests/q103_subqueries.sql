-- # Q103: Subqueries (see docs/query-optimizations.rst). Each test runs a query
-- # with the optimization, and again after SET OPTIMIZATIONS DISABLE, to show
-- # what it changes in the plan that runs. The results are the same, unless the
-- # rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q103-01 evaluates the subquery one time. Without it, the subquery is
-- # evaluated for each row of T. The work of the subquery is in the step that
-- # evaluates it.
/* extensions V017-01 */
SELECT id FROM t WHERE x > (SELECT MIN(t_id) FROM u);
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_evaluations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-01';
SELECT id FROM t WHERE x > (SELECT MIN(t_id) FROM u);
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_evaluations FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT MIN(T_ID) FROM U) OPTIMIZATIONS: Q103-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_EVALUATIONS: 4
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 3
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_EVALUATIONS: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT MIN(T_ID) FROM U) OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 9 ACTUAL_EVALUATIONS: 6
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 3

-- # Q103-02 reads U one time, into a hash table. Without it, the subquery is
-- # evaluated for each row of T.
/* extensions V017-01 */
SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id = t.id);
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-02';
SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id = t.id);
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID) OPTIMIZATIONS: Q103-02 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 3 ACTUAL_EVALUATIONS: 3 ACTUAL_HASH_PROBES: 3
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 2 ACTUAL_HASH_PROBES: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID) OPTIMIZATIONS: Q103-05 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 9 ACTUAL_EVALUATIONS: 18 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0 ACTUAL_EVALUATIONS: 2 ACTUAL_HASH_PROBES: 0

-- # Q103-01 evaluates an uncorrelated IN subquery one time.
/* extensions V017-01 */
SELECT id FROM t WHERE x IN (SELECT t_id * 10 FROM u);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-01';
SELECT id FROM t WHERE x IN (SELECT t_id * 10 FROM u);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IN (SELECT T_ID * 10 FROM U) OPTIMIZATIONS: Q103-01, Q103-03
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IN (SELECT T_ID * 10 FROM U) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-01 evaluates an uncorrelated EXISTS one time.
/* extensions V017-01 */
SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE t_id = 3);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-01';
SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE t_id = 3);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE T_ID = 3) OPTIMIZATIONS: Q103-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE T_ID = 3) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # A subquery with an outer reference isn't evaluated one time (Q103-01). It is
-- # evaluated one time for each value of T.ID (Q103-05).
SELECT id FROM t WHERE x > (SELECT MIN(u.t_id) FROM u WHERE u.t_id = t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT MIN(U.T_ID) FROM U WHERE U.T_ID = T.ID) OPTIMIZATIONS: Q103-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Each statement evaluates the subquery again, so it sees the new rows of U.
-- # This is also true for a plan that vsql kept (Q501-01).
SELECT id FROM t WHERE x > (SELECT MAX(t_id) * 10 FROM u);
INSERT INTO u (id, t_id) VALUES (4, 0);
DELETE FROM u WHERE t_id = 3;
SELECT id FROM t WHERE x > (SELECT MAX(t_id) * 10 FROM u);
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: INSERT 1
-- msg: DELETE 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q501-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > (SELECT MAX(T_ID) * 10 FROM U) OPTIMIZATIONS: Q103-01, Q501-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: Q501-01

-- # Q103-02 is also used with other conditions on the subquery, and a select
-- # list of a literal.
/* extensions V017-01 */
SELECT id FROM t WHERE EXISTS (SELECT 1 FROM u WHERE u.id > 1 AND u.t_id = t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-02';
SELECT id FROM t WHERE EXISTS (SELECT 1 FROM u WHERE u.id > 1 AND u.t_id = t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT 1 FROM U WHERE U.ID > 1 AND U.T_ID = T.ID) OPTIMIZATIONS: Q103-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT 1 FROM U WHERE U.ID > 1 AND U.T_ID = T.ID) OPTIMIZATIONS: Q103-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-02 is used for each outer reference compared with =.
/* extensions V017-01 */
SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id = t.id AND u.id = t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-02';
SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id = t.id AND u.id = t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID AND U.ID = T.ID) OPTIMIZATIONS: Q103-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID AND U.ID = T.ID) OPTIMIZATIONS: Q103-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-02 is used for NOT EXISTS.
/* extensions V017-01 */
SELECT id FROM t WHERE NOT EXISTS (SELECT * FROM u WHERE u.t_id = t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-02';
SELECT id FROM t WHERE NOT EXISTS (SELECT * FROM u WHERE u.t_id = t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NOT EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID) OPTIMIZATIONS: Q103-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NOT EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID) OPTIMIZATIONS: Q103-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-02 isn't used for an outer reference that isn't compared with =.
SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id > t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE U.T_ID > T.ID) OPTIMIZATIONS: Q103-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-02 isn't used when the WHERE of the subquery has an OR.
SELECT id FROM t WHERE EXISTS (SELECT * FROM u WHERE u.t_id = t.id OR u.id = 0);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U WHERE U.T_ID = T.ID OR U.ID = 0) OPTIMIZATIONS: Q103-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-02 isn't used when the subquery has an aggregate function.
SELECT id FROM t WHERE EXISTS (SELECT MAX(id) FROM u WHERE u.t_id = t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT MAX(ID) FROM U WHERE U.T_ID = T.ID) OPTIMIZATIONS: Q103-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q103-03 compares X only with the rows of the subquery that have its hash
-- # value. Without it, X is compared with each row.
/* extensions V017-01 */
SELECT id FROM t WHERE x IN (SELECT t_id * 10 FROM u);
SELECT step, optimizations, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-03';
SELECT id FROM t WHERE x IN (SELECT t_id * 10 FROM u);
SELECT step, optimizations, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 OPTIMIZATIONS: Q103-01, Q103-03 ACTUAL_EVALUATIONS: 6 ACTUAL_HASH_PROBES: 3
-- STEP: 3 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 2 ACTUAL_HASH_PROBES: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3
-- STEP: 1 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 OPTIMIZATIONS: Q103-01 ACTUAL_EVALUATIONS: 6 ACTUAL_HASH_PROBES: 0
-- STEP: 3 OPTIMIZATIONS: NULL ACTUAL_EVALUATIONS: 2 ACTUAL_HASH_PROBES: 0

-- # Q103-03 gives the same results with NULL (UNKNOWN), NOT IN, no rows, the
-- # case and trailing spaces of strings, different number types, and rows.
/* extensions V017-01 */
SELECT id, x IN (SELECT CASE WHEN id = 2 THEN NULL ELSE t_id * 10 END FROM u) AS i, x NOT IN (SELECT CASE WHEN id = 2 THEN NULL ELSE t_id * 10 END FROM u) AS n FROM t;
SELECT id, CAST(NULL AS INT) IN (SELECT t_id FROM u) AS i, x IN (SELECT t_id FROM u WHERE id > 9) AS e FROM t WHERE id = 1;
SELECT id FROM t WHERE y IN (SELECT 'A' FROM u) OR y IN (SELECT CAST('b' AS CHAR(5)) FROM u);
SELECT id FROM t WHERE x IN (SELECT CAST(t_id * 10 AS DOUBLE PRECISION) FROM u);
SELECT id FROM t WHERE (id, x) IN (SELECT t_id, t_id * 10 FROM u);
SET OPTIMIZATIONS DISABLE 'Q103-03';
SELECT id, x IN (SELECT CASE WHEN id = 2 THEN NULL ELSE t_id * 10 END FROM u) AS i, x NOT IN (SELECT CASE WHEN id = 2 THEN NULL ELSE t_id * 10 END FROM u) AS n FROM t;
SELECT id, CAST(NULL AS INT) IN (SELECT t_id FROM u) AS i, x IN (SELECT t_id FROM u WHERE id > 9) AS e FROM t WHERE id = 1;
SELECT id FROM t WHERE y IN (SELECT 'A' FROM u) OR y IN (SELECT CAST('b' AS CHAR(5)) FROM u);
SELECT id FROM t WHERE x IN (SELECT CAST(t_id * 10 AS DOUBLE PRECISION) FROM u);
SELECT id FROM t WHERE (id, x) IN (SELECT t_id, t_id * 10 FROM u);
-- ID: 1 I: TRUE N: FALSE
-- ID: 2 I: UNKNOWN N: UNKNOWN
-- ID: 3 I: TRUE N: FALSE
-- ID: 1 I: UNKNOWN E: FALSE
-- ID: 2
-- ID: 1
-- ID: 3
-- ID: 1
-- ID: 3
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 I: TRUE N: FALSE
-- ID: 2 I: UNKNOWN N: UNKNOWN
-- ID: 3 I: TRUE N: FALSE
-- ID: 1 I: UNKNOWN E: FALSE
-- ID: 2
-- ID: 1
-- ID: 3
-- ID: 1
-- ID: 3
