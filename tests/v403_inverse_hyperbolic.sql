-- # ASINH, ACOSH and ATANH are vsql extensions (V403-27 to V403-29), the
-- # inverse hyperbolic functions of PostgreSQL, SQLite, DuckDB and spreadsheets.

/* setup */
CREATE TABLE t (x INT, d DOUBLE PRECISION);
INSERT INTO t (x, d) VALUES (2, 0.5e0), (NULL, NULL);

-- # ASINH is defined for any number.
/* types */
VALUES ROW(ASINH(0), ASINH(1e0), ASINH(-1e0), ASINH(2), ASINH(1e300), ASINH(-1e300));
-- COL1: 0e0 (DOUBLE PRECISION) COL2: 0.88137358702e0 (DOUBLE PRECISION) COL3: -0.88137358702e0 (DOUBLE PRECISION) COL4: 1.443635475179e0 (DOUBLE PRECISION) COL5: 691.468675078774e0 (DOUBLE PRECISION) COL6: -691.468675078774e0 (DOUBLE PRECISION)

-- # ACOSH is at least 0, and the argument must be at least 1.
/* types */
VALUES ROW(ACOSH(1e0), ACOSH(2), ACOSH(10.5), ACOSH(1e300));
-- COL1: 0e0 (DOUBLE PRECISION) COL2: 1.316957896925e0 (DOUBLE PRECISION) COL3: 3.042247112093e0 (DOUBLE PRECISION) COL4: 691.468675078774e0 (DOUBLE PRECISION)

VALUES ACOSH(0.999e0);
-- error 22003: numeric value out of range

VALUES ACOSH(-1);
-- error 22003: numeric value out of range

-- # ATANH is between -1 and 1, but not -1 or 1, which would be infinite.
/* types */
VALUES ROW(ATANH(0), ATANH(0.5e0), ATANH(-0.5e0), ATANH(0.999999e0));
-- COL1: 0e0 (DOUBLE PRECISION) COL2: 0.549306144334e0 (DOUBLE PRECISION) COL3: -0.549306144334e0 (DOUBLE PRECISION) COL4: 7.254328619248e0 (DOUBLE PRECISION)

VALUES ATANH(1);
-- error 22003: numeric value out of range

VALUES ATANH(-1e0);
-- error 22003: numeric value out of range

VALUES ATANH(1.5);
-- error 22003: numeric value out of range

-- # Each one is the inverse of SINH, COSH and TANH.
VALUES ROW(ASINH(SINH(0.75e0)), ACOSH(COSH(0.75e0)), ATANH(TANH(0.75e0)));
-- COL1: 0.75e0 COL2: 0.75e0 COL3: 0.75e0

-- # Any number is converted to a DOUBLE PRECISION.
/* types */
VALUES ROW(ASINH(CAST(1 AS SMALLINT)), ACOSH(CAST(2 AS BIGINT)), ATANH(CAST(0.5 AS DECIMAL(3, 1))), ASINH(CAST(1 AS REAL)));
-- COL1: 0.88137358702e0 (DOUBLE PRECISION) COL2: 1.316957896925e0 (DOUBLE PRECISION) COL3: 0.549306144334e0 (DOUBLE PRECISION) COL4: 0.88137358702e0 (DOUBLE PRECISION)

-- # A DECFLOAT is a DECFLOAT of the same precision. It's computed as a DOUBLE
-- # PRECISION, and the last of its 16 digits depends on the platform's C
-- # library (like EXP, #1767), so ATANH is rounded.
/* types */
VALUES ROW(ASINH(CAST(0 AS DECFLOAT)), ACOSH(CAST(1 AS DECFLOAT(16))), ROUND(ATANH(CAST(0.5 AS DECFLOAT)), 12));
-- COL1: 0 (DECFLOAT(34)) COL2: 0 (DECFLOAT(16)) COL3: 0.549306144334 (DECFLOAT(34))

VALUES ACOSH(CAST(0 AS DECFLOAT));
-- error 22003: numeric value out of range

VALUES ATANH(CAST(1 AS DECFLOAT(16)));
-- error 22003: numeric value out of range

-- # NULL is NULL.
/* types */
VALUES ROW(ASINH(CAST(NULL AS DOUBLE PRECISION)), ACOSH(CAST(NULL AS INTEGER)), ATANH(CAST(NULL AS DECFLOAT)));
-- COL1: NULL (DOUBLE PRECISION) COL2: NULL (DOUBLE PRECISION) COL3: NULL (DECFLOAT(34))

-- # With columns.
SELECT x, ASINH(d), ACOSH(x), ATANH(d) FROM t;
-- X: 2 COL2: 0.48121182506e0 COL3: 1.316957896925e0 COL4: 0.549306144334e0
-- X: NULL COL2: NULL COL3: NULL COL4: NULL

-- # A string isn't a number.
VALUES ASINH('1');
-- error 42883: function does not exist: ASINH(CHARACTER(1))

-- # None of the names are reserved.
CREATE TABLE asinh (asinh INT, acosh INT, atanh INT);
INSERT INTO asinh (asinh, acosh, atanh) VALUES (1, 2, 3);
SELECT asinh, acosh, atanh FROM asinh;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- ASINH: 1 ACOSH: 2 ATANH: 3

-- # The flagger.
/* flags */
SELECT ASINH(d), ACOSH(x), ATANH(d) FROM t WHERE x > 0;
-- #flags V403-27, V403-28, V403-29
-- COL1: 0.48121182506e0 COL2: 1.316957896925e0 COL3: 0.549306144334e0
