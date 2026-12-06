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

-- # This is the same for each <JSON input expression>, such as the context
-- # item of JSON_EXISTS, JSON_QUERY and JSON_TABLE, and a value of a
-- # constructor. A JSON_QUERY is a JSON.
/* flags */
VALUES JSON_EXISTS(JSON('1') FORMAT JSON, 'lax $');
VALUES JSON_QUERY(JSON('1') FORMAT JSON, 'lax $');
SELECT * FROM JSON_TABLE(JSON('{"a": 1}') FORMAT JSON, 'lax $' COLUMNS (a JSON)) AS t;
VALUES JSON_OBJECT('a' VALUE JSON('1') FORMAT JSON);
VALUES JSON_ARRAY(JSON_QUERY(JSON('[1]'), 'lax $') FORMAT JSON);
-- #flags F641, F661, T801, T821, T851
-- COL1: TRUE
-- #flags F641, F661, T801, T821, T828, T851
-- COL1: 1
-- #flags T801, T821, T851
-- A: 1
-- #flags F641, F661, T801, T811, T851
-- COL1: {"a":1}
-- #flags F641, F661, T801, T811, T821, T828, T851
-- COL1: [[1]]

-- # FORMAT JSON needs a JSON or a string (Syntax Rules, 6).
VALUES JSON_VALUE(1 FORMAT JSON, 'lax $');
-- error 42804: data type mismatch in JSON_VALUE: expected JSON, character string or binary string but got INTEGER

-- # A binary string is JSON text in UTF8, UTF16 or UTF32, which is parsed (see
-- # 9.42). The context item has an implicit FORMAT JSON (10.14, Syntax Rules,
-- # 1). An ENCODING gives the encoding. Without one, vsql finds it from the
-- # zero octets, which is implementation-defined (9.42, General Rules,
-- # 3.a.i.2.B).
CREATE TABLE t (b VARBINARY(100));
INSERT INTO t VALUES (X'7B2261223A317D');
SELECT JSON_VALUE(b, 'lax $.a'), JSON_QUERY(b FORMAT JSON ENCODING UTF8, 'lax $'), JSON_EXISTS(X'007B007D', 'lax $') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: 1 COL2: {"a":1} COL3: TRUE

VALUES (JSON_VALUE(X'005B0031005D' FORMAT JSON ENCODING UTF16, 'lax $[0]'), JSON_VALUE(X'0000005B000000310000005D' FORMAT JSON ENCODING UTF32, 'lax $[0]'));
-- COL1: 1 COL2: 1

-- # A binary string is flagged with T803 (Conformance Rules, 2).
/* flags */
VALUES JSON_VALUE(X'5B315D', 'lax $[0]');
-- #flags F641, F661, T021, T803, T821
-- COL1: 1

-- # Octets that are not valid in the encoding are an error of the path, as for
-- # JSON text that isn't valid.
VALUES (JSON_VALUE(X'005B0031005D' FORMAT JSON ENCODING UTF32, 'lax $[0]'), JSON_VALUE(X'FF', 'lax $' DEFAULT 2 ON ERROR));
-- COL1: NULL COL2: 2

VALUES JSON_VALUE(X'005B0031005D' FORMAT JSON ENCODING UTF32, 'lax $[0]' ERROR ON ERROR);
-- error 22032: invalid JSON text: not valid UTF32

-- # Only a binary string can have an ENCODING (Syntax Rules, 8).
VALUES JSON_VALUE('[1]' FORMAT JSON ENCODING UTF8, 'lax $[0]');
-- error 42601: syntax error: ENCODING cannot be used with CHARACTER(3)

VALUES JSON_VALUE(JSON('[1]') FORMAT JSON ENCODING UTF16, 'lax $[0]');
-- error 42601: syntax error: ENCODING cannot be used with JSON

VALUES JSON_VALUE('[1]' FORMAT JSON ENCODING UTF64, 'lax $[0]');
-- error 42601: syntax error: unexpected identifier at line 1, column 46 near "FORMAT JSON ENCODING UTF64,", expecting UTF8 or UTF16 or UTF32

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

-- # A JSON-returning function has an implicit FORMAT JSON (Syntax Rules, 4.a),
-- # because its output clause always has a FORMAT JSON (10.13, Syntax Rules,
-- # 1). Thus a JSON_QUERY, JSON_OBJECT, JSON_ARRAY or JSON_ARRAYAGG that
-- # returns a character string is JSON text, which is parsed. This is the same
-- # in PASSING, in the context item and in a constructor.
VALUES JSON_VALUE(JSON('{}'), 'lax $A[0]' PASSING JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10)) AS a);
-- COL1: 1

VALUES (JSON_VALUE(JSON('{}'), 'lax $A.b' PASSING JSON_OBJECT('b' VALUE 2 RETURNING VARCHAR(20)) AS a), JSON_VALUE(JSON('{}'), 'lax $A[1]' PASSING JSON_ARRAY(3, 4 RETURNING CLOB) AS a));
-- COL1: 2 COL2: 4

CREATE TABLE t (x INT);
INSERT INTO t VALUES (6), (7);
SELECT JSON_VALUE(JSON('{}'), 'lax $A[1]' PASSING JSON_ARRAYAGG(x RETURNING VARCHAR(20)) AS a) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: 7

