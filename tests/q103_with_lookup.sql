-- # Q103-06: A subquery that compares a column of a WITH query with an outer
-- # reference finds the rows in a hash table of the result (see
-- # docs/query-optimizations-q1xx.rst). Each test runs a query with the
-- # optimization, and again after SET OPTIMIZATIONS DISABLE. The results are
-- # the same.
/* setup */
CREATE TABLE t (a INT PRIMARY KEY, b INT, c VARCHAR(10));
INSERT INTO t (a, b, c) VALUES (1, 1, 'x'), (2, 1, 'y'), (3, 1, 'x'), (4, 2, 'y'), (5, 2, 'x'), (6, NULL, 'x'), (7, 3, NULL);

-- # The subquery reads only the rows of M that have the same B. Several rows
-- # have the same B. A NULL B matches no row. The code is on the FILTER step
-- # that has the subquery. The work of the subquery is in that step. Without
-- # the optimization, the subquery compares each row of M for each row of X.
/* extensions V017-01 */
WITH m AS (SELECT a, b FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE y.b = x.b AND y.a < x.a) < 2 ORDER BY x.a;
SELECT step, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain WHERE operator = 'FILTER';
SET OPTIMIZATIONS DISABLE 'Q103-06';
WITH m AS (SELECT a, b FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE y.b = x.b AND y.a < x.a) < 2 ORDER BY x.a;
SELECT step, optimizations, actual_rows, actual_evaluations, actual_hash_probes FROM vsql.last_explain WHERE operator = 'FILTER';
-- A: 1
-- A: 2
-- A: 4
-- A: 5
-- A: 6
-- A: 7
-- STEP: 4 OPTIMIZATIONS: Q103-05, Q103-06 ACTUAL_ROWS: 6 ACTUAL_EVALUATIONS: 42 ACTUAL_HASH_PROBES: 7
-- msg: SET OPTIMIZATIONS 1
-- A: 1
-- A: 2
-- A: 4
-- A: 5
-- A: 6
-- A: 7
-- STEP: 4 OPTIMIZATIONS: Q103-05 ACTUAL_ROWS: 6 ACTUAL_EVALUATIONS: 63 ACTUAL_HASH_PROBES: 0

-- # An outer reference that no row has finds no rows. The outer reference can
-- # be an expression, and it can be on the left side.
/* extensions V017-01 */
WITH m AS (SELECT a, b FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE x.b + 10 = y.b) = 0 AND (SELECT COUNT(*) FROM m AS y WHERE x.b - 1 = y.b) = 3;
SET OPTIMIZATIONS DISABLE 'Q103-06';
WITH m AS (SELECT a, b FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE x.b + 10 = y.b) = 0 AND (SELECT COUNT(*) FROM m AS y WHERE x.b - 1 = y.b) = 3;
-- A: 4
-- A: 5
-- msg: SET OPTIMIZATIONS 1
-- A: 4
-- A: 5

-- # Two reads of M compare different columns, so they use different hash
-- # tables of the same result. A read can compare more than one column.
/* extensions V017-01 */
WITH m AS (SELECT a, b, c FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE y.b = x.b) = 3 AND (SELECT COUNT(*) FROM m AS z WHERE z.c = x.c) = 4 AND (SELECT COUNT(*) FROM m AS w WHERE w.c = x.c AND w.b = x.b) = 2;
SET OPTIMIZATIONS DISABLE 'Q103-06';
WITH m AS (SELECT a, b, c FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE y.b = x.b) = 3 AND (SELECT COUNT(*) FROM m AS z WHERE z.c = x.c) = 4 AND (SELECT COUNT(*) FROM m AS w WHERE w.c = x.c AND w.b = x.b) = 2;
-- A: 1
-- A: 3
-- msg: SET OPTIMIZATIONS 1
-- A: 1
-- A: 3

-- # The query of M runs again when the statement runs again, and the hash
-- # table is made again.
WITH m AS (SELECT a, b FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE y.b = x.b) = 3;
INSERT INTO t (a, b, c) VALUES (8, 2, 'z');
WITH m AS (SELECT a, b FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE y.b = x.b) = 3;
-- A: 1
-- A: 2
-- A: 3
-- msg: INSERT 1
-- A: 1
-- A: 2
-- A: 3
-- A: 4
-- A: 5
-- A: 8

-- # A string compares with the collation of its column. The hash value is the
-- # same for values that are equal in any collation.
WITH m AS (SELECT c FROM t) SELECT x.v FROM (VALUES ('x'), ('X'), ('y  ')) AS x (v) WHERE (SELECT COUNT(*) FROM m AS y WHERE y.c = x.v) > 0;
-- V: x
-- V: y

-- # A value that has no hash value (a DECIMAL too large for a DOUBLE
-- # PRECISION) reads all of the rows, in the result and in the outer
-- # reference.
WITH m AS (SELECT CAST(a AS DECIMAL(400, 0)) * CAST(1E300 AS DECIMAL(400, 0)) * CAST(1E300 AS DECIMAL(400, 0)) AS d FROM t) SELECT COUNT(*) FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE y.d = x.d) = 1;
WITH m AS (SELECT a FROM t) SELECT x.v FROM (VALUES (CAST(1 AS DECIMAL(400, 0)) * CAST(1E300 AS DECIMAL(400, 0)) * CAST(1E300 AS DECIMAL(400, 0))), (CAST(2 AS DECIMAL(400, 0)))) AS x (v) WHERE (SELECT COUNT(*) FROM m AS y WHERE y.a = x.v) = 0;
-- COL1: 7
-- V: 1000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000

-- # Q103-06 isn't used for a comparison with IS or NOT, or for a data type that
-- # has no hash value (such as a TIMESTAMP).
WITH m AS (SELECT a, b FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE (y.b = x.b) IS TRUE) = 2;
SELECT step, optimizations FROM vsql.last_explain WHERE operator = 'FILTER';
WITH m AS (SELECT a, b FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE NOT (y.b = x.b)) = 4;
SELECT step, optimizations FROM vsql.last_explain WHERE operator = 'FILTER';
WITH m AS (SELECT a, TIMESTAMP '2026-01-01 00:00:00' + CAST(b AS INTERVAL DAY) AS ts FROM t) SELECT x.a FROM m AS x WHERE (SELECT COUNT(*) FROM m AS y WHERE y.ts = x.ts) = 2;
SELECT step, optimizations FROM vsql.last_explain WHERE operator = 'FILTER';
-- A: 4
-- A: 5
-- STEP: 4 OPTIMIZATIONS: Q103-05
-- A: 4
-- A: 5
-- STEP: 4 OPTIMIZATIONS: Q103-05
-- A: 4
-- A: 5
-- STEP: 4 OPTIMIZATIONS: Q103-05
