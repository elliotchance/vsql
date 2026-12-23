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

-- # The query of a view or derived table in a join also applies the factors.
-- # Without this, the division by zero in Q is an error.
CREATE VIEW jv AS SELECT a, b, 10 / (b - 10) AS q FROM t1;
SELECT jv.a, jv.q, d FROM jv JOIN t2 ON jv.a = c WHERE jv.b = 20;
-- msg: CREATE VIEW 1
-- A: 2 Q: 1 D: 200

SELECT x.a, x.q, d FROM (SELECT a, b, 10 / (b - 10) AS q FROM t1) AS x JOIN t2 ON x.a = c WHERE x.b = 20;
-- A: 2 Q: 1 D: 200

-- # An IN with a subquery is also applied in the query of the view.
CREATE VIEW jv2 AS SELECT a, b, 10 / (b - 10) AS q FROM t1;
SELECT jv2.a, jv2.q, d FROM jv2 JOIN t2 ON jv2.a = c WHERE jv2.b IN (SELECT b FROM t1 WHERE b = 20);
-- msg: CREATE VIEW 1
-- A: 2 Q: 1 D: 200

-- # The NULL-extended side of an outer join does not apply the factors.
CREATE VIEW jv3 AS SELECT c, d FROM t2;
SELECT a, d FROM t1 LEFT JOIN jv3 ON a = c WHERE d IS NULL;
-- msg: CREATE VIEW 1
-- A: 3 D: NULL

-- # The preserved side of an outer join applies the factors.
SELECT a, x.d FROM (SELECT c, d FROM t2) AS x LEFT JOIN t1 ON a = c WHERE x.d = 400;
-- A: NULL D: 400

-- # A factor on a column of the other table is not applied in the view.
SELECT a, d FROM (SELECT a, b FROM t1) AS x JOIN t2 ON a = c WHERE d = 200;
-- A: 2 D: 200
