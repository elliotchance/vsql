-- # DEFAULT in an INSERT or UPDATE is the default of the column (General
-- # Rules, 3), which is NULL for a column that doesn't have one.
/* setup */
CREATE TABLE t1 (x INT, y VARCHAR(10));

INSERT INTO t1 (x, y) VALUES (1, DEFAULT);
SELECT * FROM t1;
-- msg: INSERT 1
-- X: 1 Y: NULL

INSERT INTO t1 (x) VALUES (DEFAULT);
SELECT * FROM t1;
-- msg: INSERT 1
-- X: NULL Y: NULL

INSERT INTO t1 (x) VALUES DEFAULT;
SELECT * FROM t1;
-- msg: INSERT 1
-- X: NULL Y: NULL

INSERT INTO t1 (x, y) VALUES (DEFAULT, DEFAULT), (2, 'foo'), (DEFAULT, 'bar');
SELECT * FROM t1;
-- msg: INSERT 3
-- X: NULL Y: NULL
-- X: 2 Y: foo
-- X: NULL Y: bar

-- # So a NOT NULL column without a default can't be DEFAULT. vsql finds this
-- # from the statement, so it's an error even when no rows are updated.
CREATE TABLE t2 (x INT, y VARCHAR(10) NOT NULL);
INSERT INTO t2 (x, y) VALUES (1, DEFAULT);
-- msg: CREATE TABLE 1
-- error 23502: violates non-null constraint: column Y

CREATE TABLE t2 (x INT, y VARCHAR(10) NOT NULL);
INSERT INTO t2 (x, y) VALUES (1, 'foo'), (2, DEFAULT);
SELECT * FROM t2;
-- msg: CREATE TABLE 1
-- error 23502: violates non-null constraint: column Y

INSERT INTO t1 (x, y) VALUES (1, 'foo'), (2, 'bar');
UPDATE t1 SET y = DEFAULT WHERE x = 1;
SELECT * FROM t1;
-- msg: INSERT 2
-- msg: UPDATE 1
-- X: 1 Y: NULL
-- X: 2 Y: bar

INSERT INTO t1 (x, y) VALUES (1, 'foo');
UPDATE t1 SET x = DEFAULT, y = DEFAULT;
SELECT * FROM t1;
-- msg: INSERT 1
-- msg: UPDATE 1
-- X: NULL Y: NULL

CREATE TABLE t2 (x INT, y VARCHAR(10) NOT NULL);
INSERT INTO t2 (x, y) VALUES (1, 'foo');
UPDATE t2 SET y = DEFAULT;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23502: violates non-null constraint: column Y

-- # With no rows to update, a NULL default doesn't break a NOT NULL column.
CREATE TABLE t2 (x INT, y VARCHAR(10) NOT NULL);
UPDATE t2 SET y = DEFAULT;
-- msg: CREATE TABLE 1
-- warning 02000: no data
-- msg: UPDATE 0

-- # With no rows to update, a nullable column is fine.
UPDATE t1 SET x = DEFAULT;
-- warning 02000: no data
-- msg: UPDATE 0

-- # DEFAULT can only be a whole value of an INSERT or UPDATE, not part of an
-- # expression or anywhere else.
INSERT INTO t1 (x) VALUES (DEFAULT + 1);
UPDATE t1 SET x = DEFAULT + 1;
SELECT DEFAULT FROM t1;
SELECT * FROM t1 WHERE x = DEFAULT;
VALUES (DEFAULT);
VALUES CAST(DEFAULT AS INT);
-- error 42601: syntax error: unexpected "+" at line 1, column 36 near "VALUES (DEFAULT + 1", expecting ")" or ","
-- error 42601: syntax error: unexpected "+" at line 1, column 27 near "x = DEFAULT + 1"
-- error 42601: syntax error: unexpected DEFAULT at line 1, column 8 near "SELECT DEFAULT FROM"
-- error 42601: syntax error: unexpected DEFAULT at line 1, column 28 near "WHERE x = DEFAULT"
-- error 42601: syntax error: unexpected ")" at line 1, column 16 near "VALUES (DEFAULT)", expecting ","
-- error 42601: syntax error: unexpected DEFAULT at line 1, column 13 near "VALUES CAST(DEFAULT AS"
