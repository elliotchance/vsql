-- # vsql plans some parts of a query more than one time. The warnings of the
-- # extra plans are not in the result.
/* setup */
CREATE TABLE t1 (id VARCHAR(10) PRIMARY KEY, x INTEGER);
CREATE TABLE t2 (id INTEGER PRIMARY KEY, y INTEGER);
CREATE TABLE t3 (id INTEGER PRIMARY KEY, z INTEGER);
INSERT INTO t1 (id, x) VALUES ('abc', 1);
INSERT INTO t2 (id, y) VALUES (1, 2);
INSERT INTO t3 (id, z) VALUES (2, 3);
CREATE VIEW v1 AS SELECT id, x FROM t1;

-- # A comma join of three tables, which vsql can join in a different order.
SELECT z FROM t3, t2, t1 WHERE t1.id = CAST('abcdef' AS VARCHAR(3)) AND t1.x = t2.id AND t2.y = t3.id;
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- Z: 3

-- # A derived table and a view that use the key of their table.
SELECT x FROM (SELECT id, x FROM t1) AS d WHERE id = CAST('abcdef' AS VARCHAR(3));
SELECT x FROM v1 WHERE id = CAST('abcdef' AS VARCHAR(3));
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- X: 1
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- X: 1

-- # A table of a join.
SELECT t1.x FROM t1 JOIN t2 ON t1.x = t2.id WHERE t1.id = CAST('abcdef' AS VARCHAR(3));
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- X: 1

-- # The statistics do not change the warnings. vsql calculates the constant to
-- # estimate the rows, but an estimate does not add a warning.
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT z FROM t3, t2, t1 WHERE t1.id = CAST('abcdef' AS VARCHAR(3)) AND t1.x = t2.id AND t2.y = t3.id;
SELECT x FROM v1 WHERE id = CAST('abcdef' AS VARCHAR(3));
-- msg: VACUUM ANALYZE 10
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- Z: 3
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- X: 1
