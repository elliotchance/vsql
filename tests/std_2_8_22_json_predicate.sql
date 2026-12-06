-- # IS JSON is TRUE if a character string is JSON text (General Rules, 2.c and
-- # 3), and UNKNOWN for a NULL (General Rules, 2.a).
CREATE TABLE t (id INT, s VARCHAR(100));
INSERT INTO t VALUES (1, '{"a": [1, 2]}'), (2, '[1'), (3, ' 1 '), (4, NULL), (5, ''), (6, '{"a": 1} x');
SELECT id, s IS JSON FROM t;
SELECT id FROM t WHERE s IS JSON;
SELECT id FROM t WHERE s IS NOT JSON;
-- msg: CREATE TABLE 1
-- msg: INSERT 6
-- ID: 1 COL2: TRUE
-- ID: 2 COL2: FALSE
-- ID: 3 COL2: TRUE
-- ID: 4 COL2: UNKNOWN
-- ID: 5 COL2: FALSE
-- ID: 6 COL2: FALSE
-- ID: 1
-- ID: 3
-- ID: 2
-- ID: 5
-- ID: 6

-- # IS JSON needs Features T821 and T801, for a JSON and a character string
-- # (Conformance Rules, 1 to 3).
/* flags */
VALUES '1' IS JSON;
-- #flags F641, F661, T801, T821
-- COL1: TRUE

/* flags */
VALUES JSON('1') IS NOT JSON;
-- #flags F641, F661, T801, T821
-- COL1: FALSE

-- # FORMAT JSON is implicit (Syntax Rules, 1). An explicit FORMAT JSON of a
-- # JSON needs Feature T851 (Conformance Rules, 5).
/* flags */
VALUES ('[1]' FORMAT JSON IS JSON, '[1' FORMAT JSON IS NOT JSON);
-- #flags F641, F661, T031, T801, T821
-- COL1: TRUE COL2: TRUE

/* flags */
VALUES JSON('[1]') FORMAT JSON IS JSON;
-- #flags F641, F661, T801, T821, T851
-- COL1: TRUE

-- # A JSON is always an SQL/JSON item (General Rules, 2.b), but it's UNKNOWN
-- # if it's NULL. The JSON null isn't NULL.
/* types */
VALUES (JSON('null') IS JSON, CAST(NULL AS JSON) IS JSON, CAST(NULL AS JSON) IS NOT JSON);
-- COL1: TRUE (BOOLEAN) COL2: UNKNOWN (BOOLEAN) COL3: UNKNOWN (BOOLEAN)

