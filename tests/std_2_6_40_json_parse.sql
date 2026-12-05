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
