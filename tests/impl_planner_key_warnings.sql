-- # vsql calculates the values of a key condition to find the range of the key,
-- # and the WHERE clause calculates them again for each row of the range. Only
-- # the WHERE clause adds the warnings.
/* setup */
CREATE TABLE t1 (id VARCHAR(10) PRIMARY KEY, x INTEGER, n INTEGER);
INSERT INTO t1 (id, x, n) VALUES ('abc', 1, 3);
INSERT INTO t1 (id, x, n) VALUES ('def', 2, 4);
INSERT INTO t1 (id, x, n) VALUES ('ghi', 5, 5);
CREATE TABLE t2 (id INTEGER PRIMARY KEY, s VARCHAR(10));
INSERT INTO t2 (id, s) VALUES (1, 'abcdef');
INSERT INTO t2 (id, s) VALUES (2, 'defghi');
INSERT INTO t2 (id, s) VALUES (3, 'zzz');
CREATE VIEW v1 AS SELECT id, x FROM t1;

-- # One row, so one warning.
SELECT x FROM t1 WHERE id = CAST('abcdef' AS VARCHAR(3));
-- warning 01004: string data, right truncation
-- X: 1

-- # The query of a derived table or a view also has the condition, but it does
-- # not add the warning.
SELECT x FROM (SELECT id, x FROM t1) AS d WHERE id = CAST('abcdef' AS VARCHAR(3));
SELECT x FROM v1 WHERE id = CAST('abcdef' AS VARCHAR(3));
SELECT x FROM v1 WHERE id IN (SELECT CAST(s AS VARCHAR(3)) FROM t2);
-- warning 01004: string data, right truncation
-- X: 1
-- warning 01004: string data, right truncation
-- X: 1
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- X: 1
-- X: 2

-- # A warning for each row of a range, and none when there is no row.
SELECT x FROM t1 WHERE id >= CAST('defghi' AS VARCHAR(3));
SELECT x FROM t1 WHERE id = CAST('zzzzzz' AS VARCHAR(3));
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- X: 2
-- X: 5

-- # vsql calculates a value with a parameter when the statement runs.
/* params 'abcdef' */
SELECT x FROM t1 WHERE id = CAST(? || 'x' AS VARCHAR(3));
-- #params SELECT x FROM t1 WHERE id = CAST('abcdef' || 'x' AS VARCHAR(3))
-- warning 01004: string data, right truncation
-- X: 1

-- # The WHERE clause does not examine an INTEGER condition again when the range
-- # covers it (Q203-01). A value that adds a warning is not covered, so that
-- # the warning is not lost.
/* extensions V002-01 */
CREATE INDEX t1_n ON t1 (n);
SELECT s FROM t2 WHERE id = CHAR_LENGTH(CAST('abcdef' AS VARCHAR(3)));
SELECT x FROM t1 WHERE n = CHAR_LENGTH(CAST('abcdef' AS VARCHAR(3)));
-- msg: CREATE INDEX 1
-- warning 01004: string data, right truncation
-- S: zzz
-- warning 01004: string data, right truncation
-- X: 1

-- # An IN list.
SELECT x FROM t1 WHERE id IN (CAST('abcdef' AS VARCHAR(3)), 'def');
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- X: 1
-- X: 2

-- # vsql runs a subquery only one time, so the range adds its warnings.
SELECT x FROM t1 WHERE id IN (SELECT CAST(s AS VARCHAR(3)) FROM t2);
SELECT x FROM t1 WHERE id = (SELECT CAST(s AS VARCHAR(3)) FROM t2 WHERE t2.id = 1);
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- X: 1
-- X: 2
-- warning 01004: string data, right truncation
-- X: 1

-- # The key of a joined table.
SELECT x FROM t2 JOIN t1 ON t1.id = CAST(t2.s AS VARCHAR(3));
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- X: 1
-- X: 2

UPDATE t1 SET x = 9 WHERE id = CAST('abcdef' AS VARCHAR(3));
DELETE FROM t1 WHERE id = CAST('abcdef' AS VARCHAR(3));
-- warning 01004: string data, right truncation
-- msg: UPDATE 1
-- warning 01004: string data, right truncation
-- msg: DELETE 1
