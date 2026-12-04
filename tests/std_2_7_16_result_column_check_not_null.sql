/* define t */
CREATE TABLE t (a INT CHECK (a IS NOT NULL), b INT, c INT, d INT, e INT, f INT, CHECK (t.b IS NOT NULL), CHECK (c IS NOT NULL) DEFERRABLE, CHECK (d IS NOT NULL OR e IS NOT NULL), CHECK (f IS NULL));
INSERT INTO t (a, b, c, d, e, f) VALUES (1, 2, 3, 4, 5, NULL);

/* define p */
CREATE TABLE p (id INT PRIMARY KEY, x INT CHECK (x IS NOT NULL), y INT);
INSERT INTO p (id, x, y) VALUES (1, 2, NULL);

-- # A CHECK makes a column known not null only when it's enforced, not
-- # deferrable, and exactly "column IS NOT NULL". It can be on the column or
-- # the table (B), and the name can be qualified or quoted. C is deferrable,
-- # D and E are only checked together, and F is the opposite, so they can be
-- # NULL.
/* include t */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate A, B, C, D, E, F from step 1

/* include t */
/* extensions V001-01 */
EXPLAIN SELECT t.* FROM t;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate A, B, C, D, E, F from step 1

CREATE TABLE "q r" ("s t" INT CHECK ("s t" IS NOT NULL));
/* extensions V001-01 */
EXPLAIN SELECT * FROM "q r";
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of "q r"
-- STEP: 2 DESCRIPTION: Calculate "s t" from step 1

-- # A result column that names the column is known not null too, and so is a
-- # renamed or qualified one, but an expression of it isn't.
/* include t */
/* extensions V001-01 */
EXPLAIN SELECT a, t.b AS y, c, d, f, a + 1 FROM t;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate A, Y, C, D, F, COL6 from step 1

/* include p */
/* extensions V001-01 */
EXPLAIN SELECT x, y FROM p WHERE id = 1;
-- STEP: 1 DESCRIPTION: Read P by its primary key where ID = 1
-- STEP: 2 DESCRIPTION: Calculate X, Y from step 1

CREATE TABLE "q r" ("s t" INT CHECK ("s t" IS NOT NULL));
/* extensions V001-01 */
EXPLAIN SELECT "s t" FROM "q r";
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of "q r"
-- STEP: 2 DESCRIPTION: Calculate "s t" from step 1

-- # The columns stay NOT NULL when the rows are found by a primary key lookup.
/* include p */
/* extensions V001-01 */
EXPLAIN SELECT * FROM p WHERE id = 1;
-- STEP: 1 DESCRIPTION: Read P by its primary key where ID = 1
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1

-- # A correlation name, with and without the primary key lookup.
/* include p */
/* extensions V001-01 */
EXPLAIN SELECT * FROM p AS d (i, j, k);
-- STEP: 1 DESCRIPTION: Read all of P
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as D
-- STEP: 3 DESCRIPTION: Calculate I, J, K from step 2

/* include p */
/* extensions V001-01 */
EXPLAIN SELECT * FROM p AS d (i, j, k) WHERE i = 1;
-- STEP: 1 DESCRIPTION: Read P by its primary key where I = 1
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as D
-- STEP: 3 DESCRIPTION: Calculate I, J, K from step 2

-- # Both sides of an INNER JOIN.
/* include p */
CREATE TABLE "q r" ("s t" INT CHECK ("s t" IS NOT NULL));
/* extensions V001-01 */
EXPLAIN SELECT * FROM p INNER JOIN "q r" ON id = "s t";
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of P
-- STEP: 2 DESCRIPTION: Read all of "q r"
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by "s t"
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: ID = "s t"
-- STEP: 5 DESCRIPTION: Calculate ID, X, Y, "s t" from step 4

-- # The CHECK only changes what a query knows about a column. The rows are
-- # stored and read the same way, including through a derived table.
/* include t */
SELECT * FROM (SELECT * FROM t) AS d;
SELECT * FROM t;
-- A: 1 B: 2 C: 3 D: 4 E: 5 F: NULL
-- A: 1 B: 2 C: 3 D: 4 E: 5 F: NULL

/* include p */
SELECT * FROM p WHERE id = 1;
-- ID: 1 X: 2 Y: NULL
