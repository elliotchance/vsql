/* setup */
CREATE TABLE PUBLIC.t1 (x INT, y VARCHAR(16));
INSERT INTO t1 (x, y) VALUES (123, 'hello');
INSERT INTO t1 (x, y) VALUES (456, 'world');

-- # A derived table's columns get the names of the subquery's select list.
-- # Leaving out the correlation name is a vsql extension (V201-02).
/* extensions V001-01 V201-02 */
EXPLAIN SELECT * FROM (SELECT * FROM t1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate X, Y from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as $1
-- STEP: 4 DESCRIPTION: Calculate X, Y from step 3

/* extensions V001-01 V201-02 */
EXPLAIN SELECT * FROM (SELECT x FROM t1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate X from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as $1
-- STEP: 4 DESCRIPTION: Calculate X from step 3

/* extensions V001-01 V201-02 */
EXPLAIN SELECT x FROM (SELECT x FROM t1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate X from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as $1
-- STEP: 4 DESCRIPTION: Calculate X from step 3

/* extensions V201-02 */
SELECT x FROM (SELECT x FROM t1);
-- X: 123
-- X: 456

/* extensions V201-02 */
SELECT * FROM (SELECT x FROM t1);
-- X: 123
-- X: 456

/* extensions V001-01 V201-02 */
EXPLAIN SELECT x, y FROM (SELECT x, y FROM t1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate X, Y from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as $1
-- STEP: 4 DESCRIPTION: Calculate X, Y from step 3

/* extensions V201-02 */
SELECT x, y FROM (SELECT x, y FROM t1);
-- X: 123 Y: hello
-- X: 456 Y: world

/* extensions V001-01 V201-02 */
EXPLAIN SELECT y FROM (SELECT x, y FROM t1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate X, Y from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as $1
-- STEP: 4 DESCRIPTION: Calculate Y from step 3

/* extensions V201-02 */
SELECT y FROM (SELECT x, y FROM t1);
-- Y: hello
-- Y: world

-- # The outer query can order and group the rows of a derived table.
/* extensions V201-02 */
SELECT x FROM (SELECT x FROM t1) ORDER BY x DESC;
-- X: 456
-- X: 123

SELECT t.y, COUNT(*) FROM (SELECT y FROM t1) AS t GROUP BY t.y;
-- Y: hello COL2: 1
-- Y: world COL2: 1

-- # An expression without AS gets a generated name, like COL1. With AS it
-- # has that name, and the outer query can rename it again.
/* extensions V001-01 V201-02 */
EXPLAIN SELECT * FROM (SELECT x + char_length(y) FROM t1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate COL1 from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as $1
-- STEP: 4 DESCRIPTION: Calculate COL1 from step 3

/* extensions V201-02 */
SELECT * FROM (SELECT x + char_length(y) FROM t1);
-- COL1: 128
-- COL1: 461

/* extensions V001-01 V201-02 */
EXPLAIN SELECT * FROM (SELECT x + char_length(y) AS foo FROM t1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate FOO from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as $1
-- STEP: 4 DESCRIPTION: Calculate FOO from step 3

/* extensions V201-02 */
SELECT * FROM (SELECT x + char_length(y) AS foo FROM t1);
-- FOO: 128
-- FOO: 461

/* extensions V001-01 V201-02 */
EXPLAIN SELECT foo AS bar FROM (SELECT x + char_length(y) AS foo FROM t1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Calculate FOO from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as $1
-- STEP: 4 DESCRIPTION: Calculate BAR from step 3

/* extensions V201-02 */
SELECT foo AS bar FROM (SELECT x + char_length(y) AS foo FROM t1);
-- BAR: 128
-- BAR: 461

-- # The outer WHERE filters the rows of the derived table, and its columns
-- # can be qualified with the correlation name.
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (1);
INSERT INTO t (x) VALUES (2);
SELECT * FROM (SELECT x FROM t) AS s WHERE x > 5;
SELECT * FROM (SELECT x FROM t) AS s WHERE 1 = 0;
SELECT * FROM (SELECT x FROM t) AS s WHERE x = 2;
SELECT * FROM (SELECT x FROM t) AS s WHERE s.x = 1;
SELECT x * 10 AS y FROM (SELECT x FROM t) AS s WHERE x > 1;
SELECT COUNT(*) FROM (SELECT x FROM t) AS s WHERE x > 1;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- X: 2
-- X: 1
-- Y: 20
-- COL1: 1

SELECT * FROM (VALUES 1, 2, 3) AS v (n) WHERE n >= 2;
-- N: 2
-- N: 3

-- # A derived column list renames the subquery's columns, and must have one
-- # name for each column (Syntax Rules, 11.b.ii.1.B).
CREATE TABLE t (a INT, b INT);
INSERT INTO t (a, b) VALUES (1, 2);
SELECT * FROM (SELECT a, b FROM t) AS x (c, d);
SELECT x.d, c FROM (SELECT * FROM t) AS x (c, d) WHERE d = 2;
SELECT * FROM (SELECT a + 1, b FROM t) AS x (c, d);
SELECT * FROM (SELECT a FROM t) AS x (c, d);
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- C: 1 D: 2
-- D: 2 C: 1
-- C: 2 D: 2
-- error 42601: syntax error: ROW provides the wrong number of columns for the correlation

/* extensions V001-01 */
CREATE TABLE t (a INT, b INT);
EXPLAIN SELECT * FROM (SELECT a, b FROM t) AS x (c, d);
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate A, B from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as X
-- STEP: 4 DESCRIPTION: Calculate C, D from step 3
