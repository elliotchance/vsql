-- # JSON_OBJECT makes an object, and JSON_ARRAY makes an array. Without a
-- # RETURNING, and without a JSON value, the result is the JSON text in a
-- # character string (Syntax Rules, 2.b). vsql uses VARCHAR(10485760).
/* types */
VALUES (JSON_OBJECT('a' VALUE 1, 'b' VALUE 'x'), JSON_ARRAY(1, 'x', TRUE));
-- COL1: {"a":1,"b":"x"} (CHARACTER VARYING(10485760)) COL2: [1,"x",true] (CHARACTER VARYING(10485760))

-- # The character string is flagged with T803 (10.13, Conformance Rules, 2).
/* flags */
VALUES JSON_OBJECT('a' VALUE 1);
-- #flags F641, F661, T803, T811
-- COL1: {"a":1}

/* flags */
VALUES JSON_ARRAY(1);
-- #flags F641, F661, T803, T811
-- COL1: [1]

-- # With a JSON value, the result is a JSON (Syntax Rules, 2.a).
/* types */
VALUES (JSON_OBJECT('a' VALUE JSON('[1, 2]')), JSON_ARRAY(1, JSON('{"b": null}')));
-- COL1: {"a":[1,2]} (JSON) COL2: [1,{"b":null}] (JSON)

/* flags */
VALUES JSON_ARRAY(JSON('1'));
-- #flags F641, F661, T801, T811
-- COL1: [1]

-- # No arguments.
/* types */
VALUES (JSON_OBJECT(), JSON_ARRAY(), JSON_OBJECT(RETURNING JSON), JSON_ARRAY(RETURNING JSON));
-- COL1: {} (CHARACTER VARYING(10485760)) COL2: [] (CHARACTER VARYING(10485760)) COL3: {} (JSON) COL4: [] (JSON)

-- # RETURNING must be a JSON or a string (10.13, Syntax Rules, 2).
-- # The text is cast, but text that's too long is a 22001 error (9.43, General
-- # Rules, 2.a.iii).
/* types */
VALUES (JSON_ARRAY(1, 2 RETURNING VARCHAR(10)), JSON_ARRAY(1 RETURNING CHAR(5) FORMAT JSON), JSON_OBJECT('a' VALUE 1 RETURNING CLOB), JSON_ARRAY(1 RETURNING JSON));
-- COL1: [1,2] (CHARACTER VARYING(10)) COL2: [1]   (CHARACTER(5)) COL3: {"a":1} (CHARACTER LARGE OBJECT) COL4: [1] (JSON)

VALUES JSON_ARRAY(1, 2, 3 RETURNING VARCHAR(6));
-- error 22001: string data right truncation for CHARACTER VARYING(6)

VALUES JSON_ARRAY(1 RETURNING INT);
-- error 42804: data type mismatch in RETURNING: expected JSON, character string or binary string but got INTEGER

-- # A binary string is the JSON text in UTF8, UTF16 or UTF32. Without an
-- # ENCODING, it's UTF8, which is implementation-defined (10.13, Syntax Rules,
-- # 2.b). UTF16 and UTF32 are big-endian. A character string can't have an
-- # ENCODING (10.13, Syntax Rules, 2.a).
/* types */
VALUES (JSON_OBJECT(RETURNING VARBINARY(10)), JSON_ARRAY(1, 'é' RETURNING BLOB FORMAT JSON ENCODING UTF16), JSON_OBJECT('a' VALUE 1 RETURNING BINARY(7) FORMAT JSON ENCODING UTF8));
-- COL1: 7B7D (BINARY VARYING(10)) COL2: 005B0031002C002200E90022005D (BINARY LARGE OBJECT) COL3: 7B2261223A317D (BINARY(7))

VALUES (JSON_ARRAY(1 RETURNING VARBINARY(12) FORMAT JSON ENCODING UTF32), JSON_ARRAY(RETURNING JSON FORMAT JSON ENCODING UTF8));
-- COL1: 0000005B000000310000005D COL2: []

