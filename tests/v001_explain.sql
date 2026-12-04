-- # EXPLAIN (V001-01) returns the plan of a query, one line per row, without
-- # running it. TABLE reads every row of the table and EXPR is the columns that
-- # are returned. Like any keyword, EXPLAIN can be in lower case.
/* extensions V001-01 */
CREATE TABLE t1 (x INT);
EXPLAIN SELECT * FROM t1;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate X from step 1

/* extensions V001-01 */
CREATE TABLE t1 (x INT);
explain SELECT * FROM t1;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate X from step 1

-- # Each clause is a line of the plan, after the rows are read. ROW and ROWS
-- # mean the same, so the plan always says ROWS.
/* extensions V001-01 */
CREATE TABLE t1 (x INT);
EXPLAIN SELECT * FROM t1 WHERE x > 100;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 100
-- STEP: 3 DESCRIPTION: Calculate X from step 2

/* extensions V001-01 */
CREATE TABLE t1 (x INT);
EXPLAIN SELECT * FROM t1 OFFSET 5 ROW;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep OFFSET 5 ROWS of step 1
-- STEP: 3 DESCRIPTION: Calculate X from step 2

/* extensions V001-01 */
CREATE TABLE t1 (x INT);
EXPLAIN SELECT * FROM t1 FETCH FIRST 2 ROW ONLY;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 1
-- STEP: 3 DESCRIPTION: Calculate X from step 2

/* extensions V001-01 */
CREATE TABLE t1 (x INT);
EXPLAIN SELECT * FROM t1 OFFSET 3 ROWS FETCH FIRST 2 ROWS ONLY;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep OFFSET 3 ROWS FETCH FIRST 2 ROWS ONLY of step 1
-- STEP: 3 DESCRIPTION: Calculate X from step 2

/* extensions V001-01 */
CREATE TABLE t1 (x INT);
EXPLAIN SELECT * FROM t1
WHERE x >= 123 AND x <= 456
OFFSET 3 ROWS FETCH FIRST 2 ROWS ONLY;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X >= 123 AND X <= 456
-- STEP: 3 DESCRIPTION: Keep OFFSET 3 ROWS FETCH FIRST 2 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate X from step 3

-- # A dynamic parameter is shown with its value in place. A number in params
-- # is a DOUBLE PRECISION, but it's cast to the INTEGER of x.
/* extensions V001-01 */
CREATE TABLE t1 (x INT);
/* params 2 */
EXPLAIN SELECT * FROM t1 WHERE x = ?;
-- msg: CREATE TABLE 1
-- #params EXPLAIN SELECT * FROM t1 WHERE x = 2.0e0
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 2
-- STEP: 3 DESCRIPTION: Calculate X from step 2

-- # Only a query, DELETE or UPDATE can be explained. Any other statement is a
-- # syntax error.
EXPLAIN CREATE TABLE t1 (x INT);
EXPLAIN DROP TABLE t1 RESTRICT;
EXPLAIN INSERT INTO t1 (x) VALUES (0);
-- error 42601: syntax error: Cannot EXPLAIN CREATE TABLE
-- error 42601: syntax error: Cannot EXPLAIN DROP TABLE
-- error 42601: syntax error: Cannot EXPLAIN INSERT

-- # The statement is a syntax error before its names are resolved, so it's the
-- # same when it's prepared (as dynamic parameters make it) and the table
-- # doesn't exist.
/* params */
EXPLAIN INSERT INTO t1 (x) VALUES (0);
-- error 42601: syntax error: Cannot EXPLAIN INSERT

-- # EXPLAIN DELETE (V001-02) and EXPLAIN UPDATE (V001-03) show how the rows
-- # are found. There's no EXPR because they don't return any columns.
/* extensions V001-02 */
CREATE TABLE t1 (x INT);
EXPLAIN DELETE FROM t1;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1

/* extensions V001-02 */
CREATE TABLE t1 (x INT);
EXPLAIN DELETE FROM t1 WHERE x = 35;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 35

/* extensions V001-03 */
CREATE TABLE t1 (x INT);
EXPLAIN UPDATE t1 SET x = 1;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1

/* extensions V001-03 */
CREATE TABLE t1 (x INT);
EXPLAIN UPDATE t1 SET x = 1 WHERE x = 35;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 35

-- # A column of the PRIMARY KEY is NOT NULL (11.7, Syntax Rules, 7). A WHERE
-- # that compares the key with = only reads that range of the key, and is still
-- # applied to each row. A WHERE on another column has to read every row.
/* extensions V001-01 */
CREATE TABLE t1 (x INT, PRIMARY KEY(x));
EXPLAIN SELECT * FROM t1;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate X from step 1

