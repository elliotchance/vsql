/* setup */
CREATE TABLE t (x INT, g INT);
INSERT INTO t (x, g) VALUES (1, 1), (NULL, 1), (3, 2), (NULL, 2), (5, 3), (6, 3), (7, 4), (8, 4);

-- # BETWEEN, NULLIF, COALESCE and a simple CASE are rewritten as the
-- # expressions that the standard defines them as. An operand that the
-- # rewritten expression uses more than once is still evaluated only once for
-- # each row. If RANDOM() was evaluated twice, some of these rows would be
-- # missing.
SELECT COUNT(*) FROM t AS a, t AS b, t AS c WHERE FLOOR(RANDOM() * 2) NOT BETWEEN 0.5 AND 0.6;
SELECT COUNT(*) FROM t AS a, t AS b, t AS c WHERE FLOOR(RANDOM() * 2) NOT BETWEEN SYMMETRIC 0.6 AND 0.5;
SELECT COUNT(*) FROM t AS a, t AS b, t AS c WHERE COALESCE(NULLIF(FLOOR(RANDOM() * 2), 0), 5) IN (1, 5);
SELECT COUNT(*) FROM t AS a, t AS b, t AS c WHERE CASE FLOOR(RANDOM() * 3) WHEN 0, 1 THEN 'a' WHEN 2 THEN 'b' END IS NOT NULL;
-- COL1: 512
-- COL1: 512
-- COL1: 512
-- COL1: 512

-- # A column, literal or parameter is used directly.
/* types */
SELECT x, x BETWEEN 2 AND 6, NULLIF(x, 3), COALESCE(x, g, 0), CASE x WHEN 1 THEN 'one' WHEN 3, 5 THEN 'odd' END FROM t;
-- X: 1 (INTEGER) COL2: FALSE (BOOLEAN) COL3: 1 (INTEGER) COL4: 1 (INTEGER) COL5: one (CHARACTER(3))
-- X: NULL (INTEGER) COL2: UNKNOWN (BOOLEAN) COL3: NULL (INTEGER) COL4: 1 (INTEGER) COL5: NULL (CHARACTER)
-- X: 3 (INTEGER) COL2: TRUE (BOOLEAN) COL3: NULL (INTEGER) COL4: 3 (INTEGER) COL5: odd (CHARACTER(3))
-- X: NULL (INTEGER) COL2: UNKNOWN (BOOLEAN) COL3: NULL (INTEGER) COL4: 2 (INTEGER) COL5: NULL (CHARACTER)
-- X: 5 (INTEGER) COL2: TRUE (BOOLEAN) COL3: 5 (INTEGER) COL4: 5 (INTEGER) COL5: odd (CHARACTER(3))
-- X: 6 (INTEGER) COL2: TRUE (BOOLEAN) COL3: 6 (INTEGER) COL4: 6 (INTEGER) COL5: NULL (CHARACTER)
-- X: 7 (INTEGER) COL2: FALSE (BOOLEAN) COL3: 7 (INTEGER) COL4: 7 (INTEGER) COL5: NULL (CHARACTER)
-- X: 8 (INTEGER) COL2: FALSE (BOOLEAN) COL3: 8 (INTEGER) COL4: 8 (INTEGER) COL5: NULL (CHARACTER)

-- # An operand that is an expression.
/* types */
SELECT x + 1 BETWEEN 2 AND g + 3, NULLIF(x + 1, 4), COALESCE(x + 1, g * 1.5), CASE x + 1 WHEN 2 THEN 'two' ELSE 'other' END FROM t;
-- COL1: TRUE (BOOLEAN) COL2: 2 (INTEGER) COL3: 2.0 (NUMERIC(12, 1)) COL4: two   (CHARACTER(5))
-- COL1: UNKNOWN (BOOLEAN) COL2: NULL (INTEGER) COL3: 1.5 (NUMERIC(12, 1)) COL4: other (CHARACTER(5))
-- COL1: TRUE (BOOLEAN) COL2: NULL (INTEGER) COL3: 4.0 (NUMERIC(12, 1)) COL4: other (CHARACTER(5))
-- COL1: UNKNOWN (BOOLEAN) COL2: NULL (INTEGER) COL3: 3.0 (NUMERIC(12, 1)) COL4: other (CHARACTER(5))
-- COL1: TRUE (BOOLEAN) COL2: 6 (INTEGER) COL3: 6.0 (NUMERIC(12, 1)) COL4: other (CHARACTER(5))
-- COL1: FALSE (BOOLEAN) COL2: 7 (INTEGER) COL3: 7.0 (NUMERIC(12, 1)) COL4: other (CHARACTER(5))
-- COL1: FALSE (BOOLEAN) COL2: 8 (INTEGER) COL3: 8.0 (NUMERIC(12, 1)) COL4: other (CHARACTER(5))
-- COL1: FALSE (BOOLEAN) COL2: 9 (INTEGER) COL3: 9.0 (NUMERIC(12, 1)) COL4: other (CHARACTER(5))

-- # With three-valued logic, a NULL bound does not always make BETWEEN
-- # UNKNOWN.
VALUES (5 BETWEEN CAST(NULL AS INT) AND 2, 5 BETWEEN 6 AND CAST(NULL AS INT), 5 BETWEEN CAST(NULL AS INT) AND 6, 5 NOT BETWEEN CAST(NULL AS INT) AND 2);
-- COL1: FALSE COL2: FALSE COL3: UNKNOWN COL4: TRUE

