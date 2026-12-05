-- # The WHERE clause of a join is applied to the joined rows, but it can still
-- # use the PRIMARY KEY (or an index) of a table to read only the rows that it
-- # can be true for, like it does for a single table (see
-- # impl_planner_primary_key_range.sql). That's only for a table that's never
-- # NULL-extended: either side of an INNER JOIN, the left side of a LEFT JOIN
-- # and the right side of a RIGHT JOIN. Leaving out a row of the other side
-- # would NULL-extend a row that should have been joined instead.

/* setup */
CREATE TABLE a (id INT PRIMARY KEY, x INT);
CREATE TABLE b (id INT PRIMARY KEY, x INT);
CREATE TABLE c (id INT PRIMARY KEY, x INT);
INSERT INTO a (id, x) VALUES (1, 10), (2, 20), (3, 30), (4, NULL);
INSERT INTO b (id, x) VALUES (10, 1), (20, 2), (40, 4);
INSERT INTO c (id, x) VALUES (1, 100), (2, 200), (3, 300);

/* extensions V001-01 */
EXPLAIN SELECT a.id, b.id FROM a JOIN b ON b.id = a.x WHERE a.id BETWEEN 2 AND 3;
EXPLAIN SELECT a.id, b.id FROM a LEFT JOIN b ON b.x = a.id WHERE a.id = 1 AND b.id = 10;
EXPLAIN SELECT a.id, b.id FROM b RIGHT JOIN a ON b.x = a.id WHERE a.id = 1 AND b.id = 10;
EXPLAIN SELECT a.id, b.id, c.id FROM a LEFT JOIN b ON b.x = a.id JOIN c ON c.x = a.x WHERE a.id < 3 AND b.id > 5 AND c.id = 1;
-- STEP: 1 DESCRIPTION: Read A by its primary key where A.ID >= 2 AND A.ID <= 3
-- STEP: 2 DESCRIPTION: Read B by its primary key where B.ID = A.X
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of B found by its primary key where B.ID = A.X
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where A.ID BETWEEN 2 AND 3
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4
-- STEP: 1 DESCRIPTION: Read A by its primary key where A.ID = 1
-- STEP: 2 DESCRIPTION: Read all of B
-- STEP: 3 DESCRIPTION: LEFT join step 1 to step 2 on B.X = A.ID
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where A.ID = 1 AND B.ID = 10
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4
-- STEP: 1 DESCRIPTION: Read all of B
-- STEP: 2 DESCRIPTION: Read A by its primary key where A.ID = 1
-- STEP: 3 DESCRIPTION: RIGHT join step 1 to step 2 on B.X = A.ID
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where A.ID = 1 AND B.ID = 10
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4
-- STEP: 1 DESCRIPTION: Read A by its primary key where A.ID < 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where A.ID < 3
-- STEP: 3 DESCRIPTION: Read all of B
-- STEP: 4 DESCRIPTION: LEFT join step 2 to step 3 on B.X = A.ID
-- STEP: 5 DESCRIPTION: Read C by its primary key where C.ID = 1
-- STEP: 6 DESCRIPTION: INNER join step 4 to step 5 on C.X = A.X
-- STEP: 7 DESCRIPTION: Keep the rows of step 6 where A.ID < 3 AND B.ID > 5 AND C.ID = 1
-- STEP: 8 DESCRIPTION: Calculate ID, ID, ID from step 7

SELECT a.id, b.id FROM a JOIN b ON b.id = a.x WHERE a.id BETWEEN 2 AND 3;
SELECT a.id, b.id FROM a LEFT JOIN b ON b.x = a.id WHERE a.id >= 3 AND (b.id = 10 OR b.id IS NULL);
SELECT a.id, b.id FROM b RIGHT JOIN a ON b.x = a.id WHERE a.id <= 2 AND (b.id = 20 OR b.id IS NULL);
-- ID: 2 ID: 20
-- ID: 3 ID: NULL
-- ID: 2 ID: 20
