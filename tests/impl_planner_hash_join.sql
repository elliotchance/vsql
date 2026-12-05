-- # A join condition with "outer column = inner column" builds a hash table of
-- # the inner rows. Only the rows with the same hash value are compared, but
-- # the result must be the same as comparing each pair.
/* setup */
CREATE TABLE a (id INT, n NUMERIC(10, 2), s VARCHAR(10), c CHAR(5));
CREATE TABLE b (id BIGINT, d DOUBLE PRECISION, s CHAR(10));
INSERT INTO a (id, n, s, c) VALUES (1, 1.5, 'x', 'p'), (2, 2, 'Y ', 'q'), (NULL, NULL, NULL, NULL), (3, 3, 'z', 'r');
INSERT INTO b (id, d, s) VALUES (1, 1.5, 'x'), (2, 2.0, 'y'), (NULL, NULL, NULL), (4, 4, 'p');

/* counters */
SELECT a.id, b.id FROM a JOIN b ON a.id = b.id;
-- ID: 1 ID: 1
-- ID: 2 ID: 2
-- #counters rows_read=8 join_pairs=2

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
