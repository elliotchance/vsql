-- # UPPER and LOWER have the type of their argument, including its length
-- # (Syntax Rules, 9).
/* types */
VALUES UPPER('Hello');
-- COL1: HELLO (CHARACTER(5))

/* types */
VALUES LOWER('Hello');
-- COL1: hello (CHARACTER(5))

/* extensions V001-01 */
CREATE TABLE t (a VARCHAR(10));
INSERT INTO t (a) VALUES ('Hello');
EXPLAIN SELECT UPPER(a), LOWER(a) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate COL1, COL2 from step 1

-- # The argument must be one character string.
VALUES UPPER(123);
VALUES LOWER(TRUE);
VALUES UPPER();
VALUES LOWER('abc', 123);
-- error 42883: function does not exist: UPPER(INTEGER)
-- error 42883: function does not exist: LOWER(BOOLEAN)
-- error 42601: syntax error: unexpected ")" at line 1, column 14 near "VALUES UPPER()"
-- error 42601: syntax error: unexpected "," at line 1, column 19 near "LOWER('abc', 123"
