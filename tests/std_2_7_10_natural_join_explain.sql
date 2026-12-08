-- # ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 10.b
/* setup */
CREATE TABLE t (x INTEGER, a INTEGER);
CREATE TABLE u (b INTEGER, x INTEGER);
INSERT INTO t (x, a) VALUES (1, 10);
INSERT INTO t (x, a) VALUES (2, 20);
INSERT INTO t (x, a) VALUES (NULL, 30);
INSERT INTO u (b, x) VALUES (100, 1);
INSERT INTO u (b, x) VALUES (300, 3);
INSERT INTO u (b, x) VALUES (400, NULL);

/* define p */
CREATE TABLE p (k INTEGER);
CREATE TABLE q (m INTEGER);
INSERT INTO p (k) VALUES (1);
INSERT INTO p (k) VALUES (2);
INSERT INTO q (m) VALUES (5);

/* define nn */
CREATE TABLE n1 (k INTEGER NOT NULL, s VARCHAR(10));
CREATE TABLE n2 (k INTEGER NOT NULL, s INTEGER);

-- # A common column of an inner join is known not null. It's whatever the
-- # preserved side's column is in an outer join.
/* include nn */
/* extensions V001-01 */
EXPLAIN SELECT * FROM n1 NATURAL JOIN (SELECT k FROM n2) AS d;
-- STEP: 1 DESCRIPTION: Read all of N1
-- STEP: 2 DESCRIPTION: Read all of N2
-- STEP: 3 DESCRIPTION: Calculate K from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as D
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by D.K
-- STEP: 6 DESCRIPTION: INNER join step 1 to the hash table of step 5: ":memory:".PUBLIC.N1.K = D.K
-- STEP: 7 DESCRIPTION: Calculate K, S from step 6

/* include nn */
/* extensions V001-01 */
EXPLAIN SELECT * FROM (SELECT CAST(k AS INTEGER) AS k FROM n2) AS d NATURAL LEFT JOIN n1;
-- STEP: 1 DESCRIPTION: Read all of N2
-- STEP: 2 DESCRIPTION: Calculate K from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as D
-- STEP: 4 DESCRIPTION: Read all of N1
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by ":memory:".PUBLIC.N1.K
-- STEP: 6 DESCRIPTION: LEFT join step 3 to the hash table of step 5: D.K = ":memory:".PUBLIC.N1.K
-- STEP: 7 DESCRIPTION: Calculate K, S from step 6

/* include nn */
/* extensions V001-01 */
EXPLAIN SELECT * FROM n1 NATURAL LEFT JOIN (SELECT CAST(k AS INTEGER) AS k FROM n2) AS d;
-- STEP: 1 DESCRIPTION: Read all of N1
-- STEP: 2 DESCRIPTION: Read all of N2
-- STEP: 3 DESCRIPTION: Calculate K from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as D
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by D.K
-- STEP: 6 DESCRIPTION: LEFT join step 1 to the hash table of step 5: ":memory:".PUBLIC.N1.K = D.K
-- STEP: 7 DESCRIPTION: Calculate K, S from step 6

-- # A NATURAL join in a subquery.
/* include p */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE EXISTS (SELECT * FROM p NATURAL LEFT JOIN q);
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM P NATURAL LEFT JOIN Q)
-- STEP: 3 DESCRIPTION: Calculate X, A from step 2
