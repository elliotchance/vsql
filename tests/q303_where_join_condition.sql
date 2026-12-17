-- # Q303-02: A WHERE equality of a column of each side is also a condition of
-- # a join (see docs/query-optimizations.rst). Each test runs a query with the
-- # optimization, and again after SET OPTIMIZATIONS DISABLE, to show what it
-- # changes in the plan that runs. The results are the same.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # The equality U.T_ID = T.ID is a condition of the join, so the join uses a
-- # hash table for it instead of making every pair of rows.
/* extensions V017-01 */
SELECT t.id, u.id FROM t, u WHERE u.t_id = t.id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q303-02';
SELECT t.id, u.id FROM t, u WHERE u.t_id = t.id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01, Q303-02 ACTUAL_ROWS: 3
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where U.T_ID = T.ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on TRUE OPTIMIZATIONS: NULL ACTUAL_ROWS: 9
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where U.T_ID = T.ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3

-- # The equality T.ID = U.T_ID is a condition of the join, and T is read by its
-- # PRIMARY KEY for each row of U.
/* extensions V017-01 */
SELECT t.id, u.id FROM u, t WHERE t.id = u.t_id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q303-02';
SELECT t.id, u.id FROM u, t WHERE t.id = u.t_id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q302-01, Q303-02 ACTUAL_ROWS: 3
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where T.ID = U.T_ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on TRUE OPTIMIZATIONS: NULL ACTUAL_ROWS: 9
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where T.ID = U.T_ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3

-- # A comma join without a WHERE clause has no condition to add.
SELECT COUNT(*) AS c FROM t, u;
SELECT step, operator, actual_rows AS r FROM vsql.last_explain;
-- C: 9
-- STEP: 1 OPERATOR: SCAN R: 3
-- STEP: 2 OPERATOR: SCAN R: 3
-- STEP: 3 OPERATOR: NL_JOIN R: 9
-- STEP: 4 OPERATOR: AGGREGATE R: 1
-- STEP: 5 OPERATOR: PROJECT R: 1

-- # A condition of an outer join stays in the WHERE clause: the right side of a
-- # LEFT JOIN can be NULL-extended, and then the WHERE removes the row.
SELECT t.id, u.id FROM t LEFT JOIN u ON TRUE WHERE u.t_id = t.id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: LEFT join step 1 to step 2 on TRUE OPTIMIZATIONS: NULL ACTUAL_ROWS: 9
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where U.T_ID = T.ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
