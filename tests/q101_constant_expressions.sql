-- # Q101: Constant expressions (see docs/query-optimizations.rst). Each test
-- # runs a query with the optimization, and again after SET OPTIMIZATIONS
-- # DISABLE, to show what it changes in the plan that runs. The results are the
-- # same, unless the rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q101-01 calculates 10 + 10 one time, and the step shows its value. Without
-- # it, the expression is calculated for each row. The steps don't count the
-- # work that it saves.
/* extensions V017-01 */
SELECT id FROM t WHERE x = 10 + 10;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
SELECT id FROM t WHERE x = 10 + 10;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 + 10 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-01 calculates each part of a nested expression one time.
/* extensions V017-01 */
SELECT id FROM t WHERE x = (1 + 2) * 10 - 10;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
SELECT id FROM t WHERE x = (1 + 2) * 10 - 10;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = (1 + 2) * 10 - 10 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-01 calculates a function of a constant one time.
/* extensions V017-01 */
SELECT id FROM t WHERE x = ABS(-20);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
SELECT id FROM t WHERE x = ABS(-20);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = ABS(-20) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-06 calculates a CAST of a constant one time.
/* extensions V017-01 */
SELECT id FROM t WHERE x = CAST('20' AS INT);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-06';
SELECT id FROM t WHERE x = CAST('20' AS INT);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-06
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = CAST('20' AS INTEGER) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-06 is for the whole CAST, so 1 + 2 in it doesn't show Q101-01.
-- # Without Q101-06, the CAST is calculated for each row, but 1 + 2 is still
-- # calculated one time (Q101-01). A CAST in a larger number is part of that
-- # number, which is still calculated one time (Q101-01).
/* extensions V017-01 */
SELECT id FROM t WHERE x = CAST(10 + 10 AS BIGINT);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-06';
SELECT id FROM t WHERE x = CAST(10 + 10 AS BIGINT);
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT id FROM t WHERE x = CAST(1 + 2 AS BIGINT) * 10 - 10;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-06
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = CAST(20 AS BIGINT) OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Each code is for one kind of constant expression, so without Q101-01, a
-- # CAST is still calculated one time (Q101-06).
/* extensions V017-01 */
SELECT id FROM t WHERE x = CAST('20' AS INT);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
SELECT id FROM t WHERE x = CAST('20' AS INT);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-06
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-06
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-02 calculates a constant character string one time.
/* extensions V017-01 */
SELECT id FROM t WHERE y = 'a' || 'b' OR y = 'b';
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-02';
SELECT id FROM t WHERE y = 'a' || 'b' OR y = 'b';
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'ab' OR Y = 'b' OPTIMIZATIONS: Q101-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'a' || 'b' OR Y = 'b' OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-03 calculates a constant binary string one time.
/* extensions V017-01 */
SELECT id FROM t WHERE HEX_TO_BINARY('0' || CAST(x / 10 AS VARCHAR(1)) || 'ff') = X'02' || X'FF';
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-03';
SELECT id FROM t WHERE HEX_TO_BINARY('0' || CAST(x / 10 AS VARCHAR(1)) || 'ff') = X'02' || X'FF';
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where HEX_TO_BINARY('0' || CAST(X / 10 AS CHARACTER VARYING(1)) || 'ff') = X'02FF' OPTIMIZATIONS: Q101-03
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where HEX_TO_BINARY('0' || CAST(X / 10 AS CHARACTER VARYING(1)) || 'ff') = X'02' || X'FF' OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-04 calculates a constant datetime one time. The left side uses X,
-- # so it isn't constant.
/* extensions V017-01 */
SELECT id FROM t WHERE DATE '2020-01-01' + x * INTERVAL '1' DAY = DATE '2020-01-01' + INTERVAL '20' DAY;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-04';
SELECT id FROM t WHERE DATE '2020-01-01' + x * INTERVAL '1' DAY = DATE '2020-01-01' + INTERVAL '20' DAY;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where DATE '2020-01-01' + X * INTERVAL '1' DAY(2) = DATE '2020-01-21' OPTIMIZATIONS: Q101-04
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where DATE '2020-01-01' + X * INTERVAL '1' DAY(2) = DATE '2020-01-01' + INTERVAL '20' DAY(2) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-04 calculates a constant interval one time.
/* extensions V017-01 */
SELECT id FROM t WHERE x * INTERVAL '1' DAY = INTERVAL '10' DAY + INTERVAL '10' DAY;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-04';
SELECT id FROM t WHERE x * INTERVAL '1' DAY = INTERVAL '10' DAY + INTERVAL '10' DAY;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X * INTERVAL '1' DAY(2) = INTERVAL '20' DAY(8) OPTIMIZATIONS: Q101-04
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X * INTERVAL '1' DAY(2) = INTERVAL '10' DAY(2) + INTERVAL '10' DAY(2) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-05 calculates a constant condition one time.
/* extensions V017-01 */
SELECT id FROM t WHERE x = 20 OR 1 = 2;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-05';
SELECT id FROM t WHERE x = 20 OR 1 = 2;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OR FALSE OPTIMIZATIONS: Q101-05
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OR 1 = 2 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-07 parses a constant JSON value one time.
/* extensions V017-01 */
SELECT id FROM t WHERE JSON('[' || CAST(x AS VARCHAR(2)) || ']') = JSON('[20]');
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-07';
SELECT id FROM t WHERE JSON('[' || CAST(x AS VARCHAR(2)) || ']') = JSON('[20]');
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where JSON('[' || CAST(X AS CHARACTER VARYING(2)) || ']') = JSON('[20]') OPTIMIZATIONS: Q101-07
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where JSON('[' || CAST(X AS CHARACTER VARYING(2)) || ']') = JSON('[20]') OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-01 calculates only the constant side of a comparison. X * (1 + 1) uses
-- # a column, so only 1 + 1 is constant.
/* extensions V017-01 */
SELECT id FROM t WHERE x * (1 + 1) = 20 + 20;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
SELECT id FROM t WHERE x * (1 + 1) = 20 + 20;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X * 2 = 40 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X * (1 + 1) = 20 + 20 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-01 calculates each constant of an IN list and a BETWEEN.
/* extensions V017-01 */
SELECT id FROM t WHERE x IN (5 + 5, 15 + 15) AND x BETWEEN 1 + 1 AND 25 + 5;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
SELECT id FROM t WHERE x IN (5 + 5, 15 + 15) AND x BETWEEN 1 + 1 AND 25 + 5;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IN (10, 30) AND X BETWEEN 2 AND 30 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X IN (5 + 5, 15 + 15) AND X BETWEEN 1 + 1 AND 25 + 5 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-01 keeps the data type of the value, so 1.5 + 1.5 is a NUMERIC.
/* extensions V017-01 */
SELECT id, 1.5 + 1.5 AS n FROM t WHERE x > 1.5 + 1.5;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
SELECT id, 1.5 + 1.5 AS n FROM t WHERE x > 1.5 + 1.5;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1 N: 3.0
-- ID: 2 N: 3.0
-- ID: 3 N: 3.0
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 3.0 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID, N from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 N: 3.0
-- ID: 2 N: 3.0
-- ID: 3 N: 3.0
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X > 1.5 + 1.5 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID, N from step 2 OPTIMIZATIONS: NULL

