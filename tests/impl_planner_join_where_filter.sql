-- # The AND factors of the WHERE that use only one table of a join filter the
-- # rows of that table before the join (see add_table_where_plan). The whole
-- # WHERE is still applied after the join.

/* setup */
CREATE TABLE t1 (a INT, b INT);
CREATE TABLE t2 (c INT, d INT);
INSERT INTO t1 VALUES (1, 10), (2, 20), (3, 30);
INSERT INTO t2 VALUES (1, 100), (2, 200), (4, 400);

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 JOIN t2 ON a = c WHERE b > 10 AND d < 300;
SELECT * FROM t1 JOIN t2 ON a = c WHERE b > 10 AND d < 300;
-- EXPLAIN: $1:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T1 (A INTEGER, B INTEGER)
-- EXPLAIN:   WHERE B > 10
-- EXPLAIN: $2:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T2 (C INTEGER, D INTEGER)
-- EXPLAIN:   WHERE D < 300
-- EXPLAIN: INNER JOIN ON A = C (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)
-- EXPLAIN: WHERE B > 10 AND D < 300
-- EXPLAIN: EXPR (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)
-- A: 2 B: 20 C: 2 D: 200

-- # Each table has 3 rows, and the factors keep 2 of each, so the join
-- # evaluates its condition for 4 pairs of rows instead of 9. The WHERE after
-- # the join evaluates the joined row again. A factor that uses both tables
-- # filters only after the join.
/* counters */
SELECT * FROM t1 JOIN t2 ON a = c WHERE b > 10 AND d < 300;
SELECT * FROM t1 JOIN t2 ON a = c WHERE b + d > 0;
-- A: 2 B: 20 C: 2 D: 200
-- COUNTERS: rows_read=6 join_pairs=4 filtered_rows=7 kept_rows=5
-- A: 1 B: 10 C: 1 D: 100
-- A: 2 B: 20 C: 2 D: 200
-- COUNTERS: rows_read=6 join_pairs=9 filtered_rows=2 kept_rows=2

-- # A factor that uses both tables, or an OR of the two tables, is only after
-- # the join.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 JOIN t2 ON a = c WHERE b + d > 0 AND (b = 10 OR d = 200);
-- EXPLAIN: $1:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T1 (A INTEGER, B INTEGER)
-- EXPLAIN: $2:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T2 (C INTEGER, D INTEGER)
-- EXPLAIN: INNER JOIN ON A = C (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)
-- EXPLAIN: WHERE B + D > 0 AND (B = 10 OR D = 200)
-- EXPLAIN: EXPR (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)

-- # The side of an outer join that is NULL-extended is not filtered, because a
-- # row that the factor is false for still makes a NULL-extended row.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 LEFT JOIN t2 ON a = c WHERE b > 10 AND d IS NULL;
SELECT * FROM t1 LEFT JOIN t2 ON a = c WHERE b > 10 AND d IS NULL;
-- EXPLAIN: $1:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T1 (A INTEGER, B INTEGER)
-- EXPLAIN:   WHERE B > 10
-- EXPLAIN: $2:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T2 (C INTEGER, D INTEGER)
-- EXPLAIN: LEFT JOIN ON A = C (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)
-- EXPLAIN: WHERE B > 10 AND D IS NULL
-- EXPLAIN: EXPR (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)
-- A: 3 B: 30 C: NULL D: NULL

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 RIGHT JOIN t2 ON a = c WHERE b IS NULL AND d > 100;
-- EXPLAIN: $1:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T1 (A INTEGER, B INTEGER)
-- EXPLAIN: $2:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T2 (C INTEGER, D INTEGER)
-- EXPLAIN:   WHERE D > 100
-- EXPLAIN: RIGHT JOIN ON A = C (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)
-- EXPLAIN: WHERE B IS NULL AND D > 100
-- EXPLAIN: EXPR (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)

-- # A factor with a subquery, or without a column, is only after the join.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 JOIN t2 ON a = c WHERE b IN (SELECT d / 10 FROM t2) AND 1 = 1;
-- EXPLAIN: $1:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T1 (A INTEGER, B INTEGER)
-- EXPLAIN: $2:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T2 (C INTEGER, D INTEGER)
-- EXPLAIN: INNER JOIN ON A = C (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)
-- EXPLAIN: WHERE B IN (SELECT D / 10 FROM T2) AND 1 = 1
-- EXPLAIN: EXPR (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)

-- # A factor that uses a column of an outer query is only after the join.
SELECT a, (SELECT COUNT(*) FROM t1 AS x JOIN t2 AS y ON x.a = y.c WHERE x.b > t1.b) AS n FROM t1;
-- A: 1 N: 1
-- A: 2 N: 0
-- A: 3 N: 0

-- # A comma is a join too.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1, t2 WHERE b > 10;
-- EXPLAIN: $1:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T1 (A INTEGER, B INTEGER)
-- EXPLAIN:   WHERE B > 10
-- EXPLAIN: $2:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T2 (C INTEGER, D INTEGER)
-- EXPLAIN: INNER JOIN ON TRUE (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)
-- EXPLAIN: WHERE B > 10
-- EXPLAIN: EXPR (":memory:".PUBLIC.T1.A INTEGER, ":memory:".PUBLIC.T1.B INTEGER, ":memory:".PUBLIC.T2.C INTEGER, ":memory:".PUBLIC.T2.D INTEGER)
