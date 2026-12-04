-- # The context item can be JSON text, which is a character string. It has an
-- # implicit FORMAT JSON, so it's parsed (10.14, Syntax Rules, 1; 9.46, General
-- # Rules, 4.a). It's flagged with T803 (Conformance Rules, 2).
CREATE TABLE t (s VARCHAR(100));
INSERT INTO t VALUES ('{"name": "Bob", "tags": ["a", "b"]}');
SELECT JSON_VALUE(s, 'lax $.name'), JSON_QUERY(s, 'lax $.tags'), JSON_EXISTS(s, 'lax $.tags[1]') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: Bob COL2: ["a","b"] COL3: TRUE

/* flags */
VALUES JSON_VALUE('[1]', 'lax $[0]');
-- #flags F641, F661, T803, T821
-- COL1: 1

-- # An explicit FORMAT JSON is the same (Syntax Rules, 1). For a JSON, it's
-- # flagged with T851 (Conformance Rules, 3).
/* flags */
VALUES JSON_VALUE('[1]' FORMAT JSON, 'lax $[0]');
-- #flags F641, F661, T803, T821
-- COL1: 1

/* flags */
VALUES JSON_VALUE(JSON('[1]') FORMAT JSON, 'lax $[0]');
-- #flags F641, F661, T801, T821, T851
-- COL1: 1

/* flags */
VALUES JSON('[1]' FORMAT JSON);
-- #flags F641, F661, T801, T851
-- COL1: [1]

-- # FORMAT JSON needs a JSON or a character string (Syntax Rules, 6). vsql
-- # doesn't parse a binary string yet. Only a binary string can have an
-- # ENCODING (Syntax Rules, 8).
VALUES JSON_VALUE(1 FORMAT JSON, 'lax $');
-- error 42804: data type mismatch in JSON_VALUE: expected JSON or character string but got INTEGER

VALUES JSON_VALUE(X'5B315D', 'lax $[0]');
-- error 42804: data type mismatch in JSON_VALUE: expected JSON or character string but got BINARY(3)

VALUES JSON_VALUE('[1]' FORMAT JSON ENCODING UTF8, 'lax $[0]');
-- error 42601: syntax error: unexpected ENCODING at line 1, column 37 near "'[1]' FORMAT JSON ENCODING UTF8", expecting ","

-- # JSON text that isn't valid is an error of the path, which is handled by ON
-- # ERROR (9.46, General Rules, 4.b). It's parsed even when the path doesn't
-- # use it, which is implementation-defined (9.46, General Rules, 4).
VALUES (JSON_VALUE('[1', 'lax $[0]'), JSON_QUERY('[1', 'lax $' EMPTY ARRAY ON ERROR), JSON_VALUE('[1', 'lax 1' DEFAULT 2 ON ERROR));
-- COL1: NULL COL2: [] COL3: 2

VALUES JSON_VALUE('[1', 'lax $[0]' ERROR ON ERROR);
-- error 22032: invalid JSON text: expected , or ] at position 3

-- # A NULL is NULL.
/* types */
VALUES (JSON_VALUE(CAST(NULL AS VARCHAR(5)), 'lax $'), JSON_EXISTS(CAST(NULL AS CHAR(5)), 'lax $') IS UNKNOWN);
-- COL1: NULL (CHARACTER VARYING(10485760)) COL2: TRUE (BOOLEAN)

-- # A <JSON argument> with FORMAT JSON is JSON text, which is parsed (9.46,
-- # General Rules, 11.b.i.1.C). Without it, a character string is an SQL/JSON
-- # string (9.46, General Rules, 11.b.i.2.A).
VALUES (JSON_VALUE(JSON('{}'), 'lax $A[1]' PASSING '[1, 2]' FORMAT JSON AS a), JSON_VALUE(JSON('{}'), 'lax $A' PASSING '[1, 2]' AS a));
-- COL1: 2 COL2: [1, 2]

/* flags */
VALUES JSON_VALUE(JSON('{}'), 'lax $A' PASSING '1' FORMAT JSON AS a);
-- #flags F641, F661, T801, T803, T821, T823
-- COL1: 1

/* flags */
VALUES JSON_VALUE(JSON('{}'), 'lax $A' PASSING JSON('1') FORMAT JSON AS a);
-- #flags F641, F661, T801, T821, T823, T851
-- COL1: 1

-- # A NULL with FORMAT JSON is the empty sequence (9.46, General Rules,
-- # 11.b.i.1.A).
VALUES (JSON_EXISTS(JSON('{}'), 'lax $A' PASSING CAST(NULL AS VARCHAR(5)) FORMAT JSON AS a), JSON_EXISTS(JSON('{}'), 'lax $A' PASSING CAST(NULL AS VARCHAR(5)) AS a));
-- COL1: FALSE COL2: TRUE

-- # JSON text that isn't valid is the result of the variable, so it's an error
-- # only when the path uses it.
VALUES (JSON_VALUE(JSON('1'), 'lax $' PASSING '[' FORMAT JSON AS a), JSON_VALUE(JSON('1'), 'lax $A' PASSING '[' FORMAT JSON AS a));
-- COL1: 1 COL2: NULL

VALUES JSON_VALUE(JSON('1'), 'lax $A' PASSING '[' FORMAT JSON AS a ERROR ON ERROR);
-- error 22032: invalid JSON text: expected a JSON value at position 2

VALUES JSON_VALUE(JSON('1'), 'lax $A' PASSING 1 FORMAT JSON AS a);
-- error 42804: data type mismatch in PASSING: expected JSON or character string but got INTEGER

VALUES JSON_VALUE(JSON('1'), 'lax $A' PASSING X'31' FORMAT JSON AS a);
-- error 42804: data type mismatch in PASSING: expected JSON or character string but got BINARY(1)

-- # EXPLAIN shows each FORMAT JSON.
/* extensions V001-01 */
CREATE TABLE t (s VARCHAR(100));
EXPLAIN SELECT * FROM t WHERE JSON_QUERY(s FORMAT JSON, 'lax $A' PASSING s FORMAT JSON AS a RETURNING VARCHAR(10) FORMAT JSON OMIT QUOTES) = JSON_QUERY(JSON(s FORMAT JSON), 'lax $' RETURNING VARCHAR(10));
-- msg: CREATE TABLE 1
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (S CHARACTER VARYING(100))
-- EXPLAIN: WHERE JSON_QUERY(S FORMAT JSON, 'lax $A' PASSING S FORMAT JSON AS A RETURNING CHARACTER VARYING(10) FORMAT JSON OMIT QUOTES) = JSON_QUERY(JSON(S FORMAT JSON), 'lax $' RETURNING CHARACTER VARYING(10))
-- EXPLAIN: EXPR (":memory:".PUBLIC.T.S CHARACTER VARYING(100))
