-- # The parts of the WHERE clause (joined by AND) that the range of a PRIMARY
-- # KEY or index covers exactly aren't checked again for each row. That's only
-- # an integer column compared with =, <, <=, > or >= (or BETWEEN) to a constant
-- # integer that the column can hold, when the range is made from it. Anything
-- # else is still checked by the WHERE clause.

/* setup */
CREATE TABLE t (id INT PRIMARY KEY, name VARCHAR(10));
INSERT INTO t (id, name) VALUES (-2, 'minus two'), (1, 'one'), (2, 'two'), (3, 'three'), (5, 'five'), (6, 'six');

/* define c */
CREATE TABLE c (a INT, b INT, x INT, PRIMARY KEY (a, b));
INSERT INTO c (a, b, x) VALUES (1, 1, 1), (1, 2, 2), (1, 3, 3), (2, 1, 4), (2, 2, 5), (3, 1, 6);

/* define si */
CREATE TABLE si (id SMALLINT PRIMARY KEY);
INSERT INTO si (id) VALUES (1), (2), (32767);

/* define bi */
CREATE TABLE bi (id BIGINT PRIMARY KEY);
INSERT INTO bi (id) VALUES (9007199254740992), (9007199254740993), (9007199254740994);

/* define s */
CREATE TABLE s (code VARCHAR(10) PRIMARY KEY);
INSERT INTO s (code) VALUES ('a'), ('a b'), ('b');

/* define n */
CREATE TABLE n (id INT PRIMARY KEY, v INT, w INT);
INSERT INTO n (id, v, w) VALUES (1, 1, 1), (2, 2, NULL), (3, NULL, 2), (4, 3, 3), (5, 2, 4), (6, NULL, NULL);

SELECT * FROM t WHERE id = 2;
SELECT * FROM t WHERE id = 4;
SELECT * FROM t WHERE 5 = id;
SELECT * FROM t WHERE id = -2;
-- ID: 2 NAME: two
-- ID: 5 NAME: five
-- ID: -2 NAME: minus two

SELECT * FROM t WHERE id = 2 AND name = 'two';
SELECT * FROM t WHERE id = 2 AND name = 'one';
SELECT * FROM t WHERE name <> 'x' AND id = 3 AND (name = 'two' OR name = 'three') AND TRUE;
-- ID: 2 NAME: two
-- ID: 3 NAME: three

SELECT * FROM t WHERE id >= 1 AND id <= 5;
SELECT * FROM t WHERE id BETWEEN 2 AND 3;
SELECT * FROM t WHERE id <= 2;
SELECT * FROM t WHERE 5 <= id;
SELECT * FROM t WHERE id BETWEEN 3 AND 1;
-- ID: 1 NAME: one
-- ID: 2 NAME: two
-- ID: 3 NAME: three
-- ID: 5 NAME: five
-- ID: 2 NAME: two
-- ID: 3 NAME: three
-- ID: -2 NAME: minus two
-- ID: 1 NAME: one
-- ID: 2 NAME: two
-- ID: 5 NAME: five
-- ID: 6 NAME: six

SELECT * FROM t WHERE id >= 1 AND id >= 2 AND id <= 5 AND id <= 3;
-- ID: 2 NAME: two
-- ID: 3 NAME: three

SELECT * FROM t WHERE id > 1 AND id < 5;
SELECT * FROM t WHERE id > 1 AND id >= 1 AND id < 3;
-- ID: 2 NAME: two
-- ID: 3 NAME: three
-- ID: 2 NAME: two

SELECT * FROM t WHERE id = 2 AND id = 3;
SELECT * FROM t WHERE id = 3 AND id = 3;
SELECT * FROM t WHERE id >= 5 AND id = 3;
SELECT * FROM t WHERE id >= 2 AND id = 3;
-- ID: 3 NAME: three
-- ID: 3 NAME: three

SELECT * FROM t WHERE id = 1 OR id = 2 OR id = 4;
SELECT * FROM t WHERE (id = 1 OR id = 2) AND id >= 2;
-- ID: 1 NAME: one
-- ID: 2 NAME: two
-- ID: 2 NAME: two

