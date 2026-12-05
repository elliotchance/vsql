-- # JSON_QUERY is the JSON value that a path finds. The context item is always
-- # a JSON, so without a RETURNING, the result is a JSON (Syntax Rules, 1.a and
-- # 2).
/* types */
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"name": "Bob", "tags": ["a", "b"], "address": {"city": "Paris"}, "age": 42}'));
SELECT JSON_QUERY(j, 'lax $.tags'), JSON_QUERY(j, 'lax $.address'), JSON_QUERY(j, 'lax $.name'), JSON_QUERY(j, 'lax $.age') FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: ["a","b"] (JSON) COL2: {"city":"Paris"} (JSON) COL3: "Bob" (JSON) COL4: 42 (JSON)

/* flags */
VALUES JSON_QUERY(JSON('[1]'), 'lax $[0]');
-- #flags F641, F661, T801, T821, T828
-- COL1: 1

-- # The result is a JSON, so it can be stored in a JSON column.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON_QUERY(JSON('{"a": [1, {"b": 2}]}'), 'lax $.a'));
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- J: [1,{"b":2}]

-- # A NULL is NULL (General Rules, 1). The SQL/JSON null is a JSON value, so
-- # it's not NULL.
/* types */
VALUES (JSON_QUERY(CAST(NULL AS JSON), 'lax $'), JSON_QUERY(JSON('{"a": null}'), 'lax $.a'));
-- COL1: NULL (JSON) COL2: null (JSON)

-- # RETURNING must be a JSON or a string (10.13, Syntax Rules, 2).
-- # FORMAT JSON is implicit (10.13, Syntax Rules, 1).
/* types */
VALUES (JSON_QUERY(JSON('[1]'), 'lax $' RETURNING JSON), JSON_QUERY(JSON('[1]'), 'lax $' RETURNING JSON FORMAT JSON));
-- COL1: [1] (JSON) COL2: [1] (JSON)

VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING INT);
-- error 42804: data type mismatch in RETURNING: expected JSON, character string or binary string but got INTEGER

-- # A binary string is the JSON text in UTF8, UTF16 or UTF32 (9.43, General
-- # Rules, 2.a.i.2). Without an ENCODING, it's UTF8, which is
-- # implementation-defined (10.13, Syntax Rules, 2.b). UTF16 and UTF32 are
-- # big-endian, without a byte order mark. A character after U+FFFF is a
-- # surrogate pair in UTF16.
/* types */
VALUES (JSON_QUERY(JSON('[1, "é"]'), 'lax $' RETURNING VARBINARY(10)), JSON_QUERY(JSON('["😀"]'), 'lax $' RETURNING BLOB FORMAT JSON ENCODING UTF16), JSON_QUERY(JSON('["😀"]'), 'lax $' RETURNING VARBINARY(100) FORMAT JSON ENCODING UTF32));
-- COL1: 5B312C22C3A9225D (BINARY VARYING(10)) COL2: 005B0022D83DDE000022005D (BINARY LARGE OBJECT) COL3: 0000005B000000220001F600000000220000005D (BINARY VARYING(100))

/* flags */
VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARBINARY(10) FORMAT JSON ENCODING UTF8);
-- #flags F641, F661, T021, T801, T803, T821, T828
-- COL1: 5B315D

-- # The length of a binary string is in octets. JSON text that is too long is
-- # a 22001 error (9.43, General Rules, 2.a.iii), which is handled by ON
-- # ERROR. A BINARY is padded with zero octets, as a cast does.
VALUES (JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARBINARY(5) FORMAT JSON ENCODING UTF16), JSON_QUERY(JSON('[1]'), 'lax $' RETURNING BINARY(4)));
-- COL1: NULL COL2: 5B315D00

VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARBINARY(5) FORMAT JSON ENCODING UTF16 ERROR ON ERROR);
-- error 22001: string data right truncation for BINARY VARYING(5)

-- # The ON EMPTY and ON ERROR behaviors are also in the encoding.
VALUES (JSON_QUERY(JSON('[1]'), 'lax $.a' RETURNING VARBINARY(10) FORMAT JSON ENCODING UTF16 EMPTY ARRAY ON EMPTY), JSON_QUERY(JSON('[1]'), 'strict $.a' RETURNING VARBINARY(10) FORMAT JSON ENCODING UTF16 EMPTY OBJECT ON ERROR));
-- COL1: 005B005D COL2: 007B007D

-- # With OMIT QUOTES, a string is the characters of the string in the encoding,
-- # which are cast (9.49, General Rules, 5.b.ii).
VALUES (JSON_QUERY(JSON('"ab"'), 'lax $' RETURNING VARBINARY(10) FORMAT JSON ENCODING UTF16 OMIT QUOTES), JSON_QUERY(JSON('"ab"'), 'lax $' RETURNING VARBINARY(10) KEEP QUOTES));
-- COL1: 00610062 COL2: 22616222

