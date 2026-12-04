-- # PASSING gives the values of the variables of the path. $NAME is the value
-- # of the <JSON argument> with the name NAME (9.46, General Rules, 11.b).
CREATE TABLE t (j JSON, i INT);
INSERT INTO t VALUES (JSON('[10, 20, 30]'), 1), (JSON('[40, 50]'), 5);
SELECT JSON_VALUE(j, 'lax $[$I]' PASSING i AS i), JSON_EXISTS(j, 'lax $[$I]' PASSING i AS i) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: 20 COL2: TRUE
-- COL1: NULL COL2: FALSE

-- # PASSING needs Feature T823.
/* flags */
VALUES JSON_VALUE(JSON('1'), 'lax $ + $X' PASSING 2 AS x);
-- #flags F641, F661, T801, T821, T823
-- COL1: 3

-- # A path variable is case sensitive. Its name is the name of the <JSON
-- # argument> as vsql stores it, which is upper case if it is not delimited.
VALUES (JSON_VALUE(JSON('1'), 'lax $X' PASSING 1 AS x), JSON_VALUE(JSON('1'), 'lax $x' PASSING 2 AS "x"), JSON_VALUE(JSON('1'), 'lax $X * $x' PASSING 3 AS X, 4 AS "x"));
-- COL1: 1 COL2: 2 COL3: 12

VALUES JSON_VALUE(JSON('1'), 'lax $x' PASSING 1 AS x);
-- error 42601: syntax error: unknown variable $x at position 5 of SQL/JSON path

-- # A <JSON argument> can be in PASSING only once. A <JSON argument> that the
-- # path does not use is not an error.
VALUES JSON_VALUE(JSON('1'), 'lax $' PASSING 1 AS x, 2 AS X);
-- error 42601: syntax error: X is in PASSING more than once

VALUES JSON_VALUE(JSON('1'), 'lax $' PASSING 1 AS x, 2 AS y);
-- COL1: 1

-- # A JSON is its SQL/JSON item, and a NULL JSON is the empty sequence (9.46,
-- # General Rules, 11.b.i.1).
VALUES (JSON_VALUE(JSON('1'), 'lax $A[1]' PASSING JSON('[1, 2]') AS a), JSON_VALUE(JSON('1'), 'lax $O.k' PASSING JSON('{"k": "v"}') AS o), JSON_EXISTS(JSON('1'), 'lax $N' PASSING CAST(NULL AS JSON) AS n));
-- COL1: 2 COL2: v COL3: FALSE

-- # Another NULL is the SQL/JSON null (9.46, General Rules, 11.b.ii.2).
/* types */
VALUES (JSON_EXISTS(JSON('1'), 'lax $N' PASSING CAST(NULL AS INT) AS n), JSON_VALUE(JSON('1'), 'lax $N' PASSING CAST(NULL AS INT) AS n RETURNING INT));
-- COL1: TRUE (BOOLEAN) COL2: NULL (INTEGER)

-- # A character string, a number and a BOOLEAN are an SQL/JSON scalar with
-- # the same value (9.46, General Rules, 11.b.i.2.A).
/* types */
VALUES (JSON_VALUE(JSON('1'), 'lax $S' PASSING 'abc' AS s), JSON_VALUE(JSON('1'), 'lax $S' PASSING CAST('ab' AS CHAR(4)) AS s), JSON_VALUE(JSON('1'), 'lax $S' PASSING '' AS s), JSON_VALUE(JSON('1'), 'lax $B' PASSING TRUE AS b RETURNING BOOLEAN), JSON_VALUE(JSON('1'), 'lax $B' PASSING FALSE AS b RETURNING BOOLEAN));
-- COL1: abc (CHARACTER VARYING(10485760)) COL2: ab   (CHARACTER VARYING(10485760)) COL3:  (CHARACTER VARYING(10485760)) COL4: TRUE (BOOLEAN) COL5: FALSE (BOOLEAN)

-- # An integer, a NUMERIC, a DECIMAL and a DECFLOAT are exact. A REAL and a
-- # DOUBLE PRECISION are approximate.
VALUES (JSON_VALUE(JSON('1'), 'lax $N' PASSING CAST(7 AS SMALLINT) AS n), JSON_VALUE(JSON('1'), 'lax $N' PASSING -9000000000 AS n), JSON_VALUE(JSON('1'), 'lax $N' PASSING CAST(1.50 AS NUMERIC(5, 2)) AS n), JSON_VALUE(JSON('1'), 'lax $N' PASSING CAST(2.5 AS DECIMAL(3, 1)) AS n), JSON_VALUE(JSON('1'), 'lax $N' PASSING CAST(1.25 AS DECFLOAT) AS n));
-- COL1: 7 COL2: -9000000000 COL3: 1.50 COL4: 2.5 COL5: 1.25