VALUES JSON_ARRAY(1 RETURNING VARBINARY(11) FORMAT JSON ENCODING UTF32);
-- error 22001: string data right truncation for BINARY VARYING(11)

VALUES JSON_ARRAY(1 RETURNING VARCHAR(10) FORMAT JSON ENCODING UTF8);
-- error 42601: syntax error: ENCODING cannot be used with RETURNING CHARACTER VARYING(10)

/* flags */
VALUES JSON_ARRAY(1 RETURNING VARBINARY(10));
-- #flags F641, F661, T021, T803, T811
-- COL1: 5B315D

-- # An explicit FORMAT JSON of RETURNING JSON is flagged with T851 (10.13,
-- # Conformance Rules, 3). Without it, it isn't.
/* flags */
VALUES JSON_ARRAY(1 RETURNING JSON FORMAT JSON);
VALUES JSON_OBJECT('a' VALUE 1 RETURNING JSON FORMAT JSON);
VALUES JSON_OBJECT('a' VALUE 1 RETURNING JSON);
-- #flags F641, F661, T801, T811, T851
-- COL1: [1]
-- #flags F641, F661, T801, T811, T851
-- COL1: {"a":1}
-- #flags F641, F661, T801, T811
-- COL1: {"a":1}

-- # A character string, a number and a BOOLEAN are SQL/JSON scalars (General
-- # Rules, 2.d.ii.1.F.IV.1). A number with an exponent is approximate.
VALUES JSON_ARRAY('a"b', '', 0, 12, -3, 1.50, CAST(2 AS SMALLINT), CAST(1.5 AS DOUBLE PRECISION), 1e2, FALSE, CAST(NULL AS BOOLEAN) NULL ON NULL);
-- COL1: ["a\"b","",0,12,-3,1.50,2,1.5e0,100.0e0,false,null]

-- # A datetime is a string with its ISO 8601 value. This deviates from General
-- # Rules, 2.d.ii.1.F.IV.2, where the cast gives the literal of the value (6.13,
-- # General Rules, 12.e).
VALUES JSON_OBJECT('d' VALUE DATE '2024-02-29', 't' VALUE TIMESTAMP '2024-02-29 10:20:30', 'tz' VALUE TIMESTAMP '2024-02-29 10:20:30.5+05:00');
-- COL1: {"d":"2024-02-29","t":"2024-02-29T10:20:30","tz":"2024-02-29T10:20:30.5+0500"}

VALUES JSON_ARRAY(TIME '12:00:00', TIME '12:00:00+01:00', CAST(TIMESTAMP '2024-01-02 03:04:05.123456' AS TIMESTAMP(3)));
-- COL1: ["12:00:00","12:00:00+0100","2024-01-02T03:04:05.123"]

-- # Other values, such as an interval, are cast to a character string (General
-- # Rules, 2.d.ii.1.F.IV.2), which is the literal of the value.
VALUES JSON_OBJECT('i' VALUE INTERVAL '3' DAY);
-- COL1: {"i":"INTERVAL '3' DAY(2)"}

-- # A binary string needs FORMAT JSON (10.12, Syntax Rules, 7). With it, the
-- # binary string is JSON text, which is parsed. Only a binary string can have
-- # an ENCODING (10.12, Syntax Rules, 8).
VALUES JSON_ARRAY(X'01');
-- error 42804: data type mismatch in JSON_ARRAY: expected a type that is not a binary string but got BINARY(1)

VALUES (JSON_OBJECT('a' VALUE X'5B315D' FORMAT JSON), JSON_ARRAY(X'005B0031005D' FORMAT JSON ENCODING UTF16, (VALUES X'0000005B0000005D') FORMAT JSON ENCODING UTF32));
-- COL1: {"a":[1]} COL2: [[1],[]]

