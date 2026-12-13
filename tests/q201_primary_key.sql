-- # Q201: Primary key (see docs/query-optimizations.rst). Each test runs a
-- # query with the optimization, and again after SET OPTIMIZATIONS DISABLE, to
-- # show what it changes in the plan that runs. The results are the same,
-- # unless the rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q201-01 reads only the row with ID 2. Without it, each row of T is read.
/* extensions V017-01 */
SELECT x FROM t WHERE id = 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT x FROM t WHERE id = 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # Q201-01 reads only the rows of a range.
/* extensions V017-01 */
SELECT x FROM t WHERE id >= 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT x FROM t WHERE id >= 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID >= 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # The value can be on the left of the comparison.
/* extensions V017-01 */
SELECT x FROM t WHERE 2 = id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT x FROM t WHERE 2 = id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where 2 = ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # Q201-01 reads only the rows of a BETWEEN.
/* extensions V017-01 */
SELECT x FROM t WHERE id BETWEEN 2 AND 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT x FROM t WHERE id BETWEEN 2 AND 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 AND ID <= 3 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID BETWEEN 2 AND 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # Two comparisons joined by AND make one range.
/* extensions V017-01 */
SELECT x FROM t WHERE id > 1 AND id <= 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT x FROM t WHERE id > 1 AND id <= 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 1 AND ID <= 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1 AND ID <= 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # The tightest bound on the same side is used.
/* extensions V017-01 */
SELECT x FROM t WHERE id >= 1 AND id >= 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT x FROM t WHERE id >= 1 AND id >= 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 1 AND ID >= 3 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 30
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID >= 1 AND ID >= 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # The value can be a constant expression.
/* extensions V017-01 */
SELECT x FROM t WHERE id = 1 + 1;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT x FROM t WHERE id = 1 + 1;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 2 OPTIMIZATIONS: Q101-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # The value can be a parameter.
/* extensions V017-01 */
/* params 2 */
SELECT x FROM t WHERE id = ?;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
/* params 2 */
SELECT x FROM t WHERE id = ?;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- #params SELECT x FROM t WHERE id = 2.0e0
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- #params SELECT x FROM t WHERE id = 2.0e0
-- X: 20
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # An OR of = on the key reads a range for each value.
SELECT x FROM t WHERE id = 1 OR id = 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 10
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 1 OR ID = 3 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 1 OR ID = 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # NOT BETWEEN isn't one range.
SELECT x FROM t WHERE id NOT BETWEEN 2 AND 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 10
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID NOT BETWEEN 2 AND 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # BETWEEN SYMMETRIC can have its bounds either way around, so it doesn't make
-- # a range.
SELECT x FROM t WHERE id BETWEEN SYMMETRIC 3 AND 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID BETWEEN SYMMETRIC 3 AND 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # A value that the column can't hold exactly isn't used for the range, so
-- # each row is read.
SELECT x FROM t WHERE id = 1.5;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = 1.5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0

-- # A value that fails isn't used for the range.
SELECT x FROM t WHERE id > 5 AND id = 1 / 0;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 5 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 5 AND ID = 1 / 0 OPTIMIZATIONS: Q101-01 ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0

-- # With a PRIMARY KEY of two columns, the first is compared with = and the
-- # next has a range.
/* extensions V017-01 */
CREATE TABLE c (a INT, b INT, v INT, PRIMARY KEY (a, b));
INSERT INTO c (a, b, v) VALUES (1, 1, 11), (1, 2, 12), (1, 3, 13), (2, 1, 21);
SELECT v FROM c WHERE a = 1 AND b >= 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT v FROM c WHERE a = 1 AND b >= 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- V: 12
-- V: 13
-- STEP: 1 DESCRIPTION: Read C by its primary key where A = 1 AND B >= 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Calculate V from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- V: 12
-- V: 13
-- STEP: 1 DESCRIPTION: Read all of C OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where A = 1 AND B >= 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate V from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # A range of only the second column of the key isn't used.
CREATE TABLE c (a INT, b INT, v INT, PRIMARY KEY (a, b));
INSERT INTO c (a, b, v) VALUES (1, 1, 11), (1, 2, 12), (2, 2, 22);
SELECT v FROM c WHERE b = 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- V: 12
-- V: 22
-- STEP: 1 DESCRIPTION: Read all of C OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate V from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # The WHERE clause makes a range of the left side of a LEFT JOIN.
/* extensions V017-01 */
SELECT t.id, u.id FROM t LEFT JOIN u ON u.t_id = t.id WHERE t.id = 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT t.id, u.id FROM t LEFT JOIN u ON u.t_id = t.id WHERE t.id = 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read T by its primary key where T.ID = 3 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.ID = 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where T.ID = 3 OPTIMIZATIONS: Q303-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 4 DESCRIPTION: Build a hash table of step 3 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 5 DESCRIPTION: LEFT join step 2 to the hash table of step 4: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where T.ID = 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 7 DESCRIPTION: Calculate ID, ID from step 6 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # The right side of a LEFT JOIN can be NULL-extended, so the WHERE clause
-- # doesn't make a range of it.
SELECT t.id, u.id FROM t LEFT JOIN u ON u.t_id = t.id WHERE u.id = 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01 ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where U.ID = 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # A > or < bound doesn't read the row that is equal to the bound.
/* extensions V017-01 */
SELECT x FROM t WHERE id > 1 AND id < 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT x FROM t WHERE id > 1 AND id < 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 20
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 1 AND ID < 3 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1 AND ID < 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 20
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1 AND ID < 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # A > or < bound of the second column of the key.
/* extensions V017-01 */
CREATE TABLE c (a INT, b INT, v INT, PRIMARY KEY (a, b));
INSERT INTO c (a, b, v) VALUES (1, 1, 11), (1, 2, 12), (1, 3, 13), (2, 2, 22);
SELECT v FROM c WHERE a = 1 AND b > 1 AND b < 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT v FROM c WHERE a = 1 AND b > 1 AND b < 3;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- V: 12
-- STEP: 1 DESCRIPTION: Read C by its primary key where A = 1 AND B > 1 AND B < 3 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B > 1 AND B < 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate V from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- V: 12
-- STEP: 1 DESCRIPTION: Read all of C OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where A = 1 AND B > 1 AND B < 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate V from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # A > and a >= with the same value: the > is tighter.
/* extensions V017-01 */
SELECT x FROM t WHERE id >= 2 AND id > 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q201-01';
SELECT x FROM t WHERE id >= 2 AND id > 2;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 AND ID > 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 30
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID >= 2 AND ID > 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
