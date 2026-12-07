-- # ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 10
/* setup */
CREATE TABLE t (x INTEGER, a INTEGER);
CREATE TABLE u (x INTEGER, b INTEGER);
INSERT INTO t (x, a) VALUES (1, 10);
INSERT INTO t (x, a) VALUES (2, 20);
INSERT INTO t (x, a) VALUES (NULL, 30);
INSERT INTO u (x, b) VALUES (1, 100);
INSERT INTO u (x, b) VALUES (3, 300);
INSERT INTO u (x, b) VALUES (NULL, 400);

/* define nn1 */
CREATE TABLE nn1 (k INTEGER NOT NULL, c INTEGER NOT NULL);
CREATE TABLE nu (k INTEGER, d INTEGER);

/* extensions V001-01 */
EXPLAIN SELECT * FROM t JOIN u USING (x);
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Read all of U
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by ":memory:".PUBLIC.U.X
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: ":memory:".PUBLIC.T.X = ":memory:".PUBLIC.U.X
-- STEP: 5 DESCRIPTION: Calculate X, A, B from step 4

/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE EXISTS (SELECT * FROM u AS p JOIN u AS q USING (x, b));
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM U AS P INNER JOIN U AS Q USING (X, B))
-- STEP: 3 DESCRIPTION: Calculate X, A from step 2

-- # ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 14.c
-- # The common column is NOT NULL when a side that the join never fills with
-- # NULLs has it NOT NULL. Other NOT NULL columns of a side that an outer
-- # join can fill with NULLs become nullable.
/* include nn1 */
/* extensions V001-01 */
EXPLAIN SELECT nu.d FROM nu JOIN nn1 USING (k);
-- STEP: 1 DESCRIPTION: Read all of NU
-- STEP: 2 DESCRIPTION: Read all of NN1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by ":memory:".PUBLIC.NN1.K
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: ":memory:".PUBLIC.NU.K = ":memory:".PUBLIC.NN1.K
-- STEP: 5 DESCRIPTION: Calculate D from step 4

/* include nn1 */
/* extensions V001-01 */
EXPLAIN SELECT nu.d FROM nu LEFT JOIN nn1 USING (k);
-- STEP: 1 DESCRIPTION: Read all of NU
-- STEP: 2 DESCRIPTION: Read all of NN1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by ":memory:".PUBLIC.NN1.K
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: ":memory:".PUBLIC.NU.K = ":memory:".PUBLIC.NN1.K
-- STEP: 5 DESCRIPTION: Calculate D from step 4

/* include nn1 */
/* extensions V001-01 */
EXPLAIN SELECT nu.d FROM nn1 LEFT JOIN nu USING (k);
-- STEP: 1 DESCRIPTION: Read all of NN1
-- STEP: 2 DESCRIPTION: Read all of NU
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by ":memory:".PUBLIC.NU.K
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: ":memory:".PUBLIC.NN1.K = ":memory:".PUBLIC.NU.K
-- STEP: 5 DESCRIPTION: Calculate D from step 4

/* include nn1 */
/* extensions V001-01 */
EXPLAIN SELECT nu.d FROM nu RIGHT JOIN nn1 USING (k);
-- STEP: 1 DESCRIPTION: Read all of NU
-- STEP: 2 DESCRIPTION: Read all of NN1
-- STEP: 3 DESCRIPTION: Build a hash table of step 1 by ":memory:".PUBLIC.NU.K
-- STEP: 4 DESCRIPTION: RIGHT join step 2 to the hash table of step 3: ":memory:".PUBLIC.NU.K = ":memory:".PUBLIC.NN1.K
-- STEP: 5 DESCRIPTION: Calculate D from step 4

/* include nn1 */
/* extensions V001-01 */
EXPLAIN SELECT nu.d FROM nn1 RIGHT JOIN nu USING (k);
-- STEP: 1 DESCRIPTION: Read all of NN1
-- STEP: 2 DESCRIPTION: Read all of NU
-- STEP: 3 DESCRIPTION: Build a hash table of step 1 by ":memory:".PUBLIC.NN1.K
-- STEP: 4 DESCRIPTION: RIGHT join step 2 to the hash table of step 3: ":memory:".PUBLIC.NN1.K = ":memory:".PUBLIC.NU.K
-- STEP: 5 DESCRIPTION: Calculate D from step 4

-- # A NOT NULL column becomes nullable once a left join can fill it with
-- # NULLs, so the left side of a later USING can already be NULL.
/* include nn1 */
CREATE TABLE nn3 (k INTEGER NOT NULL);
/* extensions V001-01 */
EXPLAIN SELECT nu.d FROM nu LEFT JOIN nn1 ON nu.k = nn1.k LEFT JOIN nn3 ON nn1.k = nn3.k;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of NU
-- STEP: 2 DESCRIPTION: Read all of NN1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by NN1.K
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: NU.K = NN1.K
-- STEP: 5 DESCRIPTION: Read all of NN3
-- STEP: 6 DESCRIPTION: Build a hash table of step 5 by NN3.K
-- STEP: 7 DESCRIPTION: LEFT join step 4 to the hash table of step 6: NN1.K = NN3.K
-- STEP: 8 DESCRIPTION: Calculate D from step 7

/* include nn1 */
CREATE TABLE nn2 (k INTEGER NOT NULL, c INTEGER NOT NULL);
/* extensions V001-01 */
EXPLAIN SELECT nu.d FROM nu LEFT JOIN nn1 ON nu.k = nn1.k LEFT JOIN nn2 USING (c);
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of NU
-- STEP: 2 DESCRIPTION: Read all of NN1
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by NN1.K
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: NU.K = NN1.K
-- STEP: 5 DESCRIPTION: Read all of NN2
-- STEP: 6 DESCRIPTION: Build a hash table of step 5 by ":memory:".PUBLIC.NN2.C
-- STEP: 7 DESCRIPTION: LEFT join step 4 to the hash table of step 6: ":memory:".PUBLIC.NN1.C = ":memory:".PUBLIC.NN2.C
-- STEP: 8 DESCRIPTION: Calculate D from step 7
