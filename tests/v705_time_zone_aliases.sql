-- # TIMESTAMPTZ and TIMETZ are vsql extensions: aliases for TIMESTAMP WITH
-- # TIME ZONE and TIME WITH TIME ZONE, as in PostgreSQL (6.1, <data type>).
/* extensions V705-01 V705-02 */
CREATE TABLE t (a TIMESTAMPTZ, b TIMESTAMPTZ(3), c TIMETZ, d TIMETZ(0));
INSERT INTO t (a, b, c, d) VALUES (TIMESTAMP '2022-06-30 21:47:32.123456+05:00', TIMESTAMP '2022-06-30 21:47:32.123456+05:00', TIME '21:47:32.123456+05:00', TIME '21:47:32.123456+05:00');
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: 2022-06-30T21:47:32.123456+0500 B: 2022-06-30T21:47:32.123+0500 C: 21:47:32+0500 D: 21:47:32+0500

-- # Without a precision it is TIMESTAMP(6) WITH TIME ZONE or TIME(0) WITH TIME
-- # ZONE (Syntax Rules, 36 and 34).
/* types */
/* extensions V705-01 V705-02 */
VALUES CAST(TIMESTAMP '2022-06-30 12:34:56' AS TIMESTAMPTZ);
VALUES CAST(TIME '12:34:56' AS TIMETZ);
-- COL1: 2022-06-30T12:34:56.000000+0500 (TIMESTAMP(6) WITH TIME ZONE)
-- COL1: 12:34:56+0500 (TIME(0) WITH TIME ZONE)

/* types */
/* extensions V705-01 V705-02 */
VALUES CAST(TIMESTAMP '2022-06-30 12:34:56.123456' AS TIMESTAMPTZ(3));
VALUES CAST(TIME '12:34:56.123456+05:00' AS TIMETZ(3));
-- COL1: 2022-06-30T12:34:56.123+0500 (TIMESTAMP(3) WITH TIME ZONE)
-- COL1: 12:34:56.123+0500 (TIME(3) WITH TIME ZONE)

-- # The maximum precision is 6, the same as TIMESTAMP and TIME.
VALUES CAST(TIMESTAMP '2022-06-30 12:34:56' AS TIMESTAMPTZ(7));
VALUES CAST(TIME '12:34:56' AS TIMETZ(7));
-- error 42601: syntax error: TIMESTAMP(7): cannot have precision greater than 6
-- error 42601: syntax error: TIME(7): cannot have precision greater than 6

-- # They are not reserved words, so they can still be names.
CREATE TABLE t (timestamptz INT, timetz INT);
INSERT INTO t (timestamptz, timetz) VALUES (1, 2);
SELECT timestamptz, timetz FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- TIMESTAMPTZ: 1 TIMETZ: 2

/* extensions V705-01 V705-02 */
CREATE TABLE t (a TIMESTAMPTZ(3), b TIMETZ(2));
SELECT column_name, data_type, datetime_precision FROM information_schema.columns WHERE table_name = 'T' ORDER BY ordinal_position;
-- msg: CREATE TABLE 1
-- COLUMN_NAME: A DATA_TYPE: TIMESTAMP WITH TIME ZONE DATETIME_PRECISION: 3
-- COLUMN_NAME: B DATA_TYPE: TIME WITH TIME ZONE DATETIME_PRECISION: 2

/* flags */
/* extensions V705-01 V705-02 */
CREATE TABLE t (a TIMESTAMPTZ, b TIMETZ);
-- #flags V705-01, V705-02
-- msg: CREATE TABLE 1

/* flags */
/* extensions V705-01 V705-02 */
CREATE TABLE t (a TIMESTAMPTZ(3), b TIMETZ(2));
-- #flags F555, V705-01, V705-02
-- msg: CREATE TABLE 1

-- # WITH TIME ZONE is not allowed after TIMESTAMPTZ, or WITHOUT after TIMETZ.
CREATE TABLE t (a TIMESTAMPTZ WITH TIME ZONE);
CREATE TABLE t (b TIMETZ(3) WITHOUT TIME ZONE);
-- error 42601: syntax error: unexpected WITH at line 1, column 31 near "(a TIMESTAMPTZ WITH TIME"
-- error 42601: syntax error: unexpected WITHOUT at line 1, column 29 near "(3) WITHOUT TIME"
