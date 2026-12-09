-- # Q302: Index join (see docs/query-optimizations.rst). Each test runs a query
-- # with the optimization, and again after SET OPTIMIZATIONS DISABLE, to show
-- # what it changes in the plan that runs. The results are the same, unless the
-- # rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);
INSERT INTO u (id, t_id) VALUES (4, 20);

-- # Q302-01 finds the row of T for each row of U by the PRIMARY KEY. Without
-- # it, the join uses a hash table.
/* extensions V017-01 */
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q302-01';
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 3 Y: c
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 4
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q302-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: Calculate ID, Y from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 3 Y: c
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: T.ID = U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 5 DESCRIPTION: Calculate ID, Y from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1

-- # Q302-01 also needs Q201-01.
/* extensions V017-01 */
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id;
SELECT step, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id;
SELECT step, optimizations FROM vsql.last_explain;
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 3 Y: c
-- STEP: 1 OPTIMIZATIONS: NULL
-- STEP: 2 OPTIMIZATIONS: Q201-01
-- STEP: 3 OPTIMIZATIONS: Q302-01
-- STEP: 4 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 3 Y: c
-- STEP: 1 OPTIMIZATIONS: NULL
-- STEP: 2 OPTIMIZATIONS: NULL
-- STEP: 3 OPTIMIZATIONS: Q301-01
-- STEP: 4 OPTIMIZATIONS: Q301-01
-- STEP: 5 OPTIMIZATIONS: NULL

-- # Q302-02 finds the rows of T for each row of U by an index. Without it, the
-- # join uses a hash table.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x);
SELECT u.id, t.id FROM u JOIN t ON t.x = u.t_id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q302-02';
SELECT u.id, t.id FROM u JOIN t ON t.x = u.t_id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 4 ID: 2
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read T by index T_X where T.X = U.T_ID OPTIMIZATIONS: Q202-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 2 ACTUAL_LOOPS: 4
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by index T_X where T.X = U.T_ID OPTIMIZATIONS: Q302-02 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- msg: SET OPTIMIZATIONS 1
-- ID: 4 ID: 2
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by T.X OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: T.X = U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1

-- # Q302-02 also needs Q202-01.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x);
SELECT u.id, t.id FROM u JOIN t ON t.x = u.t_id;
SELECT step, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q202-01';
SELECT u.id, t.id FROM u JOIN t ON t.x = u.t_id;
SELECT step, optimizations FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 4 ID: 2
-- STEP: 1 OPTIMIZATIONS: NULL
-- STEP: 2 OPTIMIZATIONS: Q202-01
-- STEP: 3 OPTIMIZATIONS: Q302-02
-- STEP: 4 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 4 ID: 2
-- STEP: 1 OPTIMIZATIONS: NULL
-- STEP: 2 OPTIMIZATIONS: NULL
-- STEP: 3 OPTIMIZATIONS: Q301-01
-- STEP: 4 OPTIMIZATIONS: Q301-01
-- STEP: 5 OPTIMIZATIONS: NULL

-- # The rest of the join condition is still applied to each pair.
/* extensions V017-01 */
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id AND t.x > 10;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q302-01';
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id AND t.x > 10;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
-- ID: 3 Y: c
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 4
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by its primary key where T.ID = U.T_ID AND T.X > 10 OPTIMIZATIONS: Q302-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: Calculate ID, Y from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- msg: SET OPTIMIZATIONS 1
-- ID: 3 Y: c
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: T.ID = U.T_ID AND T.X > 10 OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 5 DESCRIPTION: Calculate ID, Y from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1

-- # A NULL in the outer row reads no rows.
/* extensions V017-01 */
INSERT INTO u (id, t_id) VALUES (5, NULL);
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q302-01';
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
-- msg: INSERT 1
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 3 Y: c
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 5 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 5
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of T found by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q302-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: Calculate ID, Y from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 3 Y: c
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 5 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: T.ID = U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 5 DESCRIPTION: Calculate ID, Y from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1

-- # A LEFT JOIN finds its rows by the PRIMARY KEY.
/* extensions V017-01 */
SELECT u.id, t.y FROM u LEFT JOIN t ON t.id = u.t_id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q302-01';
SELECT u.id, t.y FROM u LEFT JOIN t ON t.id = u.t_id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 3 Y: c
-- ID: 4 Y: NULL
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 4
-- STEP: 3 DESCRIPTION: LEFT join each row of step 1 to the rows of T found by its primary key where T.ID = U.T_ID OPTIMIZATIONS: Q302-01 ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: Calculate ID, Y from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 3 Y: c
-- ID: 4 Y: NULL
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: T.ID = U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 5 DESCRIPTION: Calculate ID, Y from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1

-- # A PRIMARY KEY of two columns is used for both columns.
/* extensions V017-01 */
CREATE TABLE c (a INT, b INT, v INT, PRIMARY KEY (a, b));
INSERT INTO c (a, b, v) VALUES (1, 1, 11), (1, 2, 12), (3, 3, 33), (3, 4, 34);
SELECT u.id, c.v FROM u JOIN c ON c.a = u.t_id AND c.b = u.id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q302-01';
SELECT u.id, c.v FROM u JOIN c ON c.a = u.t_id AND c.b = u.id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- ID: 1 V: 11
-- ID: 2 V: 12
-- ID: 3 V: 33
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read C by its primary key where C.A = U.T_ID AND C.B = U.ID OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 4
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of C found by its primary key where C.A = U.T_ID AND C.B = U.ID OPTIMIZATIONS: Q302-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: Calculate ID, V from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 V: 11
-- ID: 2 V: 12
-- ID: 3 V: 33
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read all of C OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by C.A, C.B OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: C.A = U.T_ID AND C.B = U.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 5 DESCRIPTION: Calculate ID, V from step 4 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1

-- # An OR in the join condition can't make a range.
SELECT u.id, t.y FROM u JOIN t ON t.id = u.t_id OR t.id = u.id;
SELECT step, description, optimizations, actual_rows, actual_rows_read, actual_loops FROM vsql.last_explain;
-- ID: 1 Y: a
-- ID: 2 Y: a
-- ID: 2 Y: b
-- ID: 3 Y: c
-- STEP: 1 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4 ACTUAL_LOOPS: 1
-- STEP: 2 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_LOOPS: 1
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on T.ID = U.T_ID OR T.ID = U.ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
-- STEP: 4 DESCRIPTION: Calculate ID, Y from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0 ACTUAL_LOOPS: 1
