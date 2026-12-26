-- # INT2, INT4 and INT8 are the PostgreSQL names of SMALLINT, INTEGER and
-- # BIGINT (V702-01 to V702-03). They are the same types, so a column declared
-- # with one of them has the name of the standard type.
/* extensions V702-01 V702-02 V702-03 */
CREATE TABLE t (a INT2, b INT4, c INT8);
SELECT column_name, data_type, numeric_precision FROM information_schema.columns WHERE table_name = 'T' ORDER BY column_name;
-- msg: CREATE TABLE 1
-- COLUMN_NAME: A DATA_TYPE: SMALLINT NUMERIC_PRECISION: 16
-- COLUMN_NAME: B DATA_TYPE: INTEGER NUMERIC_PRECISION: 32
-- COLUMN_NAME: C DATA_TYPE: BIGINT NUMERIC_PRECISION: 64

/* extensions V702-01 V702-02 V702-03 */
/* types */
VALUES ROW(CAST(1 AS INT2), CAST(2 AS INT4), CAST(3 AS INT8));
-- COL1: 1 (SMALLINT) COL2: 2 (INTEGER) COL3: 3 (BIGINT)

-- # They are non-reserved words, so they are still names.
CREATE TABLE t (int2 INT, int4 INT, int8 INT);
INSERT INTO t (int2, int4, int8) VALUES (1, 2, 3);
SELECT int2, int4, int8 FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- INT2: 1 INT4: 2 INT8: 3

-- # A name can be the same as the type of its column.
/* extensions V702-01 */
CREATE TABLE t (int2 INT2);
INSERT INTO t (int2) VALUES (1);
SELECT int2 FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- INT2: 1

-- # An alias has the limits of its type. The words are not case sensitive.
/* extensions V702-01 */
CREATE TABLE t (x int2);
INSERT INTO t (x) VALUES (32768);
INSERT INTO t (x) VALUES (32767);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- error 22003: numeric value out of range
-- msg: INSERT 1
-- X: 32767

-- # Each alias is flagged, and INT8 also needs T071 for BIGINT.
/* extensions V702-01 V702-02 V702-03 */
/* flags */
CREATE TABLE t (a INT2, b INT4, c INT8);
-- #flags T071, V702-01, V702-02, V702-03
-- msg: CREATE TABLE 1

/* extensions V702-01 */
/* flags */
VALUES CAST(1 AS INT2);
-- #flags F641, F661, V702-01
-- COL1: 1

/* extensions V702-02 */
/* flags */
VALUES CAST(1 AS INT4);
-- #flags F641, F661, V702-02
-- COL1: 1

/* extensions V702-03 */
/* flags */
VALUES CAST(1 AS INT8);
-- #flags F641, F661, T071, V702-03
-- COL1: 1
