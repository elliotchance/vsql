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

-- # An aggregate function and a GROUP BY use only the columns that are in
-- # them.
SELECT COUNT(*) AS n FROM v;
-- N: 2

SELECT x, COUNT(*) AS n FROM v GROUP BY x ORDER BY x;
-- X: 1 N: 1
-- X: 2 N: 1

SELECT SUM(x) AS s FROM v HAVING COUNT(*) > 1;
-- S: 3

/* extensions V202-03 */
SELECT x FROM v GROUP BY x ORDER BY MAX(x) DESC;
-- X: 2
-- X: 1

-- # A window function uses only the columns of its PARTITION BY and ORDER BY.
SELECT x, ROW_NUMBER() OVER (PARTITION BY x ORDER BY x DESC) AS n FROM v ORDER BY x;
-- X: 1 N: 1
-- X: 2 N: 1

SELECT x FROM (SELECT x, ROW_NUMBER() OVER (ORDER BY x) AS n FROM v) AS d WHERE n = 2;
-- X: 2

-- # A subquery with an outer reference uses only its outer references.
SELECT x FROM v WHERE EXISTS (SELECT * FROM t WHERE t.x = v.x);
-- X: 1
-- X: 2

SELECT x FROM v WHERE EXISTS (SELECT * FROM t WHERE t.x = v.c);
-- error 22012: division by zero

-- # A subquery without an outer reference can't use a column of the view.
SELECT x FROM v WHERE x IN (SELECT x FROM t);
-- X: 1
-- X: 2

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

SELECT COUNT(c) AS n FROM v;
-- error 22012: division by zero

SELECT c, COUNT(*) AS n FROM v GROUP BY c;
-- error 22012: division by zero

SELECT x, ROW_NUMBER() OVER (PARTITION BY c) AS n FROM v;
-- error 22012: division by zero

SELECT x, ROW_NUMBER() OVER (ORDER BY c) AS n FROM v;
-- error 22012: division by zero

-- # A window is calculated even when the query does not use its result.
SELECT x FROM (SELECT x, ROW_NUMBER() OVER (ORDER BY c) AS n FROM v) AS d;
-- error 22012: division by zero

SELECT x FROM v GROUP BY x HAVING MIN(c) IS NULL;
-- error 22012: division by zero

/* extensions V202-03 */
SELECT x FROM v GROUP BY x ORDER BY MAX(c);
-- error 22012: division by zero

-- # Each other query calculates all of the columns. DISTINCT and GROUP BY in
-- # the view can give different rows without a column (V3 has DISTINCT). All of
-- # the reads of a WITH query that is read more than once have the same result.
SELECT x FROM v3;
-- error 22012: division by zero

SELECT x FROM (SELECT x, COUNT(*) AS n, (SELECT 1 / (MIN(x) - 1) FROM t) AS c FROM t GROUP BY x) AS d;
-- error 22012: division by zero

WITH w AS (SELECT x, (SELECT 1 / (MIN(x) - 1) FROM t) AS c FROM t) SELECT x FROM w WHERE x IN (SELECT x FROM w);
-- error 22012: division by zero

SELECT x FROM (SELECT x FROM t UNION SELECT (SELECT 1 / (MIN(x) - 1) FROM t) FROM t) AS d;
-- error 22012: division by zero

SELECT d.y FROM (SELECT t.x, u.x, (SELECT 1 / (MIN(x) - 1) FROM t) AS y FROM t, t AS u) AS d;
-- error 22012: division by zero

-- # A view in a join also does not calculate the columns that are not used,
-- # unless the query after the join can give different rows without a column.
SELECT v.x FROM v, t;
-- X: 1
-- X: 1
-- X: 2
-- X: 2

SELECT DISTINCT v.x FROM v, t;
-- error 22012: division by zero
