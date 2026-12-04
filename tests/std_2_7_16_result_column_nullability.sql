/* setup */
CREATE TABLE a (id INT NOT NULL, x INT);
CREATE TABLE b (id INT NOT NULL, y INT);
INSERT INTO a (id, x) VALUES (1, 10);
INSERT INTO b (id, y) VALUES (2, 20);

-- # A result column that's just a reference to a NOT NULL column is NOT NULL
-- # too, however the column is named (Syntax Rules, 20). That includes a
-- # PRIMARY KEY column and a column renamed by a correlation name.
/* extensions V001-01 */
EXPLAIN SELECT id, x FROM a;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Calculate ID, X from step 1

/* extensions V001-01 */
EXPLAIN SELECT * FROM a;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Calculate ID, X from step 1

/* extensions V001-01 */
EXPLAIN SELECT a.id AS p, public.a.id AS q FROM a;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Calculate P, Q from step 1

CREATE TABLE pk (id INT PRIMARY KEY);
/* extensions V001-01 */
EXPLAIN SELECT id FROM pk;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of PK
-- STEP: 2 DESCRIPTION: Calculate ID from step 1

/* extensions V001-01 */
EXPLAIN SELECT d.i FROM a AS d (i, j);
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as D
-- STEP: 3 DESCRIPTION: Calculate I from step 2

-- # Any other expression can be NULL, even one that never is, because vsql
-- # doesn't have T101 (Syntax Rules, 21). A column in parentheses isn't just a
-- # column reference.
/* extensions V001-01 */
EXPLAIN SELECT id + 1, (id), 1, COALESCE(id, 1) FROM a;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Calculate COL1, COL2, COL3, COL4 from step 1

-- # A grouping column and a column of a derived table stay NOT NULL, but
-- # COUNT(*) is another expression.
/* extensions V001-01 */
EXPLAIN SELECT id, COUNT(*) FROM a GROUP BY id;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID ASC
-- STEP: 3 DESCRIPTION: Group the rows of step 2 into ID, COUNT(*)
-- STEP: 4 DESCRIPTION: Calculate ID, COL2 from step 3

/* extensions V001-01 */
EXPLAIN SELECT i, x FROM (SELECT id AS i, x FROM a) AS d;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Calculate I, X from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as D
-- STEP: 4 DESCRIPTION: Calculate I, X from step 3

-- # A scalar subquery is NULL when it has no rows, so it can be NULL even when
-- # its column can't. A column of a UNION ALL can be NULL too, since vsql
-- # doesn't have T101 (7.17, Syntax Rules, 19.b.ii.1.A).
CREATE TABLE c (id INT NOT NULL);
/* extensions V001-01 */
EXPLAIN SELECT (SELECT a.id FROM c) FROM a;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Calculate COL1 from step 1

/* extensions V001-01 */
EXPLAIN SELECT id FROM a UNION ALL SELECT id FROM b;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Calculate ID from step 1
-- STEP: 3 DESCRIPTION: Read all of B
-- STEP: 4 DESCRIPTION: Calculate ID from step 3
-- STEP: 5 DESCRIPTION: UNION ALL of step 2 and step 4

-- # An INNER JOIN keeps NOT NULL. An outer join keeps it only on the side that
-- # it preserves, since the other side is NULL for a row without a match, and
-- # that carries through nested joins, WHERE and ORDER BY. The standard has no
-- # outer join column known not null (7.10, Syntax Rules, 14.a), so keeping
-- # the preserved side is vsql's own rule (7.10, Syntax Rules, 15.c).
/* extensions V001-01 */
EXPLAIN SELECT a.id AS p, b.id AS q, y FROM a INNER JOIN b ON a.id = b.id;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by B.ID
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: A.ID = B.ID
-- STEP: 5 DESCRIPTION: Calculate P, Q, Y from step 4

/* extensions V001-01 */
EXPLAIN SELECT * FROM a LEFT JOIN b ON a.id = b.id;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by B.ID
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: A.ID = B.ID
-- STEP: 5 DESCRIPTION: Calculate ID, X, ID, Y from step 4

