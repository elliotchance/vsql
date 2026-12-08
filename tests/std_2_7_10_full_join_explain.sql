-- # ISO/IEC 9075-2:2023, 7.10, <joined table>, General Rules, 5.d
/* setup */
CREATE TABLE t1 (f1 INT, f2 INT);
INSERT INTO t1 (f1, f2) VALUES (123, 1);
INSERT INTO t1 (f1, f2) VALUES (456, 2);
INSERT INTO t1 (f1, f2) VALUES (789, 3);
CREATE TABLE t2 (f3 INT, f4 INT);
INSERT INTO t2 (f3, f4) VALUES (123, 5);
INSERT INTO t2 (f3, f4) VALUES (345, 7);
INSERT INTO t2 (f3, f4) VALUES (789, 6);
INSERT INTO t2 (f3, f4) VALUES (NULL, 8);
CREATE TABLE t0 (f5 INT);

/* define k */
CREATE TABLE k1 (id INT PRIMARY KEY, a INT NOT NULL);
CREATE TABLE k2 (id INT PRIMARY KEY, b INT NOT NULL);
INSERT INTO k1 (id, a) VALUES (1, 10);
INSERT INTO k1 (id, a) VALUES (2, 20);
INSERT INTO k2 (id, b) VALUES (2, 200);
INSERT INTO k2 (id, b) VALUES (3, 300);

/* define u */
CREATE TABLE u1 (x INT, a INT);
CREATE TABLE u2 (x INT, b INT);
INSERT INTO u1 (x, a) VALUES (1, 10);
INSERT INTO u1 (x, a) VALUES (2, 20);
INSERT INTO u1 (x, a) VALUES (NULL, 30);
INSERT INTO u2 (x, b) VALUES (1, 100);
INSERT INTO u2 (x, b) VALUES (3, 300);
INSERT INTO u2 (x, b) VALUES (NULL, 400);

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 FULL JOIN t2 ON f1 = f3;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by F3
-- STEP: 4 DESCRIPTION: FULL join step 1 to the hash table of step 3: F1 = F3
-- STEP: 5 DESCRIPTION: Calculate F1, F2, F3, F4 from step 4

/* include k */
/* extensions V001-01 */
EXPLAIN SELECT * FROM k1 FULL JOIN k2 ON k1.id = k2.id;
-- STEP: 1 DESCRIPTION: Read all of K1
-- STEP: 2 DESCRIPTION: Read all of K2
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by K2.ID
-- STEP: 4 DESCRIPTION: FULL join step 1 to the hash table of step 3: K1.ID = K2.ID
-- STEP: 5 DESCRIPTION: Calculate ID, A, ID, B from step 4

/* include k */
/* extensions V001-01 */
EXPLAIN SELECT * FROM k1 FULL JOIN k2 ON k1.id = k2.id WHERE k1.id = 1;
-- STEP: 1 DESCRIPTION: Read all of K1
-- STEP: 2 DESCRIPTION: Read all of K2
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by K2.ID
-- STEP: 4 DESCRIPTION: FULL join step 1 to the hash table of step 3: K1.ID = K2.ID
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where K1.ID = 1
-- STEP: 6 DESCRIPTION: Calculate ID, A, ID, B from step 5

/* include k */
/* extensions V001-01 */
EXPLAIN SELECT * FROM k1 FULL JOIN k2 USING (id);
-- STEP: 1 DESCRIPTION: Read all of K1
-- STEP: 2 DESCRIPTION: Read all of K2
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by ":memory:".PUBLIC.K2.ID
-- STEP: 4 DESCRIPTION: FULL join step 1 to the hash table of step 3: ":memory:".PUBLIC.K1.ID = ":memory:".PUBLIC.K2.ID
-- STEP: 5 DESCRIPTION: Calculate ID, A, B from step 4

/* include k */
/* include u */
/* extensions V001-01 */
EXPLAIN SELECT * FROM k1 FULL JOIN u2 ON TRUE FULL JOIN k2 USING (b);
-- STEP: 1 DESCRIPTION: Read all of K1
-- STEP: 2 DESCRIPTION: Read all of U2
-- STEP: 3 DESCRIPTION: FULL join step 1 to step 2 on TRUE
-- STEP: 4 DESCRIPTION: Read all of K2
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by ":memory:".PUBLIC.K2.B
-- STEP: 6 DESCRIPTION: FULL join step 3 to the hash table of step 5: ":memory:".PUBLIC.U2.B = ":memory:".PUBLIC.K2.B
-- STEP: 7 DESCRIPTION: Calculate B, ID, A, X, ID from step 6

-- # A FULL join in a subquery.
/* extensions V001-01 */
EXPLAIN SELECT * FROM t0 WHERE EXISTS (SELECT * FROM t1 FULL JOIN t2 ON f1 = f3);
-- STEP: 1 DESCRIPTION: Read all of T0
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where EXISTS (SELECT * FROM T1 FULL JOIN T2 ON F1 = F3)
-- STEP: 3 DESCRIPTION: Calculate F5 from step 2