VALUES JSON_ARRAY((VALUES X'5B315D') FORMAT JSON ENCODING UTF8);
-- COL1: [[1]]

VALUES JSON_ARRAY('[1]' FORMAT JSON ENCODING UTF8);
-- error 42601: syntax error: ENCODING cannot be used with CHARACTER(3)

VALUES JSON_ARRAY(X'5B31' FORMAT JSON);
-- error 22032: invalid JSON text: expected , or ] at position 3

-- # With FORMAT JSON, a character string is JSON text, which is parsed
-- # (General Rules, 2.d.ii.1.F.III). It's flagged with T803 (10.12, Conformance
-- # Rules, 2).
/* types */
VALUES (JSON_OBJECT('a' VALUE '[1, {"b": 2}]' FORMAT JSON), JSON_ARRAY('"x"' FORMAT JSON, '"x"'));
-- COL1: {"a":[1,{"b":2}]} (CHARACTER VARYING(10485760)) COL2: ["x","\"x\""] (CHARACTER VARYING(10485760))

VALUES JSON_ARRAY('[1,' FORMAT JSON);
-- error 22032: invalid JSON text: expected a JSON value at position 4

VALUES JSON_ARRAY(1 FORMAT JSON);
-- error 42804: data type mismatch in JSON_ARRAY: expected JSON, character string or binary string but got INTEGER

-- # An explicit FORMAT JSON of a JSON is flagged with T851 (10.12, Conformance
-- # Rules, 3).
/* flags */
VALUES JSON_ARRAY(JSON('1') FORMAT JSON);
-- #flags F641, F661, T801, T811, T851
-- COL1: [1]

-- # A JSON-returning function has an implicit FORMAT JSON (10.12, Syntax
-- # Rules, 4.a), so its JSON text is parsed, and isn't a string.
/* types */
VALUES JSON_OBJECT('a' VALUE JSON_ARRAY(1, 2), 'b' VALUE JSON_OBJECT('c' VALUE JSON_ARRAY()), 'q' VALUE JSON_QUERY('[3]', 'lax $'));
-- COL1: {"a":[1,2],"b":{"c":[]},"q":[3]} (CHARACTER VARYING(10485760))

-- # Any other expression isn't a JSON-returning function, so it's a string.
VALUES JSON_ARRAY(JSON_ARRAY(1) || '');
-- COL1: ["[1]"]

-- # NULL ON NULL is the default of JSON_OBJECT (Syntax Rules, 6.a), and
-- # ABSENT ON NULL is the default of JSON_ARRAY (Syntax Rules, 7.a). A JSON
-- # that is the SQL/JSON null is also removed with ABSENT ON NULL (General
-- # Rules, 2.d.ii.3.B.II and 3.c.ii.2.B.II).
CREATE TABLE t (x INT, j JSON);
INSERT INTO t VALUES (NULL, JSON('null'));
SELECT JSON_OBJECT('x' VALUE x, 'j' VALUE j), JSON_OBJECT('x' VALUE x, 'j' VALUE j ABSENT ON NULL), JSON_ARRAY(x, j), JSON_ARRAY(x, j NULL ON NULL) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: {"x":null,"j":null} COL2: {} COL3: [] COL4: [null,null]

-- # A NULL with FORMAT JSON is also the SQL/JSON null (General Rules,
-- # 2.d.ii.1.F.I).
VALUES JSON_ARRAY(CAST(NULL AS VARCHAR(10)) FORMAT JSON NULL ON NULL);
-- COL1: [null]

-- # The key must be a character string. A NULL key is a 22004 error (General
-- # Rules, 2.d.ii.1.D).
VALUES JSON_OBJECT(1 VALUE 2);
-- error 42804: data type mismatch in JSON_OBJECT: expected character string but got INTEGER

VALUES JSON_OBJECT(CAST(NULL AS VARCHAR(10)) VALUE 1);
-- error 22004: null value not allowed: key of a JSON object member

