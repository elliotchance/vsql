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

SELECT a.id, b.id FROM a JOIN b ON b.id = a.x WHERE a.id BETWEEN 2 AND 3;
SELECT a.id, b.id FROM a LEFT JOIN b ON b.x = a.id WHERE a.id >= 3 AND (b.id = 10 OR b.id IS NULL);
SELECT a.id, b.id FROM b RIGHT JOIN a ON b.x = a.id WHERE a.id <= 2 AND (b.id = 20 OR b.id IS NULL);
-- ID: 2 ID: 20
-- ID: 3 ID: NULL
-- ID: 2 ID: 20