-- # Only a value that is only the function has the implicit FORMAT JSON. A
-- # function in an expression (such as a concatenation) is a character string.
VALUES (JSON_VALUE(JSON('{}'), 'lax $A' PASSING JSON_ARRAY(1 RETURNING VARCHAR(10)) || '' AS a), JSON_VALUE(JSON('{}'), 'lax $A' PASSING JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10)) || '' AS a));
-- COL1: [1] COL2: [1]

-- # It's flagged with T803, like an explicit FORMAT JSON of a character string.
-- # A JSON_QUERY that returns a JSON is a JSON.
/* flags */
VALUES JSON_VALUE(JSON('{}'), 'lax $A[0]' PASSING JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10)) AS a);
-- #flags F641, F661, T801, T803, T821, T823, T828
-- COL1: 1

VALUES (JSON_VALUE(JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10)), 'lax $[0]'), JSON_VALUE(JSON('{}'), 'lax $A[0]' PASSING JSON_QUERY(JSON('[1]'), 'lax $') AS a), JSON_ARRAY(JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10))));
-- COL1: 1 COL2: 1 COL3: [[1]]

-- # The JSON text is the result of the variable, so text that isn't valid
-- # (such as JSON_QUERY with OMIT QUOTES) is an error only when the path uses
-- # it.
VALUES (JSON_VALUE(JSON('1'), 'lax $' PASSING JSON_QUERY(JSON('"a"'), 'lax $' RETURNING VARCHAR(10) OMIT QUOTES) AS a), JSON_VALUE(JSON('1'), 'lax $A' PASSING JSON_QUERY(JSON('"a"'), 'lax $' RETURNING VARCHAR(10) OMIT QUOTES) AS a));
-- COL1: 1 COL2: NULL

-- # A variable after starts with can't have an implicit FORMAT JSON (9.46,
-- # Syntax Rules, 8).
VALUES JSON_EXISTS(JSON('"abc"'), 'lax $ ? (@ starts with $S)' PASSING JSON_QUERY(JSON('"a"'), 'lax $' RETURNING VARCHAR(10)) AS s);
-- error 42601: syntax error: $S after starts with cannot have FORMAT JSON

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
-- error 42804: data type mismatch in PASSING: expected JSON, character string or binary string but got INTEGER

-- # A binary string in PASSING needs a FORMAT JSON (Syntax Rules, 7). With
-- # it, it's JSON text in an encoding.
VALUES (JSON_VALUE(JSON('1'), 'lax $A' PASSING X'31' FORMAT JSON AS a), JSON_VALUE(JSON('1'), 'lax $A[1]' PASSING X'005B0031002C0032005D' FORMAT JSON ENCODING UTF16 AS a));
-- COL1: 1 COL2: 2

VALUES JSON_VALUE(JSON('1'), 'lax $A' PASSING X'31' AS a);
-- error 42804: data type mismatch in PASSING: expected a type that is not a binary string but got BINARY(1)

VALUES JSON_VALUE(JSON('1'), 'lax $A' PASSING '1' FORMAT JSON ENCODING UTF8 AS a);
-- error 42601: syntax error: ENCODING cannot be used with CHARACTER(1)

-- # EXPLAIN shows each FORMAT JSON, and each ENCODING.
/* extensions V001-01 */
CREATE TABLE t (s VARCHAR(100));
EXPLAIN SELECT * FROM t WHERE JSON_QUERY(s FORMAT JSON, 'lax $A' PASSING s FORMAT JSON AS a RETURNING VARCHAR(10) FORMAT JSON OMIT QUOTES) = JSON_QUERY(JSON(s FORMAT JSON), 'lax $' RETURNING VARCHAR(10));
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where JSON_QUERY(S FORMAT JSON, 'lax $A' PASSING S FORMAT JSON AS A RETURNING CHARACTER VARYING(10) FORMAT JSON OMIT QUOTES) = JSON_QUERY(JSON(S FORMAT JSON), 'lax $' RETURNING CHARACTER VARYING(10))
-- STEP: 3 DESCRIPTION: Calculate S from step 2

/* extensions V001-01 */
EXPLAIN VALUES (JSON_VALUE(X'31' FORMAT JSON ENCODING UTF8, 'lax $A' PASSING X'31' FORMAT JSON ENCODING UTF16 AS a), JSON_QUERY(JSON('1'), 'lax $' RETURNING VARBINARY(10) FORMAT JSON ENCODING UTF32), JSON_ARRAY(X'31' FORMAT JSON ENCODING UTF8 RETURNING BLOB FORMAT JSON ENCODING UTF16), JSON(X'31' FORMAT JSON ENCODING UTF8));
-- STEP: 1 DESCRIPTION: VALUES (COL1 CHARACTER VARYING(10485760), COL2 BINARY VARYING(10), COL3 BINARY LARGE OBJECT, COL4 JSON) = ROW(JSON_VALUE(X'31' FORMAT JSON ENCODING UTF8, 'lax $A' PASSING X'31' FORMAT JSON ENCODING UTF16 AS A), JSON_QUERY(JSON('1'), 'lax $' RETURNING BINARY VARYING(10) FORMAT JSON ENCODING UTF32), JSON_ARRAY(X'31' FORMAT JSON ENCODING UTF8 RETURNING BINARY LARGE OBJECT FORMAT JSON ENCODING UTF16), JSON(X'31' FORMAT JSON ENCODING UTF8))
