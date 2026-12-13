-- # DATETIME is a vsql extension: an alias for TIMESTAMP WITHOUT TIME ZONE,
-- # as in MySQL and SQLite (6.1, <data type>).
/* extensions V704-01 */
CREATE TABLE t (a DATETIME, b DATETIME(3));
INSERT INTO t (a, b) VALUES (TIMESTAMP '2022-06-30 21:47:32.123456', TIMESTAMP '2022-06-30 21:47:32.123456');
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: 2022-06-30T21:47:32.123456 B: 2022-06-30T21:47:32.123

-- # Without a precision it is TIMESTAMP(6) WITHOUT TIME ZONE (Syntax Rules, 36).
/* extensions V704-01 */
VALUES CAST('2022-06-30 12:34:56' AS DATETIME);
-- COL1: 2022-06-30T12:34:56.000000

/* extensions V704-01 */
VALUES CAST('2022-06-30 12:34:56.123456' AS DATETIME(2));
-- COL1: 2022-06-30T12:34:56.12

-- # The maximum precision is 6, the same as TIMESTAMP.
VALUES CAST('2022-06-30 12:34:56' AS DATETIME(7));
-- error 42601: syntax error: TIMESTAMP(7): cannot have precision greater than 6

-- # DATETIME is not a reserved word, so it can still be a name.
CREATE TABLE t (datetime INT);
INSERT INTO t (datetime) VALUES (1);
SELECT datetime FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- DATETIME: 1

/* extensions V704-01 */
CREATE TABLE t (datetime DATETIME(3));
SELECT data_type, datetime_precision FROM information_schema.columns WHERE table_name = 'T';
-- msg: CREATE TABLE 1
-- DATA_TYPE: TIMESTAMP DATETIME_PRECISION: 3

/* flags */
/* extensions V704-01 */
CREATE TABLE t (a DATETIME, b DATETIME(3));
-- #flags F555, V704-01
-- msg: CREATE TABLE 1

-- # DATETIME cannot have WITH TIME ZONE, and WITHOUT TIME ZONE is the same.
CREATE TABLE t (a DATETIME WITH TIME ZONE);
CREATE TABLE t (b DATETIME(3) WITHOUT TIME ZONE);
-- error 42601: syntax error: unexpected WITH at line 1, column 28 near "(a DATETIME WITH TIME"
-- error 42601: syntax error: unexpected WITHOUT at line 1, column 31 near "(3) WITHOUT TIME"
