-- # ROW_COUNT is a vsql extension (V413-03): the number of rows that the
-- # previous statement of the connection inserted, updated or deleted. It's the
-- # same value as SQLRowCount in libvsql.

-- # It's 0 before the first statement.
/* types */
VALUES ROW_COUNT();
-- COL1: 0 (BIGINT)

CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (NULL), (NULL), (NULL);
VALUES ROW_COUNT();
UPDATE t SET x = 2 WHERE x IS NULL;
VALUES ROW_COUNT();
DELETE FROM t WHERE x = 2;
VALUES ROW_COUNT();
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- COL1: 4
-- msg: UPDATE 3
-- COL1: 3
-- msg: DELETE 3
-- COL1: 3

-- # A statement that doesn't change any rows is 0.
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1);
UPDATE t SET x = 2 WHERE x > 5;
VALUES ROW_COUNT();
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- warning 02000: no data
-- msg: UPDATE 0
-- COL1: 0

-- # It's 0 after any other statement, such as DDL, a query (even ROW_COUNT()
-- # itself) or a statement that fails.
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (2);
CREATE TABLE u (y INT);
VALUES ROW_COUNT();
INSERT INTO t VALUES (3), (4);
SELECT * FROM t WHERE x < 2;
VALUES ROW_COUNT();
INSERT INTO t VALUES (5), (6);
VALUES ROW_COUNT();
VALUES ROW_COUNT();
INSERT INTO t VALUES (7), (8);
INSERT INTO t VALUES (9), (1 / 0);
VALUES ROW_COUNT();
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: CREATE TABLE 1
-- COL1: 0
-- msg: INSERT 2
-- X: 1
-- COL1: 0
-- msg: INSERT 2
-- COL1: 2
-- COL1: 0
-- msg: INSERT 2
-- error 22012: division by zero
-- COL1: 0

-- # It's the row count of the previous statement while a statement runs, so an
-- # INSERT can record it.
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (2), (3);
INSERT INTO t VALUES (ROW_COUNT());
SELECT * FROM t WHERE x > 2;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: INSERT 1
-- X: 3
-- X: 3

-- # It doesn't have arguments.
VALUES ROW_COUNT('x');
-- error 42883: function does not exist: ROW_COUNT(CHARACTER(1))

-- # It depends on the connection, so it can't be in a CHECK constraint or a
-- # generated column.
CREATE TABLE c (a BIGINT, CHECK (a <> ROW_COUNT()));
CREATE TABLE c (a BIGINT, b BIGINT GENERATED ALWAYS AS (ROW_COUNT()));
-- error 42601: syntax error: non-deterministic function ROW_COUNT cannot be used in a CHECK constraint
-- error 42601: syntax error: non-deterministic function ROW_COUNT cannot be used in a generation expression

-- # The flagger.
/* flags */
VALUES ROW_COUNT();
-- flags: F641, F661, V413-03
-- COL1: 0
