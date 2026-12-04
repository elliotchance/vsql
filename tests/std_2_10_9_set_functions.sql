/* setup */
CREATE TABLE nums (s SMALLINT, i INTEGER, b BIGINT, n NUMERIC(5, 2), d DECIMAL(5, 2), r REAL, f DOUBLE PRECISION);
INSERT INTO nums (s, i, b, n, d, r, f) VALUES (1, 10, 100, 1.25, 1.25, 1.5, 1.5e0);
INSERT INTO nums (s, i, b, n, d, r, f) VALUES (2, -20, 200, 2.5, 2.5, 2.5, 2.5e0);
INSERT INTO nums (s, i, b, n, d, r, f) VALUES (4, 40, 400, -3.12, -3.12, -3.5, -3.5e0);
INSERT INTO nums (s, i, b, n, d, r, f) VALUES (NULL, NULL, NULL, NULL, NULL, NULL, NULL);

-- # SUM of an integer is a BIGINT, and of a NUMERIC or DECIMAL is one without a
-- # precision (Syntax Rules, 7.g.ii). AVG of an exact number (Syntax Rules,
-- # 7.g.iii), SUM and AVG of an approximate number (Syntax Rules, 7.g.iv), and
-- # MIN and MAX (Syntax Rules, 7.f) are the type of the argument.
/* extensions V001-01 */
EXPLAIN SELECT SUM(s), SUM(i), SUM(b), SUM(n), SUM(d), SUM(r), SUM(f) FROM nums;
-- STEP: 1 DESCRIPTION: Read all of NUMS
-- STEP: 2 DESCRIPTION: Calculate SUM(S), SUM(I), SUM(B), SUM(N), SUM(D), SUM(R), SUM(F) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2, COL3, COL4, COL5, COL6, COL7 from step 2

SELECT SUM(s), SUM(i), SUM(b), SUM(n), SUM(d), SUM(r), SUM(f) FROM nums;
-- warning 01003: null value eliminated in set function
-- COL1: 7 COL2: 30 COL3: 700 COL4: 0.63 COL5: 0.63 COL6: 0.5e0 COL7: 0.5e0

/* extensions V001-01 */
EXPLAIN SELECT AVG(s), AVG(i), AVG(b), AVG(n), AVG(d), AVG(r), AVG(f) FROM nums;
-- STEP: 1 DESCRIPTION: Read all of NUMS
-- STEP: 2 DESCRIPTION: Calculate AVG(S), AVG(I), AVG(B), AVG(N), AVG(D), AVG(R), AVG(F) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2, COL3, COL4, COL5, COL6, COL7 from step 2

SELECT AVG(s), AVG(i), AVG(b), AVG(n), AVG(d), AVG(r), AVG(f) FROM nums;
-- warning 01003: null value eliminated in set function
-- COL1: 2.3333333333333333 COL2: 10.0000000000000000 COL3: 233.3333333333333333 COL4: 0.2100000000000000 COL5: 0.2100000000000000 COL6: 0.166667e0 COL7: 0.166666666667e0

/* extensions V001-01 */
EXPLAIN SELECT MIN(s), MIN(i), MIN(b), MIN(n), MIN(d), MIN(r), MIN(f) FROM nums;
-- STEP: 1 DESCRIPTION: Read all of NUMS
-- STEP: 2 DESCRIPTION: Calculate MIN(S), MIN(I), MIN(B), MIN(N), MIN(D), MIN(R), MIN(F) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2, COL3, COL4, COL5, COL6, COL7 from step 2

SELECT MIN(s), MIN(i), MIN(b), MIN(n), MIN(d), MIN(r), MIN(f) FROM nums;
-- warning 01003: null value eliminated in set function
-- COL1: 1 COL2: -20 COL3: 100 COL4: -3.12 COL5: -3.12 COL6: -3.5e0 COL7: -3.5e0

/* extensions V001-01 */
EXPLAIN SELECT MAX(s), MAX(i), MAX(b), MAX(n), MAX(d), MAX(r), MAX(f) FROM nums;
-- STEP: 1 DESCRIPTION: Read all of NUMS
-- STEP: 2 DESCRIPTION: Calculate MAX(S), MAX(I), MAX(B), MAX(N), MAX(D), MAX(R), MAX(F) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2, COL3, COL4, COL5, COL6, COL7 from step 2

