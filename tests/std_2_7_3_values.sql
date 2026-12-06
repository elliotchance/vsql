-- # A value without ROW is a row of one column (7.1, Syntax Rules, 1) with the
-- # value's type. A derived table without a correlation name is a vsql
-- # extension (V201-02).
/* extensions V201-02 */
SELECT * FROM (VALUES 1);
-- COL1: 1

/* extensions V001-01 V201-02 */
EXPLAIN SELECT * FROM (VALUES 1);
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER) = ROW(1)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as $1
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2

/* extensions V001-01 V201-02 */
EXPLAIN SELECT * FROM (VALUES 1.23);
-- STEP: 1 DESCRIPTION: VALUES (COL1 NUMERIC(3, 2)) = ROW(1.23)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as $1
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2

/* extensions V201-02 */
SELECT * FROM (VALUES 1.23);
-- COL1: 1.23

-- # Each value after VALUES is a row of its own, so values of different types
-- # in one column are an error (Syntax Rules, 4). ROW(...) makes one row of
-- # many columns.
/* extensions V201-02 */
SELECT * FROM (VALUES 1, 'foo', TRUE);
-- error 42804: data type mismatch in row 2, column 1 of VALUES: expected INTEGER but got CHARACTER(3)

/* extensions V001-01 V201-02 */
EXPLAIN SELECT * FROM (VALUES ROW(1, 'foo', TRUE));
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER, COL2 CHARACTER(3), COL3 BOOLEAN) = ROW(1, 'foo', TRUE)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as $1
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2, COL3 from step 2

/* extensions V001-01 */
EXPLAIN SELECT * FROM (VALUES 1, 'foo', TRUE) AS t1 (abc, col2, "f");
-- error 42804: data type mismatch in row 2, column 1 of VALUES: expected INTEGER but got CHARACTER(3)

/* extensions V001-01 */
EXPLAIN SELECT * FROM (VALUES ROW(1, 'foo', TRUE)) AS t1 (abc, col2, "f");
-- STEP: 1 DESCRIPTION: VALUES (ABC INTEGER, COL2 CHARACTER(3), "f" BOOLEAN) = ROW(1, 'foo', TRUE)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T1
-- STEP: 3 DESCRIPTION: Calculate ABC, COL2, "f" from step 2

SELECT * FROM (VALUES 1, 'foo', TRUE) AS t1 (abc, col2, "f");
SELECT * FROM (VALUES ROW(1, 'foo', TRUE)) AS t1 (abc, col2, "f");
-- error 42804: data type mismatch in row 2, column 1 of VALUES: expected INTEGER but got CHARACTER(3)
-- ABC: 1 COL2: foo f: TRUE

-- # A string literal is CHARACTER of its length, even when it looks like a
-- # number or a timestamp. Without ROW, a string and a number are two rows of
-- # one column, so their types can't be combined.
/* types */
VALUES 'cool';
-- COL1: cool (CHARACTER(4))

/* types */
VALUES 'cool', 12.3;
-- error 42804: data type mismatch in row 2, column 1 of VALUES: expected CHARACTER(4) but got NUMERIC(3, 1)

/* types */
VALUES ROW('cool', 12.3);
-- COL1: cool (CHARACTER(4)) COL2: 12.3 (NUMERIC(3, 1))

/* types */
VALUES '12.3';
-- COL1: 12.3 (CHARACTER(4))

/* types */
VALUES '2022-06-30 21:47:32';
-- COL1: 2022-06-30 21:47:32 (CHARACTER(19))

/* extensions V001-01 */
EXPLAIN VALUES 'hello';
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER(5)) = ROW('hello')

/* extensions V001-01 */
EXPLAIN VALUES 'hello', 1.22;
-- error 42804: data type mismatch in row 2, column 1 of VALUES: expected CHARACTER(5) but got NUMERIC(3, 2)

/* extensions V001-01 */
EXPLAIN VALUES ROW('hello', 1.22);
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER(5), COL2 NUMERIC(3, 2)) = ROW('hello', 1.22)

-- # Several ROWs as a derived table, with and without a correlation name and
-- # a derived column list.
/* extensions V201-02 */
SELECT * FROM (VALUES ROW(123), ROW(456));
-- COL1: 123
-- COL1: 456

