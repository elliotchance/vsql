/* setup */
CREATE TABLE t (id INT PRIMARY KEY, g VARCHAR(10), x INT);
INSERT INTO t (id, g, x) VALUES (1, 'a', 30), (2, 'b', 10), (3, 'a', 20), (4, 'b', 40), (5, 'a', NULL);

-- # ROW_NUMBER numbers the rows in the order of the window, from 1 (9.23,
-- # Syntax Rules, 5.f). NULL is first for ASC (10.10, Syntax Rules, 3). The
-- # rows stay in the order that they were read.
/* flags */
SELECT id, ROW_NUMBER() OVER (ORDER BY x) AS rn FROM t;
-- #flags T611
-- ID: 1 RN: 4
-- ID: 2 RN: 2
-- ID: 3 RN: 3
-- ID: 4 RN: 5
-- ID: 5 RN: 1

-- # The rows of each partition are numbered on their own (7.15, General Rules,
-- # 3 and 4). NULL is last for DESC.
SELECT id, g, ROW_NUMBER() OVER (PARTITION BY g ORDER BY x DESC) AS rn FROM t ORDER BY g, rn;
-- ID: 1 G: a RN: 1
-- ID: 3 G: a RN: 2
-- ID: 5 G: a RN: 3
-- ID: 4 G: b RN: 1
-- ID: 2 G: b RN: 2

-- # Without an ORDER BY, all of the rows of a partition are peers, which are
-- # numbered in the order that they were read (7.15, General Rules, 4).
SELECT id, ROW_NUMBER() OVER () FROM t;
SELECT id, ROW_NUMBER() OVER (PARTITION BY g) FROM t;
-- ID: 1 COL2: 1
-- ID: 2 COL2: 2
-- ID: 3 COL2: 3
-- ID: 4 COL2: 4
-- ID: 5 COL2: 5
-- ID: 1 COL2: 1
-- ID: 2 COL2: 1
-- ID: 3 COL2: 2
-- ID: 4 COL2: 2
-- ID: 5 COL2: 3

-- # Peers are also numbered in the order that they were read.
SELECT id, ROW_NUMBER() OVER (ORDER BY g) FROM t;
-- ID: 1 COL2: 1
-- ID: 2 COL2: 4
-- ID: 3 COL2: 2
-- ID: 4 COL2: 5
-- ID: 5 COL2: 3

-- # The null values of a partitioning column are in the same partition.
CREATE TABLE n (id INT, g INT);
INSERT INTO n (id, g) VALUES (1, NULL), (2, 1), (3, NULL), (4, 1), (5, NULL);
SELECT id, ROW_NUMBER() OVER (PARTITION BY g ORDER BY id DESC) FROM n;
-- msg: CREATE TABLE 1
-- msg: INSERT 5
-- ID: 1 COL2: 3
-- ID: 2 COL2: 2
-- ID: 3 COL2: 2
-- ID: 4 COL2: 1
-- ID: 5 COL2: 1

-- # A partition can have more than one column, and a window function can be in
-- # an expression.
SELECT id, ROW_NUMBER() OVER (PARTITION BY g, x ORDER BY id) * 10 FROM t;
-- ID: 1 COL2: 10
-- ID: 2 COL2: 10
-- ID: 3 COL2: 10
-- ID: 4 COL2: 10
-- ID: 5 COL2: 10

-- # A window with a sort key that can have a different value each time is
-- # never the same as another window.
SELECT COUNT(*), MAX(rn) FROM (SELECT ROW_NUMBER() OVER (ORDER BY RANDOM()) AS rn, ROW_NUMBER() OVER (ORDER BY RANDOM()) AS rn2 FROM t) AS d WHERE rn2 > 0;
-- COL1: 5 COL2: 5

-- # Each window function has its own window.
SELECT id, ROW_NUMBER() OVER (ORDER BY id) AS a, ROW_NUMBER() OVER (ORDER BY id DESC) AS b, ROW_NUMBER() OVER (ORDER BY t.id) AS c FROM t;
-- ID: 1 A: 1 B: 5 C: 1
-- ID: 2 A: 2 B: 4 C: 2
-- ID: 3 A: 3 B: 3 C: 3
-- ID: 4 A: 4 B: 2 C: 4
-- ID: 5 A: 5 B: 1 C: 5

