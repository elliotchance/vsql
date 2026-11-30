-- # V204-01: A * can be anywhere in the select list, with other items. Its
-- # columns are in the place of the *.

/* define t */
CREATE TABLE t (x INT NOT NULL, y VARCHAR(10));
INSERT INTO t (x, y) VALUES (1, 'a');
INSERT INTO t (x, y) VALUES (2, 'b');

/* define u */
CREATE TABLE u (x INT NOT NULL, z VARCHAR(10));
INSERT INTO u (x, z) VALUES (1, 'p');
INSERT INTO u (x, z) VALUES (3, 'q');

-- # Only a * with other items is flagged.
/* include t */
/* flags */
/* extensions V204-01 */
SELECT *, x * 2 AS d FROM t;
-- flags: V204-01
-- X: 1 Y: a D: 2
-- X: 2 Y: b D: 4

/* include t */
/* flags */
SELECT * FROM t;
-- flags:
-- X: 1 Y: a
-- X: 2 Y: b

/* include t */
/* flags */
SELECT t.*, x * 2 AS d FROM t;
-- flags:
-- X: 1 Y: a D: 2
-- X: 2 Y: b D: 4

/* include t */
/* extensions V204-01 */
SELECT x * 2 AS d, * FROM t;
-- D: 2 X: 1 Y: a
-- D: 4 X: 2 Y: b

/* include t */
/* extensions V204-01 */
SELECT y AS a, *, x * 10 FROM t;
-- A: a X: 1 Y: a COL4: 10
-- A: b X: 2 Y: b COL4: 20

-- # The * can be used more than once.
/* include t */
/* extensions V204-01 */
SELECT *, * FROM t;
-- X: 1 Y: a X: 1 Y: a
-- X: 2 Y: b X: 2 Y: b

/* include t */
/* extensions V204-01 */
SELECT *, t.* FROM t;
-- X: 1 Y: a X: 1 Y: a
-- X: 2 Y: b X: 2 Y: b

/* include t */
/* extensions V204-01 */
SELECT DISTINCT 1 AS o, * FROM t ORDER BY x DESC;
-- O: 1 X: 2 Y: b
-- O: 1 X: 1 Y: a

/* include t */
/* extensions V204-01 */
SELECT *, x + 1 AS n FROM t WHERE x > 1 ORDER BY n;
-- X: 2 Y: b N: 3

/* include t */
/* extensions V204-01 */
SELECT 0 AS z, * FROM t AS r ORDER BY r.x DESC;
-- Z: 0 X: 2 Y: b
-- Z: 0 X: 1 Y: a

-- # A column of * can have the same name as another column.
/* include t */
/* extensions V204-01 */
SELECT y AS x, * FROM t;
-- X: a X: 1 Y: a
-- X: b X: 2 Y: b

-- # With more than one table, the columns of each table are in the order of
-- # the tables.
/* include t u */
/* extensions V204-01 */
SELECT 'j' AS j, * FROM t INNER JOIN u ON t.x = u.x;
-- J: j X: 1 Y: a X: 1 Z: p

/* include t u */
/* extensions V204-01 */
SELECT *, u.* FROM t, u ORDER BY t.x, u.x;
-- X: 1 Y: a X: 1 Z: p X: 1 Z: p
-- X: 1 Y: a X: 3 Z: q X: 3 Z: q
-- X: 2 Y: b X: 1 Z: p X: 1 Z: p
-- X: 2 Y: b X: 3 Z: q X: 3 Z: q

/* include t u */
/* extensions V204-01 */
SELECT t.y, *, u.z FROM t LEFT JOIN u ON t.x = u.x ORDER BY t.x;
-- Y: a X: 1 Y: a X: 1 Z: p Z: p
-- Y: b X: 2 Y: b X: NULL Z: NULL Z: NULL

-- # It can be in a subquery, a derived table and a view.
/* include t */
/* extensions V204-01 */
SELECT * FROM (SELECT x * 2 AS d, * FROM t) AS s WHERE s.x = 2;
-- D: 4 X: 2 Y: b

/* include t */
/* extensions V204-01 */
SELECT x FROM t WHERE EXISTS (SELECT 1, * FROM t AS v WHERE v.x = t.x + 1);
-- X: 1

/* include t */
/* extensions V204-01 */
CREATE VIEW w AS SELECT x * 2 AS d, * FROM t;
SELECT * FROM w;
SELECT w.y, * FROM w WHERE w.x = 1;
-- msg: CREATE VIEW 1
-- D: 2 X: 1 Y: a
-- D: 4 X: 2 Y: b
-- Y: a D: 2 X: 1 Y: a

/* include t */
/* extensions V001-01 V204-01 */
EXPLAIN SELECT 1 AS o, * FROM t;
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (X INTEGER NOT NULL, Y CHARACTER VARYING(10))
-- EXPLAIN: EXPR (O INTEGER, ":memory:".PUBLIC.T.X INTEGER NOT NULL, ":memory:".PUBLIC.T.Y CHARACTER VARYING(10))

-- # A * still needs a FROM.
SELECT 1, *;
-- error 42601: syntax error: unexpected end of statement at line 1, column 12 near "SELECT 1, *", expecting "," or FROM

/* include t */
SELECT *, FROM t;
-- error 42601: syntax error: unexpected FROM at line 1, column 11 near "SELECT *, FROM t"; hint: remove the "," before FROM
