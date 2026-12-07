/* setup */
CREATE TABLE t (x INT);
CREATE TABLE e (x INT);
INSERT INTO t (x) VALUES (1), (2);

-- # vsql calculates a constant expression when it compiles it, but it raises
-- # an error only if there is a row.
SELECT 1 / 0 FROM e;
SELECT x FROM e WHERE x = 1 / 0;

SELECT 1 / 0 FROM t;
-- error 22012: division by zero

SELECT x FROM t WHERE x = ABS(-2147483647 - 1);
-- error 22003: numeric value out of range

-- # A CAST that can add a warning is not constant. It adds the warning for
-- # each row, and not when there is no row.
SELECT CAST(X'0102' AS BINARY(1)) FROM e;

SELECT CAST(X'0102' AS BINARY(1)) FROM t;
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- COL1: 01
-- COL1: 01

SELECT x, 1 + 2 FROM t;
-- X: 1 COL2: 3
-- X: 2 COL2: 3

-- # A kept plan reads the new value of each parameter each time that it runs.
/* params 1 2 1 */
SELECT x, ? + 1, ? * 2 FROM t WHERE x = ?;
/* params 2 3 2 */
SELECT x, ? + 1, ? * 2 FROM t WHERE x = ?;
-- #params SELECT x, 1.0e0 + 1, 2.0e0 * 2 FROM t WHERE x = 1.0e0
-- X: 1 COL2: 2 COL3: 4
-- #params SELECT x, 2.0e0 + 1, 3.0e0 * 2 FROM t WHERE x = 2.0e0
-- X: 2 COL2: 3 COL3: 6
