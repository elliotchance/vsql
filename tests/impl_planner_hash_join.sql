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
