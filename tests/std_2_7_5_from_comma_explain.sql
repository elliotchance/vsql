/* setup */
CREATE TABLE t1 (a INT, x INT);
CREATE TABLE t2 (b INT, x INT);
CREATE TABLE t3 (c INT);
INSERT INTO t1 (a, x) VALUES (1, 10);
INSERT INTO t1 (a, x) VALUES (2, 20);
INSERT INTO t2 (b, x) VALUES (3, 10);
INSERT INTO t2 (b, x) VALUES (4, 40);
INSERT INTO t3 (c) VALUES (5);

-- # A comma is planned as an INNER JOIN ON TRUE.
/* extensions V001-01 */
EXPLAIN SELECT a FROM t1, t3;
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Read all of T3
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on TRUE
-- STEP: 4 DESCRIPTION: Calculate A from step 3
