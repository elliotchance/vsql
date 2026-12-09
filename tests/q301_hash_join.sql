-- # Q301: Hash join (see docs/query-optimizations.rst). Each test runs a query
-- # with the optimization, and again after SET OPTIMIZATIONS DISABLE, to show
-- # what it changes in the plan that runs. The results are the same, unless the
-- # rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q301-01 compares each row of T with only the rows of U that have the same
-- # hash value. Without it, each pair of rows is compared.
/* extensions V017-01 */
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id;
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q301-01';
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id;
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 3 ACTUAL_HASH_PROBES: 0
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 6 ACTUAL_HASH_PROBES: 3
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 6 ACTUAL_HASH_PROBES: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on U.T_ID = T.ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 9 ACTUAL_HASH_PROBES: 0
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 6 ACTUAL_HASH_PROBES: 0

-- # The rest of the join condition is still applied to each pair.
/* extensions V017-01 */
CREATE TABLE w (n INT, v INT);
INSERT INTO w (n, v) VALUES (1, 10), (2, 10), (3, 30), (4, 40);
SELECT t.id, w.n FROM t JOIN w ON w.v = t.x AND w.n > 1;
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q301-01';
SELECT t.id, w.n FROM t JOIN w ON w.v = t.x AND w.n > 1;
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- ID: 1 N: 2
-- ID: 3 N: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of W OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by W.V OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 7 ACTUAL_HASH_PROBES: 4
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: W.V = T.X AND W.N > 1 OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 3 ACTUAL_HASH_PROBES: 0
-- STEP: 5 DESCRIPTION: Calculate ID, N from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 4 ACTUAL_HASH_PROBES: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 N: 2
-- ID: 3 N: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of W OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on W.V = T.X AND W.N > 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 12 ACTUAL_HASH_PROBES: 0
-- STEP: 4 DESCRIPTION: Calculate ID, N from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 4 ACTUAL_HASH_PROBES: 0

-- # Each pair of columns compared with = is in the hash value.
/* extensions V017-01 */
CREATE TABLE w (n INT, v INT);
INSERT INTO w (n, v) VALUES (1, 10), (2, 10), (3, 30), (4, 40);
SELECT t.id, w.n FROM t JOIN w ON w.v = t.x AND w.n = t.id;
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q301-01';
SELECT t.id, w.n FROM t JOIN w ON w.v = t.x AND w.n = t.id;
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- ID: 1 N: 1
-- ID: 3 N: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of W OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by W.V, W.N OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 14 ACTUAL_HASH_PROBES: 4
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: W.V = T.X AND W.N = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 2 ACTUAL_HASH_PROBES: 0
-- STEP: 5 DESCRIPTION: Calculate ID, N from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 4 ACTUAL_HASH_PROBES: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 N: 1
-- ID: 3 N: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of W OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on W.V = T.X AND W.N = T.ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 12 ACTUAL_HASH_PROBES: 0
-- STEP: 4 DESCRIPTION: Calculate ID, N from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_EVALUATIONS: 4 ACTUAL_HASH_PROBES: 0

-- # A LEFT JOIN uses a hash table.
/* extensions V017-01 */
CREATE TABLE w (n INT, v INT);
INSERT INTO w (n, v) VALUES (1, 10), (2, 10), (3, 30), (4, 40);
SELECT t.id, w.n FROM t LEFT JOIN w ON w.v = t.x;
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q301-01';
SELECT t.id, w.n FROM t LEFT JOIN w ON w.v = t.x;
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- ID: 1 N: 1
-- ID: 1 N: 2
-- ID: 2 N: NULL
-- ID: 3 N: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of W OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by W.V OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 7 ACTUAL_HASH_PROBES: 4
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: W.V = T.X OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 3 ACTUAL_HASH_PROBES: 0
-- STEP: 5 DESCRIPTION: Calculate ID, N from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 8 ACTUAL_HASH_PROBES: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 N: 1
-- ID: 1 N: 2
-- ID: 2 N: NULL
-- ID: 3 N: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of W OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: LEFT join step 1 to step 2 on W.V = T.X OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 12 ACTUAL_HASH_PROBES: 0
-- STEP: 4 DESCRIPTION: Calculate ID, N from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 8 ACTUAL_HASH_PROBES: 0

-- # A join without a comparison with = compares each pair.
CREATE TABLE w (n INT, v INT);
INSERT INTO w (n, v) VALUES (1, 10), (2, 10), (3, 30), (4, 40);
SELECT t.id, w.n FROM t JOIN w ON w.v > t.x;
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- ID: 1 N: 3
-- ID: 1 N: 4
-- ID: 2 N: 3
-- ID: 2 N: 4
-- ID: 3 N: 4
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of W OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on W.V > T.X OPTIMIZATIONS: NULL ACTUAL_ROWS: 5 ACTUAL_EVALUATIONS: 12 ACTUAL_HASH_PROBES: 0
-- STEP: 4 DESCRIPTION: Calculate ID, N from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 5 ACTUAL_EVALUATIONS: 10 ACTUAL_HASH_PROBES: 0

-- # A NOT isn't used for the hash value.
CREATE TABLE w (n INT, v INT);
INSERT INTO w (n, v) VALUES (1, 10), (2, 10), (3, 30), (4, 40);
SELECT t.id, w.n FROM t JOIN w ON NOT (w.v <> t.x);
SELECT step, description, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- ID: 1 N: 1
-- ID: 1 N: 2
-- ID: 3 N: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 2 DESCRIPTION: Read all of W OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_EVALUATIONS: 0 ACTUAL_HASH_PROBES: 0
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on NOT (W.V <> T.X) OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 12 ACTUAL_HASH_PROBES: 0
-- STEP: 4 DESCRIPTION: Calculate ID, N from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_EVALUATIONS: 6 ACTUAL_HASH_PROBES: 0
