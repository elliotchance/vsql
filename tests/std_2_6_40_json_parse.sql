-- # JSON parses a character string into a JSON (Syntax Rules, 1). The NULL
-- # value is the NULL value of a JSON (General Rules, 2), which is not the
-- # SQL/JSON null.
/* types */
VALUES JSON('[1, 2]'), JSON(CAST(NULL AS VARCHAR(10))), JSON('null');
-- COL1: [1,2] (JSON)
-- COL1: NULL (JSON)
-- COL1: null (JSON)

-- # The text can be any character string expression, such as a column.
CREATE TABLE t (s VARCHAR(100), c CLOB);
INSERT INTO t VALUES ('{"a": 1}', '[true]');
SELECT JSON(s), JSON(c), JSON(s || '') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: {"a":1} COL2: [true] COL3: {"a":1}

-- # FORMAT JSON is implicit (Syntax Rules, 2). An explicit FORMAT JSON is
-- # flagged with T851 (Conformance Rules, 3), also with an ENCODING.
/* flags */
VALUES JSON('[1]');
VALUES JSON('[1]' FORMAT JSON);
VALUES JSON(X'7B7D' FORMAT JSON ENCODING UTF8);
-- #flags F641, F661, T801
-- COL1: [1]
-- #flags F641, F661, T801, T851
-- COL1: [1]
-- #flags F641, F661, T021, T801, T851
-- COL1: {}

-- # The text must be a character string.
VALUES JSON(123);
-- error 42804: data type mismatch in JSON: expected character string or binary string but got INTEGER

-- # A binary string is JSON text in an encoding (see 9.42). Only a binary
-- # string can have an ENCODING (10.12, Syntax Rules, 8).
VALUES (JSON(X'7B7D'), JSON(X'007B007D' FORMAT JSON ENCODING UTF16));
-- COL1: {} COL2: {}

VALUES JSON('{}' FORMAT JSON ENCODING UTF8);
-- error 42601: syntax error: ENCODING cannot be used with CHARACTER(2)

VALUES JSON(JSON('1'));
-- error 42804: data type mismatch in JSON: expected character string or binary string but got JSON

-- # A dynamic parameter is a character string.
/* params '{"x": [1]}' */
/* types */
VALUES JSON(?);
-- #params VALUES JSON('{"x": [1]}')
-- COL1: {"x":[1]} (JSON)

-- # A JSON value can be in a view, a subquery and a CASE.
CREATE VIEW v (j) AS VALUES JSON('{"v": 1}');
SELECT * FROM v;
SELECT j FROM (SELECT JSON('[1]') FROM v) AS s (j);
VALUES CASE WHEN TRUE THEN JSON('1') ELSE JSON('2') END;
-- msg: CREATE VIEW 1
-- J: {"v":1}
-- J: [1]
-- COL1: 1

-- # The order of the members of an object is implementation-dependent, so
-- # JSON is possibly non-deterministic (9.16, Syntax Rules, 1.w). It can't be
-- # in a CHECK constraint or a generated column.
CREATE TABLE c (s VARCHAR(10) CHECK (JSON(s) IS NOT NULL));
CREATE TABLE c (s VARCHAR(10), j JSON GENERATED ALWAYS AS (JSON(s)));
-- error 42601: syntax error: JSON cannot be used in a CHECK constraint
-- error 42601: syntax error: JSON cannot be used in a generation expression

-- # JSON needs Feature T801, as does the JSON data type.
/* flags */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{}'));
-- #flags T801
-- msg: CREATE TABLE 1
-- #flags T801
-- msg: INSERT 1

-- # WITH UNIQUE KEYS is an error for an object with two members that have the
-- # same key (9.42, General Rules, 3.a.iii.2), in any object of the text.
-- # WITHOUT UNIQUE KEYS is the default (Syntax Rules, 4). KEYS is optional.
-- # Both are flagged with T802 (Conformance Rules, 2).
/* flags */
VALUES JSON('{"a": 1, "b": {"a": 2}}' WITH UNIQUE KEYS);
VALUES JSON('{"a": 1, "a": 2}' WITHOUT UNIQUE);
VALUES JSON('[{"a": 1}, {"b": 1, "b": 2}]' WITH UNIQUE);
-- #flags F641, F661, T801, T802
-- COL1: {"a":1,"b":{"a":2}}
-- #flags F641, F661, T801, T802
-- COL1: {"a":1,"a":2}
-- #flags F641, F661, T801, T802
-- error 22037: non-unique keys in a JSON object: b

CREATE VIEW v AS SELECT JSON(s FORMAT JSON WITH UNIQUE KEYS) AS a, JSON(s WITHOUT UNIQUE KEYS) AS b FROM (VALUES '{"x": 1}') AS t (s);
SELECT * FROM v;
VALUES JSON('{"x": 1, "x": 1}' FORMAT JSON WITH UNIQUE KEYS);
-- msg: CREATE VIEW 1
-- A: {"x":1} B: {"x":1}
-- error 22037: non-unique keys in a JSON object: x

-- # A binary string with an ENCODING can also have WITH UNIQUE KEYS.
VALUES JSON(X'007B0022006100220020003A00200031007D' FORMAT JSON ENCODING UTF16 WITH UNIQUE KEYS);
VALUES JSON(X'7B2261223A312C2261223A327D' WITH UNIQUE KEYS);
-- COL1: {"a":1}
-- error 22037: non-unique keys in a JSON object: a
