-- # Q305: Join order (see docs/query-optimizations.rst). Each test runs a query
-- # with the optimization, and again after SET OPTIMIZATIONS DISABLE, to show
-- # what it changes in the plan that runs. The results are the same, unless the
-- # rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q305-01 reads the rows of U where ID > 1 first, and finds the row of T for
-- # each of them by its PRIMARY KEY. Without it, vsql reads all of T first.
/* extensions V017-01 */
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE u.id > 1;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q305-01';
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE u.id > 1;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2
-- STEP: 3 OPERATOR: INDEX_NL_JOIN OPTIMIZATIONS: Q302-01, Q305-01 ACTUAL_ROWS: 2
-- STEP: 4 OPERATOR: FILTER OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
-- STEP: 5 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2
-- STEP: 3 OPERATOR: HASH_BUILD OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2
-- STEP: 4 OPERATOR: HASH_JOIN OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2
-- STEP: 5 OPERATOR: FILTER OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
-- STEP: 6 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 2

-- # The rows are in the order of the side that vsql reads first, so a query
-- # needs ORDER BY for an order.
/* extensions V017-01 */
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE u.id > 1 ORDER BY t.id DESC;
SET OPTIMIZATIONS DISABLE 'Q305-01';
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE u.id > 1 ORDER BY t.id DESC;
-- ID: 3 ID: 3
-- ID: 1 ID: 2
-- msg: SET OPTIMIZATIONS 1
-- ID: 3 ID: 3
-- ID: 1 ID: 2

-- # The two sides have a key for the WHERE clause, so vsql reads the left side
-- # first.
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE u.id > 1 AND t.id < 3;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 2
-- STEP: 1 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2
-- STEP: 2 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2
-- STEP: 3 OPERATOR: HASH_BUILD OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2
-- STEP: 4 OPERATOR: HASH_JOIN OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1
-- STEP: 5 OPERATOR: FILTER OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 6 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 1

-- # The left side has no key for the join condition (T.X), so vsql reads the
-- # left side first.
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.x WHERE u.id > 1;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 OPERATOR: PK_RANGE OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2
-- STEP: 3 OPERATOR: HASH_BUILD OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2
-- STEP: 4 OPERATOR: HASH_JOIN OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 0
-- STEP: 5 OPERATOR: FILTER OPTIMIZATIONS: NULL ACTUAL_ROWS: 0
-- STEP: 6 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 0

-- # The left side of a LEFT JOIN is always read first.
SELECT t.id, u.id FROM t LEFT JOIN u ON u.t_id = t.id WHERE u.id > 1;
SELECT step, operator, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 OPERATOR: SCAN OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 OPERATOR: SCAN OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 OPERATOR: HASH_BUILD OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 4 OPERATOR: HASH_JOIN OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 4
-- STEP: 5 OPERATOR: FILTER OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
-- STEP: 6 OPERATOR: PROJECT OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
