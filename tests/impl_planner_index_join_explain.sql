/* setup */
CREATE TABLE a (id INT PRIMARY KEY, x VARCHAR(10), y INT);
CREATE TABLE b (id INT PRIMARY KEY, x VARCHAR(10), y INT, z DOUBLE PRECISION);
INSERT INTO a (id, x, y) VALUES (1, 'b', 5), (2, 'a', NULL), (3, 'c', 1), (4, NULL, 2), (5, 'b', 3);
INSERT INTO b (id, x, y, z) VALUES (10, 'b', 1, 1.5), (11, 'a', 2, 2), (12, 'b', 3, 3), (13, NULL, 4, 4), (14, 'd', 5, 5);

/* extensions V001-01 V002-01 */
CREATE INDEX b_x ON b (x);
EXPLAIN SELECT a.id, b.id FROM a JOIN b ON b.x = a.x;
EXPLAIN SELECT a.id, b.id FROM a LEFT JOIN b ON a.x = b.x;
EXPLAIN SELECT a.id, b.id FROM b RIGHT JOIN a ON b.x = a.x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read B by index B_X where B.X = A.X
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of B found by index B_X where B.X = A.X
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read B by index B_X where B.X = A.X
-- STEP: 3 DESCRIPTION: LEFT join each row of step 1 to the rows of B found by index B_X where A.X = B.X
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3
-- STEP: 1 DESCRIPTION: Read B by index B_X where B.X = A.X
-- STEP: 2 DESCRIPTION: Read all of A
-- STEP: 3 DESCRIPTION: RIGHT join each row of step 2 to the rows of B found by index B_X where B.X = A.X
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3

-- # The PRIMARY KEY.
/* extensions V001-01 */
EXPLAIN SELECT a.id, b.x FROM a JOIN b ON b.id = a.y + 9;
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read B by its primary key where B.ID = A.Y + 9
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of B found by its primary key where B.ID = A.Y + 9
-- STEP: 4 DESCRIPTION: Calculate ID, X from step 3

-- # A value that's the same for every row can also be used.
/* extensions V001-01 V002-01 */
CREATE INDEX b_x ON b (x);
EXPLAIN SELECT a.id, b.id FROM a JOIN b ON b.x = 'b';
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read B by index B_X where B.X = 'b'
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of B found by index B_X where B.X = 'b'
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3

-- # A correlation name, with or without new names for the columns.
/* extensions V001-01 V002-01 */
CREATE INDEX b_x ON b (x);
EXPLAIN SELECT a.id, c.id FROM a JOIN b AS c ON c.x = a.x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read B by index B_X where C.X = A.X
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as C
-- STEP: 4 DESCRIPTION: INNER join each row of step 1 to the rows of B found by index B_X where C.X = A.X
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4

-- # USING.
/* extensions V001-01 V002-01 */
CREATE INDEX b_x ON b (x);
EXPLAIN SELECT x, a.id, b.id FROM a JOIN b USING (x);
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read B by index B_X where ":memory:".PUBLIC.B.X = ":memory:".PUBLIC.A.X
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of B found by index B_X where ":memory:".PUBLIC.A.X = ":memory:".PUBLIC.B.X
-- STEP: 4 DESCRIPTION: Calculate X, ID, ID from step 3

-- # The leading columns of an index, then a range.
/* extensions V001-01 V002-01 */
CREATE INDEX b_x_y ON b (x, y DESC);
CREATE INDEX b_y ON b (y);
EXPLAIN SELECT a.id, b.id FROM a JOIN b ON b.x = a.x AND b.y >= a.y;
EXPLAIN SELECT a.id, b.id FROM a JOIN b ON b.y > a.y AND b.y <= a.y + 2;
-- msg: CREATE INDEX 1
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read B by index B_X_Y where B.X = A.X AND B.Y >= A.Y
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of B found by index B_X_Y where B.X = A.X AND B.Y >= A.Y
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read B by index B_Y where B.Y > A.Y AND B.Y <= A.Y + 2
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of B found by index B_Y where B.Y > A.Y AND B.Y <= A.Y + 2
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3

-- # An index isn't used when the join condition has an OR, compares the inner
-- # side with itself, or the inner side isn't a table.
/* extensions V001-01 V002-01 */
CREATE INDEX b_x ON b (x);
EXPLAIN SELECT a.id, b.id FROM a JOIN b ON b.x = a.x OR b.id = 10;
EXPLAIN SELECT a.id, b.id FROM a JOIN b ON b.x = b.x;
EXPLAIN SELECT a.id, d.id FROM a JOIN (SELECT * FROM b) AS d ON d.x = a.x;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on B.X = A.X OR B.ID = 10
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: INNER join step 1 to step 2 on B.X = B.X
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3
-- STEP: 1 DESCRIPTION: Read all of A
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: Calculate ID, X, Y, Z from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as D
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by D.X
-- STEP: 6 DESCRIPTION: INNER join step 1 to the hash table of step 5: D.X = A.X
-- STEP: 7 DESCRIPTION: Calculate ID, ID from step 6