-- # Q101-01 calculates an expression that uses a parameter one time.
/* extensions V017-01 */
/* params 10 */
SELECT id FROM t WHERE x = ? + 10;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
/* params 10 */
SELECT id FROM t WHERE x = ? + 10;
SELECT step, description, optimizations FROM vsql.last_explain;
-- #params SELECT id FROM t WHERE x = 10.0e0 + 10
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 + 10 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- #params SELECT id FROM t WHERE x = 10.0e0 + 10
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 + 10 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # A literal alone isn't calculated, so Q101-01 isn't used.
SELECT id FROM t WHERE x = 20;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # A constant expression in the select list is also calculated one time, but
-- # that step doesn't show the code.
SELECT id, 10 + 10 AS n FROM t;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1 N: 20
-- ID: 2 N: 20
-- ID: 3 N: 20
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Calculate ID, N from step 1 OPTIMIZATIONS: NULL

-- # With Q101-01, the error of 1 / 0 is raised when the first row is checked,
-- # the same as without it.
/* extensions V017-01 */
SELECT id FROM t WHERE x = 1 / 0;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
SELECT id FROM t WHERE x = 1 / 0;
SELECT step, description, optimizations FROM vsql.last_explain;
-- error 22012: division by zero
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 1 / 0 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- error 22012: division by zero
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 1 / 0 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # With Q101-01, the error of 1 / 0 isn't raised when there are no rows, the
-- # same as without it.
/* extensions V017-01 */
SELECT id FROM t WHERE id > 5 AND x = 1 / 0;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-01';
SELECT id FROM t WHERE id > 5 AND x = 1 / 0;
SELECT step, description, optimizations FROM vsql.last_explain;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 5 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 1 / 0 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 5 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 1 / 0 OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-02 calculates a string function one time.
/* extensions V017-01 */
SELECT id FROM t WHERE y = LOWER('B');
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-02';
SELECT id FROM t WHERE y = LOWER('B');
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'b' OPTIMIZATIONS: Q101-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = LOWER('B') OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-02 calculates SUBSTRING and TRIM one time.
/* extensions V017-01 */
SELECT id FROM t WHERE y = SUBSTRING('abc' FROM 2 FOR 1) OR y = TRIM('  c  ');
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-02';
SELECT id FROM t WHERE y = SUBSTRING('abc' FROM 2 FOR 1) OR y = TRIM('  c  ');
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'b' OR Y = 'c' OPTIMIZATIONS: Q101-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = SUBSTRING('abc' FROM 2 FOR 1) OR Y = TRIM(BOTH FROM '  c  ') OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-02 calculates a concatenation one time.
/* extensions V017-01 */
SELECT id FROM t WHERE y = 'b' || '';
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-02';
SELECT id FROM t WHERE y = 'b' || '';
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'b' OPTIMIZATIONS: Q101-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'b' || '' OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # A constant expression that adds a warning adds it for each row, the same as
-- # without Q101-06.
/* extensions V017-01 */
SELECT id FROM t WHERE y = CAST('bcd' AS VARCHAR(1));
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-06';
SELECT id FROM t WHERE y = CAST('bcd' AS VARCHAR(1));
SELECT step, description, optimizations FROM vsql.last_explain;
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'b' OPTIMIZATIONS: Q101-06
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = CAST('bcd' AS CHARACTER VARYING(1)) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # A constant expression that adds a warning doesn't add it when there are no
-- # rows, the same as without Q101-06.
/* extensions V017-01 */
SELECT id FROM t WHERE id > 5 AND y = CAST('bcd' AS VARCHAR(1));
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-06';
SELECT id FROM t WHERE id > 5 AND y = CAST('bcd' AS VARCHAR(1));
SELECT step, description, optimizations FROM vsql.last_explain;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 5 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = 'b' OPTIMIZATIONS: Q101-06
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID > 5 OPTIMIZATIONS: Q201-01, Q203-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = CAST('bcd' AS CHARACTER VARYING(1)) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # An expression with a parameter is calculated at the first row, and its
-- # warning is added again for each row.
/* extensions V017-01 */
/* params 'b' */
SELECT id FROM t WHERE y = CAST(? || 'cd' AS VARCHAR(1));
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-06';
/* params 'b' */
SELECT id FROM t WHERE y = CAST(? || 'cd' AS VARCHAR(1));
SELECT step, description, optimizations FROM vsql.last_explain;
-- #params SELECT id FROM t WHERE y = CAST('b' || 'cd' AS VARCHAR(1))
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = CAST('b' || 'cd' AS CHARACTER VARYING(1)) OPTIMIZATIONS: Q101-06
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- #params SELECT id FROM t WHERE y = CAST('b' || 'cd' AS VARCHAR(1))
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where Y = CAST('b' || 'cd' AS CHARACTER VARYING(1)) OPTIMIZATIONS: Q101-02
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-08 calculates a call of a DETERMINISTIC function with constant
-- # arguments one time. A function that isn't DETERMINISTIC is calculated for
-- # each row.
/* extensions V017-01 */
CREATE FUNCTION twice(n INT) RETURNS INT CONTAINS SQL DETERMINISTIC RETURN n * 2;
CREATE FUNCTION thrice(n INT) RETURNS INT CONTAINS SQL NOT DETERMINISTIC RETURN n * 3;
SELECT id FROM t WHERE x = twice(5 + 5);
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT id FROM t WHERE x = thrice(10);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-08';
SELECT id FROM t WHERE x = twice(5 + 5);
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 20 OPTIMIZATIONS: Q101-08
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = THRICE(10) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = TWICE(10) OPTIMIZATIONS: Q101-01, Q104-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-08 also calculates a DETERMINISTIC function of create_function one
-- # time. vsql doesn't check that the function is deterministic. A larger
-- # constant expression has its own code. Without Q101-08, the larger
-- # expression isn't a constant, so the function is called for each row.
/* extensions V017-01 */
/* external_function CREATE FUNCTION nulls(a INT, b INT) RETURNS INT NO SQL DETERMINISTIC LANGUAGE C EXTERNAL */
/* external_function CREATE FUNCTION nulls_now(a INT, b INT) RETURNS INT NO SQL LANGUAGE C EXTERNAL */
SELECT id FROM t WHERE x = 10 + nulls(1, 2);
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT id FROM t WHERE x = 10 + nulls_now(1, 2);
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q101-08';
SELECT id FROM t WHERE x = 10 + nulls(1, 2);
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 OPTIMIZATIONS: Q101-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- ID: 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 + NULLS_NOW(1, 2) OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where X = 10 + NULLS(1, 2) OPTIMIZATIONS: Q104-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # Q101-08 is the code for each data type of the result. An error of the
-- # function is only raised if there's a row.
CREATE FUNCTION tag(s VARCHAR(10)) RETURNS VARCHAR(12) CONTAINS SQL DETERMINISTIC RETURN '<' || s || '>';
CREATE FUNCTION bad(n INT) RETURNS INT CONTAINS SQL DETERMINISTIC RETURN 1 / n;
CREATE TABLE no_rows (x INT);
SELECT id FROM t WHERE tag(y) = tag('b');
SELECT step, description, optimizations FROM vsql.last_explain;
SELECT x FROM no_rows WHERE x = bad(0);
SELECT id FROM t WHERE x = bad(0);
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where TAG(Y) = '<b>' OPTIMIZATIONS: Q101-08, Q104-01
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL
-- error 22012: division by zero
