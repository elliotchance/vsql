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

-- # JSON_OBJECTAGG has binary strings in an encoding, the same as
-- # JSON_ARRAYAGG.
CREATE TABLE t (k VARCHAR(10), b VARBINARY(10));
INSERT INTO t VALUES ('a', X'31');
SELECT JSON_OBJECTAGG(k VALUE b FORMAT JSON ENCODING UTF8), JSON_OBJECTAGG(k : 1 RETURNING VARBINARY(20) FORMAT JSON ENCODING UTF8) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: {"a":1} COL2: 7B2261223A317D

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

-- # ORDER BY sorts the elements (General Rules, 5.c), and it's flagged with
-- # T813 (Conformance Rules, 3). Rows that are equal for the sort keys stay
-- # in the order in which vsql reads them.
/* flags */
CREATE TABLE t (x INT, y INT);
INSERT INTO t VALUES (1, 2), (2, 1), (3, 2), (NULL, 3);
SELECT JSON_ARRAYAGG(x ORDER BY y DESC, x NULLS FIRST NULL ON NULL RETURNING JSON) FROM t;
-- #flags
-- msg: CREATE TABLE 1
-- #flags F641
-- msg: INSERT 4
-- #flags T611, T801, T811, T813
-- COL1: [null,1,3,2]

CREATE TABLE t (g INT, x INT);
INSERT INTO t VALUES (1, 2), (1, 1), (2, 3), (2, NULL);
SELECT g, JSON_ARRAYAGG(x ORDER BY x DESC) FROM t GROUP BY g ORDER BY g;
SELECT JSON_ARRAYAGG(x ORDER BY x) FILTER (WHERE g = 3) FROM t;
CREATE VIEW v AS SELECT JSON_ARRAYAGG(x ORDER BY g, x DESC ABSENT ON NULL) AS a FROM t;
SELECT * FROM v;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- G: 1 COL2: [2,1]
-- G: 2 COL2: [3]
-- COL1: NULL
-- msg: CREATE VIEW 1
-- A: [2,1,3]

-- # A sort key can't contain an aggregate function.
CREATE TABLE t (x INT);
SELECT JSON_ARRAYAGG(x ORDER BY COUNT(x)) FROM t;
-- msg: CREATE TABLE 1
-- error 42601: syntax error: nested set function: JSON_ARRAYAGG(X ORDER BY COUNT(X) ASC)

-- # A sort key can be a JSON (see std_2_9_14_json_ordering.sql).
CREATE TABLE t (x INT, j JSON);
INSERT INTO t VALUES (1, JSON('[2]')), (2, JSON('1'));
SELECT JSON_ARRAYAGG(x ORDER BY j) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: [2,1]

-- # JSON_OBJECTAGG makes an object of the names and values of a group. It's
-- # flagged with T812 (Conformance Rules, 2), and a ":" instead of VALUE is
-- # flagged with T814 (Conformance Rules, 4).
/* flags */
CREATE TABLE t (k VARCHAR(10), x INT);
INSERT INTO t VALUES ('a', 1), ('b', 2);
SELECT JSON_OBJECTAGG(k VALUE x) FROM t;
SELECT JSON_OBJECTAGG(KEY k VALUE x) FROM t;
SELECT JSON_OBJECTAGG(k : x RETURNING JSON) FROM t;
-- #flags
-- msg: CREATE TABLE 1
-- #flags F641
-- msg: INSERT 2
-- #flags T803, T812
-- COL1: {"a":1,"b":2}
-- #flags T803, T812
-- COL1: {"a":1,"b":2}
-- #flags T801, T812, T814
-- COL1: {"a":1,"b":2}

-- # An explicit FORMAT JSON of RETURNING JSON is flagged with T851 (10.13,
-- # Conformance Rules, 3). So is an explicit FORMAT JSON of a JSON value
-- # (10.12, Conformance Rules, 3).
/* flags */
CREATE TABLE t (k VARCHAR(10), x INT);
INSERT INTO t VALUES ('a', 1);
SELECT JSON_ARRAYAGG(x RETURNING JSON FORMAT JSON) FROM t;
SELECT JSON_OBJECTAGG(k VALUE x RETURNING JSON FORMAT JSON) FROM t;
SELECT JSON_ARRAYAGG(JSON('[1]') FORMAT JSON) FROM t;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: INSERT 1
-- #flags T801, T811, T851
-- COL1: [1]
-- #flags T801, T812, T851
-- COL1: {"a":1}
-- #flags T801, T811, T851
-- COL1: [[1]]

-- # NULL ON NULL is the default (Syntax Rules, 4.a). With no rows, the result
-- # is NULL (General Rules, 4.b.i). The members with the same key are kept.
/* types */
CREATE TABLE t (g INT, k VARCHAR(10), x INT, j JSON);
INSERT INTO t VALUES (1, 'b', 1, JSON('[1]')), (1, 'a', NULL, NULL), (2, 'a', 2, JSON('null')), (2, 'a', 3, JSON('{}'));
SELECT g, JSON_OBJECTAGG(k VALUE x), JSON_OBJECTAGG(k VALUE x ABSENT ON NULL), JSON_OBJECTAGG(k VALUE j ABSENT ON NULL) FROM t GROUP BY g ORDER BY g;
SELECT JSON_OBJECTAGG(k VALUE x), JSON_OBJECTAGG(k VALUE j) FROM t WHERE g = 3;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- G: 1 (INTEGER) COL2: {"b":1,"a":null} (CHARACTER VARYING(10485760)) COL3: {"b":1} (CHARACTER VARYING(10485760)) COL4: {"b":[1]} (JSON)
-- G: 2 (INTEGER) COL2: {"a":2,"a":3} (CHARACTER VARYING(10485760)) COL3: {"a":2,"a":3} (CHARACTER VARYING(10485760)) COL4: {"a":{}} (JSON)
-- COL1: NULL (CHARACTER VARYING(10485760)) COL2: NULL (JSON)

