-- # Q202: Index (see docs/query-optimizations.rst). Each test runs a query with
-- # the optimization, and again after SET OPTIMIZATIONS DISABLE, to show what
-- # it changes in the plan that runs. The results are the same, unless the
-- # rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q202-01 reads only the rows of the index with X = 20. Without it, each row
-- # of T is read.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x);
SELECT id FROM t WHERE x = 20;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q202-01';
SELECT id FROM t WHERE x = 20;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 20 OPTIMIZATIONS: Q202-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # Q202-01 reads only the rows of a range of the index.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x);
SELECT id FROM t WHERE x > 15;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q202-01';
SELECT id FROM t WHERE x > 15;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read T by index T_X where X > 15 OPTIMIZATIONS: Q202-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 4
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 15 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 15 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # An index of two columns: the first is compared with =, and the next has a
-- # range.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x_y ON t (x, y);
SELECT id FROM t WHERE x = 20 AND y >= 'b';
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q202-01';
SELECT id FROM t WHERE x = 20 AND y >= 'b';
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X_Y where X = 20 AND Y >= 'b' OPTIMIZATIONS: Q202-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y >= 'b' OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 AND Y >= 'b' OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # A range of only the second column of the index isn't used.
/* extensions V002-01 */
CREATE INDEX t_x_y ON t (x, y);
SELECT id FROM t WHERE y = 'b';
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'b' OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # The PRIMARY KEY is used when it has the same columns compared with = as the
-- # index.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT id FROM t WHERE id = 2 AND x = 20;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # The index with more columns compared with = is used.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x_y ON t (x, y);
SELECT id FROM t WHERE id > 1 AND x = 20 AND y = 'b';
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q202-01';
SELECT id FROM t WHERE id > 1 AND x = 20 AND y = 'b';
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X_Y where X = 20 AND Y = 'b' OPTIMIZATIONS: Q202-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1 AND Y = 'b' OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 1 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1 AND X = 20 AND Y = 'b' OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # A NULL is never in a range.
/* extensions V002-01 V017-01 */
INSERT INTO t (id, x, y) VALUES (4, NULL, 'd');
CREATE INDEX t_x ON t (x);
SELECT id FROM t WHERE x < 25;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q202-01';
SELECT id FROM t WHERE x < 25;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: INSERT 1
-- msg: CREATE INDEX 1
-- ID: 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X < 25 OPTIMIZATIONS: Q202-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 4
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X < 25 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 4
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X < 25 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # An OR of = on the same column reads a range of the index for each value.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT id FROM t WHERE x = 10 OR x = 30;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 10 OR X = 30 OPTIMIZATIONS: Q202-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 4
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 OR X = 30 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # A > or < bound of an index doesn't read the entries that are equal to the
-- # bound.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x);
SELECT id FROM t WHERE x > 10 AND x < 30;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q202-01';
SELECT id FROM t WHERE x > 10 AND x < 30;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X > 10 AND X < 30 OPTIMIZATIONS: Q202-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 10 AND X < 30 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 10 AND X < 30 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # A > or < bound of a DESC index.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x DESC);
SELECT id FROM t WHERE x > 10 AND x < 30;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q202-01';
SELECT id FROM t WHERE x > 10 AND x < 30;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X > 10 AND X < 30 OPTIMIZATIONS: Q202-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 10 AND X < 30 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 10 AND X < 30 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
