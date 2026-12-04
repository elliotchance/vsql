/* setup */
CREATE TABLE t1 (x INT, y VARCHAR(10));
INSERT INTO t1 (x, y) VALUES (1, 'a'), (2, 'b'), (3, 'c');

-- # A subquery in a comparison is the value of its one row (E061-09).
SELECT * FROM t1 WHERE x = (SELECT MAX(x) FROM t1);
-- X: 3 Y: c

SELECT * FROM t1 WHERE (SELECT MIN(x) FROM t1) < x;
-- X: 2 Y: b
-- X: 3 Y: c

SELECT * FROM t1 WHERE y <> (SELECT y FROM t1 WHERE x = 2);
-- X: 1 Y: a
-- X: 3 Y: c

VALUES (SELECT COUNT(*) FROM t1) = 3;
VALUES (SELECT x FROM t1 WHERE x = 1) < (SELECT x FROM t1 WHERE x = 2);
-- COL1: TRUE
-- COL1: TRUE

-- # A subquery without any rows is NULL (General Rules, 3.b), and has the type
-- # of its column (Syntax Rules, 5).
CREATE TABLE t2 (x INT);
SELECT * FROM t1 WHERE x = (SELECT x FROM t2);
-- msg: CREATE TABLE 1

CREATE TABLE t2 (x INT);
VALUES 1 = (SELECT x FROM t2);
-- msg: CREATE TABLE 1
-- COL1: UNKNOWN

/* types */
VALUES (SELECT y FROM t1 WHERE x > 3);
-- COL1: NULL (CHARACTER VARYING(10))

-- # It's an error if there's more than one row (General Rules, 3.a), but only
-- # when it's evaluated. Here t2 has no rows, so the subquery never is.
SELECT * FROM t1 WHERE x = (SELECT x FROM t1);
-- error 21000: cardinality violation: more than one row returned by a subquery used as an expression

CREATE TABLE t2 (x INT);
SELECT * FROM t2 WHERE x = (SELECT x FROM t1);
-- msg: CREATE TABLE 1

-- # A subquery can be used as any other value (F471).
/* types */
VALUES (SELECT MAX(x) FROM t1);
-- COL1: 3 (INTEGER)

/* types */
VALUES (SELECT y FROM t1 WHERE x = 2);
-- COL1: b (CHARACTER VARYING(10))

SELECT x, (SELECT MAX(x) FROM t1) - x AS d FROM t1;
-- X: 1 D: 2
-- X: 2 D: 1
-- X: 3 D: 0

VALUES ((SELECT MAX(x) FROM t1) + 1) * 2;
VALUES (SELECT (SELECT COUNT(*) FROM t1) FROM t1 WHERE x = 1);
-- COL1: 8
-- COL1: 3

CREATE TABLE t2 (x INT);
VALUES CASE WHEN (SELECT COUNT(*) FROM t2) = 0 THEN 'empty' ELSE (SELECT y FROM t1 WHERE x = 1) END;
-- msg: CREATE TABLE 1
-- COL1: empty

VALUES 2 BETWEEN (SELECT MIN(x) FROM t1) AND (SELECT MAX(x) FROM t1);
-- COL1: TRUE

CREATE TABLE t2 (x INT);
VALUES COALESCE((SELECT x FROM t2), 0);
-- msg: CREATE TABLE 1
-- COL1: 0

VALUES ROW((SELECT MIN(x) FROM t1), (SELECT MAX(x) FROM t1));
-- COL1: 1 COL2: 3

/* extensions V202-02 V202-03 */
SELECT x FROM t1 ORDER BY (SELECT MAX(x) FROM t1) - x;
-- X: 3
-- X: 2
-- X: 1

SELECT y, COUNT(*) FROM t1 GROUP BY y HAVING COUNT(*) = (SELECT MIN(x) FROM t1);
-- Y: a COL2: 1
-- Y: b COL2: 1
-- Y: c COL2: 1

SELECT y, (SELECT MAX(x) FROM t1) AS m FROM t1 GROUP BY y;
-- Y: a M: 3
-- Y: b M: 3
-- Y: c M: 3

-- # An aggregate function can't contain a subquery (6.9, Syntax Rules, 1).
SELECT MAX((SELECT MIN(x) FROM t1) + x) FROM t1;
-- error 42601: syntax error: a subquery cannot be used in an aggregate function

-- # A subquery can be in a join condition.
SELECT a.x, b.x FROM t1 AS a INNER JOIN t1 AS b ON b.x = (SELECT MAX(x) FROM t1);
-- X: 1 X: 3
-- X: 2 X: 3
-- X: 3 X: 3