-- # A NULL name is an exception (General Rules, 4.b.ii.2.B), and a name must
-- # be a character string.
CREATE TABLE t (k VARCHAR(10), x INT);
INSERT INTO t VALUES (NULL, 1);
SELECT JSON_OBJECTAGG(k VALUE x) FROM t;
SELECT JSON_OBJECTAGG(x VALUE k) FROM t;
SELECT JSON_OBJECTAGG(k VALUE COUNT(x)) FROM t;
SELECT JSON_OBJECTAGG(k VALUE x RETURNING VARCHAR(2)) FROM (VALUES ('a', 1)) AS u (k, x);
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 22004: null value not allowed: key of a JSON object member
-- error 42804: data type mismatch in JSON_OBJECTAGG: expected character string but got INTEGER
-- error 42601: syntax error: nested set function: JSON_OBJECTAGG(K VALUE COUNT(X))
-- error 22001: string data right truncation for CHARACTER VARYING(2)

-- # FORMAT JSON parses the text, an aggregate of an outer query, and the SQL
-- # text of JSON_OBJECTAGG.
CREATE TABLE t (k VARCHAR(10), s VARCHAR(10));
INSERT INTO t VALUES ('a', '[1]'), ('b', NULL);
SELECT JSON_OBJECTAGG(k VALUE s FORMAT JSON) FROM t;
SELECT JSON_ARRAYAGG(JSON_OBJECTAGG(k VALUE s)) FROM t;
SELECT (SELECT JSON_OBJECTAGG(t.k VALUE t.s) FROM (VALUES 1) AS u (y)) FROM t;
CREATE VIEW v AS SELECT JSON_OBJECTAGG(k : s FORMAT JSON ABSENT ON NULL RETURNING VARCHAR(20) FORMAT JSON) FILTER (WHERE k > 'a') AS a, JSON_OBJECTAGG(k VALUE s NULL ON NULL) AS b FROM t;
SELECT * FROM v;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: {"a":[1],"b":null}
-- error 42601: syntax error: nested set function: JSON_ARRAYAGG(JSON_OBJECTAGG(K VALUE S))
-- COL1: {"a":"[1]","b":null}
-- msg: CREATE VIEW 1
-- A: {} B: {"a":"[1]","b":null}

-- # A ":" can't come after KEY (Syntax Rules, 5 of Subclause 6.34).
SELECT JSON_OBJECTAGG(KEY 'a' : 1) FROM (VALUES 1) AS t (x);
-- error 42601: syntax error: unexpected ":" at line 1, column 31 near "(KEY 'a' : 1"

-- # In JSON_OBJECTAGG, a datetime is also a string with its ISO 8601 value,
-- # which deviates from the cast in General Rules, 4.b.ii.2.D.IV.2.
CREATE TABLE t (d DATE);
INSERT INTO t VALUES (DATE '2024-01-01');
SELECT JSON_OBJECTAGG('d' : d) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: {"d":"2024-01-01"}

-- # WITH UNIQUE KEYS is an error for two rows with the same name (General
-- # Rules, 4.b.ii.3), and the JSON text of FORMAT JSON is parsed with it. It's
-- # flagged with T830 (Conformance Rules, 5). WITHOUT UNIQUE KEYS is the
-- # default (Syntax Rules, 4.b).
/* flags */
CREATE TABLE t (g INT, k VARCHAR(10), s VARCHAR(20));
INSERT INTO t VALUES (1, 'a', '{"x": 1}'), (1, 'b', NULL), (2, 'a', '1'), (2, 'a', '2'), (3, 'c', '{"y": 1, "y": 2}');
SELECT JSON_OBJECTAGG(k VALUE s FORMAT JSON WITH UNIQUE KEYS) FROM t WHERE g = 1;
SELECT JSON_OBJECTAGG(k VALUE s ABSENT ON NULL WITH UNIQUE) FROM t WHERE g = 2;
SELECT JSON_OBJECTAGG(k VALUE s FORMAT JSON WITH UNIQUE KEYS) FROM t WHERE g = 3;
SELECT JSON_OBJECTAGG(k VALUE s FORMAT JSON WITHOUT UNIQUE KEYS RETURNING JSON) FROM t WHERE g > 1;
-- #flags
-- msg: CREATE TABLE 1
-- #flags F641
-- msg: INSERT 5
-- #flags T803, T812, T830
-- COL1: {"a":{"x":1},"b":null}
-- #flags T803, T812, T830
-- error 22030: duplicate JSON object key value: a
-- #flags T803, T812, T830
-- error 22037: non-unique keys in a JSON object: y
-- #flags T801, T803, T812, T830
-- COL1: {"a":1,"a":2,"c":{"y":1,"y":2}}

CREATE TABLE t (k VARCHAR(10));
INSERT INTO t VALUES ('a'), ('b');
CREATE VIEW v AS SELECT JSON_OBJECTAGG(k VALUE 1 WITH UNIQUE KEYS) AS a, JSON_OBJECTAGG(k : 2 ABSENT ON NULL WITHOUT UNIQUE KEYS) AS b FROM t;
SELECT * FROM v;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: CREATE VIEW 1
-- A: {"a":1,"b":1} B: {"a":2,"b":2}
