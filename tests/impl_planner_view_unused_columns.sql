-- # The select list of a view or derived table does not calculate a column that
-- # the query does not use (see Plan.leave_out_unused_columns). Thus, the
-- # division by zero in C is not an error when the query does not use C.

/* setup */
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1);
INSERT INTO t VALUES (2);
CREATE VIEW v AS SELECT x, (SELECT 1 / (MIN(x) - 1) FROM t) AS c FROM t;
CREATE VIEW v2 AS SELECT x, c FROM v;
CREATE VIEW v3 AS SELECT DISTINCT x, (SELECT 1 / (MIN(x) - 1) FROM t) AS c FROM t;

SELECT x FROM v;
-- X: 1
-- X: 2

/* extensions V001-01 */
EXPLAIN SELECT x FROM v;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate X from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V
-- STEP: 4 DESCRIPTION: Calculate X from step 3

SELECT x FROM (SELECT x, (SELECT 1 / (MIN(x) - 1) FROM t) AS c FROM t) AS d;
-- X: 1
-- X: 2

-- # A WHERE, an ORDER BY and a FETCH FIRST can use the other columns.
SELECT x * 10 AS y FROM v WHERE x > 0 ORDER BY x DESC FETCH FIRST 1 ROW WITH TIES;
-- Y: 20

-- # A query that uses no column of the view calculates no column of it.
SELECT 1 AS k FROM v;
-- K: 1
-- K: 1

/* extensions V001-01 */
EXPLAIN SELECT 1 AS k FROM v;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate no columns from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V
-- STEP: 4 DESCRIPTION: Calculate K from step 3

-- # A view that reads a view (V2 reads V).
SELECT x FROM v2;
-- X: 1
-- X: 2

-- # The column is calculated when the query uses it.
SELECT c FROM v;
-- error 22012: division by zero

SELECT * FROM v;
-- error 22012: division by zero

SELECT x FROM v WHERE c IS NULL;
-- error 22012: division by zero

SELECT x FROM v ORDER BY c;
-- error 22012: division by zero

SELECT x FROM v2 WHERE c = 1;
-- error 22012: division by zero

-- # Each other query calculates all of the columns. DISTINCT and GROUP BY can
-- # give different rows without a column (V3 has DISTINCT). A WITH query can
-- # be read again.
SELECT x FROM v3;
-- error 22012: division by zero

SELECT x FROM (SELECT x, COUNT(*) AS n, (SELECT 1 / (MIN(x) - 1) FROM t) AS c FROM t GROUP BY x) AS d;
-- error 22012: division by zero

WITH w AS (SELECT x, (SELECT 1 / (MIN(x) - 1) FROM t) AS c FROM t) SELECT x FROM w;
-- error 22012: division by zero

SELECT x FROM (SELECT x FROM t UNION SELECT (SELECT 1 / (MIN(x) - 1) FROM t) FROM t) AS d;
-- error 22012: division by zero

SELECT v.x FROM v, t;
-- error 22012: division by zero

SELECT COUNT(*) AS n FROM v;
-- error 22012: division by zero

SELECT x FROM v WHERE x IN (SELECT x FROM t);
-- error 22012: division by zero

SELECT d.y FROM (SELECT t.x, u.x, (SELECT 1 / (MIN(x) - 1) FROM t) AS y FROM t, t AS u) AS d;
-- error 22012: division by zero
