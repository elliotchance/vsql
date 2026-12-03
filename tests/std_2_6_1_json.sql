-- # A JSON column stores the SQL/JSON item of JSON(text), and shows it as JSON
-- # text without white space (4.8, JSON types). The NULL value is different
-- # from the SQL/JSON null.
/* types */
CREATE TABLE t (id INT, j JSON);
INSERT INTO t VALUES (1, JSON('{"a": 1, "b": [true, false, null]}')), (2, JSON('null')), (3, NULL);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- ID: 1 (INTEGER) J: {"a":1,"b":[true,false,null]} (JSON)
-- ID: 2 (INTEGER) J: null (JSON)
-- ID: 3 (INTEGER) J: NULL (JSON)

-- # Each kind of value is stored and read back.
CREATE TABLE t (j JSON NOT NULL);
INSERT INTO t VALUES (JSON('true')), (JSON('false')), (JSON('null')), (JSON('""')), (JSON('[]')), (JSON('{}'));
INSERT INTO t VALUES (JSON('"hi"')), (JSON('-12')), (JSON('1.50')), (JSON('2E3')), (JSON('[{}, [], ""]'));
INSERT INTO t VALUES (JSON('{"k": {"l": {"m": [1, [2, [3]]]}}}'));
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 6
-- msg: INSERT 5
-- msg: INSERT 1
-- J: true
-- J: false
-- J: null
-- J: ""
-- J: []
-- J: {}
-- J: "hi"
-- J: -12
-- J: 1.50
-- J: 2000.0e0
-- J: [{},[],""]
-- J: {"k":{"l":{"m":[1,[2,[3]]]}}}

-- # A JSON can be updated, and keeps its value when another column is updated.
CREATE TABLE t (id INT, j JSON);
INSERT INTO t VALUES (1, JSON('[1]')), (2, JSON('[2]'));
UPDATE t SET j = JSON('{"updated": true}') WHERE id = 1;
UPDATE t SET id = 3 WHERE id = 2;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: UPDATE 1
-- msg: UPDATE 1
-- ID: 1 J: {"updated":true}
-- ID: 3 J: [2]

-- # An UPDATE that changes no rows still checks its expressions.
CREATE TABLE t (j JSON);
UPDATE t SET j = JSON('[1]') WHERE FALSE;
UPDATE t SET j = 'x' WHERE FALSE;
-- msg: CREATE TABLE 1
-- warning 02000: no data
-- msg: UPDATE 0
-- error 42846: cannot coerce CHARACTER(1) to JSON

-- # A JSON that is longer than the threshold is a large value, and is read
-- # back the same.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('["' || REPEAT('x', 100000) || '", 1]'));
SELECT j IS NULL FROM t;
UPDATE t SET j = JSON('[2]');
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: FALSE
-- msg: UPDATE 1
-- J: [2]

-- # A character string is not a JSON. It must be parsed with JSON (4.8.2,
-- # Comparison and assignment of JSON values). A JSON is not a character
-- # string either.
CREATE TABLE t (j JSON, s VARCHAR(100));
INSERT INTO t (j) VALUES ('{}');
INSERT INTO t (s) VALUES (JSON('{}'));
INSERT INTO t (j) VALUES (1);
-- msg: CREATE TABLE 1
-- error 42846: cannot coerce CHARACTER(2) to JSON
-- error 42846: cannot coerce JSON to CHARACTER VARYING(100)
-- error 42846: cannot coerce INTEGER to JSON

-- # A JSON can only be cast to a JSON (6.13, Syntax Rules, 7).
/* types */
VALUES CAST(JSON('[1]') AS JSON);
-- COL1: [1] (JSON)

VALUES CAST('[1]' AS JSON);
-- error 42846: cannot coerce CHARACTER(3) to JSON

VALUES CAST(JSON('[1]') AS VARCHAR(10));
-- error 42846: cannot coerce JSON to CHARACTER VARYING(10)

/* types */
VALUES CAST(NULL AS JSON);
-- COL1: NULL (JSON)

-- # There is no JSON literal, so the default of a JSON can only be NULL.
CREATE TABLE t (j JSON DEFAULT NULL);
INSERT INTO t DEFAULT VALUES;
SELECT * FROM t;
CREATE TABLE u (j JSON DEFAULT '{}');
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- J: NULL
-- error 42601: syntax error: DEFAULT '{}' is not valid for column J JSON

-- # The INFORMATION_SCHEMA shows the type as JSON, without a length or
-- # precision.
CREATE TABLE t (j JSON);
SELECT DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, NUMERIC_PRECISION FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'T';
-- msg: CREATE TABLE 1
-- DATA_TYPE: JSON CHARACTER_MAXIMUM_LENGTH: NULL NUMERIC_PRECISION: NULL

-- # JSON in an equality operation, a grouping operation or an ordering
-- # operation needs Features T879, T880 and T881, which vsql doesn't support
-- # yet (9.11, 9.12 and 9.14, Conformance Rules).
CREATE TABLE t (j JSON);
SELECT * FROM t WHERE j = j;
SELECT * FROM t WHERE j < JSON('1');
SELECT * FROM t ORDER BY j;
SELECT j FROM t GROUP BY j;
SELECT DISTINCT j FROM t;
SELECT MAX(j) FROM t;
-- msg: CREATE TABLE 1
-- error 42883: cannot compare JSON and JSON
-- error 42601: syntax error: operand of < cannot be a JSON
-- error 42601: syntax error: J in ORDER BY cannot be a JSON
-- error 42601: syntax error: column J in GROUP BY cannot be a JSON
-- error 42601: syntax error: column 1 of SELECT DISTINCT cannot be a JSON
-- error 42601: syntax error: argument of MAX cannot be a JSON

/* extensions V202-01 */
CREATE TABLE t (j JSON);
SELECT * FROM t ORDER BY JSON('1');
-- msg: CREATE TABLE 1
-- error 42601: syntax error: JSON('1') in ORDER BY cannot be a JSON

-- # A JSON cannot be in a key or an index, because those compare values.
/* extensions V002-01 */
CREATE TABLE t (j JSON PRIMARY KEY);
CREATE TABLE t (j JSON UNIQUE);
CREATE TABLE t (j JSON);
CREATE INDEX i ON t (j);
-- error 42601: syntax error: column J in PRIMARY KEY cannot be a JSON
-- error 42601: syntax error: column J in UNIQUE cannot be a JSON
-- msg: CREATE TABLE 1
-- error 42601: syntax error: column J in index ":memory:".PUBLIC.I cannot be a JSON