-- # The window is of the rows after the WHERE (7.15, General Rules, 1.b).
SELECT id, ROW_NUMBER() OVER (ORDER BY x) FROM t WHERE x > 15;
-- ID: 1 COL2: 2
-- ID: 3 COL2: 1
-- ID: 4 COL2: 3

-- # The ORDER BY of the query can use the result, by its name or with the
-- # window function itself (6.10, Syntax Rules, 2.a).
SELECT id, ROW_NUMBER() OVER (ORDER BY x DESC) AS rn FROM t ORDER BY rn;
SELECT id FROM t ORDER BY ROW_NUMBER() OVER (ORDER BY x DESC);
SELECT id FROM t ORDER BY ROW_NUMBER() OVER (ORDER BY x DESC) DESC FETCH FIRST 2 ROWS ONLY;
-- ID: 4 RN: 1
-- ID: 1 RN: 2
-- ID: 3 RN: 3
-- ID: 2 RN: 4
-- ID: 5 RN: 5
-- ID: 4
-- ID: 1
-- ID: 3
-- ID: 2
-- ID: 5
-- ID: 5
-- ID: 2

-- # A name in the window is a column of the table, not of the result.
SELECT id AS x, ROW_NUMBER() OVER (ORDER BY x) AS rn FROM t ORDER BY x;
-- X: 1 RN: 4
-- X: 2 RN: 2
-- X: 3 RN: 3
-- X: 4 RN: 5
-- X: 5 RN: 1

-- # A WHERE on a derived table is after the window function of the derived
-- # table, so it can't be moved into the derived table.
SELECT * FROM (SELECT id, ROW_NUMBER() OVER (PARTITION BY g ORDER BY x) AS rn FROM t) AS d WHERE rn = 1 ORDER BY id;
SELECT * FROM (SELECT id, x, ROW_NUMBER() OVER (ORDER BY x) AS rn FROM t) AS d WHERE x > 15 ORDER BY id;
SELECT * FROM (SELECT id, ROW_NUMBER() OVER (ORDER BY x) AS rn FROM t) AS d ORDER BY id FETCH FIRST 2 ROWS ONLY;
-- ID: 2 RN: 1
-- ID: 5 RN: 1
-- ID: 1 X: 30 RN: 4
-- ID: 3 X: 20 RN: 3
-- ID: 4 X: 40 RN: 5
-- ID: 1 RN: 4
-- ID: 2 RN: 2

-- # In a grouped query, the window is of the groups, and it can use the
-- # grouping columns and aggregate functions (7.15, Syntax Rules, 6).
SELECT g, COUNT(*) AS c, ROW_NUMBER() OVER (ORDER BY COUNT(*) DESC) AS rn FROM t GROUP BY g ORDER BY g;
SELECT g, ROW_NUMBER() OVER (ORDER BY g DESC) AS rn FROM t GROUP BY g HAVING COUNT(*) > 0 ORDER BY g;
SELECT COUNT(*), ROW_NUMBER() OVER () FROM t;
SELECT ROW_NUMBER() OVER (ORDER BY MAX(x)) FROM t;
-- G: a C: 3 RN: 1
-- G: b C: 2 RN: 2
-- G: a RN: 2
-- G: b RN: 1
-- COL1: 5 COL2: 1
-- warning 01003: null value eliminated in set function
-- COL1: 1

SELECT g, ROW_NUMBER() OVER (ORDER BY x) FROM t GROUP BY g;
-- error 42803: column X must be in the GROUP BY clause or used in an aggregate function

