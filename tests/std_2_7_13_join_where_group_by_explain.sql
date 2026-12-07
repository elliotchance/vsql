/* setup */
CREATE TABLE t1 (id INT NOT NULL, x INT, PRIMARY KEY (id));
INSERT INTO t1 (id, x) VALUES (1, 10);
INSERT INTO t1 (id, x) VALUES (2, 20);
INSERT INTO t1 (id, x) VALUES (3, 30);
CREATE TABLE t2 (t1_id INT, y INT);
INSERT INTO t2 (t1_id, y) VALUES (1, 100);
INSERT INTO t2 (t1_id, y) VALUES (2, 200);
INSERT INTO t2 (t1_id, y) VALUES (2, 300);
INSERT INTO t2 (t1_id, y) VALUES (4, 400);

/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 JOIN t2 ON t1.id = t2.t1_id WHERE id = 2;
-- STEP: 1 DESCRIPTION: Read T1 by its primary key where ID = 2
-- STEP: 2 DESCRIPTION: Read all of T2
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by T2.T1_ID
-- STEP: 4 DESCRIPTION: INNER join step 1 to the hash table of step 3: T1.ID = T2.T1_ID
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID = 2
-- STEP: 6 DESCRIPTION: Calculate ID, X, T1_ID, Y from step 5