-- # A character string can't have an ENCODING (10.13, Syntax Rules, 2.a). An
-- # ENCODING of a JSON has no effect.
VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10) FORMAT JSON ENCODING UTF8);
-- error 42601: syntax error: ENCODING cannot be used with RETURNING CHARACTER VARYING(10)

/* types */
VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING JSON FORMAT JSON ENCODING UTF16);
-- COL1: [1] (JSON)

-- # An explicit FORMAT JSON of a JSON is flagged with T851 (10.13,
-- # Conformance Rules, 3).
/* flags */
VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING JSON FORMAT JSON);
-- #flags F641, F661, T801, T821, T828, T851
-- COL1: [1]

-- # A character string is the JSON text of the value, without white space
-- # (9.49, General Rules, 5.c). It's flagged with T803 (10.13, Conformance
-- # Rules, 2).
/* types */
VALUES (JSON_QUERY(JSON('{"a": [1, "b"]}'), 'lax $.a' RETURNING VARCHAR(20)), JSON_QUERY(JSON('{"a": [1, "b"]}'), 'lax $' RETURNING CHAR(15) FORMAT JSON), JSON_QUERY(JSON('"b"'), 'lax $' RETURNING CLOB));
-- COL1: [1,"b"] (CHARACTER VARYING(20)) COL2: {"a":[1,"b"]}   (CHARACTER(15)) COL3: "b" (CHARACTER LARGE OBJECT)

/* flags */
VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10));
-- #flags F641, F661, T801, T803, T821, T828
-- COL1: [1]

-- # JSON text that is the context item is a character string, so the result is
-- # a character string too. It's implementation-defined, and vsql uses
-- # VARCHAR(10485760) (Syntax Rules, 1.b).
/* types */
VALUES (JSON_QUERY('{"a": [1]}', 'lax $.a'), JSON_QUERY('{"a": [1]}', 'lax $.a' RETURNING JSON));
-- COL1: [1] (CHARACTER VARYING(10485760)) COL2: [1] (JSON)

-- # A NULL is NULL of the type of the result.
/* types */
VALUES (JSON_QUERY(CAST(NULL AS VARCHAR(5)), 'lax $'), JSON_QUERY(CAST(NULL AS JSON), 'lax $' RETURNING VARCHAR(5)));
-- COL1: NULL (CHARACTER VARYING(10485760)) COL2: NULL (CHARACTER VARYING(5))

-- # OMIT QUOTES is the characters of one string, rather than its JSON text
-- # (9.49, General Rules, 5.b). Other items are their JSON text.
VALUES (JSON_QUERY(JSON('"a\"b"'), 'lax $' RETURNING VARCHAR(10) OMIT QUOTES), JSON_QUERY(JSON('"a\"b"'), 'lax $' RETURNING VARCHAR(10) KEEP QUOTES ON SCALAR STRING), JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10) OMIT QUOTES ON SCALAR STRING), JSON_QUERY(JSON('""'), 'lax $' RETURNING VARCHAR(10) OMIT QUOTES) = '');
-- COL1: a"b COL2: "a\"b" COL3: [1] COL4: TRUE

