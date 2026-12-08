/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 100), (2, 20, 200);

/* extensions V001-01 V002-01 V002-03 */
CREATE INDEX IF NOT EXISTS t_x ON t (x);
EXPLAIN SELECT * FROM t WHERE x = 10;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 10
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1

-- # The existing index is kept: the new definition isn't compared with it, or
-- # checked.
/* extensions V001-01 V002-01 V002-03 */
CREATE INDEX t_x ON t (x);
CREATE INDEX IF NOT EXISTS t_x ON t (y);
CREATE INDEX IF NOT EXISTS t_x ON t (nosuch, nosuch);
EXPLAIN SELECT * FROM t WHERE y = 100;
EXPLAIN SELECT * FROM t WHERE x = 10;
-- msg: CREATE INDEX 1
-- msg: CREATE INDEX 0
-- msg: CREATE INDEX 0
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 100
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 10
-- STEP: 2 DESCRIPTION: Calculate ID, X, Y from step 1
