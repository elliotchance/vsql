/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT);
INSERT INTO t (id, x) VALUES (1, 10);
INSERT INTO t (id, x) VALUES (2, 20);
INSERT INTO t (id, x) VALUES (3, 30);

-- # EXPLAIN.
/* extensions V001-02 */
EXPLAIN DELETE FROM t AS u WHERE u.x = 10;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as U
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where U.X = 10

/* extensions V001-03 */
EXPLAIN UPDATE t u SET x = 1 WHERE u.id = 1;
-- STEP: 1 DESCRIPTION: Read T by its primary key where U.ID = 1
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as U