-- # A window function can be in a subquery, a view and with DISTINCT.
SELECT id, (SELECT MAX(rn) FROM (SELECT ROW_NUMBER() OVER () AS rn FROM t AS u) AS v) FROM t WHERE id = 1;
CREATE VIEW w AS SELECT id, ROW_NUMBER() OVER (PARTITION BY g ORDER BY x) AS rn FROM t;
SELECT * FROM w WHERE rn = 2;
SELECT DISTINCT g, ROW_NUMBER() OVER (PARTITION BY g) AS rn FROM t ORDER BY g, rn;
SELECT ROW_NUMBER() OVER () FROM (VALUES 1) AS v (y);
-- ID: 1 COL2: 5
-- msg: CREATE VIEW 1
-- ID: 3 RN: 2
-- ID: 4 RN: 2
-- G: a RN: 1
-- G: a RN: 2
-- G: a RN: 3
-- G: b RN: 1
-- G: b RN: 2
-- COL1: 1

-- # A subquery has its own select list, also in a statement that can't have a
-- # window function. A CASE, COALESCE or NULLIF can have one.
UPDATE t SET x = (SELECT ROW_NUMBER() OVER () FROM (VALUES 1) AS v (y)) WHERE id = 1;
SELECT id, x, CASE WHEN ROW_NUMBER() OVER (ORDER BY id) = 1 THEN 'first' END, COALESCE(NULLIF(ROW_NUMBER() OVER (ORDER BY id), 2), 0) FROM t WHERE id < 4;
-- msg: UPDATE 1
-- ID: 1 X: 1 COL3: first COL4: 1
-- ID: 2 X: 10 COL3: NULL COL4: 0
-- ID: 3 X: 20 COL3: NULL COL4: 3

-- # The examples of docs/functions-window.rst.
CREATE TABLE products (name VARCHAR(20), category VARCHAR(20), price NUMERIC(5, 2));
INSERT INTO products (name, category, price) VALUES ('Apple', 'fruit', 1.50), ('Banana', 'fruit', 0.25), ('Carrot', 'vegetable', 0.75), ('Daikon', 'vegetable', 2.00);
SELECT name, ROW_NUMBER() OVER (ORDER BY price) AS rn FROM products ORDER BY rn;
SELECT name, category, ROW_NUMBER() OVER (PARTITION BY category ORDER BY price DESC) AS rn FROM products ORDER BY category, rn;
SELECT name, category FROM (SELECT name, category, ROW_NUMBER() OVER (PARTITION BY category ORDER BY price) AS rn FROM products) AS p WHERE rn = 1 ORDER BY category;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- NAME: Banana RN: 1
-- NAME: Carrot RN: 2
-- NAME: Apple RN: 3
-- NAME: Daikon RN: 4
-- NAME: Apple CATEGORY: fruit RN: 1
-- NAME: Banana CATEGORY: fruit RN: 2
-- NAME: Daikon CATEGORY: vegetable RN: 1
-- NAME: Carrot CATEGORY: vegetable RN: 2
-- NAME: Banana CATEGORY: fruit
-- NAME: Carrot CATEGORY: vegetable

-- # The step that numbers the rows needs all of them.
/* extensions V001-01 */
EXPLAIN SELECT id, ROW_NUMBER() OVER (PARTITION BY g ORDER BY x) FROM t;
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Number the rows of step 1 for ROW_NUMBER() OVER (PARTITION BY G ORDER BY X ASC)
-- STEP: 3 DESCRIPTION: Calculate ID, COL2 from step 2

-- # A window function can only be in the select list or the ORDER BY of a
-- # query (6.10, Syntax Rules, 2).
SELECT id FROM t WHERE ROW_NUMBER() OVER () = 1;
-- error 42601: syntax error: a window function cannot be used in WHERE

SELECT g FROM t GROUP BY g HAVING ROW_NUMBER() OVER () = 1;
-- error 42601: syntax error: a window function cannot be used in HAVING

SELECT a.id FROM t AS a JOIN t AS b ON ROW_NUMBER() OVER () = a.id;
-- error 42601: syntax error: a window function cannot be used in a join condition

VALUES ROW_NUMBER() OVER ();
-- error 42601: syntax error: a window function cannot be used in VALUES

UPDATE t SET x = ROW_NUMBER() OVER ();
-- error 42601: syntax error: a window function cannot be used in UPDATE