/* types */
VALUES (JSON_VALUE(JSON('1'), 'lax $N' PASSING CAST(1.5 AS REAL) AS n RETURNING DOUBLE PRECISION), JSON_VALUE(JSON('1'), 'lax $N' PASSING 2.5e0 AS n RETURNING DOUBLE PRECISION), JSON_VALUE(JSON('1'), 'lax $N * 2' PASSING CAST(1.25 AS DECFLOAT) AS n RETURNING NUMERIC(5, 2)));
-- COL1: 1.5e0 (DOUBLE PRECISION) COL2: 2.5e0 (DOUBLE PRECISION) COL3: 2.50 (NUMERIC(5, 2))

-- # A DECFLOAT with an exponent is approximate. A DECFLOAT that is too large for a DOUBLE PRECISION is an
-- # error of the variable, which ON ERROR handles (9.46, General Rules,
-- # 11.b.ii.1). The error is only for a path that uses the variable.
VALUES (JSON_VALUE(JSON('1'), 'lax $N' PASSING CAST('1E+20' AS DECFLOAT) AS n RETURNING DOUBLE PRECISION), JSON_VALUE(JSON('1'), 'lax $N' PASSING CAST('1E+400' AS DECFLOAT(34)) AS n), JSON_VALUE(JSON('1'), 'lax $' PASSING CAST('1E+400' AS DECFLOAT(34)) AS n));
-- COL1: 1e+20 COL2: NULL COL3: 1

VALUES JSON_VALUE(JSON('1'), 'lax $N' PASSING CAST('1E+400' AS DECFLOAT(34)) AS n ERROR ON ERROR);
-- error 22003: numeric value out of range

-- # Another value is cast to a character string, which is
-- # implementation-defined (9.46, General Rules, 11.b.i.2.B). vsql doesn't have
-- # SQL/JSON items that are datetimes yet, so a datetime is also cast to a
-- # character string. A datetime and an interval are cast to their literal.
VALUES (JSON_VALUE(JSON('1'), 'lax $I' PASSING INTERVAL '3' DAY AS i), JSON_VALUE(JSON('1'), 'lax $D' PASSING DATE '2024-02-29' AS d), JSON_VALUE(JSON('1'), 'lax $D' PASSING DATE '2024-02-29' AS d RETURNING DATE));
-- COL1: INTERVAL '3' DAY(2) COL2: DATE '2024-02-29' COL3: 2024-02-29

-- # A binary string needs FORMAT JSON, which vsql doesn't support yet (Feature
-- # T851) (10.12, Syntax Rules, 7).
VALUES JSON_VALUE(JSON('1'), 'lax $B' PASSING X'00' AS b);
-- error 42804: data type mismatch in PASSING: expected a type that is not a binary string but got BINARY(1)

-- # An error of the value of a <JSON argument> is not handled by ON ERROR,
-- # because it is not an error of the path. The values are not evaluated when
-- # the context item is NULL.
VALUES JSON_VALUE(JSON('1'), 'lax $X' PASSING 1 / 0 AS x NULL ON ERROR);
-- error 22012: division by zero

VALUES (JSON_VALUE(CAST(NULL AS JSON), 'lax $X' PASSING 1 / 0 AS x), JSON_EXISTS(CAST(NULL AS JSON), 'lax $X' PASSING 1 / 0 AS x));
-- COL1: NULL COL2: UNKNOWN

-- # A variable can't be the key of a member accessor.
VALUES JSON_VALUE(JSON('{"a": 1, "b": 2}'), 'lax $.$K' PASSING 'b' AS k);
-- error 42601: syntax error: unexpected "$K" at position 7 of SQL/JSON path

-- # A <JSON argument> can be any value expression, such as a dynamic parameter
-- # or an aggregate function.
/* params 'b' */
VALUES JSON_VALUE(JSON('[1, 2, 3]'), 'lax $[$I]' PASSING CHAR_LENGTH(?) AS i);
-- #params VALUES JSON_VALUE(JSON('[1, 2, 3]'), 'lax $[$I]' PASSING CHAR_LENGTH('b') AS i)
-- COL1: 2

CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (2), (3);
SELECT JSON_VALUE(JSON('[10, 20, 30, 40]'), 'lax $[$N]' PASSING COUNT(*) AS n) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- COL1: 40

-- # PASSING is shown with its names.
/* extensions V001-01 */
CREATE TABLE t (j JSON, x INT);
EXPLAIN SELECT * FROM t WHERE JSON_EXISTS(j, 'lax $[$X]' PASSING x AS x) OR JSON_VALUE(j, 'lax $a + $B' PASSING x + 1 AS "a", 2 AS b RETURNING INT) = 3;
-- msg: CREATE TABLE 1
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (J JSON, X INTEGER)
-- EXPLAIN: WHERE JSON_EXISTS(J, 'lax $[$X]' PASSING X AS X) OR JSON_VALUE(J, 'lax $a + $B' PASSING X + 1 AS "a", 2 AS B RETURNING INTEGER) = 3
-- EXPLAIN: EXPR (":memory:".PUBLIC.T.J JSON, ":memory:".PUBLIC.T.X INTEGER)
