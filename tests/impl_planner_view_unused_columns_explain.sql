/* setup */
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1);
INSERT INTO t VALUES (2);
CREATE VIEW v AS SELECT x, (SELECT 1 / (MIN(x) - 1) FROM t) AS c FROM t;
CREATE VIEW v2 AS SELECT x, c FROM v;
CREATE VIEW v3 AS SELECT DISTINCT x, (SELECT 1 / (MIN(x) - 1) FROM t) AS c FROM t;

/* extensions V001-01 */
EXPLAIN SELECT x FROM v;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate X from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V
-- STEP: 4 DESCRIPTION: Calculate X from step 3

/* extensions V001-01 */
EXPLAIN SELECT 1 AS k FROM v;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate no columns from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V
-- STEP: 4 DESCRIPTION: Calculate K from step 3

/* extensions V001-01 */
EXPLAIN SELECT x, ROW_NUMBER() OVER (ORDER BY x DESC) AS n FROM v;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate X from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as V
-- STEP: 4 DESCRIPTION: Number the rows of step 3 for ROW_NUMBER() OVER (ORDER BY X DESC)
-- STEP: 5 DESCRIPTION: Calculate X, N from step 4