SELECT MAX(s), MAX(i), MAX(b), MAX(n), MAX(d), MAX(r), MAX(f) FROM nums;
-- warning 01003: null value eliminated in set function
-- COL1: 4 COL2: 40 COL3: 400 COL4: 2.50 COL5: 2.50 COL6: 2.5e0 COL7: 2.5e0

-- # Every set function is NULL for an empty set (except COUNT).
SELECT SUM(i), AVG(n), MIN(s), MAX(d), COUNT(f) FROM nums WHERE i > 1000;
-- COL1: NULL COL2: NULL COL3: NULL COL4: NULL COL5: 0

-- # The average of an exact number has a scale of at least 16 (Syntax Rules,
-- # 7.g.iii, the scale is implementation-defined), and is truncated.
SELECT AVG(i), AVG(n) FROM nums WHERE i > 0;
SELECT AVG(n) FROM nums WHERE n > 0;
-- COL1: 25.0000000000000000 COL2: -0.9350000000000000
-- COL1: 1.8750000000000000

-- # The sum of integers is a BIGINT, so it can be larger than the values.
CREATE TABLE big (i INTEGER);
INSERT INTO big (i) VALUES (2147483647);
INSERT INTO big (i) VALUES (2147483647);
SELECT SUM(i), AVG(i) FROM big;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- COL1: 4294967294 COL2: 2147483647.0000000000000000

-- # A SUM out of the range of a BIGINT is an exception (General Rules, 7.d.v).
-- # An AVG isn't, and nor is a SUM that only goes out of range part way.
CREATE TABLE big (b BIGINT);
INSERT INTO big (b) VALUES (9223372036854775807);
INSERT INTO big (b) VALUES (1);
SELECT SUM(b) FROM big;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- error 22003: numeric value out of range

CREATE TABLE big (b BIGINT);
INSERT INTO big (b) VALUES (9223372036854775807);
INSERT INTO big (b) VALUES (9223372036854775807);
SELECT AVG(b) FROM big;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- COL1: 9223372036854775807.0000000000000000

CREATE TABLE big (b BIGINT);
INSERT INTO big (b) VALUES (9223372036854775807);
INSERT INTO big (b) VALUES (1);
INSERT INTO big (b) VALUES (-2);
SELECT SUM(b) FROM big;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- COL1: 9223372036854775806

-- # The sum of exact numbers can have more digits than the argument.
/* extensions V001-01 */
CREATE TABLE big (n NUMERIC(3, 1));
INSERT INTO big (n) VALUES (99.9);
INSERT INTO big (n) VALUES (99.9);
EXPLAIN SELECT SUM(n) FROM big;
SELECT SUM(n) FROM big;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- STEP: 1 DESCRIPTION: Read all of BIG
-- STEP: 2 DESCRIPTION: Calculate SUM(N) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2
-- COL1: 199.8

-- # The same for approximate numbers: a SUM past the largest REAL or DOUBLE
-- # PRECISION is out of range, but their AVG isn't.
CREATE TABLE big (r REAL);
INSERT INTO big (r) VALUES (3e38);
INSERT INTO big (r) VALUES (3e38);
SELECT SUM(r) FROM big;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- error 22003: numeric value out of range

CREATE TABLE big (r REAL);
INSERT INTO big (r) VALUES (3e38);
INSERT INTO big (r) VALUES (3e38);
SELECT AVG(r) FROM big;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- COL1: 3e+38

CREATE TABLE big (f DOUBLE PRECISION);
INSERT INTO big (f) VALUES (1e308);
INSERT INTO big (f) VALUES (1e308);
SELECT SUM(f) FROM big;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- error 22003: numeric value out of range

