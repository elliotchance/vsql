-- # Q103-04: An IN subquery without an outer reference reads a range of a key
-- # for each of its values. Each test runs a query with the optimization, and
-- # again after SET OPTIMIZATIONS DISABLE. The results are the same.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c'), (4, NULL, 'd'), (5, 50, NULL);
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3), (4, NULL), (5, 7);

-- # The PRIMARY KEY is read for each value of the subquery. A value that is in
-- # the subquery two times is read one time, and NULL is not read. The work of
-- # the subquery is in the step that reads the key.
/* extensions V017-01 */
SELECT id, x FROM t WHERE id IN (SELECT t_id FROM u);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-04';
SELECT id, x FROM t WHERE id IN (SELECT t_id FROM u);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 1 X: 10
-- ID: 3 X: 30
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-04, Q201-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 7
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-01, Q103-03 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID, X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 X: 10
-- ID: 3 X: 30
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 5
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-01, Q103-03 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 5
-- STEP: 3 DESCRIPTION: Calculate ID, X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # An index is read for each value. A NULL in the column is never read.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x);
SELECT id, x FROM t WHERE x IN (SELECT t_id * 10 FROM u);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-04';
SELECT id, x FROM t WHERE x IN (SELECT t_id * 10 FROM u);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 1 X: 10
-- ID: 3 X: 30
-- STEP: 1 DESCRIPTION: Read T by index T_X where X IN (SELECT T_ID * 10 FROM U) OPTIMIZATIONS: Q103-04, Q202-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 9
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IN (SELECT T_ID * 10 FROM U) OPTIMIZATIONS: Q103-01, Q103-03 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID, X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 X: 10
-- ID: 3 X: 30
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 5
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IN (SELECT T_ID * 10 FROM U) OPTIMIZATIONS: Q103-01, Q103-03 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 5
-- STEP: 3 DESCRIPTION: Calculate ID, X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # The other conditions are still checked.
SELECT id FROM t WHERE id IN (SELECT t_id FROM u) AND x > 10;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 3
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: Q103-04, Q201-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U) AND X > 10 OPTIMIZATIONS: Q103-01, Q103-03
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # A subquery without rows reads no rows of T.
SELECT id FROM t WHERE id IN (SELECT t_id FROM u WHERE id > 100);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID IN (SELECT T_ID FROM U WHERE ID > 100) OPTIMIZATIONS: Q103-04, Q201-01 ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U WHERE ID > 100) OPTIMIZATIONS: Q103-01, Q103-03 ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0

-- # A subquery of only NULL reads no rows of T.
SELECT id FROM t WHERE id IN (SELECT t_id FROM u WHERE t_id IS NULL);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID IN (SELECT T_ID FROM U WHERE T_ID IS NULL) OPTIMIZATIONS: Q103-04, Q201-01 ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 5
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U WHERE T_ID IS NULL) OPTIMIZATIONS: Q103-01, Q103-03 ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0

-- # The result of IN with NULL is UNKNOWN when no value is equal. The WHERE
-- # clause keeps only TRUE, so the rows are the same. IS UNKNOWN does not use a
-- # range.
SELECT id FROM t WHERE (id IN (SELECT t_id FROM u)) IS UNKNOWN;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- ID: 4
-- ID: 5
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where (ID IN (SELECT T_ID FROM U)) IS UNKNOWN OPTIMIZATIONS: Q103-01, Q103-03
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # NOT IN does not use a range.
SELECT id FROM t WHERE id NOT IN (SELECT t_id FROM u WHERE t_id IS NOT NULL);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- ID: 4
-- ID: 5
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID NOT IN (SELECT T_ID FROM U WHERE T_ID IS NOT NULL) OPTIMIZATIONS: Q103-01, Q103-03
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # A subquery with an outer reference does not use a range.
SELECT id FROM t WHERE id IN (SELECT t_id FROM u WHERE u.id = t.id);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U WHERE U.ID = T.ID) OPTIMIZATIONS: Q103-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Without Q103-01, the subquery is evaluated for each row, so it does not use
-- # a range.
/* extensions V017-01 */
SET OPTIMIZATIONS DISABLE 'Q103-01';
SELECT id FROM t WHERE id IN (SELECT t_id FROM u);
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID FROM U) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # A value that the key can't hold exactly reads all of the rows. The value is
-- # still compared with each row.
/* extensions V017-01 */
SELECT id FROM t WHERE id IN (SELECT t_id + 0.5 FROM u);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SELECT id FROM t WHERE id IN (SELECT CAST(t_id AS DOUBLE PRECISION) FROM u);
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-04';
SELECT id FROM t WHERE id IN (SELECT t_id + 0.5 FROM u);
SELECT id FROM t WHERE id IN (SELECT CAST(t_id AS DOUBLE PRECISION) FROM u);
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID IN (SELECT T_ID + 0.5 FROM U) OPTIMIZATIONS: Q103-04, Q201-01 ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 10
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT T_ID + 0.5 FROM U) OPTIMIZATIONS: Q103-01, Q103-03 ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID IN (SELECT CAST(T_ID AS DOUBLE PRECISION) FROM U) OPTIMIZATIONS: Q103-04, Q201-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 7
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT CAST(T_ID AS DOUBLE PRECISION) FROM U) OPTIMIZATIONS: Q103-01, Q103-03 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3

-- # A character string is compared with the spaces at its end removed.
/* extensions V017-01 */
CREATE TABLE s (name VARCHAR(10) PRIMARY KEY);
INSERT INTO s (name) VALUES ('a'), ('b'), ('c ');
SELECT name FROM s WHERE name IN (SELECT CAST('a  ' AS CHAR(3)) FROM u WHERE id = 1);
SELECT name FROM s WHERE name IN (SELECT 'b ' FROM u WHERE id = 1);
SELECT name || '|' AS name FROM s WHERE name IN (SELECT 'c' FROM u WHERE id = 1);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q103-04';
SELECT name FROM s WHERE name IN (SELECT CAST('a  ' AS CHAR(3)) FROM u WHERE id = 1);
SELECT name FROM s WHERE name IN (SELECT 'b ' FROM u WHERE id = 1);
SELECT name || '|' AS name FROM s WHERE name IN (SELECT 'c' FROM u WHERE id = 1);
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- NAME: a
-- NAME: b
-- NAME: c |
-- STEP: 1 DESCRIPTION: Read S by its primary key where NAME IN (SELECT 'c' FROM U WHERE ID = 1) OPTIMIZATIONS: Q103-04, Q201-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NAME IN (SELECT 'c' FROM U WHERE ID = 1) OPTIMIZATIONS: Q103-01, Q103-03
-- STEP: 3 DESCRIPTION: Calculate NAME from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- NAME: a
-- NAME: b
-- NAME: c |

-- # When the subquery fails, all of the rows are read, and the WHERE clause
-- # raises the error.
SELECT id FROM t WHERE id IN (SELECT 1 / (t_id - t_id) FROM u);
-- error 22012: division by zero

-- # The subquery is evaluated again by each statement.
SELECT id FROM t WHERE id IN (SELECT t_id FROM u);
INSERT INTO u (id, t_id) VALUES (6, 2);
SELECT id FROM t WHERE id IN (SELECT t_id FROM u);
-- ID: 1
-- ID: 3
-- msg: INSERT 1
-- ID: 1
-- ID: 2
-- ID: 3
