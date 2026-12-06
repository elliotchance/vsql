-- # A correlated EXISTS with "inner column = outer column" reads the subquery
-- # one time, and finds the values of each outer row in a hash table. The
-- # result must be the same as evaluating the subquery for each row.
/* setup */
CREATE TABLE o (id INT, s VARCHAR(10), c CHAR(5), d DOUBLE PRECISION);
CREATE TABLE i (oid BIGINT, s CHAR(10), n NUMERIC(10, 2), q INT);
INSERT INTO o (id, s, c, d) VALUES (1, 'a', 'x', 1.5), (2, 'B', 'y', 2), (3, NULL, NULL, NULL), (4, 'd', 'z', 4);
INSERT INTO i (oid, s, n, q) VALUES (1, 'a', 1.5, 10), (2, 'b', 2, 20), (NULL, NULL, NULL, 30), (4, 'z', 4.25, 40), (4, 'x', 4, 5);

SELECT id FROM o WHERE EXISTS (SELECT * FROM i WHERE i.oid = o.id);
-- ID: 1
-- ID: 2
-- ID: 4

SELECT id FROM o WHERE NOT EXISTS (SELECT * FROM i WHERE o.id = i.oid);
-- ID: 3

-- # Strings compare with their case, and CHAR is padded.
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i WHERE i.s = o.s);
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i WHERE i.s = o.c);
-- ID: 1
-- ID: 1
-- ID: 4

-- # Numbers of different types, more than one equality, and conditions of the
-- # subquery only.
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i WHERE i.n = o.d);
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i WHERE i.oid = o.id AND i.n = o.d);
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i WHERE i.oid = o.id AND i.q > 15);
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i WHERE i.oid = o.id AND i.q < 10 AND 'x' = i.s);
-- ID: 1
-- ID: 2
-- ID: 4
-- ID: 1
-- ID: 2
-- ID: 4
-- ID: 2
-- ID: 4
-- ID: 4

-- # Other subqueries are evaluated for each row, such as with an aggregate
-- # function, an expression or a reference to the containing query that is
-- # not an equality.
SELECT id FROM o WHERE EXISTS (SELECT COUNT(*) FROM i WHERE i.oid = o.id);
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i WHERE i.oid = o.id + 1);
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i WHERE i.oid > o.id);
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i WHERE i.oid = o.id OR i.q = 30);
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4
-- ID: 1
-- ID: 3
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4

-- # A reference to a query that contains the containing query.
SELECT id FROM o WHERE EXISTS (SELECT 1 FROM i AS i1 WHERE i1.oid = o.id AND EXISTS (SELECT 1 FROM i AS i2 WHERE i2.oid = o.id AND i2.q = i1.q + 30));

-- # An empty containing query does not read the subquery, so an error in it
-- # is not raised.
SELECT id FROM o WHERE id > 10 AND EXISTS (SELECT 1 FROM i WHERE i.oid = o.id AND 1 / (i.q - 30) > 0);

-- # A statement that runs again reads the subquery again.
INSERT INTO i (oid, s, n, q) VALUES (3, 'c', 3, 50);
SELECT id FROM o WHERE NOT EXISTS (SELECT * FROM i WHERE o.id = i.oid);
-- msg: INSERT 1
