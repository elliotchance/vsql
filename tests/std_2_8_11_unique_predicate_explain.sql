/* setup */
CREATE TABLE t1 (x INT, y VARCHAR(10));
INSERT INTO t1 (x, y) VALUES (1, 'a'), (2, 'a'), (3, NULL), (3, NULL);

/* define t2 */
CREATE TABLE t2 (x INT);

/* include t2 */
/* extensions V001-01 */
EXPLAIN SELECT * FROM t1 WHERE NOT UNIQUE (SELECT x FROM t2 WHERE x > 1);
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NOT UNIQUE (SELECT X FROM T2 WHERE X > 1)
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2
