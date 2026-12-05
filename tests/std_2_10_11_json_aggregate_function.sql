-- # JSON_ARRAYAGG makes an array of the values of a group. Without a JSON
-- # value, the result is the JSON text in a character string (Syntax Rules,
-- # 1.b). It's flagged with T811 (Conformance Rules, 1) and T803.
/* types */
CREATE TABLE t (g INT, x INT, s VARCHAR(10));
INSERT INTO t VALUES (1, 1, 'a'), (1, NULL, NULL), (2, 3, '[3]');
SELECT g, JSON_ARRAYAGG(x), JSON_ARRAYAGG(s) FROM t GROUP BY g;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- G: 1 (INTEGER) COL2: [1] (CHARACTER VARYING(10485760)) COL3: ["a"] (CHARACTER VARYING(10485760))
-- G: 2 (INTEGER) COL2: [3] (CHARACTER VARYING(10485760)) COL3: ["[3]"] (CHARACTER VARYING(10485760))

/* flags */
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1);
SELECT JSON_ARRAYAGG(x) FROM t;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: INSERT 1
-- #flags T803, T811
-- COL1: [1]

-- # ABSENT ON NULL is the default (Syntax Rules, 5.a). A NULL isn't removed
-- # before the values are aggregated, so there's no 01003 warning. A group
-- # with only NULLs is an empty array.
CREATE TABLE t (x INT, j JSON);
INSERT INTO t VALUES (1, JSON('1')), (NULL, NULL), (2, JSON('null'));
SELECT JSON_ARRAYAGG(x), JSON_ARRAYAGG(x NULL ON NULL), JSON_ARRAYAGG(j), JSON_ARRAYAGG(j NULL ON NULL), JSON_ARRAYAGG(x ABSENT ON NULL) FILTER (WHERE x IS NULL) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- COL1: [1,2] COL2: [1,null,2] COL3: [1] COL4: [1,null,null] COL5: []

-- # With no rows, the result is NULL (General Rules, 5.f.i).
/* types */
CREATE TABLE t (x INT, j JSON);
SELECT JSON_ARRAYAGG(x), JSON_ARRAYAGG(j), JSON_ARRAYAGG(x RETURNING VARCHAR(10)) FROM t;
-- msg: CREATE TABLE 1
-- COL1: NULL (CHARACTER VARYING(10485760)) COL2: NULL (JSON) COL3: NULL (CHARACTER VARYING(10))

-- # FORMAT JSON parses the text, and RETURNING is the type of the result.
/* types */
CREATE TABLE t (s VARCHAR(10));
INSERT INTO t VALUES ('[1]'), ('{}');
SELECT JSON_ARRAYAGG(s FORMAT JSON), JSON_ARRAYAGG(s RETURNING JSON), JSON_ARRAYAGG(JSON_ARRAY(s)) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: [[1],{}] (CHARACTER VARYING(10485760)) COL2: ["[1]","{}"] (JSON) COL3: [["[1]"],["{}"]] (CHARACTER VARYING(10485760))

CREATE TABLE t (s VARCHAR(10));
INSERT INTO t VALUES ('[1]'), ('{}');
SELECT JSON_ARRAYAGG(s RETURNING VARCHAR(5)) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- error 22001: string data right truncation for CHARACTER VARYING(5)

-- # A binary string is the JSON text in an encoding (see 6.35).
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (2);
SELECT JSON_ARRAYAGG(x RETURNING VARBINARY(20) FORMAT JSON ENCODING UTF16) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: 005B0031002C0032005D

CREATE TABLE t (x INT);
SELECT JSON_ARRAYAGG(x RETURNING INT) FROM t;
-- msg: CREATE TABLE 1
-- error 42804: data type mismatch in RETURNING: expected JSON, character string or binary string but got INTEGER

-- # JSON_ARRAYAGG is an aggregate function, so it can't contain one.
CREATE TABLE t (x INT);
SELECT JSON_ARRAYAGG(COUNT(x)) FROM t;
-- msg: CREATE TABLE 1
-- error 42601: syntax error: nested set function: JSON_ARRAYAGG(COUNT(X))

-- # An aggregate of an outer query, and the SQL text of JSON_ARRAYAGG.
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (2);
SELECT (SELECT JSON_ARRAYAGG(t.x NULL ON NULL RETURNING JSON) FROM (VALUES 1) AS u (y)) FROM t;
CREATE VIEW v AS SELECT JSON_ARRAYAGG(x FORMAT JSON ABSENT ON NULL RETURNING VARCHAR(20) FORMAT JSON) FILTER (WHERE x > '1') AS a FROM (SELECT CAST(x AS VARCHAR(10)) FROM t) AS u (x);
SELECT * FROM v;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: [1,2]
-- msg: CREATE VIEW 1
-- A: [2]

-- # A datetime is a string with its ISO 8601 value, which deviates from the
-- # cast in General Rules, 5.f.ii.2.D.II (see json_constructor_item).
CREATE TABLE t (d DATE, ts TIMESTAMP);
INSERT INTO t VALUES (DATE '2024-01-01', TIMESTAMP '2024-01-02 03:04:05');
SELECT JSON_ARRAYAGG(d), JSON_ARRAYAGG(ts) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: ["2024-01-01"] COL2: ["2024-01-02T03:04:05.000000"]
