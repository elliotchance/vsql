/* setup */
CREATE TABLE t1 (f1 INT, f2 INT);
INSERT INTO t1 (f1, f2) VALUES (123, 1);
INSERT INTO t1 (f1, f2) VALUES (456, 2);
INSERT INTO t1 (f1, f2) VALUES (789, 3);
INSERT INTO t1 (f1, f2) VALUES (234, 4);
CREATE TABLE t2 (f3 INT, f4 INT);
INSERT INTO t2 (f3, f4) VALUES (123, 5);
INSERT INTO t2 (f3, f4) VALUES (789, 6);
INSERT INTO t2 (f3, f4) VALUES (345, 7);

-- # When every right row has a match, RIGHT JOIN gives the same rows as an
-- # inner join.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 RIGHT JOIN t2 ON TRUE;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: RIGHT join step 2 to step 1 on TRUE
-- STEP: 4 DESCRIPTION: Calculate F1, F2, F3, F4 from step 3

-- # A right row with no match is still kept once, with NULLs for the columns
-- # of the left table (General Rules, 4.i.ii). vsql sorts the NULLs first.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 RIGHT JOIN t2 ON f1 = f3;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: Build a hash table of step 1 by F1
-- STEP: 4 DESCRIPTION: RIGHT join step 2 to the hash table of step 3: F1 = F3
-- STEP: 5 DESCRIPTION: Calculate F1, F2, F3, F4 from step 4

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 RIGHT JOIN t2 ON f1 = f3 ORDER BY f1, f3 DESC;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: Build a hash table of step 1 by F1
-- STEP: 4 DESCRIPTION: RIGHT join step 2 to the hash table of step 3: F1 = F3
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by F1 ASC, F3 DESC
-- STEP: 6 DESCRIPTION: Calculate F1, F2, F3, F4 from step 5

-- # OUTER is optional. With a condition other than equality, no F1 is greater
-- # than 789, so that's the row that gets NULLs.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 RIGHT OUTER JOIN t2 ON TRUE;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: RIGHT join step 2 to step 1 on TRUE
-- STEP: 4 DESCRIPTION: Calculate F1, F2, F3, F4 from step 3

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 RIGHT JOIN t2 ON f1 > f3;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: RIGHT join step 2 to step 1 on F1 > F3
-- STEP: 4 DESCRIPTION: Calculate F1, F2, F3, F4 from step 3
