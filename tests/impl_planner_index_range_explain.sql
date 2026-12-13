/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x VARCHAR(10), y INT);
INSERT INTO t (id, x, y) VALUES (1, 'b', 5), (2, 'a', NULL), (3, 'c', 1), (4, 'b', 2), (5, NULL, 3), (6, 'a b', 4);

/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT * FROM t WHERE x = 'b';
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b'
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

-- # Each leading column compared with = narrows the range, then a range of the
-- # next column. A condition on a later column alone can't use the index.
/* extensions V001-01 V002-01 */
CREATE INDEX t_xy ON t (x, y DESC);
EXPLAIN SELECT * FROM t WHERE y = 2;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 2
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y from step 2

-- # The PRIMARY KEY or index with the most leading columns compared with = is
-- # used, then a range of the next column. The PRIMARY KEY is used when they're
-- # the same, then the index that's first by name.
/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
CREATE INDEX t_xy ON t (x, y);
CREATE INDEX t_y ON t (y);
CREATE INDEX t_y2 ON t (y);
EXPLAIN SELECT id FROM t WHERE id = 1 AND x = 'b';
EXPLAIN SELECT id FROM t WHERE id > 1 AND x = 'b';
EXPLAIN SELECT id FROM t WHERE x = 'b' AND y > 1;
EXPLAIN SELECT id FROM t WHERE x = 'b' AND y = 1;
EXPLAIN SELECT id FROM t WHERE x > 'b' AND y = 1;
EXPLAIN SELECT id FROM t WHERE x > 'b' AND y > 1;
-- msg: CREATE INDEX 1
-- msg: CREATE INDEX 1
-- msg: CREATE INDEX 1
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID = 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID > 1 AND X = 'b'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X = 'b' AND Y > 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b' AND Y > 1
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_XY where X = 'b' AND Y = 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'b' AND Y = 1
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_Y where Y = 1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 'b'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where X > 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 'b' AND Y > 1
-- STEP: 3 DESCRIPTION: Calculate ID from step 2

-- # An OR of = on the same column reads a range of the index for each value.
/* extensions V001-01 V002-01 */
CREATE INDEX t_x ON t (x);
EXPLAIN SELECT id FROM t WHERE x = 'a' OR x = 'b';
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read T by index T_X where X = 'a' OR X = 'b'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 'a' OR X = 'b'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
