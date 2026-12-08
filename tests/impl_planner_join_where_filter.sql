-- # The AND factors of the WHERE that use only one table of a join filter the
-- # rows of that table before the join (see add_table_where_plan). The whole
-- # WHERE is still applied after the join.

/* setup */
CREATE TABLE t1 (a INT, b INT);
CREATE TABLE t2 (c INT, d INT);
INSERT INTO t1 VALUES (1, 10), (2, 20), (3, 30);
INSERT INTO t2 VALUES (1, 100), (2, 200), (4, 400);

SELECT * FROM t1 JOIN t2 ON a = c WHERE b > 10 AND d < 300;
-- A: 2 B: 20 C: 2 D: 200

-- # The side of an outer join that is NULL-extended is not filtered, because a
-- # row that the factor is false for still makes a NULL-extended row.
SELECT * FROM t1 LEFT JOIN t2 ON a = c WHERE b > 10 AND d IS NULL;
-- A: 3 B: 30 C: NULL D: NULL

-- # A factor that uses a column of an outer query is only after the join.
SELECT a, (SELECT COUNT(*) FROM t1 AS x JOIN t2 AS y ON x.a = y.c WHERE x.b > t1.b) AS n FROM t1;
-- A: 1 N: 1
-- A: 2 N: 0
-- A: 3 N: 0
