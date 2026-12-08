/* setup */
CREATE TABLE t (x INTEGER, y INTEGER, z INTEGER);
INSERT INTO t (x, y, z) VALUES (1, 30, 200);
INSERT INTO t (x, y, z) VALUES (2, 10, 300);
INSERT INTO t (x, y, z) VALUES (3, 20, 100);

-- # EXPLAIN shows the sort by the alias, after any NEXT VALUE FOR is evaluated.
CREATE SEQUENCE seq;
/* extensions V001-01 */
EXPLAIN SELECT NEXT VALUE FOR seq AS n FROM t ORDER BY n;
-- msg: CREATE SEQUENCE 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: SEQUENCE VALUES (NEXT VALUE FOR SEQ) of step 1
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by N ASC
-- STEP: 4 DESCRIPTION: Calculate N from step 3

/* extensions V001-01 */
EXPLAIN SELECT y + 1 AS a FROM t ORDER BY a;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by A ASC
-- STEP: 3 DESCRIPTION: Calculate A from step 2