-- # The type constraint is VALUE if it's not specified (Syntax Rules, 2).
-- # ARRAY, OBJECT and SCALAR are FALSE for an SQL/JSON item of another type
-- # (General Rules, 3.b to 3.d).
CREATE TABLE j (s VARCHAR(100));
INSERT INTO j VALUES ('[]'), ('[1]'), ('{}'), ('{"a": 1}'), ('1'), ('"a"'), ('null'), ('true'), ('[');
SELECT s, s IS JSON VALUE AS v, s IS JSON ARRAY AS a, s IS JSON OBJECT AS o, s IS JSON SCALAR AS sc, s IS NOT JSON SCALAR AS nsc FROM j;
-- msg: CREATE TABLE 1
-- msg: INSERT 9
-- S: [] V: TRUE A: TRUE O: FALSE SC: FALSE NSC: TRUE
-- S: [1] V: TRUE A: TRUE O: FALSE SC: FALSE NSC: TRUE
-- S: {} V: TRUE A: FALSE O: TRUE SC: FALSE NSC: TRUE
-- S: {"a": 1} V: TRUE A: FALSE O: TRUE SC: FALSE NSC: TRUE
-- S: 1 V: TRUE A: FALSE O: FALSE SC: TRUE NSC: FALSE
-- S: "a" V: TRUE A: FALSE O: FALSE SC: TRUE NSC: FALSE
-- S: null V: TRUE A: FALSE O: FALSE SC: TRUE NSC: FALSE
-- S: true V: TRUE A: FALSE O: FALSE SC: TRUE NSC: FALSE
-- S: [ V: FALSE A: FALSE O: FALSE SC: FALSE NSC: TRUE

VALUES (JSON('[1]') IS JSON ARRAY, JSON('[1]') IS JSON OBJECT, JSON('{}') IS JSON OBJECT, JSON('1') IS JSON SCALAR);
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: TRUE

-- # Text that can't be parsed for any reason isn't JSON, such as arrays that
-- # are nested too deep (General Rules, 3.a).
VALUES (REPEAT('[', 1001) || REPEAT(']', 1001)) IS JSON;
-- COL1: FALSE

-- # IS NOT JSON is the same as NOT (... IS JSON) (Syntax Rules, 4).
VALUES ('[1]' IS NOT JSON ARRAY, NOT ('[1]' IS JSON ARRAY), '1' IS NOT JSON OBJECT);
-- COL1: FALSE COL2: FALSE COL3: TRUE

-- # The input must be a JSON or a string. A binary string is JSON text in an
-- # encoding (see 9.42). Octets that are not valid in the encoding are not
-- # JSON. Only a binary string can have an ENCODING (10.12, Syntax Rules, 8).
VALUES 1 IS JSON;
-- error 42804: data type mismatch in IS JSON: expected JSON, character string or binary string but got INTEGER

VALUES (X'5B315D' IS JSON, X'005B0031005D' FORMAT JSON ENCODING UTF16 IS JSON ARRAY, X'005B0031005D' FORMAT JSON ENCODING UTF32 IS NOT JSON, X'5B31' IS JSON);
-- COL1: TRUE COL2: TRUE COL3: TRUE COL4: FALSE

VALUES '[1]' FORMAT JSON ENCODING UTF8 IS JSON;
-- error 42601: syntax error: ENCODING cannot be used with CHARACTER(3)

/* extensions V001-01 */
EXPLAIN VALUES X'5B315D' FORMAT JSON ENCODING UTF8 IS JSON;
-- STEP: 1 DESCRIPTION: VALUES (COL1 BOOLEAN) = ROW(X'5B315D' FORMAT JSON ENCODING UTF8 IS JSON)

-- # A dynamic parameter is a JSON.
/* params NULL JSON */
VALUES ? IS JSON ARRAY;
-- #params VALUES CAST(NULL AS JSON) IS JSON ARRAY
-- COL1: UNKNOWN

-- # It can be an operand of AND, OR and IS, and in a CASE.
VALUES ('1' IS JSON AND '[' IS NOT JSON, ('1' IS JSON) IS TRUE, CASE WHEN '{}' IS JSON OBJECT THEN 'object' ELSE 'other' END);
-- COL1: TRUE COL2: TRUE COL3: object

-- # It isn't a <when operand> of a simple CASE.
VALUES CASE '1' WHEN IS JSON THEN 1 END;
-- error 42601: syntax error: unexpected IS at line 1, column 22 near "CASE '1' WHEN IS JSON"

-- # FORMAT that isn't FORMAT JSON IS JSON is still a syntax error.
VALUES '1' FORMAT JSON;
-- error 42601: syntax error: unexpected FORMAT at line 1, column 12 near "VALUES '1' FORMAT JSON"

VALUES '1' FORMAT;
-- error 42601: syntax error: unexpected FORMAT at line 1, column 12 near "VALUES '1' FORMAT"

-- # A <JSON key uniqueness constraint> needs Feature T822 (Conformance Rules,
-- # 4). KEYS is optional.
/* flags */
VALUES '1' IS JSON WITH UNIQUE KEYS;
-- #flags F641, F661, T801, T821, T822
-- COL1: TRUE

/* flags */
VALUES '{"a": 1, "a": 2}' IS NOT JSON OBJECT WITHOUT UNIQUE;
-- #flags F641, F661, T801, T821, T822
-- COL1: FALSE

-- # WITHOUT UNIQUE KEYS is implicit (Syntax Rules, 3). With WITH UNIQUE KEYS,
-- # text that has an object with two members that have the same key isn't JSON
-- # (General Rules, 2.c and 3.a, and 9.42, General Rules, 3.a.iii.2). It's not
-- # an error. All objects are checked, also nested objects. The same key in two
-- # different objects is not a duplicate.
CREATE TABLE k (id INT, s VARCHAR(100));
INSERT INTO k VALUES (1, '{"a": 1, "b": 2}'), (2, '{"a": 1, "a": 2}'), (3, '[{"a": 1}, {"a": 1}]'), (4, '[1, {"x": {"a": 1, "a": 1}}]'), (5, '{"a": {"a": 1}}'), (6, '{"a": 1, "\u0061": 2}'), (7, '"a"'), (8, NULL), (9, '{"a": 1,}');
SELECT id, s IS JSON AS j, s IS JSON WITHOUT UNIQUE KEYS AS wo, s IS JSON WITH UNIQUE KEYS AS w, s IS NOT JSON WITH UNIQUE KEYS AS nw, s IS JSON OBJECT WITH UNIQUE KEYS AS ow FROM k;
-- msg: CREATE TABLE 1
-- msg: INSERT 9
-- ID: 1 J: TRUE WO: TRUE W: TRUE NW: FALSE OW: TRUE
-- ID: 2 J: TRUE WO: TRUE W: FALSE NW: TRUE OW: FALSE
-- ID: 3 J: TRUE WO: TRUE W: TRUE NW: FALSE OW: FALSE
-- ID: 4 J: TRUE WO: TRUE W: FALSE NW: TRUE OW: FALSE
-- ID: 5 J: TRUE WO: TRUE W: TRUE NW: FALSE OW: TRUE
-- ID: 6 J: TRUE WO: TRUE W: FALSE NW: TRUE OW: FALSE
-- ID: 7 J: TRUE WO: TRUE W: TRUE NW: FALSE OW: FALSE
-- ID: 8 J: UNKNOWN WO: UNKNOWN W: UNKNOWN NW: UNKNOWN OW: UNKNOWN
-- ID: 9 J: FALSE WO: FALSE W: FALSE NW: TRUE OW: FALSE

VALUES (X'7B2261223A312C2261223A327D' IS JSON WITH UNIQUE KEYS, X'7B2261223A312C2262223A327D' IS JSON SCALAR WITH UNIQUE KEYS, '{"a": 1, "a": 2}' FORMAT JSON IS JSON ARRAY WITH UNIQUE KEYS);
-- COL1: FALSE COL2: FALSE COL3: FALSE

-- # A JSON isn't parsed, so its keys aren't checked (General Rules, 2.b). The
-- # members of a JSON with the same key are kept.
VALUES (JSON('{"a": 1, "a": 2}') IS JSON WITH UNIQUE KEYS, JSON('{"a": 1, "a": 2}') IS NOT JSON OBJECT WITH UNIQUE KEYS, CAST(NULL AS JSON) IS JSON WITH UNIQUE KEYS);
-- COL1: TRUE COL2: FALSE COL3: UNKNOWN

-- # IS NOT JSON ... WITH UNIQUE KEYS is the same as NOT (... IS JSON ... WITH
-- # UNIQUE KEYS) (Syntax Rules, 4).
VALUES ('{"a": 1, "a": 2}' IS NOT JSON WITH UNIQUE KEYS, NOT ('{"a": 1, "a": 2}' IS JSON WITH UNIQUE KEYS));
-- COL1: TRUE COL2: TRUE

-- # A <JSON key uniqueness constraint> is only WITH UNIQUE or WITHOUT UNIQUE.
VALUES '1' IS JSON WITH KEYS;
-- error 42601: syntax error: unexpected WITH at line 1, column 20 near "'1' IS JSON WITH KEYS"

/* extensions V001-01 */
EXPLAIN VALUES ('1' IS JSON WITH UNIQUE, '1' IS NOT JSON SCALAR WITHOUT UNIQUE KEYS);
-- STEP: 1 DESCRIPTION: VALUES (COL1 BOOLEAN, COL2 BOOLEAN) = ROW('1' IS JSON WITH UNIQUE KEYS, '1' IS NOT JSON SCALAR WITHOUT UNIQUE KEYS)

-- # It's shown in EXPLAIN.
/* extensions V001-01 */
CREATE TABLE j (s VARCHAR(100));
EXPLAIN SELECT * FROM j WHERE s FORMAT JSON IS NOT JSON ARRAY AND s IS JSON;
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of J
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S FORMAT JSON IS NOT JSON ARRAY AND S IS JSON
-- STEP: 3 DESCRIPTION: Calculate S from step 2