-- # The members are in the order of the arguments, and a key can be in more
-- # than one member. The key is any character string expression.
VALUES JSON_OBJECT('b' VALUE 1, 'a' || 'b' VALUE 2, 'b' VALUE 3, CAST('c' AS CHAR(3)) VALUE 4);
-- COL1: {"b":1,"ab":2,"b":3,"c  ":4}

-- # KEY is optional. It's the keyword when a name comes after it (Syntax
-- # Rules, 5), so KEY can also be a column.
CREATE TABLE k (key VARCHAR(10));
INSERT INTO k VALUES ('x');
SELECT JSON_OBJECT(KEY 'a' VALUE 1, KEY(key) VALUE 2, key VALUE 3, key || 'y' VALUE 4) FROM k;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: {"a":1,"x":2,"x":3,"xy":4}

-- # A ":" can be instead of VALUE, which is flagged with T814 (Conformance
-- # Rules, 4). It can't come after KEY (Syntax Rules, 5).
/* flags */
VALUES JSON_OBJECT('a' : 1, 'b':2, 'c' VALUE 3);
-- #flags F641, F661, T803, T811, T814
-- COL1: {"a":1,"b":2,"c":3}

VALUES JSON_OBJECT(KEY 'a' : 1);
-- error 42601: syntax error: unexpected ":" at line 1, column 28 near "(KEY 'a' : 1"

-- # The first ":" of a member is always the separator, also without a space
-- # after it, so "'a' :x" has the column x as its value. A host parameter
-- # after it needs its own ":", and a statement that's run on its own can't
-- # have a host parameter.
SELECT JSON_OBJECT('a' :x, ('b') :x) FROM (VALUES 1) AS t (x);
-- COL1: {"a":1,"b":1}

VALUES JSON_OBJECT('a' : :x);
-- error 42601: syntax error: unexpected ":" at line 1, column 26 near "('a' : :x"

-- # A JSON_ARRAY with a query is an array of the values of its rows (General
-- # Rules, 4). One scalar subquery is also a query (Syntax Rules, 7.d).
CREATE TABLE q (x INT, s VARCHAR(10));
INSERT INTO q VALUES (1, '[1]'), (NULL, NULL), (3, '{}');
VALUES (JSON_ARRAY(SELECT x FROM q), JSON_ARRAY((SELECT x FROM q) NULL ON NULL), JSON_ARRAY((SELECT s FROM q) FORMAT JSON), JSON_ARRAY(SELECT x FROM q WHERE x > 5));
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- COL1: [1,3] COL2: [1,null,3] COL3: [[1],{}] COL4: []

-- # The value of a query isn't a <JSON input expression>, so the result is a
-- # character string, also for a JSON column.
/* types */
VALUES JSON_ARRAY(VALUES JSON('1'));
-- COL1: [1] (CHARACTER VARYING(10485760))

CREATE TABLE q (x INT, s VARCHAR(10));
VALUES JSON_ARRAY(TABLE q);
-- msg: CREATE TABLE 1
-- error 42601: syntax error: subquery must return only one column

CREATE TABLE q (x INT);
VALUES JSON_ARRAY(SELECT X'01' FROM q);
-- msg: CREATE TABLE 1
-- error 42804: data type mismatch in JSON_ARRAY: expected a type that is not a binary string but got BINARY(1)

VALUES JSON_ARRAY((VALUES 1) FORMAT JSON);
-- error 42804: data type mismatch in JSON_ARRAY: expected JSON, character string or binary string but got INTEGER

-- # A constructor can contain an aggregate function, so it can be in a grouped
-- # query.
CREATE TABLE g (x INT);
INSERT INTO g VALUES (1), (2);
SELECT JSON_OBJECT('n' VALUE COUNT(*), 'sum' VALUE SUM(x)), JSON_ARRAY(MIN(x), MAX(x)), JSON_ARRAY((SELECT MAX(x) FROM g)) FROM g;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: {"n":2,"sum":3} COL2: [1,2] COL3: [2]

