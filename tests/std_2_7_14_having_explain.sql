/* setup */
CREATE TABLE t (a INT, b INT);
INSERT INTO t (a, b) VALUES (1, 10);
INSERT INTO t (a, b) VALUES (1, 20);
INSERT INTO t (a, b) VALUES (2, 30);
INSERT INTO t (a, b) VALUES (3, NULL);
INSERT INTO t (a, b) VALUES (3, 40);
INSERT INTO t (a, b) VALUES (3, 50);

-- # HAVING keeps only the groups where the condition is TRUE
-- # (General Rules, 1).
/* extensions V001-01 */
EXPLAIN SELECT a, COUNT(*) FROM t GROUP BY a HAVING COUNT(*) > 1;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by A with a hash table, then sort the groups: A, COUNT(*)
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where COUNT(*) > 1
-- STEP: 4 DESCRIPTION: Calculate A, COL2 from step 3