/* extensions V001-01 V201-02 */
EXPLAIN SELECT * FROM (VALUES ROW(123), ROW(456));
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER) = ROW(123), ROW(456)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as $1
-- STEP: 3 DESCRIPTION: Calculate COL1 from step 2

/* extensions V201-02 */
SELECT * FROM (VALUES ROW(123, 'hi'), ROW(456, 'there'));
-- COL1: 123 COL2: hi
-- COL1: 456 COL2: there

/* extensions V001-01 V201-02 */
EXPLAIN SELECT * FROM (VALUES ROW(123, 'hi'), ROW(456, 'there'));
-- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER, COL2 CHARACTER(5)) = ROW(123, 'hi'), ROW(456, 'there')
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as $1
-- STEP: 3 DESCRIPTION: Calculate COL1, COL2 from step 2

SELECT * FROM (VALUES ROW(123, 'hi'), ROW(456, 'there')) AS foo (bar, baz);
-- BAR: 123 BAZ: hi
-- BAR: 456 BAZ: there

/* extensions V001-01 */
EXPLAIN SELECT *
FROM (VALUES ROW(123, 'hi'), ROW(456, 'there')) AS foo (bar, baz);
-- STEP: 1 DESCRIPTION: VALUES (BAR INTEGER, BAZ CHARACTER(5)) = ROW(123, 'hi'), ROW(456, 'there')
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as FOO
-- STEP: 3 DESCRIPTION: Calculate BAR, BAZ from step 2

-- # The derived column list must name every column (7.6, Syntax Rules,
-- # 11.b.ii.1.B), and every row must have the same number of columns
-- # (Syntax Rules, 1).
SELECT * FROM (VALUES 1, 2) AS t1 (foo);
-- FOO: 1
-- FOO: 2

SELECT * FROM (VALUES 1, 2) AS t1 (foo, bar, baz);
-- error 42601: syntax error: ROW provides the wrong number of columns for the correlation

SELECT * FROM (VALUES ROW(1, 2), ROW(3, 4)) AS t1 (foo, bar);
-- FOO: 1 BAR: 2
-- FOO: 3 BAR: 4

SELECT * FROM (VALUES ROW(1, 2), ROW(3, 4)) AS t1 (foo);
SELECT * FROM (VALUES ROW(1), ROW(3, 4)) AS t1 (foo, bar);
-- error 42601: syntax error: ROW provides the wrong number of columns for the correlation
-- error 42601: syntax error: VALUES rows must have the same number of columns

-- # FETCH and OFFSET of the outer query apply to the rows of the VALUES. An
-- # OFFSET past the last row returns no rows.
/* extensions V001-01 */
EXPLAIN SELECT * FROM (VALUES ROW(1, 2), ROW(3, 4), ROW(5, 6)) AS t1 (foo, bar)
FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: VALUES (FOO INTEGER, BAR INTEGER) = ROW(1, 2), ROW(3, 4), ROW(5, 6)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T1
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate FOO, BAR from step 3

SELECT * FROM (VALUES ROW(1, 2), ROW(3, 4), ROW(5, 6)) AS t1 (foo, bar)
FETCH FIRST 2 ROWS ONLY;
-- FOO: 1 BAR: 2
-- FOO: 3 BAR: 4

/* extensions V001-01 */
EXPLAIN SELECT * FROM (VALUES ROW(1, 2), ROW(3, 4), ROW(5, 6)) AS t1 (foo, bar)
OFFSET 1 ROW;
-- STEP: 1 DESCRIPTION: VALUES (FOO INTEGER, BAR INTEGER) = ROW(1, 2), ROW(3, 4), ROW(5, 6)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T1
-- STEP: 3 DESCRIPTION: Keep OFFSET 1 ROWS of step 2
-- STEP: 4 DESCRIPTION: Calculate FOO, BAR from step 3

SELECT * FROM (VALUES ROW(1, 2), ROW(3, 4), ROW(5, 6)) AS t1 (foo, bar)
OFFSET 1 ROW;
-- FOO: 3 BAR: 4
-- FOO: 5 BAR: 6

SELECT * FROM (VALUES ROW(1, 2), ROW(3, 4), ROW(5, 6)) AS t1 (foo, bar)
OFFSET 10 ROWS;

