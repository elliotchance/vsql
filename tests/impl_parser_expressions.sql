-- # Each form of expression that the hand-written parser has (see
-- # vsql/parser.v). The tests check every statement that it parses against the
-- # LALR parser (see vsql/parser_check_d_vsqltest.v), so these are also the
-- # edge cases of that.
/* setup */
CREATE TABLE t (x INT, b BOOLEAN, s VARCHAR(20), v VARBINARY(10));
INSERT INTO t (x, b, s, v) VALUES (1, TRUE, 'a', X'00');

-- # NOT applies to the boolean test after it, including a predicate. A
-- # boolean operation is flagged with T031.
/* flags */
UPDATE t SET b = NOT x = 1;
SELECT b FROM t;
-- flags: T031
-- msg: UPDATE 1
-- flags:
-- B: FALSE

-- # A boolean test of a predicate, and each truth value (F571).
/* flags */
UPDATE t SET x = 2 WHERE x = 1 IS TRUE;
UPDATE t SET x = 3 WHERE x = 2 IS NOT FALSE;
UPDATE t SET x = 4 WHERE x = 3 IS NOT UNKNOWN;
UPDATE t SET x = 5 WHERE x = 9 IS FALSE;
UPDATE t SET x = 6 WHERE x = 5 IS NOT TRUE;
UPDATE t SET x = 7 WHERE b IS UNKNOWN;
SELECT x FROM t;
-- flags: F571
-- msg: UPDATE 1
-- flags: F571
-- msg: UPDATE 1
-- flags: F571
-- msg: UPDATE 1
-- flags: F571
-- msg: UPDATE 1
-- flags: F571
-- warning 02000: no data
-- msg: UPDATE 0
-- flags: F571
-- warning 02000: no data
-- msg: UPDATE 0
-- flags:
-- X: 5

-- # A boolean value expression in parentheses is a boolean predicand, also
-- # in a predicate (where it's a boolean operation).
/* flags */
UPDATE t SET b = (x = 1) OR b;
UPDATE t SET x = 8 WHERE (x = 1) = b;
SELECT x, b FROM t;
-- flags: T031
-- msg: UPDATE 1
-- flags: T031
-- msg: UPDATE 1
-- flags:
-- X: 8 B: TRUE

-- # A common value expression in parentheses, on its own or in a predicate,
-- # and each not equals operator.
/* extensions V301-01 */
UPDATE t SET x = (x + 1);
UPDATE t SET x = 9 WHERE (x + 0) = 2 OR x + 1 = 3;
UPDATE t SET x = 10 WHERE x <> 9 AND x != 9 OR x = (x * 1);
SELECT x FROM t;
-- msg: UPDATE 1
-- msg: UPDATE 1
-- msg: UPDATE 1
-- X: 10

-- # Values and concatenation.
/* flags */
UPDATE t SET s = CURRENT_SCHEMA;
UPDATE t SET s = s || CURRENT_CATALOG || '!', v = X'01', b = UNKNOWN;
SELECT * FROM t;
-- flags: F763
-- msg: UPDATE 1
-- flags: F762, T021, T031
-- msg: UPDATE 1
-- flags:
-- X: 1 B: UNKNOWN S: PUBLIC:memory:! V: 01

-- # A datetime value function on its own, or as a numeric primary, with or
-- # without a precision (F555).
UPDATE t SET x = 12 WHERE CURRENT_DATE - CURRENT_DATE IS NOT NULL;
SELECT x FROM t;
-- msg: UPDATE 1
-- X: 12

/* flags */
UPDATE t SET x = 13 WHERE CURRENT_TIME(3) IS NOT NULL AND CURRENT_TIMESTAMP(3) IS NOT NULL;
SELECT x FROM t;
-- flags: F411, F555
-- msg: UPDATE 1
-- flags:
-- X: 13