/* extensions V001-01 */
CREATE TABLE t1 (x INT, PRIMARY KEY(x));
EXPLAIN SELECT * FROM t1 WHERE x = 10;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read T1 by its primary key where X = 10
-- STEP: 2 DESCRIPTION: Calculate X from step 1

/* extensions V001-01 */
CREATE TABLE t1 (x INT, b INT, PRIMARY KEY(x));
EXPLAIN SELECT * FROM t1 WHERE b = 10;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 10
-- STEP: 3 DESCRIPTION: Calculate X, B from step 2

/* extensions V001-01 */
CREATE TABLE t1 (x INT, b INT, PRIMARY KEY(x));
EXPLAIN SELECT * FROM t1 WHERE x = 10 AND b = 20;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read T1 by its primary key where X = 10
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 20
-- STEP: 3 DESCRIPTION: Calculate X, B from step 2

-- # Transaction statements can't be explained either.
EXPLAIN START TRANSACTION;
EXPLAIN COMMIT;
EXPLAIN ROLLBACK;
-- error 42601: syntax error: Cannot EXPLAIN START TRANSACTION
-- error 42601: syntax error: Cannot EXPLAIN COMMIT
-- error 42601: syntax error: Cannot EXPLAIN ROLLBACK

-- # Expressions are shown as SQL, and VALUES shows the type of each column.
/* extensions V001-01 */
CREATE TABLE t1 (x INT);
EXPLAIN SELECT * FROM t1 WHERE x = 1 OR x = 2;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 1 OR X = 2
-- STEP: 3 DESCRIPTION: Calculate X from step 2

/* extensions V001-01 */
EXPLAIN VALUES TRUE AND FALSE OR TRUE;
-- STEP: 1 DESCRIPTION: VALUES (COL1 BOOLEAN) = ROW(TRUE AND FALSE OR TRUE)

/* extensions V001-01 */
EXPLAIN VALUES (1 + 2) * 3;
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER) = ROW((1 + 2) * 3)

/* extensions V001-01 */
EXPLAIN VALUES -CAST(1 AS INT);
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER) = ROW(-CAST(1 AS INTEGER))

/* extensions V001-01 */
EXPLAIN VALUES 'a' || 'b';
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER(2)) = ROW('a' || 'b')

/* extensions V001-01 */
EXPLAIN VALUES ROW(TRUE IS TRUE, TRUE IS NOT FALSE, NOT TRUE IS UNKNOWN);
-- STEP: 1 DESCRIPTION: VALUES (COL1 BOOLEAN, COL2 BOOLEAN, COL3 BOOLEAN) = ROW(TRUE IS TRUE, TRUE IS NOT FALSE, NOT TRUE IS UNKNOWN)

/* extensions V001-01 */
EXPLAIN VALUES ROW(1 IS NULL, 1 IS NOT NULL);
-- STEP: 1 DESCRIPTION: VALUES (COL1 BOOLEAN, COL2 BOOLEAN) = ROW(1 IS NULL, 1 IS NOT NULL)

/* extensions V001-01 */
EXPLAIN VALUES ROW('a' LIKE 'b', 'a' NOT LIKE 'b');
-- STEP: 1 DESCRIPTION: VALUES (COL1 BOOLEAN, COL2 BOOLEAN) = ROW('a' LIKE 'b', 'a' NOT LIKE 'b')

/* extensions V001-01 */
EXPLAIN VALUES ROW('a' SIMILAR TO 'b', 'a' NOT SIMILAR TO 'b');
-- STEP: 1 DESCRIPTION: VALUES (COL1 BOOLEAN, COL2 BOOLEAN) = ROW('a' SIMILAR TO 'b', 'a' NOT SIMILAR TO 'b')

/* extensions V001-01 */
EXPLAIN VALUES CAST(NULL AS INT);
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER) = ROW(CAST(NULL AS INTEGER))

-- # A string parameter is shown as a literal.
/* params 'abc' */
/* extensions V001-01 */
EXPLAIN VALUES CAST(? AS VARCHAR(5));
-- #params EXPLAIN VALUES CAST('abc' AS VARCHAR(5))
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER VARYING(5)) = ROW(CAST('abc' AS CHARACTER VARYING(5)))

-- # A derived table is planned first, under its name, and is then read like a
-- # table.
/* extensions V001-01 */
EXPLAIN SELECT * FROM (VALUES 1, 2) AS t (x);
-- STEP: 1 DESCRIPTION: VALUES (X INTEGER) = ROW(1), ROW(2)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T
-- STEP: 3 DESCRIPTION: Calculate X from step 2

-- STEP: 1 DESCRIPTION: VALUES (X INTEGER) = ROW(1), ROW(2)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T
-- STEP: 3 DESCRIPTION: Calculate X from step 2