INSERT INTO t (id) VALUES (ROW_NUMBER() OVER ());
-- error 42601: syntax error: a window function cannot be used in INSERT

CREATE TABLE gc (x INT, y INT GENERATED ALWAYS AS (ROW_NUMBER() OVER ()));
-- error 42601: syntax error: a window function cannot be used in a generation expression

SELECT * FROM GENERATE_SERIES(1, ROW_NUMBER() OVER ());
-- error 42601: syntax error: a window function cannot be used in GENERATE_SERIES

SET TIME ZONE ROW_NUMBER() OVER ();
-- error 42601: syntax error: a window function cannot be used in SET TIME ZONE

CREATE TABLE c (x INT CHECK (x > ROW_NUMBER() OVER ()));
-- error 42601: syntax error: a window function cannot be used in a CHECK constraint

CREATE FUNCTION f (y INT) RETURNS INT CONTAINS SQL RETURN ROW_NUMBER() OVER ();
-- error 42601: syntax error: a window function cannot be used in a function

SELECT id FROM t UNION SELECT id FROM t ORDER BY ROW_NUMBER() OVER (ORDER BY id);
-- error 42601: syntax error: a window function cannot be used in the ORDER BY of a set operation

-- # An aggregate function cannot contain a window function (10.9, Syntax
-- # Rules, 7.a), and a window function cannot contain another one (7.15,
-- # Syntax Rules, 7), a subquery or an outer reference (9.23, Syntax Rules, 3).
SELECT SUM(ROW_NUMBER() OVER ()) FROM t;
-- error 42601: syntax error: a window function cannot be used in an aggregate function

SELECT CORR(x, ROW_NUMBER() OVER ()) FROM t;
-- error 42601: syntax error: a window function cannot be used in an aggregate function

SELECT ROW_NUMBER() OVER (ORDER BY ROW_NUMBER() OVER ()) FROM t;
-- error 42601: syntax error: a window function cannot be used in a window function

SELECT ROW_NUMBER() OVER (ORDER BY (SELECT MAX(x) FROM t)) FROM t;
-- error 42601: syntax error: a subquery cannot be used in a window function

SELECT (SELECT ROW_NUMBER() OVER (ORDER BY t.x) FROM (VALUES 1) AS v (y)) FROM t;
-- error 42601: syntax error: an outer reference cannot be used in a window function

-- # A partitioning column must be a column reference, and it can't be a large
-- # object (7.15, Syntax Rules, 4). ROW_NUMBER can't have a frame (9.23, Syntax
-- # Rules, 5.b).
SELECT ROW_NUMBER() OVER (PARTITION BY x + 1) FROM t;
-- error 42601: syntax error: unexpected "+" at line 1, column 42 near "PARTITION BY x + 1", expecting "." or "," or ORDER or ")"

SELECT ROW_NUMBER() OVER (ORDER BY x ROWS UNBOUNDED PRECEDING) FROM t;
-- error 42601: syntax error: unexpected ROWS at line 1, column 38 near "ORDER BY x ROWS UNBOUNDED"

SELECT ROW_NUMBER() OVER w FROM t;
-- error 42601: syntax error: unexpected identifier at line 1, column 26 near "() OVER w FROM", expecting "("

CREATE TABLE l (x CLOB);
SELECT ROW_NUMBER() OVER (PARTITION BY x) FROM l;
SELECT ROW_NUMBER() OVER (ORDER BY x) FROM l;
-- msg: CREATE TABLE 1
-- error 42601: syntax error: column X in PARTITION BY cannot be a CHARACTER LARGE OBJECT
-- error 42601: syntax error: X in the ORDER BY of a window cannot be a CHARACTER LARGE OBJECT

-- # A recursive query can't have a window function in the query that reads
-- # itself (7.17, Syntax Rules, 3.j.ix.5.C.II).
WITH RECURSIVE r (n) AS (VALUES 1 UNION ALL SELECT ROW_NUMBER() OVER () + n FROM r WHERE n < 3) SELECT n FROM r;
-- error 42601: syntax error: a query that reads a WITH RECURSIVE query in its own query cannot use a window function
