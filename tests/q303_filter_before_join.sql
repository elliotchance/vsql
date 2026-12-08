-- # Q303: Filter before a join (see docs/query-optimizations.rst). Each test
-- # runs a query with the optimization, and again after SET OPTIMIZATIONS
-- # DISABLE, to show what it changes in the plan that runs. The results are the
-- # same, unless the rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q303-01 removes the rows of T where Y isn't 'a' before the join. Without
-- # it, the condition is applied to the joined rows.
/* extensions V017-01 */
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.y = 'a';
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q303-01';
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.y = 'a';
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where T.Y = 'a' OPTIMIZATIONS: Q303-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 4 DESCRIPTION: Build a hash table of step 3 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 5 DESCRIPTION: INNER join step 2 to the hash table of step 4: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where T.Y = 'a' OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 7 DESCRIPTION: Calculate ID, ID from step 6 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.Y = 'a' OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # A condition of the right side is applied before the join. U is the only
-- # side with a key for the WHERE clause, so vsql reads U first, and finds the
-- # rows of T by its PRIMARY KEY (see Q305-01).
/* extensions V017-01 */
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE u.id > 1;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q303-01';
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE u.id > 1;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2
-- STEP: 2 DESCRIPTION: Read U by its primary key where U.ID > 1 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where U.ID > 1 OPTIMIZATIONS: Q303-01 ACTUAL_ROWS: 2
-- STEP: 4 DESCRIPTION: INNER join each row of step 3 to the rows of T found by its primary key where U.T_ID = T.ID OPTIMIZATIONS: Q302-01, Q305-01 ACTUAL_ROWS: 2
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where U.ID > 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2
-- STEP: 2 DESCRIPTION: Read U by its primary key where U.ID > 1 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2
-- STEP: 3 DESCRIPTION: INNER join each row of step 2 to the rows of T found by its primary key where U.T_ID = T.ID OPTIMIZATIONS: Q302-01, Q305-01 ACTUAL_ROWS: 2
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where U.ID > 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2

-- # Each table has its own condition before the join. Without Q305-01, vsql
-- # reads T first, and joins it to a hash table of U.
/* extensions V017-01 */
SET OPTIMIZATIONS DISABLE 'Q305-01';
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.y = 'a' AND u.id > 1;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q303-01';
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.y = 'a' AND u.id > 1;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where T.Y = 'a' OPTIMIZATIONS: Q303-01 ACTUAL_ROWS: 1
-- STEP: 3 DESCRIPTION: Read U by its primary key where U.ID > 1 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where U.ID > 1 OPTIMIZATIONS: Q303-01 ACTUAL_ROWS: 2
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1
-- STEP: 6 DESCRIPTION: INNER join step 2 to the hash table of step 5: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1
-- STEP: 7 DESCRIPTION: Keep the rows of step 6 where T.Y = 'a' AND U.ID > 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 8 DESCRIPTION: Calculate ID, ID from step 7 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read U by its primary key where U.ID > 1 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.Y = 'a' AND U.ID > 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1

-- # A condition of the left side of a LEFT JOIN is applied before the join.
/* extensions V017-01 */
SELECT t.id, u.id FROM t LEFT JOIN u ON u.t_id = t.id WHERE t.y <> 'b';
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q303-01';
SELECT t.id, u.id FROM t LEFT JOIN u ON u.t_id = t.id WHERE t.y <> 'b';
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where T.Y <> 'b' OPTIMIZATIONS: Q303-01 ACTUAL_ROWS: 2
-- STEP: 3 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 4 DESCRIPTION: Build a hash table of step 3 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2
-- STEP: 5 DESCRIPTION: LEFT join step 2 to the hash table of step 4: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where T.Y <> 'b' OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 7 DESCRIPTION: Calculate ID, ID from step 6 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 4
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.Y <> 'b' OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3

-- # The right side of a LEFT JOIN can be NULL-extended, so its condition is
-- # applied after the join.
SELECT t.id, u.id FROM t LEFT JOIN u ON u.t_id = t.id WHERE u.id IS NULL;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 2 ID: NULL
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 4
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where U.ID IS NULL OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1

-- # A condition that uses both tables is applied after the join.
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.id < u.id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.ID < U.ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 1
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1

-- # A condition with a subquery is applied after the join.
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.x > (SELECT MIN(t_id) FROM u);
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.X > (SELECT MIN(T_ID) FROM U) OPTIMIZATIONS: Q103-01 ACTUAL_ROWS: 3
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3

-- # A condition with a parameter is applied after the join.
/* params 5 */
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.x > ?;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- #params SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.x > 5.0e0
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.X > 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3

-- # A condition that the range covers isn't applied again.
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id WHERE t.id = 1;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- STEP: 1 DESCRIPTION: Read T by its primary key where T.ID = 1 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 2
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.ID = 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2
