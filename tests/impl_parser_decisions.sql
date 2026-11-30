-- # Each lookahead decision of the parser (see "Lookahead Decisions" in
-- # docs/contributing.rst).
/* setup */
CREATE TABLE t (x INT, y INT);
INSERT INTO t (x, y) VALUES (1, 2);
CREATE TABLE u (x INT);
INSERT INTO u (x) VALUES (1);

-- # A value on its own is a boolean_value_expression, but with an operator or
-- # in parentheses it's a common_value_expression.
/* types */
SELECT x + 1, (x), x = 1 FROM t;
-- COL1: 2 (INTEGER) COL2: 1 (INTEGER) COL3: TRUE (BOOLEAN)

-- # A predicate is decided by the token after its first operand.
SELECT x FROM t WHERE x NOT BETWEEN 2 AND 3 AND y NOT IN (5) AND y IS NOT NULL;
-- X: 1

-- # A query in parentheses (in any number of them) is a subquery, but not when
-- # it's an operand of an operator.
/* extensions V201-01 */
SELECT ((SELECT 1)), ((SELECT 1) + 1), ((((SELECT 2)))) FROM t;
-- COL1: 1 COL2: 2 COL3: 2

-- # A row in parentheses can start with a subquery.
/* extensions V201-01 */
SELECT x FROM t WHERE ((SELECT 1), 2) = (x, y);
-- X: 1

-- # A query in parentheses is the whole query, unless a set operator or a
-- # clause follows it.
/* extensions V202-01 */
(SELECT x FROM t);
(SELECT x FROM t) UNION SELECT 3 FROM t;
(SELECT x FROM t) ORDER BY 1;
-- X: 1
-- X: 1
-- X: 3
-- X: 1

-- # A table in parentheses is a derived table, unless it's followed by a join.
SELECT * FROM (SELECT x FROM t) AS a;
SELECT * FROM ((SELECT x FROM t) AS a JOIN u ON a.x = u.x);
-- X: 1
-- X: 1 X: 1

-- # The right of a JOIN with ON is a whole table reference.
SELECT * FROM t JOIN u JOIN t AS t2 ON u.x = t2.x ON t.x = u.x;
-- X: 1 Y: 2 X: 1 X: 1 Y: 2

-- # A name followed by a left parenthesis is a function, and IF ( is always the
-- # IF function.
/* extensions V401-01 */
SELECT ABS(-x), IF(x = 1, 'one', 'other') FROM t;
-- COL1: 1 COL2: one

-- # NULL is only a value before a cast.
/* extensions V303-01 */
SELECT NULL::INT, CAST(NULL AS INT) FROM t;
-- COL1: NULL COL2: NULL

-- # SOME or ANY followed by a subquery is a quantified comparison, otherwise
-- # it's an aggregate function.
/* extensions V201-01 */
SELECT x FROM t WHERE x = ANY (SELECT x FROM u);
SELECT ANY ((SELECT TRUE) AND TRUE) FROM t;
-- X: 1
-- error 42601: syntax error: a subquery cannot be used in an aggregate function

-- # IN is followed by a subquery or a list of values, which can start with a
-- # subquery.
/* extensions V201-01 */
SELECT x FROM t WHERE x IN (SELECT x FROM u) AND x IN ((SELECT 1), 2) AND x IN ((SELECT 1));
-- X: 1

-- # LIMIT n, m is an offset and a count.
/* extensions V203-01 V203-03 */
SELECT x FROM t LIMIT 0, 1;
SELECT x FROM t LIMIT 1;
-- X: 1
-- X: 1

-- # TIME followed by WITH or WITHOUT has a time zone.
/* types */
VALUES CAST(TIME '12:34:56' AS TIME WITHOUT TIME ZONE);
-- COL1: 12:34:56 (TIME(0) WITHOUT TIME ZONE)

-- # IF EXISTS is only that when EXISTS follows IF, which can be a name.
/* extensions V104-01 V104-02 */
CREATE TABLE if (x INT);
DROP TABLE IF EXISTS if;
DROP TABLE IF EXISTS if;
-- msg: CREATE TABLE 1
-- msg: DROP TABLE 1
-- msg: DROP TABLE 0

-- # GENERATED ALWAYS AS followed by "(" is a generation clause, otherwise it's
-- # an identity column. NOT DEFERRABLE is a constraint characteristic.
CREATE TABLE g (a INT GENERATED ALWAYS AS IDENTITY, b INT GENERATED ALWAYS AS (a * 2), c INT NOT NULL NOT DEFERRABLE);
-- msg: CREATE TABLE 1

-- # Names in parentheses followed by AS are the columns of a query.
/* extensions V103-02 V103-03 */
CREATE TABLE c (a, b) AS SELECT x, y FROM t;
SELECT * FROM c;
-- msg: CREATE TABLE 1
-- A: 1 B: 2

-- # A VALUES followed by a set operator is the start of the query of an
-- # INSERT.
INSERT INTO u VALUES (5) UNION VALUES (6);
SELECT x FROM u;
-- msg: INSERT 2
-- X: 1
-- X: 5
-- X: 6

-- # A query in parentheses on its own with a WITH is contained in the query of
-- # the statement (T122, and T132 for RECURSIVE).
/* flags */
(WITH RECURSIVE r (n) AS (VALUES 1) SELECT n FROM r);
-- flags: F641, F661, T121, T122, T131, T132
-- N: 1

-- # ANY followed by something other than a subquery is the aggregate function.
/* extensions V201-01 */
SELECT x FROM t WHERE TRUE = ANY ((SELECT TRUE) AND TRUE);
-- error 42601: syntax error: a subquery cannot be used in an aggregate function

-- # A datetime_factor with a time zone after an operator.
/* types */
VALUES CURRENT_TIMESTAMP - CURRENT_TIMESTAMP AT LOCAL;
VALUES TIMESTAMP '2020-01-02 00:00:00' - TIMESTAMP '2020-01-01 00:00:00' AT LOCAL;
-- COL1: 0 00:00:00.000000 (INTERVAL DAY(8) TO SECOND(6))
-- COL1: 1 00:00:00 (INTERVAL DAY(8) TO SECOND(0))

-- # A syntax error is at the token after CREATE or DROP if it isn't one of
-- # them, and after IN if it isn't a list or a subquery.
CREATE x;
DROP x;
SELECT x FROM t WHERE x IN 1;
-- error 42601: syntax error: unexpected identifier at line 1, column 8 near "CREATE x"
-- error 42601: syntax error: unexpected identifier at line 1, column 6 near "DROP x"
-- error 42601: syntax error: unexpected number at line 1, column 28 near "WHERE x IN 1"
