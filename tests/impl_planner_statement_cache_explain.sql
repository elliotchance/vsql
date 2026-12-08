-- # An index that's created after a statement first runs is used the next time.
/* extensions V001-01 V002-01 */
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (1), (2);
EXPLAIN SELECT x FROM t WHERE x = 2;
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT x FROM t WHERE x = 2;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 2
-- STEP: 3 DESCRIPTION: Calculate X from step 2
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 2
-- STEP: 2 DESCRIPTION: Calculate X from step 1
