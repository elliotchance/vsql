/* setup */
CREATE TABLE t (id INT PRIMARY KEY, name VARCHAR(10));
INSERT INTO t (id, name) VALUES (-2, 'minus two'), (1, 'one'), (2, 'two'), (3, 'three'), (5, 'five');

/* define s */
CREATE TABLE s (code VARCHAR(10) PRIMARY KEY, n INT);
INSERT INTO s (code, n) VALUES ('a', 1), ('ab', 2), ('b', 3), ('a b', 4);

/* define c */
CREATE TABLE c (a INT, b VARCHAR(5), x INT, PRIMARY KEY (a, b));
INSERT INTO c (a, b, x) VALUES (1, 'x', 1), (1, 'y', 2), (2, 'x', 3), (2, 'y', 4), (3, 'x', 5);

-- # A range of the PRIMARY KEY only reads those rows. The WHERE clause is still
-- # applied to them, except for what the range covers (see
-- # impl_planner_covered_filter.sql).
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id > 1 AND id <= 3;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 1 AND ID <= 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # The tightest bound is used.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id > 1 AND id > 2 AND id < 5 AND id < 4;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 1 AND ID > 2 AND ID < 5 AND ID < 4
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1 AND ID > 2 AND ID < 5 AND ID < 4
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # BETWEEN is a lower and upper bound. NOT BETWEEN isn't one range, and
-- # SYMMETRIC can have its bounds either way around, so they read the whole
-- # table.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id BETWEEN -5 AND 2;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= -5 AND ID <= 2
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id NOT BETWEEN 1 AND 2;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID NOT BETWEEN 1 AND 2
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id BETWEEN SYMMETRIC 2 AND 1;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID BETWEEN SYMMETRIC 2 AND 1
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # Other conditions are only applied by the WHERE clause. <> isn't a range,
-- # so only the other bound is used.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 2 AND name = 'two';
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NAME = 'two'
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id <> 2 AND id < 2;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID < 2
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID <> 2 AND ID < 2
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # The value can be any expression that doesn't depend on the row, including
-- # a subquery. A value that uses a column of the row (id = id) can't be.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = 1 + 1;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 1 + 1
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE id = id;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID = ID
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2

-- # A character string key. Trailing spaces are ignored when comparing, so
-- # 'a  ' finds 'a', and 'a b' is before 'ab' because a space is before 'b'.
-- # A value longer than the column isn't used, like 1.5 for INT.
/* include s */
/* extensions V001-01 */
EXPLAIN SELECT * FROM s WHERE code = 'a';
-- STEP: 1 DESCRIPTION: Read S by its primary key where CODE = 'a'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where CODE = 'a'
-- STEP: 3 DESCRIPTION: Calculate CODE, N from step 2

-- # A PRIMARY KEY with more than one column uses = on the first columns, then
-- # a range of the next one. Without a condition on the first column, the
-- # whole table is read, since the key is in the order of that column.
/* include c */
/* extensions V001-01 */
EXPLAIN SELECT * FROM c WHERE a = 2 AND b = 'y';
-- STEP: 1 DESCRIPTION: Read C by its primary key where A = 2 AND B = 'y'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 'y'
-- STEP: 3 DESCRIPTION: Calculate A, B, X from step 2

/* include c */
/* extensions V001-01 */
EXPLAIN SELECT * FROM c WHERE b = 'x';
-- STEP: 1 DESCRIPTION: Read all of C
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 'x'
-- STEP: 3 DESCRIPTION: Calculate A, B, X from step 2

-- # A correlation name with new column names.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t AS x (a, b) WHERE a >= 2;
-- STEP: 1 DESCRIPTION: Read T by its primary key where A >= 2
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as X
-- STEP: 3 DESCRIPTION: Calculate A, B from step 2

-- # DELETE and UPDATE find their rows the same way.
/* extensions V001-02 */
EXPLAIN DELETE FROM t WHERE id >= 3;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 3