/* params 3 */
SELECT * FROM t WHERE id = CAST(? AS INT);
-- #params SELECT * FROM t WHERE id = CAST(3.0e0 AS INT)
-- ID: 3 NAME: three

/* params 3 */
SELECT * FROM t WHERE id = ?;
-- #params SELECT * FROM t WHERE id = 3.0e0
-- ID: 3 NAME: three

SELECT * FROM t WHERE id = 2.0;
SELECT * FROM t WHERE id = 2.5;
SELECT * FROM t WHERE id <= 2.5 AND id >= 1;
SELECT * FROM t WHERE id = 3e0;
-- ID: 2 NAME: two
-- ID: 1 NAME: one
-- ID: 2 NAME: two
-- ID: 3 NAME: three

/* include si */
SELECT * FROM si WHERE id <= 100000 AND id >= 2;
SELECT * FROM si WHERE id = 100000;
SELECT * FROM si WHERE id = 32767;
-- ID: 2
-- ID: 32767
-- ID: 32767

SELECT * FROM t WHERE id = CAST(NULL AS INT);
SELECT * FROM t WHERE id >= 1 AND id <= CAST(NULL AS INT);

SELECT * FROM t WHERE id = 1 / 0;
-- error 22012: division by zero

/* params NULL INTEGER */
SELECT * FROM t WHERE id = ?;
-- #params SELECT * FROM t WHERE id = CAST(NULL AS INTEGER)

/* include c */
SELECT * FROM t WHERE id = (SELECT MAX(x) FROM c);
-- ID: 6 NAME: six

-- # BIGINT is compared exactly.
/* include bi */
SELECT * FROM bi WHERE id = 9007199254740993;
SELECT * FROM bi WHERE id >= 9007199254740993;
-- ID: 9007199254740993
-- ID: 9007199254740993
-- ID: 9007199254740994

/* include s */
SELECT * FROM s WHERE code = 'a';
SELECT * FROM s WHERE code = 'a ';
-- CODE: a
-- CODE: a

/* include c */
SELECT x FROM c WHERE a = 1 AND b = 2;
SELECT x FROM c WHERE a = 1 AND b >= 2;
SELECT x FROM c WHERE a = 1 AND b BETWEEN 2 AND 2;
SELECT x FROM c WHERE a >= 2 AND b = 1;
SELECT x FROM c WHERE a = 1.5 AND b = 1;
SELECT x FROM c WHERE a = 2;
-- X: 2
-- X: 2
-- X: 3
-- X: 2
-- X: 4
-- X: 6
-- X: 4
-- X: 5

/* include n */
/* extensions V002-01 */
CREATE INDEX n_v ON n (v);
CREATE INDEX n_w ON n (w DESC);
SELECT id FROM n WHERE v = 2;
SELECT id FROM n WHERE v <= 2;
SELECT id FROM n WHERE v >= 2;
SELECT id FROM n WHERE w <= 2;
SELECT id FROM n WHERE w >= 2;
SELECT id FROM n WHERE w BETWEEN 2 AND 3;
-- msg: CREATE INDEX 1
-- msg: CREATE INDEX 1
-- ID: 2
-- ID: 5
-- ID: 1
-- ID: 2
-- ID: 5
-- ID: 2
-- ID: 5
-- ID: 4
-- ID: 3
-- ID: 1
-- ID: 5
-- ID: 4
-- ID: 3
-- ID: 4
-- ID: 3

SELECT * FROM t AS x (a, b) WHERE a = 1 AND b = 'one';
SELECT * FROM t AS x (a, b) WHERE a = 1 AND b = 'two';
-- A: 1 B: one

-- # UPDATE and DELETE only change the rows in the range.
UPDATE t SET name = 'TWO' WHERE id = 2;
DELETE FROM t WHERE id >= 5 AND id <= 5;
SELECT * FROM t;
-- msg: UPDATE 1
-- msg: DELETE 1
-- ID: -2 NAME: minus two
-- ID: 1 NAME: one
-- ID: 2 NAME: TWO
-- ID: 3 NAME: three
-- ID: 6 NAME: six
