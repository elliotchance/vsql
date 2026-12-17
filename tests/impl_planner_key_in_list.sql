-- # An IN list of a column of the PRIMARY KEY or of an index reads a range for
-- # each value (see KeyOperation.ranges). The WHERE clause still checks the
-- # IN list.

/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10), UNIQUE (y, id));
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c'), (4, 40, 'b'), (5, 50, 'e');
CREATE TABLE ab (a INT NOT NULL, b INT NOT NULL, v INT, PRIMARY KEY (a, b));
INSERT INTO ab (a, b, v) VALUES (1, 1, 11), (1, 2, 12), (1, 3, 13), (2, 1, 21), (2, 2, 22), (3, 3, 33);
CREATE VIEW tv AS SELECT id AS t_id, x AS t_x, y AS t_y FROM t;

-- # The rows are in the order of the key, whatever the order of the list.
SELECT id, x FROM t WHERE id IN (4, 2);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 2 X: 20
-- ID: 4 X: 40
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

SELECT id, y FROM t WHERE y IN ('e', 'b');
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 2 Y: b
-- ID: 4 Y: b
-- ID: 5 Y: e
-- STEP: 1 OPERATOR: INDEX_RANGE ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 6
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A value that is in the list two times reads its row one time. A NULL and a
-- # value that no row has read no rows.
SELECT id FROM t WHERE id IN (2, 2, CAST(NULL AS INT), 9);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 1
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # A value that the key cannot use exactly reads the rows of the other
-- # conditions (here, all of them).
SELECT id FROM t WHERE id IN (2, 2.5);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 5
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # A value that fails reads the rows of the other conditions, and the WHERE
-- # clause raises the error.
SELECT id FROM t WHERE id IN (2, 1 / 0);
-- error 22012: division by zero

-- # NOT IN does not make a range. An IN subquery makes a range (Q103-04).
SELECT id FROM t WHERE id NOT IN (1, 2, 3);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 4
-- ID: 5
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 5
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

SELECT id FROM t WHERE id IN (SELECT a FROM ab WHERE v > 20);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 2
-- ID: 3
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 8
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # A key of two columns: = then IN, IN then =, and IN then a range.
SELECT a, b FROM ab WHERE a = 1 AND b IN (3, 1);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- A: 1 B: 1
-- A: 1 B: 3
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

SELECT a, b FROM ab WHERE a IN (2, 1) AND b = 2;
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- A: 1 B: 2
-- A: 2 B: 2
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

SELECT a, b FROM ab WHERE a IN (1, 3) AND b >= 2;
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- A: 1 B: 2
-- A: 1 B: 3
-- A: 3 B: 3
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A NULL in another condition of the key reads no rows. When a value of the
-- # IN list cannot be used, the first column has no range, so the NULL of the
-- # next column cannot make one either.
SELECT a, b FROM ab WHERE a IN (1, 2) AND b = CAST(NULL AS INT);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0

SELECT a, b FROM ab WHERE a IN (1, 2.5) AND b = CAST(NULL AS INT);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 6 ACTUAL_ROWS_READ: 6
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 0 ACTUAL_ROWS_READ: 0

-- # An IN list after a column without a condition reads the rows of the other
-- # conditions one time.
SELECT a, b FROM ab WHERE b IN (1, 2);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- A: 1 B: 1
-- A: 1 B: 2
-- A: 2 B: 1
-- A: 2 B: 2
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 6 ACTUAL_ROWS_READ: 6
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 4 ACTUAL_ROWS_READ: 0

-- # With = and IN of the same column, the = makes the range.
SELECT a, b FROM ab WHERE a IN (1, 2) AND a = 2;
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- A: 2 B: 1
-- A: 2 B: 2
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # Two IN lists: the first one makes the ranges.
SELECT a, b FROM ab WHERE a IN (1, 2) AND b IN (2, 3);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- A: 1 B: 2
-- A: 1 B: 3
-- A: 2 B: 2
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 5
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # The rows of an IN list don't have the same value of the column, so an
-- # ORDER BY of the next column of the key is still sorted.
SELECT a, b FROM ab WHERE a IN (1, 2) ORDER BY b, a;
-- A: 1 B: 1
-- A: 2 B: 1
-- A: 1 B: 2
-- A: 2 B: 2
-- A: 1 B: 3

-- # An ORDER BY of the key needs no sort.
SELECT a, b FROM ab WHERE a IN (2, 1) ORDER BY a, b;
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- A: 1 B: 1
-- A: 1 B: 2
-- A: 1 B: 3
-- A: 2 B: 1
-- A: 2 B: 2
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 5
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 5 ACTUAL_ROWS_READ: 0

-- # The values can be outer references.
SELECT a, (SELECT COUNT(*) FROM t WHERE t.id IN (ab.a, ab.b)) AS n FROM ab WHERE a = 1;
-- A: 1 N: 1
-- A: 1 N: 2
-- A: 1 N: 2

-- # The IN list of a view is pushed into its query.
SELECT t_id, t_x FROM tv WHERE t_id IN (5, 1);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
-- T_ID: 1 T_X: 10
-- T_ID: 5 T_X: 50
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 4 OPERATOR: SUBPLAN ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 5 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 6 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # An UPDATE and a DELETE also read the ranges.
UPDATE t SET x = x + 1 WHERE id IN (1, 3);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
SELECT id, x FROM t;
-- msg: UPDATE 2
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- ID: 1 X: 11
-- ID: 2 X: 20
-- ID: 3 X: 31
-- ID: 4 X: 40
-- ID: 5 X: 50

DELETE FROM t WHERE id IN (1, 3);
SELECT step, operator, actual_rows, actual_rows_read FROM vsql.last_explain;
SELECT id FROM t;
-- msg: DELETE 2
-- STEP: 1 OPERATOR: PK_RANGE ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- ID: 2
-- ID: 4
-- ID: 5

-- # The value of an outer reference is known only when the subquery runs. A
-- # value that the key cannot use exactly, or that fails, reads the rows of the
-- # other conditions. A NULL in another condition then reads no rows.
CREATE TABLE o (n DOUBLE PRECISION, z INT, nul INT);
INSERT INTO o (n, z, nul) VALUES (2.5, 0, NULL);
SELECT (SELECT COUNT(*) FROM ab WHERE ab.a IN (1, o.n)) AS c FROM o;
SELECT (SELECT COUNT(*) FROM ab WHERE ab.a IN (1, o.n) AND ab.b = o.nul) AS c FROM o;
SELECT (SELECT COUNT(*) FROM ab WHERE ab.a IN (1, 10 / o.z)) AS c FROM o;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- C: 3
-- C: 0
-- error 22012: division by zero