-- # The subquery must have one column (Syntax Rules, 2). Where a row can be,
-- # it's a row subquery instead (see std_2_7_19_row_subquery.sql).
VALUES (SELECT * FROM t1) + 1;
VALUES 1 = (SELECT x, y FROM t1);
-- error 42601: syntax error: subquery must return only one column
-- error 42601: syntax error: cannot compare a row of degree 1 with a row of degree 2

-- # INSERT finds every value before any rows are written.
CREATE TABLE t2 (x INT);
INSERT INTO t2 (x) VALUES ((SELECT COUNT(*) FROM t2)), ((SELECT COUNT(*) FROM t2) + 10);
SELECT * FROM t2;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- X: 0
-- X: 10

-- # UPDATE finds every new value before any rows are changed.
UPDATE t1 SET x = (SELECT MAX(x) FROM t1) + 1;
SELECT * FROM t1;
-- msg: UPDATE 3
-- X: 4 Y: a
-- X: 4 Y: b
-- X: 4 Y: c

UPDATE t1 SET y = (SELECT y FROM t1 WHERE x = 3) WHERE x < (SELECT MAX(x) FROM t1);
SELECT * FROM t1;
-- msg: UPDATE 2
-- X: 1 Y: c
-- X: 2 Y: c
-- X: 3 Y: c

-- # An UPDATE has the same cardinality error. When no rows match there's a no
-- # data warning, but the subquery's type is still checked.
UPDATE t1 SET x = (SELECT x FROM t1);
-- error 21000: cardinality violation: more than one row returned by a subquery used as an expression

CREATE TABLE t2 (x INT);
UPDATE t1 SET x = (SELECT x FROM t2) WHERE x > 5;
-- msg: CREATE TABLE 1
-- warning 02000: no data
-- msg: UPDATE 0

UPDATE t1 SET x = (SELECT y FROM t1 WHERE x = 1) WHERE x > 5;
-- error 42846: cannot coerce CHARACTER VARYING(10) to INTEGER

-- # NEXT VALUE FOR can't be used in a subquery (6.14, Syntax Rules, 1), and has
-- # one value for each row, however many times the row uses it (6.14, General
-- # Rules, 1.a).
CREATE SEQUENCE seq1;
VALUES (SELECT NEXT VALUE FOR seq1 FROM t1 WHERE x = 1);
-- msg: CREATE SEQUENCE 1
-- error 42601: syntax error: NEXT VALUE FOR cannot be used in a subquery

CREATE SEQUENCE seq1;
SELECT NEXT VALUE FOR seq1 AS a, (SELECT COUNT(*) FROM t1) AS b, NEXT VALUE FOR seq1 AS c FROM t1;
-- msg: CREATE SEQUENCE 1
-- A: 1 B: 3 C: 1
-- A: 2 B: 3 C: 2
-- A: 3 B: 3 C: 3

-- # A parameter can be used in a subquery.
/* params 2 */
SELECT * FROM t1 WHERE x = (SELECT x FROM t1 WHERE x = ?);
-- #params SELECT * FROM t1 WHERE x = (SELECT x FROM t1 WHERE x = 2.0e0)
-- X: 2 Y: b

-- # EXPLAIN shows a subquery in the WHERE, and one in the select list is named
-- # by its position.
CREATE TABLE t2 (x INT);
/* extensions V001-01 */
EXPLAIN SELECT x, (SELECT MAX(x) FROM t2) FROM t1 WHERE y = (SELECT y FROM t1 WHERE x = 1);
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T1
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = (SELECT Y FROM T1 WHERE X = 1)
-- STEP: 3 DESCRIPTION: Calculate X, COL2 from step 2

-- # Parentheses around a subquery don't change it, and the parser has to find
-- # out whether each one is part of the subquery or the expression.
VALUES ((SELECT MAX(x) FROM t1));
-- COL1: 3

VALUES (((SELECT MAX(x) FROM t1)) + 1), ((SELECT MAX(x) FROM t1) + 2), (SELECT MAX(x) FROM t1) + 3;
-- COL1: 4
-- COL1: 5
-- COL1: 6

VALUES (((SELECT MIN(x) FROM t1)) UNION SELECT MIN(x) FROM t1);
VALUES (((SELECT MIN(x) FROM t1)) UNION SELECT MAX(x) FROM t1);
SELECT (x + 2), ((x + 2)) * 2, (y || 'b'), (x = 1), (x), ((x)) FROM t1 WHERE x = 1;
-- COL1: 1
-- error 21000: cardinality violation: more than one row returned by a subquery used as an expression
-- COL1: 3 COL2: 6 COL3: ab COL4: TRUE COL5: 1 COL6: 1
