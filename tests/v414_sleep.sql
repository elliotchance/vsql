-- # SLEEP(seconds) is a vsql extension (V414-02) that waits for a number of
-- # seconds and returns NULL. The waits are kept short so the tests stay fast.

/* types */
VALUES ROW(SLEEP(0.01), SLEEP(0), SLEEP(1E-3), SLEEP(CAST(0.002 AS REAL)));
-- COL1: NULL (INTEGER) COL2: NULL (INTEGER) COL3: NULL (INTEGER) COL4: NULL (INTEGER)

-- # A negative number or NULL doesn't wait.
/* types */
VALUES ROW(SLEEP(-1), SLEEP(-1E300), SLEEP(CAST(NULL AS DOUBLE PRECISION)));
-- COL1: NULL (INTEGER) COL2: NULL (INTEGER) COL3: NULL (INTEGER)

-- # It's called once for each row.
CREATE TABLE t (x INT);
INSERT INTO t (x) VALUES (1), (2), (3);
SELECT x, SLEEP(0.001) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- X: 1 COL2: NULL
-- X: 2 COL2: NULL
-- X: 3 COL2: NULL

-- # The seconds must be a number.
VALUES SLEEP('1');
-- error 42883: function does not exist: SLEEP(CHARACTER(1))

-- # It does something other than return a value, so it can't be in a CHECK or
-- # a generated column.
CREATE TABLE c (a INT, CHECK (a <> SLEEP(0)));
CREATE TABLE g (a INT, b INT GENERATED ALWAYS AS (SLEEP(0)));
-- error 42601: syntax error: non-deterministic function SLEEP cannot be used in a CHECK constraint
-- error 42601: syntax error: non-deterministic function SLEEP cannot be used in a generation expression

/* flags */
CREATE TABLE f (x INT);
SELECT SLEEP(x) FROM f;
-- flags:
-- msg: CREATE TABLE 1
-- flags: V414-02