-- # WITH CONDITIONAL ARRAY WRAPPER doesn't put one array or object in an array,
-- # but it does put one scalar in an array, so the text is always an array or
-- # an object (9.49, General Rules, 4.a.iv).
VALUES (JSON_QUERY(JSON('"a"'), 'lax $' RETURNING VARCHAR(10) WITH CONDITIONAL WRAPPER), JSON_QUERY(JSON('[1, 2]'), 'lax $' RETURNING VARCHAR(10) WITH CONDITIONAL WRAPPER), JSON_QUERY(JSON('{}'), 'lax $' RETURNING VARCHAR(10) WITH CONDITIONAL WRAPPER), JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' RETURNING VARCHAR(10) WITH CONDITIONAL WRAPPER));
-- COL1: ["a"] COL2: [1,2] COL3: {} COL4: [1,2]

VALUES (JSON_QUERY(JSON('[1, 2]'), 'lax $' RETURNING VARCHAR(10) WITH UNCONDITIONAL WRAPPER), JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' RETURNING VARCHAR(10) WITHOUT WRAPPER));
-- COL1: [[1,2]] COL2: NULL

VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' RETURNING VARCHAR(10) ERROR ON ERROR);
-- error 22034: more than one SQL/JSON item

-- # ON EMPTY and ON ERROR are the same, and EMPTY ARRAY and EMPTY OBJECT are
-- # their JSON text (9.49, General Rules, 4.c, 5.a and 6.a).
VALUES (JSON_QUERY(JSON('{}'), 'lax $.a' RETURNING VARCHAR(10)), JSON_QUERY(JSON('{}'), 'lax $.a' RETURNING VARCHAR(10) EMPTY ARRAY ON EMPTY), JSON_QUERY(JSON('{}'), 'lax $.a' RETURNING VARCHAR(10) ERROR ON EMPTY EMPTY OBJECT ON ERROR), JSON_QUERY(JSON('"a"'), 'lax $ * 2' RETURNING VARCHAR(10) EMPTY ARRAY ON ERROR));
-- COL1: NULL COL2: [] COL3: {} COL4: []

VALUES JSON_QUERY(JSON('{}'), 'lax $.a' RETURNING VARCHAR(10) ERROR ON EMPTY ERROR ON ERROR);
-- error 22035: no SQL/JSON item

-- # The JSON text must fit in the type. Otherwise, it's a 22001 error, which is
-- # handled by ON ERROR (9.43, General Rules, 2.a.iii; 9.49, General Rules,
-- # 6).
VALUES (JSON_QUERY(JSON('[1, 2]'), 'lax $' RETURNING VARCHAR(3)), JSON_QUERY(JSON('[1, 2]'), 'lax $' RETURNING VARCHAR(3) EMPTY ARRAY ON ERROR));
-- COL1: NULL COL2: []

-- # OMIT QUOTES casts the string instead, so a string that's too long is
-- # truncated, with a warning (9.49, General Rules, 5.b.i).
VALUES JSON_QUERY(JSON('"abcd"'), 'lax $' RETURNING CHAR(3) OMIT QUOTES);
-- warning 01004: string data, right truncation
-- COL1: abc

VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $' RETURNING VARCHAR(3) ERROR ON ERROR);
-- error 22001: string data right truncation for CHARACTER VARYING(3)

-- # The JSON text of EMPTY OBJECT ON ERROR must also fit (9.49, General Rules,
-- # 6.a.iii.2), but its error is raised.
VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $' RETURNING CHAR(1) EMPTY OBJECT ON ERROR);
-- error 22001: string data right truncation for CHARACTER(1)

-- # Without a wrapper, the path must find one item. More than one item is a
-- # 22034 error, which is NULL by default (Syntax Rules, 5 and 6; 9.44,
-- # General Rules, 4.c.iii).
VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $[*]');
-- COL1: NULL

VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' ERROR ON ERROR);
-- error 22034: more than one SQL/JSON item

/* flags */
VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' WITHOUT ARRAY WRAPPER EMPTY ARRAY ON ERROR);
-- #flags F641, F661, T801, T821, T825, T828, T829
-- COL1: []

VALUES (JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' WITHOUT WRAPPER EMPTY OBJECT ON ERROR), JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' NULL ON ERROR));
-- COL1: {} COL2: NULL

-- # WITH ARRAY WRAPPER puts the items in an array. It's UNCONDITIONAL unless
-- # it's CONDITIONAL, which only puts more than one item in an array, even if
-- # the one item is a scalar (Syntax Rules, 7; 9.44, General Rules, 4.a and
-- # 4.b).
VALUES (JSON_QUERY(JSON('[1, "a", {"b": null}]'), 'lax $[*]' WITH ARRAY WRAPPER), JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' WITH WRAPPER));
-- COL1: [1,"a",{"b":null}] COL2: [1,2]

VALUES (JSON_QUERY(JSON('[[1, 2]]'), 'lax $[0]' WITH UNCONDITIONAL ARRAY WRAPPER), JSON_QUERY(JSON('[[1, 2]]'), 'lax $[0]' WITH UNCONDITIONAL WRAPPER), JSON_QUERY(JSON('"a"'), 'lax $' WITH UNCONDITIONAL WRAPPER));
-- COL1: [[1,2]] COL2: [[1,2]] COL3: ["a"]

VALUES (JSON_QUERY(JSON('[[1, 2]]'), 'lax $[0]' WITH CONDITIONAL ARRAY WRAPPER), JSON_QUERY(JSON('"a"'), 'lax $' WITH CONDITIONAL WRAPPER), JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' WITH CONDITIONAL WRAPPER));
-- COL1: [1,2] COL2: "a" COL3: [1,2]

-- # The path finds nothing. That's NULL by default, even with a wrapper (Syntax
-- # Rules, 4; 9.44, General Rules, 4.a.i and 5.a.i).
/* types */
VALUES (JSON_QUERY(JSON('{}'), 'lax $.a'), JSON_QUERY(JSON('[]'), 'lax $[*]' WITH ARRAY WRAPPER));
-- COL1: NULL (JSON) COL2: NULL (JSON)

VALUES (JSON_QUERY(JSON('{}'), 'lax $.a' EMPTY ARRAY ON EMPTY), JSON_QUERY(JSON('{}'), 'lax $.a' EMPTY OBJECT ON EMPTY), JSON_QUERY(JSON('{}'), 'lax $.a' NULL ON EMPTY ERROR ON ERROR));
-- COL1: [] COL2: {} COL3: NULL

-- # ERROR ON EMPTY is a 22035 error, which is handled by ON ERROR (9.44,
-- # General Rules, 4.c.i.1 and 5.b).
VALUES JSON_QUERY(JSON('{}'), 'lax $.a' ERROR ON EMPTY);
-- COL1: NULL

VALUES JSON_QUERY(JSON('{}'), 'lax $.a' ERROR ON EMPTY EMPTY ARRAY ON ERROR);
-- COL1: []

VALUES JSON_QUERY(JSON('{}'), 'lax $.a' ERROR ON EMPTY ERROR ON ERROR);
-- error 22035: no SQL/JSON item

-- # An error of the path is the result of ON ERROR (General Rules, 3 and 6).
VALUES (JSON_QUERY(JSON('"a"'), 'lax $ * 2'), JSON_QUERY(JSON('"a"'), 'lax $ * 2' EMPTY OBJECT ON ERROR));
-- COL1: NULL COL2: {}

VALUES JSON_QUERY(JSON('"a"'), 'lax $ * 2' ERROR ON ERROR);
-- error 22038: singleton SQL/JSON item required

-- # KEEP QUOTES is the default. OMIT QUOTES needs a character string type
-- # (Syntax Rules, 3 and 9). A WITH wrapper can't have QUOTES (Syntax Rules,
-- # 8).
VALUES (JSON_QUERY(JSON('"a"'), 'lax $' KEEP QUOTES), JSON_QUERY(JSON('"a"'), 'lax $' WITHOUT ARRAY WRAPPER KEEP QUOTES ON SCALAR STRING));
-- COL1: "a" COL2: "a"

VALUES JSON_QUERY(JSON('"a"'), 'lax $' OMIT QUOTES);
-- error 42601: syntax error: OMIT QUOTES cannot be used with RETURNING JSON

VALUES JSON_QUERY(JSON('"a"'), 'lax $' WITH ARRAY WRAPPER KEEP QUOTES);
-- error 42601: syntax error: QUOTES cannot be used with WITH UNCONDITIONAL ARRAY WRAPPER

VALUES JSON_QUERY(JSON('"a"'), 'lax $' WITH CONDITIONAL WRAPPER OMIT QUOTES);
-- error 42601: syntax error: QUOTES cannot be used with WITH CONDITIONAL ARRAY WRAPPER

-- # The path can have variables (10.14).
VALUES JSON_QUERY(JSON('[[1], [2, 3]]'), 'lax $[$I][*]' PASSING 1 AS i WITH ARRAY WRAPPER);
-- COL1: [2,3]

-- # The context item must be a JSON or JSON text.
VALUES JSON_QUERY(1, 'lax $');
-- error 42804: data type mismatch in JSON_QUERY: expected JSON, character string or binary string but got INTEGER

-- # EXPLAIN shows the options that are specified.
/* extensions V001-01 */
CREATE TABLE t (j JSON, x INT);
EXPLAIN SELECT * FROM t WHERE JSON_QUERY(j, 'lax $[$X]' PASSING x AS x RETURNING JSON WITH CONDITIONAL WRAPPER EMPTY ARRAY ON EMPTY ERROR ON ERROR) IS NULL OR JSON_QUERY(j, 'lax $' WITHOUT WRAPPER KEEP QUOTES EMPTY OBJECT ON ERROR) IS NULL;
-- msg: CREATE TABLE 1
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (J JSON, X INTEGER)
-- EXPLAIN: WHERE JSON_QUERY(J, 'lax $[$X]' PASSING X AS X RETURNING JSON WITH CONDITIONAL ARRAY WRAPPER EMPTY ARRAY ON EMPTY ERROR ON ERROR) IS NULL OR JSON_QUERY(J, 'lax $' WITHOUT ARRAY WRAPPER KEEP QUOTES EMPTY OBJECT ON ERROR) IS NULL
-- EXPLAIN: EXPR (":memory:".PUBLIC.T.J JSON, ":memory:".PUBLIC.T.X INTEGER)

-- # vsql can't know which member of an object it finds when more than one
-- # member has the key, so JSON_QUERY is possibly non-deterministic (9.16,
-- # Syntax Rules, 1.h). It can't be in a CHECK constraint.
CREATE TABLE c (j JSON CHECK (JSON_QUERY(j, 'lax $.a') IS NOT NULL));
-- error 42601: syntax error: JSON_QUERY cannot be used in a CHECK constraint