-- # SYMMETRIC is the same in both orders.
VALUES (5 BETWEEN SYMMETRIC 6 AND 4, 5 BETWEEN SYMMETRIC 4 AND 6, 5 BETWEEN 6 AND 4, 7 BETWEEN SYMMETRIC 6 AND 4, 5 NOT BETWEEN SYMMETRIC 6 AND 4, 5 BETWEEN SYMMETRIC CAST(NULL AS INT) AND 4);
-- COL1: TRUE COL2: TRUE COL3: FALSE COL4: FALSE COL5: FALSE COL6: UNKNOWN

-- # Rows.
VALUES ((1, 2) BETWEEN (1, 1) AND (1, 3), (1, 4) BETWEEN (1, 1) AND (1, 3), (1, 2) BETWEEN SYMMETRIC (1, 3) AND (1, 1), (1, 2) NOT BETWEEN (1, CAST(NULL AS INT)) AND (1, 3));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: UNKNOWN

SELECT x FROM t WHERE (x, g) BETWEEN (3, 1) AND (g + 3, 5);
-- X: 3
-- X: 5
-- X: 6
-- X: 7

-- # NULLIF and COALESCE with NULL.
VALUES (NULLIF(CAST(NULL AS INT), 1), NULLIF(1, CAST(NULL AS INT)), NULLIF(1, 1), NULLIF(1, 2), COALESCE(CAST(NULL AS INT), CAST(NULL AS INT), 3), COALESCE(CAST(NULL AS INT), 2, 3));
-- COL1: NULL COL2: 1 COL3: NULL COL4: 1 COL5: 3 COL6: 2

SELECT COALESCE(x + 1, g + 10, 0), COALESCE(NULLIF(x, 1) + 1, CAST(NULL AS INT)) FROM t WHERE g < 3;
-- COL1: 2 COL2: NULL
-- COL1: 11 COL2: NULL
-- COL1: 4 COL2: 4
-- COL1: 12 COL2: NULL

-- # A simple CASE with a row.
SELECT x, CASE (x, g) WHEN (1, 1) THEN 'a' WHEN (3, 2), (5, 3) THEN 'b' ELSE 'c' END FROM t WHERE x IS NOT NULL;
-- X: 1 COL2: a
-- X: 3 COL2: b
-- X: 5 COL2: b
-- X: 6 COL2: c
-- X: 7 COL2: c
-- X: 8 COL2: c

-- # An error in the rewritten expression is the same.
SELECT CASE x + 1 WHEN 1 / 0 THEN 1 END FROM t;
-- error 22012: division by zero

SELECT NULLIF(x + 1, 1 / 0) FROM t;
-- error 22012: division by zero

VALUES 5 BETWEEN 10 AND 1 / 0;
-- error 22012: division by zero

SELECT NULLIF(x, 'a') FROM t;
-- error 42804: data type mismatch in NULLIF: expected INTEGER but got CHARACTER(1)

-- # Two rewritten expressions that are the same are matched, also when they
-- # have different text.
SELECT DISTINCT COALESCE(t.x + 1, g + 1, 0) FROM t ORDER BY COALESCE(x + 1, t.g + 1, 0);
-- COL1: 2
-- COL1: 3
-- COL1: 4
-- COL1: 6
-- COL1: 7
-- COL1: 8
-- COL1: 9

SELECT DISTINCT CASE t.x + 1 WHEN 2 THEN 'a' ELSE 'b' END FROM t ORDER BY CASE x + 1 WHEN 2 THEN 'a' ELSE 'b' END;
-- COL1: a
-- COL1: b

SELECT DISTINCT NULLIF(t.x + 1, 2) FROM t ORDER BY NULLIF(x + 1, 2);
-- COL1: NULL
-- COL1: 4
-- COL1: 6
-- COL1: 7
-- COL1: 8
-- COL1: 9

SELECT DISTINCT t.x + 1 BETWEEN 2 AND g + 5 FROM t ORDER BY x + 1 BETWEEN 2 AND t.g + 5;
-- COL1: UNKNOWN
-- COL1: TRUE

SELECT DISTINCT COALESCE(t.x + 1, COALESCE(g + 1, 0)) FROM t ORDER BY COALESCE(x + 1, COALESCE(t.g + 1, 0));
-- COL1: 2
-- COL1: 3
-- COL1: 4
-- COL1: 6
-- COL1: 7
-- COL1: 8
-- COL1: 9

-- # A constant part is folded, and still matched.
SELECT DISTINCT COALESCE(x + (1 + 2), 0) FROM t ORDER BY COALESCE(t.x + (1 + 2), 0);
-- COL1: 0
-- COL1: 4
-- COL1: 6
-- COL1: 8
-- COL1: 9
-- COL1: 10
-- COL1: 11

-- # They are different when an operand is different, or in a different
-- # position.
SELECT DISTINCT t.x + 1 BETWEEN 2 AND g + 5 FROM t ORDER BY x + 1 BETWEEN t.g + 5 AND 2;
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

SELECT DISTINCT COALESCE(t.x + 1, 0) FROM t ORDER BY COALESCE(x + 1, 1);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

SELECT DISTINCT COALESCE(x + 1, COALESCE(g + 1, x + 1)) FROM t ORDER BY COALESCE(x + 1, COALESCE(g + 1, g + 1));
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

-- # An aggregate function of a rewritten expression is calculated once.
/* extensions V202-03 */
SELECT g, SUM(COALESCE(t.x + 1, 0)) AS s FROM t GROUP BY g ORDER BY SUM(COALESCE(x + 1, 0)) DESC;
-- G: 4 S: 17
-- G: 3 S: 13
-- G: 2 S: 4
-- G: 1 S: 2

SELECT g, COALESCE(SUM(x) + 1, 0) AS s FROM t GROUP BY g HAVING COALESCE(SUM(x) + 1, 0) > 4;
-- warning 01003: null value eliminated in set function
-- G: 3 S: 12
-- G: 4 S: 16