-- # A dynamic parameter.
/* params '{"a":1}' */
VALUES JSON_ARRAY(? FORMAT JSON);
-- #params VALUES JSON_ARRAY('{"a":1}' FORMAT JSON)
-- COL1: [{"a":1}]

-- # A constructor can be stored in a JSON column with RETURNING JSON.
CREATE TABLE s (j JSON);
INSERT INTO s VALUES (JSON_OBJECT('a' VALUE 1 RETURNING JSON));
SELECT * FROM s;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- J: {"a":1}

-- # The SQL text of a constructor.
CREATE TABLE g (x INT);
INSERT INTO g VALUES (1), (2);
CREATE VIEW v AS SELECT JSON_OBJECT('a' VALUE '[1]' FORMAT JSON, KEY 'b' VALUE 2 ABSENT ON NULL RETURNING JSON) AS o, JSON_ARRAY(1, 2 NULL ON NULL RETURNING VARCHAR(10) FORMAT JSON) AS a, JSON_ARRAY((SELECT '1' FROM g) FORMAT JSON) AS q FROM g WHERE x = 1;
SELECT * FROM v;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: CREATE VIEW 1
-- O: {"a":[1],"b":2} A: [1,2] Q: [1,1]

-- # WITH UNIQUE KEYS is an error for two members with the same key (General
-- # Rules, 2.d.ii.2), also when ABSENT ON NULL removes one of them. It's
-- # flagged with T830 (Conformance Rules, 5). KEYS is optional, and WITHOUT
-- # UNIQUE KEYS is the default (Syntax Rules, 6.b).
/* flags */
VALUES JSON_OBJECT('a' VALUE 1, 'b' VALUE 2 WITH UNIQUE KEYS);
VALUES JSON_OBJECT('a' VALUE 1, 'a' VALUE 2 WITHOUT UNIQUE);
VALUES JSON_OBJECT('a' VALUE 1, 'a' VALUE CAST(NULL AS INT) ABSENT ON NULL WITH UNIQUE RETURNING JSON);
-- #flags F641, F661, T803, T811, T830
-- COL1: {"a":1,"b":2}
-- #flags F641, F661, T803, T811, T830
-- COL1: {"a":1,"a":2}
-- #flags F641, F661, T801, T811, T830
-- error 22030: duplicate JSON object key value: a

-- # The JSON text of a value with FORMAT JSON is parsed with the same
-- # uniqueness constraint (General Rules, 2.d.ii.1.F.III). A JSON isn't
-- # parsed, so it isn't checked.
VALUES JSON_OBJECT('a' VALUE '{"x": 1, "x": 2}' FORMAT JSON WITH UNIQUE KEYS);
VALUES JSON_OBJECT('a' VALUE JSON('{"x": 1, "x": 2}') WITH UNIQUE KEYS);
VALUES JSON_OBJECT('a' VALUE JSON_OBJECT('x' VALUE 1, 'x' VALUE 2) WITH UNIQUE KEYS);
VALUES JSON_OBJECT('a' VALUE '{"x": 1, "x": 2}' FORMAT JSON);
-- error 22037: non-unique keys in a JSON object: x
-- COL1: {"a":{"x":1,"x":2}}
-- error 22037: non-unique keys in a JSON object: x
-- COL1: {"a":{"x":1,"x":2}}

CREATE TABLE t (k VARCHAR(10));
INSERT INTO t VALUES ('a');
CREATE VIEW v AS SELECT JSON_OBJECT(k VALUE 1 WITH UNIQUE KEYS) AS a, JSON_OBJECT(k : 1 NULL ON NULL WITHOUT UNIQUE KEYS RETURNING JSON) AS b FROM t;
SELECT * FROM v;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE VIEW 1
-- A: {"a":1} B: {"a":1}