/* extensions V001-01 */
EXPLAIN SELECT a.id AS p, b.id AS q FROM a LEFT JOIN b ON a.id = b.id;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by B.ID
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: A.ID = B.ID
-- STEP: 5 DESCRIPTION: Calculate P, Q from step 4

/* extensions V001-01 */
EXPLAIN SELECT a.id AS p, b.* FROM a RIGHT JOIN b ON a.id = b.id;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Build a hash table of step 1 by A.ID
-- STEP: 4 DESCRIPTION: RIGHT join step 2 to the hash table of step 3: A.ID = B.ID
-- STEP: 5 DESCRIPTION: Calculate P, ID, Y from step 4

CREATE TABLE c (id INT NOT NULL);
/* extensions V001-01 */
EXPLAIN SELECT a.id AS p, b.id AS q, c.id AS r FROM a LEFT JOIN b ON a.id = b.id INNER JOIN c ON a.id = c.id;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by B.ID
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: A.ID = B.ID
-- STEP: 5 DESCRIPTION: Read all of C
-- STEP: 6 DESCRIPTION: Build a hash table of step 5 by C.ID
-- STEP: 7 DESCRIPTION: INNER join step 4 to the hash table of step 6: A.ID = C.ID
-- STEP: 8 DESCRIPTION: Calculate P, Q, R from step 7

CREATE TABLE c (id INT NOT NULL);
/* extensions V001-01 */
EXPLAIN SELECT a.id AS p, b.id AS q, c.id AS r FROM a INNER JOIN b ON a.id = b.id RIGHT JOIN c ON a.id = c.id;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by B.ID
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: A.ID = B.ID
-- STEP: 5 DESCRIPTION: Read all of C
-- STEP: 6 DESCRIPTION: Build a hash table of step 4 by A.ID
-- STEP: 7 DESCRIPTION: RIGHT join step 5 to the hash table of step 6: A.ID = C.ID
-- STEP: 8 DESCRIPTION: Calculate P, Q, R from step 7

CREATE TABLE c (id INT NOT NULL);
/* extensions V001-01 */
EXPLAIN SELECT a.id AS p, b.id AS q, c.id AS r FROM a LEFT JOIN (b INNER JOIN c ON b.id = c.id) ON a.id = b.id;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Read all of C
-- STEP: 4 DESCRIPTION: Build a hash table of step 3 by C.ID
-- STEP: 5 DESCRIPTION: INNER join step 2 to the hash table of step 4: B.ID = C.ID
-- STEP: 6 DESCRIPTION: Build a hash table of step 5 by B.ID
-- STEP: 7 DESCRIPTION: LEFT join step 1 to the hash table of step 6: A.ID = B.ID
-- STEP: 8 DESCRIPTION: Calculate P, Q, R from step 7

/* extensions V001-01 */
EXPLAIN SELECT a.id AS p, d.i FROM a LEFT JOIN (SELECT id AS i FROM b) AS d ON a.id = d.i;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Calculate I from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as D
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by D.I
-- STEP: 6 DESCRIPTION: LEFT join step 1 to the hash table of step 5: A.ID = D.I
-- STEP: 7 DESCRIPTION: Calculate P, I from step 6

/* extensions V001-01 */
EXPLAIN SELECT a.id AS p, b.id AS q FROM a LEFT JOIN b ON a.id = b.id WHERE a.id > 0 ORDER BY a.id;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where A.ID > 0
-- STEP: 3 DESCRIPTION: Read all of B
-- STEP: 4 DESCRIPTION: Build a hash table of step 3 by B.ID
-- STEP: 5 DESCRIPTION: LEFT join step 2 to the hash table of step 4: A.ID = B.ID
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where A.ID > 0
-- STEP: 7 DESCRIPTION: Sort the rows of step 6 by A.ID ASC
-- STEP: 8 DESCRIPTION: Calculate P, Q from step 7

-- # The NULLs that an outer join puts in a NOT NULL column.
SELECT a.id AS p, b.id AS q FROM a LEFT JOIN b ON a.id = b.id;
SELECT a.id AS p, b.id AS q FROM a RIGHT JOIN b ON a.id = b.id;
-- P: 1 Q: NULL
-- P: NULL Q: 2
