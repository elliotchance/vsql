/* setup */
CREATE TABLE t1 (a INT, b INT);
CREATE TABLE t2 (c INT, d INT);
INSERT INTO t1 VALUES (1, 10), (2, 20), (3, 30);
INSERT INTO t2 VALUES (1, 100), (2, 200), (4, 400);

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 JOIN t2 ON a = c WHERE b > 10 AND d < 300;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B > 10
-- STEP: 3 DESCRIPTION: Read all of T2
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where D < 300
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by C
-- STEP: 6 DESCRIPTION: INNER join step 2 to the hash table of step 5: A = C
-- STEP: 7 DESCRIPTION: Keep the rows of step 6 where B > 10 AND D < 300
-- STEP: 8 DESCRIPTION: Calculate A, B, C, D from step 7

-- # Each table has 3 rows, and the factors keep 2 of each (steps 2 and 4), so
-- # the join reads 2 rows of each instead of 3. The WHERE after the join is
-- # applied to the joined rows again. A factor that uses both tables filters
-- # only after the join.
SELECT * FROM t1 JOIN t2 ON a = c WHERE b > 10 AND d < 300;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
SELECT * FROM t1 JOIN t2 ON a = c WHERE b + d > 0;
SELECT step, operator, actual_rows, actual_loops FROM vsql.last_explain;
-- A: 2 B: 20 C: 2 D: 200
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: SCAN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 5 OPERATOR: HASH_BUILD ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 6 OPERATOR: HASH_JOIN ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- STEP: 7 OPERATOR: FILTER ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- STEP: 8 OPERATOR: PROJECT ACTUAL_ROWS: 1 ACTUAL_LOOPS: 1
-- A: 1 B: 10 C: 1 D: 100
-- A: 2 B: 20 C: 2 D: 200
-- STEP: 1 OPERATOR: SCAN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- STEP: 2 OPERATOR: SCAN ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- STEP: 3 OPERATOR: HASH_BUILD ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1
-- STEP: 4 OPERATOR: HASH_JOIN ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 5 OPERATOR: FILTER ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1
-- STEP: 6 OPERATOR: PROJECT ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1

-- # A factor that uses both tables, or an OR of the two tables, is only after
-- # the join.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 JOIN t2 ON a = c WHERE b + d > 0 AND (b = 10 OR d = 200);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by C
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: A = C
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where B + D > 0 AND (B = 10 OR D = 200)
-- STEP: 6 DESCRIPTION: Calculate A, B, C, D from step 5

-- # The side of an outer join that is NULL-extended is not filtered, because a
-- # row that the factor is false for still makes a NULL-extended row.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 LEFT JOIN t2 ON a = c WHERE b > 10 AND d IS NULL;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B > 10
-- STEP: 3 DESCRIPTION: Read all of T2
-- STEP: 4 DESCRIPTION: Build a hash table of step 3 by C
-- STEP: 5 DESCRIPTION: LEFT join step 2 to the hash table of step 4: A = C
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where B > 10 AND D IS NULL
-- STEP: 7 DESCRIPTION: Calculate A, B, C, D from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 RIGHT JOIN t2 ON a = c WHERE b IS NULL AND d > 100;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where D > 100
-- STEP: 4 DESCRIPTION: Build a hash table of step 1 by A
-- STEP: 5 DESCRIPTION: RIGHT join step 3 to the hash table of step 4: A = C
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where B IS NULL AND D > 100
-- STEP: 7 DESCRIPTION: Calculate A, B, C, D from step 6

-- # A factor with a subquery, or without a column, is only after the join.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 JOIN t2 ON a = c WHERE b IN (SELECT d / 10 FROM t2) AND 1 = 1;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by C
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: A = C
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where B IN (SELECT D / 10 FROM T2) AND TRUE
-- STEP: 6 DESCRIPTION: Calculate A, B, C, D from step 5

-- # A comma is a join too.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1, t2 WHERE b > 10;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B > 10
-- STEP: 3 DESCRIPTION: Read all of T2
-- STEP: 4 DESCRIPTION: INNER join step 2 to step 3 on TRUE
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where B > 10
-- STEP: 6 DESCRIPTION: Calculate A, B, C, D from step 5

-- # The query of a view in a join applies the factors before it calculates its
-- # select list.
CREATE VIEW jv AS SELECT a, b, a * b AS q FROM t1;
SELECT jv.a, jv.q, t2.d FROM jv JOIN t2 ON jv.a = t2.c WHERE jv.b = 20;
SELECT step, description FROM vsql.last_explain;
-- msg: CREATE VIEW 1
-- A: 2 Q: 40 D: 200
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B = 20
-- STEP: 3 DESCRIPTION: Calculate A, B, Q from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as JV
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where JV.B = 20
-- STEP: 6 DESCRIPTION: Read all of T2
-- STEP: 7 DESCRIPTION: Build a hash table of step 6 by T2.C
-- STEP: 8 DESCRIPTION: INNER join step 5 to the hash table of step 7: JV.A = T2.C
-- STEP: 9 DESCRIPTION: Keep the rows of step 8 where JV.B = 20
-- STEP: 10 DESCRIPTION: Calculate A, Q, D from step 9
