-- # A kept plan (Q501-01) keeps the expressions that it compiles while it runs
-- # (the select list, and the aggregate functions of a grouped query), for the
-- # next time that it runs. It doesn't keep them when they depend on this run:
-- # a parameter, an outer reference or a recursive query. Each statement here
-- # runs twice, so that the second run uses the kept plan.

/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
INSERT INTO t VALUES (1, 10, 'a'), (2, 20, 'a'), (3, 30, 'b');
CREATE TABLE u (id INT PRIMARY KEY, v INT);
INSERT INTO u VALUES (1, 100), (2, 200);

-- # The kept expressions see the rows of each run.
SELECT COUNT(*) AS c, SUM(x) AS s, MAX(y) AS m FROM t;
INSERT INTO t VALUES (4, 40, 'c');
SELECT COUNT(*) AS c, SUM(x) AS s, MAX(y) AS m FROM t;
SELECT step, optimizations FROM vsql.last_explain WHERE step = 1;
-- C: 3 S: 60 M: b
-- msg: INSERT 1
-- C: 4 S: 100 M: c
-- STEP: 1 OPTIMIZATIONS: Q501-01

/* extensions V202-03 */
SELECT y, COUNT(*) AS c FROM t GROUP BY y HAVING COUNT(*) > 1 ORDER BY SUM(x) DESC;
UPDATE t SET y = 'b' WHERE id = 1;
SELECT y, COUNT(*) AS c FROM t GROUP BY y HAVING COUNT(*) > 1 ORDER BY SUM(x) DESC;
-- Y: a C: 2
-- msg: UPDATE 1
-- Y: b C: 2

SELECT id, x * 2 AS d, UPPER(y) AS u FROM t WHERE id < 3;
DELETE FROM t WHERE id = 2;
SELECT id, x * 2 AS d, UPPER(y) AS u FROM t WHERE id < 3;
-- ID: 1 D: 20 U: A
-- ID: 2 D: 40 U: A
-- msg: DELETE 1
-- ID: 1 D: 20 U: A

-- # The parameters of the WHERE clause have their new values.
/* params 1 2 */
SELECT COUNT(*) AS c, AVG(x) AS a FROM t WHERE id BETWEEN ? AND ?;
/* params 2 3 */
SELECT COUNT(*) AS c, AVG(x) AS a FROM t WHERE id BETWEEN ? AND ?;
-- #params SELECT COUNT(*) AS c, AVG(x) AS a FROM t WHERE id BETWEEN 1.0e0 AND 2.0e0
-- C: 2 A: 15.0000000000000000
-- #params SELECT COUNT(*) AS c, AVG(x) AS a FROM t WHERE id BETWEEN 2.0e0 AND 3.0e0
-- C: 2 A: 25.0000000000000000

-- # A parameter in the select list, an aggregate function and HAVING. The
-- # HAVING is compiled for the first group, so it must not keep the value of
-- # the parameter.
/* params 1 */
SELECT id, x + ? AS p FROM t;
/* params 2 */
SELECT id, x + ? AS p FROM t;
/* params 1 */
SELECT SUM(x * ?) AS s FROM t;
/* params 3 */
SELECT SUM(x * ?) AS s FROM t;
/* params 1 */
SELECT y, COUNT(*) AS c FROM t GROUP BY y HAVING COUNT(*) > ?;
/* params 0 */
SELECT y, COUNT(*) AS c FROM t GROUP BY y HAVING COUNT(*) > ?;
-- #params SELECT id, x + 1.0e0 AS p FROM t
-- ID: 1 P: 11
-- ID: 2 P: 21
-- ID: 3 P: 31
-- #params SELECT id, x + 2.0e0 AS p FROM t
-- ID: 1 P: 12
-- ID: 2 P: 22
-- ID: 3 P: 32
-- #params SELECT SUM(x * 1.0e0) AS s FROM t
-- S: 60
-- #params SELECT SUM(x * 3.0e0) AS s FROM t
-- S: 180
-- #params SELECT y, COUNT(*) AS c FROM t GROUP BY y HAVING COUNT(*) > 1.0e0
-- Y: a C: 2
-- #params SELECT y, COUNT(*) AS c FROM t GROUP BY y HAVING COUNT(*) > 0.0e0
-- Y: a C: 2
-- Y: b C: 1

-- # An outer reference in the select list of a subquery, also with an
-- # aggregate function.
SELECT id, (SELECT u.v + t.x FROM u WHERE u.id = 1) AS s FROM t;
SELECT id, (SELECT u.v + t.x FROM u WHERE u.id = 1) AS s FROM t;
SELECT id, (SELECT COUNT(*) + t.x FROM u) AS s FROM t;
SELECT id, (SELECT COUNT(*) + t.x FROM u) AS s FROM t;
SELECT id, (SELECT SUM(u.v * t.id) FROM u) AS s FROM t;
SELECT id, (SELECT SUM(u.v * t.id) FROM u) AS s FROM t;
-- ID: 1 S: 110
-- ID: 2 S: 120
-- ID: 3 S: 130
-- ID: 1 S: 110
-- ID: 2 S: 120
-- ID: 3 S: 130
-- ID: 1 S: 12
-- ID: 2 S: 22
-- ID: 3 S: 32
-- ID: 1 S: 12
-- ID: 2 S: 22
-- ID: 3 S: 32
-- ID: 1 S: 300
-- ID: 2 S: 600
-- ID: 3 S: 900
-- ID: 1 S: 300
-- ID: 2 S: 600
-- ID: 3 S: 900

-- # A recursive query.
WITH RECURSIVE r (n, total) AS (SELECT 1, 1 FROM t WHERE id = 1 UNION ALL SELECT n + 1, total + n + 1 FROM r WHERE n < 4) SELECT n, total * 10 AS t10 FROM r;
WITH RECURSIVE r (n, total) AS (SELECT 1, 1 FROM t WHERE id = 1 UNION ALL SELECT n + 1, total + n + 1 FROM r WHERE n < 4) SELECT n, total * 10 AS t10 FROM r;
-- N: 1 T10: 10
-- N: 2 T10: 30
-- N: 3 T10: 60
-- N: 4 T10: 100
-- N: 1 T10: 10
-- N: 2 T10: 30
-- N: 3 T10: 60
-- N: 4 T10: 100