-- # MIN and MAX work with any type that can be ordered.
/* extensions V001-01 */
CREATE TABLE t (c CHARACTER(5), v VARCHAR(10), bo BOOLEAN, d DATE, t TIME, tz TIME WITH TIME ZONE, ts TIMESTAMP, tstz TIMESTAMP WITH TIME ZONE);
INSERT INTO t (c, v, bo, d, t, tz, ts, tstz) VALUES ('b', 'banana', TRUE, DATE '2022-06-30', TIME '12:34:56', TIME '12:00:00+05:00', TIMESTAMP '2022-06-30 12:34:56', TIMESTAMP '2022-06-30 12:00:00+05:00');
INSERT INTO t (c, v, bo, d, t, tz, ts, tstz) VALUES ('a', 'cherry', FALSE, DATE '2021-01-01', TIME '01:02:03', TIME '10:00:00+01:00', TIMESTAMP '2021-01-01 01:02:03', TIMESTAMP '2022-06-30 10:00:00+01:00');
INSERT INTO t (c, v, bo, d, t, tz, ts, tstz) VALUES ('c', 'apple', NULL, DATE '2023-12-31', TIME '23:59:59', TIME '09:00:00-02:00', TIMESTAMP '2023-12-31 23:59:59', TIMESTAMP '2022-06-30 09:00:00-02:00');
EXPLAIN SELECT MIN(c), MAX(c), MIN(v), MAX(v), MIN(bo), MAX(bo), MIN(d), MAX(d), MIN(t), MAX(t), MIN(tz), MAX(tz), MIN(ts), MAX(ts), MIN(tstz), MAX(tstz) FROM t;
SELECT MIN(c), MAX(c), MIN(v), MAX(v), MIN(bo), MAX(bo), MIN(d), MAX(d) FROM t;
SELECT MIN(t), MAX(t), MIN(tz), MAX(tz), MIN(ts), MAX(ts), MIN(tstz), MAX(tstz) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate MIN(C), MAX(C), MIN(V), MAX(V), MIN(BO), MAX(BO), MIN(D), MAX(D), MIN(T), MAX(T), MIN(TZ), MAX(TZ), MIN(TS), MAX(TS), MIN(TSTZ), MAX(TSTZ) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2, COL3, COL4, COL5, COL6, COL7, COL8, COL9, COL10, COL11, COL12, COL13, COL14, COL15, COL16 from step 2
-- warning 01003: null value eliminated in set function
-- COL1: a     COL2: c     COL3: apple COL4: cherry COL5: FALSE COL6: TRUE COL7: 2021-01-01 COL8: 2023-12-31
-- COL1: 01:02:03 COL2: 23:59:59 COL3: 12:00:00+0500 COL4: 09:00:00-0200 COL5: 2021-01-01T01:02:03.000000 COL6: 2023-12-31T23:59:59.000000 COL7: 2022-06-30T12:00:00.000000+0500 COL8: 2022-06-30T09:00:00.000000-0200

-- # With GROUP BY, each group has its own result.
CREATE TABLE t (x INTEGER, v VARCHAR(10));
INSERT INTO t (x, v) VALUES (1, 'b');
INSERT INTO t (x, v) VALUES (1, 'a');
INSERT INTO t (x, v) VALUES (2, 'c');
SELECT x, MIN(v), MAX(v), SUM(x), AVG(x) FROM t GROUP BY x;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- X: 1 COL2: a COL3: b COL4: 2 COL5: 1.0000000000000000
-- X: 2 COL2: c COL3: c COL4: 2 COL5: 2.0000000000000000

-- # SUM and AVG need a number.
CREATE TABLE t (d DATE);
SELECT AVG(d) FROM t;
-- msg: CREATE TABLE 1
-- error 42883: function does not exist: AVG(DATE)

CREATE TABLE t (b BOOLEAN);
SELECT SUM(b) FROM t;
-- msg: CREATE TABLE 1
-- error 42883: function does not exist: SUM(BOOLEAN)

-- # Set functions can be used in expressions.
SELECT SUM(i) * 2, AVG(n) + 1, MAX(s) - MIN(s) FROM nums;
-- warning 01003: null value eliminated in set function
-- COL1: 60 COL2: 1.2100000000000000 COL3: 3

-- # The example from #1579: the averages aren't truncated to the scale of the
-- # values.
/* types */
CREATE TABLE t (price DECIMAL(10, 2), qty INTEGER);
INSERT INTO t VALUES (1.50, 10), (0.25, 40), (4.00, 5), (3.00, 2);
SELECT AVG(price), AVG(qty) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- COL1: 2.1875000000000000 (DECIMAL(24, 16)) COL2: 14.2500000000000000 (NUMERIC(26, 16))

-- # A scale of more than 16 is kept, and an average without a precision has
-- # none.
/* types */
CREATE TABLE t (x NUMERIC(30, 20), y NUMERIC);
INSERT INTO t VALUES (1, 1), (0, 0), (0, 0);
SELECT AVG(x), AVG(y) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- COL1: 0.33333333333333333333 (NUMERIC(30, 20)) COL2: 0.3333333333333333 (NUMERIC)
