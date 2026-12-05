-- # The AND factors of the WHERE that use only one table of a join filter the
-- # rows of that table before the join (see add_table_where_plan). The whole
-- # WHERE is still applied after the join.

/* setup */
CREATE TABLE t1 (a INT, b INT);
CREATE TABLE t2 (c INT, d INT);
INSERT INTO t1 VALUES (1, 10), (2, 20), (3, 30);
INSERT INTO t2 VALUES (1, 100), (2, 200), (4, 400);

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 JOIN t2 ON a = c WHERE b > 10 AND d < 300;
SELECT * FROM t1 JOIN t2 ON a = c WHERE b > 10 AND d < 300;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B > 10
-- STEP: 3 DESCRIPTION: Read all of T2
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where D < 300
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by C
-- STEP: 6 DESCRIPTION: INNER join step 2 to the hash table of step 5: A = C
-- STEP: 7 DESCRIPTION: Keep the rows of step 6 where B > 10 AND D < 300
-- STEP: 8 DESCRIPTION: Calculate A, B, C, D from step 7
-- A: 2 B: 20 C: 2 D: 200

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
SELECT * FROM t1 LEFT JOIN t2 ON a = c WHERE b > 10 AND d IS NULL;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B > 10
-- STEP: 3 DESCRIPTION: Read all of T2
-- STEP: 4 DESCRIPTION: Build a hash table of step 3 by C
-- STEP: 5 DESCRIPTION: LEFT join step 2 to the hash table of step 4: A = C
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where B > 10 AND D IS NULL
-- STEP: 7 DESCRIPTION: Calculate A, B, C, D from step 6
-- A: 3 B: 30 C: NULL D: NULL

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
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where B IN (SELECT D / 10 FROM T2) AND 1 = 1
-- STEP: 6 DESCRIPTION: Calculate A, B, C, D from step 5

-- # A factor that uses a column of an outer query is only after the join.
SELECT a, (SELECT COUNT(*) FROM t1 AS x JOIN t2 AS y ON x.a = y.c WHERE x.b > t1.b) AS n FROM t1;
-- A: 1 N: 1
-- A: 2 N: 0
-- A: 3 N: 0

-- # A comma is a join too.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1, t2 WHERE b > 10;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where B > 10
-- STEP: 3 DESCRIPTION: Read all of T2
-- STEP: 4 DESCRIPTION: INNER join step 2 to step 3 on TRUE
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where B > 10
-- STEP: 6 DESCRIPTION: Calculate A, B, C, D from step 5
