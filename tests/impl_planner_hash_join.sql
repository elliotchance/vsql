-- # A join condition with "outer column = inner column" builds a hash table of
-- # the inner rows. Only the rows with the same hash value are compared, but
-- # the result must be the same as comparing each pair.
/* setup */
CREATE TABLE a (id INT, n NUMERIC(10, 2), s VARCHAR(10), c CHAR(5));
CREATE TABLE b (id BIGINT, d DOUBLE PRECISION, s CHAR(10));
INSERT INTO a (id, n, s, c) VALUES (1, 1.5, 'x', 'p'), (2, 2, 'Y ', 'q'), (NULL, NULL, NULL, NULL), (3, 3, 'z', 'r');
INSERT INTO b (id, d, s) VALUES (1, 1.5, 'x'), (2, 2.0, 'y'), (NULL, NULL, NULL), (4, 4, 'p');

-- # The hash table has the 4 rows of b, and each of the 4 rows of a is
-- # compared only with the rows of b that have its hash value.
SELECT a.id, b.id FROM a JOIN b ON a.id = b.id;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 2 ID: 2
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: SCAN ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: HASH_BUILD ACTUAL_ROWS: 4 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: HASH_JOIN ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 5 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1

SELECT a.n, b.d FROM a JOIN b ON a.n = b.d;
-- N: 1.50 D: 1.5e0
-- N: 2.00 D: 2e0

SELECT a.s, b.s FROM a JOIN b ON a.s = b.s;
-- S: x S: x

SELECT a.c, b.s FROM a JOIN b ON a.c = b.s;
-- C: p     S: p

SELECT a.id, b.id FROM a LEFT JOIN b ON a.id = b.id;
-- ID: 1 ID: 1
-- ID: 2 ID: 2
-- ID: NULL ID: NULL
-- ID: 3 ID: NULL

SELECT a.id, b.id FROM a RIGHT JOIN b ON a.id = b.id;
-- ID: 1 ID: 1
-- ID: 2 ID: 2
-- ID: NULL ID: NULL
-- ID: NULL ID: 4

SELECT a.id, b.id FROM a FULL JOIN b ON a.id = b.id;
-- ID: 1 ID: 1
-- ID: 2 ID: 2
-- ID: NULL ID: NULL
-- ID: 3 ID: NULL
-- ID: NULL ID: NULL
-- ID: NULL ID: 4

SELECT a.id, b.id FROM a JOIN b ON a.id = b.id AND a.n = b.d AND a.n > 1.5;
-- ID: 2 ID: 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM a FULL JOIN b ON b.id = a.id;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by B.ID
-- STEP: 4 DESCRIPTION: FULL join step 1 to the hash table of step 3: B.ID = A.ID
-- STEP: 5 DESCRIPTION: Calculate ID, N, S, C, ID, D, S from step 4

-- # A key can be a DATE or a BOOLEAN. A test with IS or NOT is not a key, but
-- # the result is the same.
CREATE TABLE c (id INT, d DATE, b BOOLEAN);
CREATE TABLE e (id INT, d DATE, b BOOLEAN);
INSERT INTO c (id, d, b) VALUES (1, DATE '2024-01-02', TRUE), (2, DATE '2024-03-04', FALSE);
INSERT INTO e (id, d, b) VALUES (3, DATE '2024-01-02', FALSE), (4, DATE '2024-05-06', TRUE);
SELECT c.id, e.id FROM c JOIN e ON c.d = e.d;
SELECT c.id, e.id FROM c JOIN e ON c.b = e.b;
SELECT c.id, e.id FROM c JOIN e ON (c.d = e.d) IS TRUE;
SELECT c.id, e.id FROM c JOIN e ON NOT (c.d <> e.d);
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 2
-- ID: 1 ID: 3
-- ID: 1 ID: 4
-- ID: 2 ID: 3
-- ID: 1 ID: 3
-- ID: 1 ID: 3

-- # When there are fewer outer rows than inner rows, the hash table is of the
-- # outer rows. The joined rows are in the same order.
CREATE TABLE c (id INT, s VARCHAR(10));
INSERT INTO c (id, s) VALUES (1, 'a'), (2, 'b'), (1, 'c'), (3, 'd'), (2, 'e');
SELECT v.x, c.s FROM (VALUES ROW(2), ROW(1)) AS v (x) JOIN c ON v.x = c.id;
SELECT v.x, c.s FROM (VALUES ROW(2), ROW(9)) AS v (x) LEFT JOIN c ON v.x = c.id;
SELECT v.x, c.s FROM c RIGHT JOIN (VALUES ROW(1), ROW(9)) AS v (x) ON v.x = c.id;
-- msg: CREATE TABLE 1
-- msg: INSERT 5
-- X: 2 S: b
-- X: 2 S: e
-- X: 1 S: a
-- X: 1 S: c
-- X: 2 S: b
-- X: 2 S: e
-- X: 9 S: NULL
-- X: 1 S: a
-- X: 1 S: c
-- X: 9 S: NULL

-- # A DECIMAL that is too large for a DOUBLE PRECISION has no hash value. The
-- # hash table is of the outer rows (there are fewer), and the outer row that
-- # has no hash value is compared with each inner row. When an inner row has
-- # no hash value, there is no hash table, and each pair of rows is compared.
CREATE TABLE d (n DECIMAL(500), s VARCHAR(10));
INSERT INTO d (n, s) VALUES (2, 'b'), (3, 'c'), (2, 'e');
SELECT v.k, d.s FROM (VALUES ROW(1, CAST(10000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000 AS DECIMAL(500))), ROW(2, CAST(2 AS DECIMAL(500)))) AS v (k, x) LEFT JOIN d ON v.x = d.n;
INSERT INTO d (n, s) VALUES (10000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000, 'big');
SELECT v.k, d.s FROM (VALUES ROW(1, CAST(10000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000 AS DECIMAL(500))), ROW(2, CAST(2 AS DECIMAL(500)))) AS v (k, x) JOIN d ON v.x = d.n;
SELECT d.s FROM d JOIN (VALUES ROW(CAST(3 AS DECIMAL(500)))) AS v (x) ON d.n = v.x;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- K: 1 S: NULL
-- K: 2 S: b
-- K: 2 S: e
-- msg: INSERT 1
-- K: 1 S: big
-- K: 2 S: b
-- K: 2 S: e
-- S: c

-- # With many outer rows, a join reads and hashes a small table instead of a
-- # PRIMARY KEY lookup for each outer row.
CREATE TABLE small (id INTEGER PRIMARY KEY, name VARCHAR(10));
INSERT INTO small (id, name) VALUES (1, 'one'), (2, 'two'), (300, 'three');
SELECT COUNT(*), MIN(s.name), MAX(s.name) FROM GENERATE_SERIES(1, 400) AS g (n) JOIN small s ON s.id = g.n;
SELECT COUNT(*), SUM(CASE WHEN small.name IS NULL THEN 0 ELSE 1 END) FROM GENERATE_SERIES(1, 400) AS g (n) LEFT JOIN small ON small.id = g.n;
SELECT COUNT(*), SUM(CASE WHEN small.name IS NULL THEN 0 ELSE 1 END) FROM small RIGHT JOIN GENERATE_SERIES(1, 400) AS g (n) ON small.id = g.n;
SELECT g.n, s.name FROM GENERATE_SERIES(1, 400) AS g (n) JOIN small s ON s.id = g.n AND s.name <> 'two';
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- COL1: 3 COL2: one COL3: two
-- COL1: 400 COL2: 3
-- COL1: 400 COL2: 3
-- N: 1 NAME: one
-- N: 300 NAME: three
