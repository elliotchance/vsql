/* setup */
CREATE TABLE t (a INT, b VARCHAR(10), c DOUBLE PRECISION);
INSERT INTO t (a, b, c) VALUES (1, 'x', 1.5);
INSERT INTO t (a, b, c) VALUES (2, 'y', 2.5);
INSERT INTO t (a, b, c) VALUES (1, 'x', 3.5);
INSERT INTO t (a, b, c) VALUES (NULL, 'y', NULL);
INSERT INTO t (a, b, c) VALUES (NULL, NULL, NULL);
INSERT INTO t (a, b, c) VALUES (2, NULL, 1.5);
INSERT INTO t (a, b, c) VALUES (NULL, NULL, 3.5);

-- # DISTINCT happens before ORDER BY.
/* extensions V001-01 */
EXPLAIN SELECT DISTINCT a FROM t ORDER BY a;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Remove the duplicate rows of step 1
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by A ASC
-- STEP: 4 DESCRIPTION: Calculate A from step 3
