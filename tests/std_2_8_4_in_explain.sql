-- # Columns, in the value or the list. A row is only selected when the result
-- # is TRUE, so a NULL in a NOT IN list selects nothing.
/* define t */
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (1);
INSERT INTO t (x) VALUES (2);
INSERT INTO t (x) VALUES (3);
INSERT INTO t (x) VALUES (NULL);

/* include t */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t WHERE x IN (1, 3);
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IN (1, 3)
-- STEP: 3 DESCRIPTION: Calculate X from step 2