-- # Each column's type combines the types of all of its rows (Syntax Rules,
-- # 4): numbers widen to fit every value, a VARCHAR makes the column VARCHAR
-- # and an approximate number makes it DOUBLE PRECISION. Types that can't be
-- # combined, or rows of different degrees, are an error.
/* types */
VALUES 1, 200000, 3;
-- COL1: 1 (INTEGER)
-- COL1: 200000 (INTEGER)
-- COL1: 3 (INTEGER)

/* extensions V001-01 */
EXPLAIN VALUES 'a', 'abc', CAST('de' AS VARCHAR(10));
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER VARYING(10)) = ROW('a'), ROW('abc'), ROW(CAST('de' AS CHARACTER VARYING(10)))

/* extensions V001-01 */
EXPLAIN VALUES ROW(1, 1.5), ROW(2.25, 3e0);
-- STEP: 1 DESCRIPTION: VALUES (COL1 NUMERIC(12, 2), COL2 DOUBLE PRECISION) = ROW(1, 1.5), ROW(2.25, 3e0)

VALUES TRUE, 1;
VALUES ROW(1, 'a'), ROW(2, DATE '2022-06-30');
VALUES ROW(1, 2), ROW(3);
-- error 42804: data type mismatch in row 2, column 1 of VALUES: expected BOOLEAN but got INTEGER
-- error 42804: data type mismatch in row 2, column 2 of VALUES: expected CHARACTER(1) but got DATE
-- error 42601: syntax error: VALUES rows must have the same number of columns

-- # A derived column list over one-column rows, and an OFFSET past the end.
SELECT * FROM (VALUES 1, 2) AS t1 (foo);
-- FOO: 1
-- FOO: 2

SELECT * FROM (VALUES 1, 2) AS t1 (foo) OFFSET 5 ROWS;

-- # OFFSET and FETCH of a VALUES in a derived table.
SELECT * FROM (VALUES 1, 2, 3 OFFSET 1 ROW) AS t (x);
-- X: 2
-- X: 3

SELECT * FROM (VALUES 1, 2, 3 FETCH FIRST 2 ROWS ONLY) AS t (x) ORDER BY x DESC;
-- X: 2
-- X: 1

/* extensions V001-01 */
EXPLAIN SELECT * FROM (VALUES 1, 2, 3 FETCH FIRST 2 ROWS ONLY) AS t (x);
-- STEP: 1 DESCRIPTION: VALUES (X INTEGER) = ROW(1), ROW(2), ROW(3)
-- STEP: 2 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as T
-- STEP: 4 DESCRIPTION: Calculate X from step 3

-- # Rows of the same type keep it. An unconstrained NUMERIC can hold 1.25, so
-- # the column stays NUMERIC, and TIME gets the largest fractional seconds
-- # precision.
/* extensions V001-01 */
EXPLAIN VALUES CAST(1 AS REAL), CAST(2 AS REAL);
-- STEP: 1 DESCRIPTION: VALUES (COL1 REAL) = ROW(CAST(1 AS REAL)), ROW(CAST(2 AS REAL))

/* extensions V001-01 */
EXPLAIN VALUES CAST(1 AS NUMERIC), 1.25;
-- STEP: 1 DESCRIPTION: VALUES (COL1 NUMERIC) = ROW(CAST(1 AS NUMERIC)), ROW(1.25)

/* extensions V001-01 */
EXPLAIN VALUES TRUE, FALSE;
-- STEP: 1 DESCRIPTION: VALUES (COL1 BOOLEAN) = ROW(TRUE), ROW(FALSE)

/* extensions V001-01 */
EXPLAIN VALUES DATE '2022-06-30', DATE '2022-07-01';
-- STEP: 1 DESCRIPTION: VALUES (COL1 DATE) = ROW(DATE '2022-06-30'), ROW(DATE '2022-07-01')

/* extensions V001-01 */
EXPLAIN VALUES TIME '12:00:00', TIME '13:00:00.123';
-- STEP: 1 DESCRIPTION: VALUES (COL1 TIME(3) WITHOUT TIME ZONE) = ROW(TIME '12:00:00'), ROW(TIME '13:00:00.123')
