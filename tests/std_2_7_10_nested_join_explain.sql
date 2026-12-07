/* setup */
CREATE TABLE t1 (a INT);
INSERT INTO t1 (a) VALUES (1);
INSERT INTO t1 (a) VALUES (2);
INSERT INTO t1 (a) VALUES (3);
CREATE TABLE t2 (x INT);
INSERT INTO t2 (x) VALUES (1);
INSERT INTO t2 (x) VALUES (2);
CREATE TABLE t3 (y INT);
INSERT INTO t3 (y) VALUES (1);
INSERT INTO t3 (y) VALUES (3);

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 LEFT JOIN t2 ON a = x LEFT JOIN t3 ON a = y;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by X
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: A = X
-- STEP: 5 DESCRIPTION: Read all of T3
-- STEP: 6 DESCRIPTION: Build a hash table of step 5 by Y
-- STEP: 7 DESCRIPTION: LEFT join step 4 to the hash table of step 6: A = Y
-- STEP: 8 DESCRIPTION: Calculate A, X, Y from step 7
