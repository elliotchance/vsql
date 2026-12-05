-- # Integers are added and multiplied as 64-bit integers, unless the result
-- # overflows. Then the result must be the same as with exact numbers.
VALUES CAST(9223372036854775806 AS BIGINT) + CAST(1 AS BIGINT);
VALUES CAST(9223372036854775807 AS BIGINT) + CAST(1 AS BIGINT);
VALUES CAST(-9223372036854775807 AS BIGINT) - CAST(1 AS BIGINT);
VALUES CAST(-9223372036854775807 AS BIGINT) - CAST(2 AS BIGINT);
VALUES CAST(2147483647 AS BIGINT) * CAST(-2147483648 AS BIGINT);
VALUES CAST(4294967296 AS BIGINT) * CAST(2147483647 AS BIGINT);
VALUES CAST(4294967296 AS BIGINT) * CAST(4294967296 AS BIGINT);
-- COL1: 9223372036854775807
-- error 22003: numeric value out of range
-- COL1: -9223372036854775808
-- error 22003: numeric value out of range
-- COL1: -4611686016279904256
-- COL1: 9223372032559808512
-- error 22003: numeric value out of range

-- # SUM of integers is a BIGINT, also when the values overflow while they are
-- # added but the sum does not.
CREATE TABLE t (x BIGINT);
INSERT INTO t (x) VALUES (9223372036854775807), (1), (-2);
SELECT SUM(x) FROM t;
INSERT INTO t (x) VALUES (2);
SELECT SUM(x) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- COL1: 9223372036854775806
-- msg: INSERT 1
-- error 22003: numeric value out of range

-- # The types of the values of an expression can change between rows.
SELECT x + 1, x + 1.5 FROM (VALUES ROW(1), ROW(2)) AS v (x);
-- COL1: 2 COL2: 2.5
-- COL1: 3 COL2: 3.5
