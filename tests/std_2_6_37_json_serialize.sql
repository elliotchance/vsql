-- # JSON_SERIALIZE is the JSON text of a JSON. Without a RETURNING, it's a
-- # character string (Syntax Rules, 1). vsql uses VARCHAR(10485760). The text
-- # has no white space, and the members of an object stay in the order of the
-- # text that made them.
/* types */
VALUES JSON_SERIALIZE(JSON(' { "b" : [1, 1.50, "x\ty"], "a" : null } '));
-- COL1: {"b":[1,1.50,"x\ty"],"a":null} (CHARACTER VARYING(10485760))

-- # A NULL is NULL (General Rules, 2), but the SQL/JSON null is the text null.
/* types */
VALUES (JSON_SERIALIZE(CAST(NULL AS JSON)), JSON_SERIALIZE(JSON('null')));
-- COL1: NULL (CHARACTER VARYING(10485760)) COL2: null (CHARACTER VARYING(10485760))

-- # The value can be a column, a JSON function or a dynamic parameter, which
-- # is a JSON.
CREATE TABLE t (j JSON);
INSERT INTO t VALUES (JSON('{"a": [true, false]}'));
SELECT JSON_SERIALIZE(j), JSON_SERIALIZE(t.j."a"), JSON_SERIALIZE(JSON_QUERY(j, 'lax $.a[0]')) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: {"a":[true,false]} COL2: [true,false] COL3: true

/* params NULL JSON */
VALUES JSON_SERIALIZE(?);
-- #params VALUES JSON_SERIALIZE(CAST(NULL AS JSON))
-- COL1: NULL

-- # The value must be a JSON (6.38, Syntax Rules, 1). A character string is
-- # not JSON text here.
VALUES JSON_SERIALIZE('[1]');
-- error 42804: data type mismatch in JSON_SERIALIZE: expected JSON but got CHARACTER(3)

VALUES JSON_SERIALIZE(1);
-- error 42804: data type mismatch in JSON_SERIALIZE: expected JSON but got INTEGER

-- # RETURNING is the character string type of the result (Syntax Rules, 4).
-- # Text that's too long is a 22001 error (9.43, General Rules, 2.a.iii).
/* types */
VALUES (JSON_SERIALIZE(JSON('[1, 2]') RETURNING VARCHAR(10)), JSON_SERIALIZE(JSON('1') RETURNING CHAR(3) FORMAT JSON), JSON_SERIALIZE(JSON('{}') RETURNING CLOB));
-- COL1: [1,2] (CHARACTER VARYING(10)) COL2: 1   (CHARACTER(3)) COL3: {} (CHARACTER LARGE OBJECT)

VALUES JSON_SERIALIZE(JSON('[1, 2, 3]') RETURNING VARCHAR(6));
-- error 22001: string data right truncation for CHARACTER VARYING(6)

/* types */
VALUES JSON_SERIALIZE(CAST(NULL AS JSON) RETURNING VARCHAR(5));
-- COL1: NULL (CHARACTER VARYING(5))

-- # The result must be a character string or a binary string (9.43, Syntax
-- # Rules, 2.a).
VALUES JSON_SERIALIZE(JSON('1') RETURNING JSON);
-- error 42804: data type mismatch in RETURNING: expected character string or binary string but got JSON

VALUES JSON_SERIALIZE(JSON('1') RETURNING INT);
-- error 42804: data type mismatch in RETURNING: expected character string or binary string but got INTEGER

-- # A binary string is the JSON text in the ENCODING (9.43, General Rules,
-- # 2.a.i.2). Without an ENCODING, it's UTF8 (10.13, Syntax Rules, 2.b), as
-- # for JSON_QUERY. UTF16 and UTF32 are big-endian, and a character outside
-- # the BMP is a surrogate pair in UTF16.
/* types */
VALUES (JSON_SERIALIZE(JSON('[1, "é"]') RETURNING VARBINARY(10)), JSON_SERIALIZE(JSON('[1]') RETURNING VARBINARY(10) FORMAT JSON ENCODING UTF8), JSON_SERIALIZE(JSON('["😀"]') RETURNING BLOB FORMAT JSON ENCODING UTF16), JSON_SERIALIZE(JSON('[1]') RETURNING VARBINARY(20) FORMAT JSON ENCODING UTF32));
-- COL1: 5B312C22C3A9225D (BINARY VARYING(10)) COL2: 5B315D (BINARY VARYING(10)) COL3: 005B0022D83DDE000022005D (BINARY LARGE OBJECT) COL4: 0000005B000000310000005D (BINARY VARYING(20))

-- # The text is parsed again to the same JSON.
VALUES JSON(JSON_SERIALIZE(JSON('{"a": "é"}') RETURNING VARBINARY(100) FORMAT JSON ENCODING UTF16) FORMAT JSON ENCODING UTF16) = JSON('{"a": "é"}');
-- COL1: TRUE

-- # The length of a binary string is in octets. Text that's too long is a
-- # 22001 error (9.43, General Rules, 2.a.iii). A BINARY is padded with zero
-- # octets, as a cast does. A NULL is NULL.
/* types */
VALUES (JSON_SERIALIZE(JSON('[1]') RETURNING BINARY(4)), JSON_SERIALIZE(CAST(NULL AS JSON) RETURNING VARBINARY(5)));
-- COL1: 5B315D00 (BINARY(4)) COL2: NULL (BINARY VARYING(5))

VALUES JSON_SERIALIZE(JSON('[1]') RETURNING VARBINARY(5) FORMAT JSON ENCODING UTF16);
-- error 22001: string data right truncation for BINARY VARYING(5)

-- # Only a binary string can have an ENCODING (10.13, Syntax Rules, 2.a).
VALUES JSON_SERIALIZE(JSON('[1]') RETURNING VARCHAR(10) FORMAT JSON ENCODING UTF8);
-- error 42601: syntax error: ENCODING cannot be used with RETURNING CHARACTER VARYING(10)

-- # The text is parsed again to the same JSON (9.43, General Rules, 2.a.ii).
VALUES JSON(JSON_SERIALIZE(JSON('{"a": [1e2, "é"]}'))) = JSON('{"a": [1e2, "é"]}');
-- COL1: TRUE

-- # A datetime can't be in JSON text (9.43, General Rules, 2.a.ii.2), also
-- # when it's in an array. The error is 22032 (invalid JSON text).
VALUES JSON_SERIALIZE(JSON_ARRAY(1, JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()')));
-- error 22032: invalid JSON text: an SQL/JSON datetime cannot be in JSON text

-- # The order of the members of an object in the text is
-- # implementation-dependent, so JSON_SERIALIZE is possibly non-deterministic
-- # (9.16, Syntax Rules, 1.v). It can't be in a CHECK constraint or a generated
-- # column.
CREATE TABLE c (j JSON CHECK (JSON_SERIALIZE(j) <> ''));
CREATE TABLE c (j JSON, s VARCHAR(100) GENERATED ALWAYS AS (JSON_SERIALIZE(j)));
-- error 42601: syntax error: JSON_SERIALIZE cannot be used in a CHECK constraint
-- error 42601: syntax error: JSON_SERIALIZE cannot be used in a generation expression

-- # JSON_SERIALIZE needs Feature T801 (Conformance Rules, 1). Its result is a
-- # string type with FORMAT JSON, which is flagged with T803 (10.13,
-- # Conformance Rules, 2). An explicit FORMAT JSON is flagged with T851
-- # (Conformance Rules, 2).
/* flags */
VALUES JSON_SERIALIZE(JSON('1'));
-- #flags F641, F661, T801, T803
-- COL1: 1

/* flags */
VALUES JSON_SERIALIZE(JSON('1') RETURNING VARCHAR(10));
-- #flags F641, F661, T801, T803
-- COL1: 1

/* flags */
VALUES JSON_SERIALIZE(JSON('1') RETURNING VARCHAR(10) FORMAT JSON);
-- #flags F641, F661, T801, T803, T851
-- COL1: 1

/* flags */
VALUES JSON_SERIALIZE(JSON('1') RETURNING VARBINARY(10) FORMAT JSON ENCODING UTF8);
-- #flags F641, F661, T021, T801, T803, T851
-- COL1: 31

-- # JSON_SERIALIZE is shown with what it has.
/* extensions V001-01 */
CREATE TABLE t (j JSON);
EXPLAIN SELECT * FROM t WHERE JSON_SERIALIZE(j) = '1' OR JSON_SERIALIZE(j RETURNING VARCHAR(10) FORMAT JSON) = '2';
-- msg: CREATE TABLE 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where JSON_SERIALIZE(J) = '1' OR JSON_SERIALIZE(J RETURNING CHARACTER VARYING(10) FORMAT JSON) = '2'
-- STEP: 3 DESCRIPTION: Calculate J from step 2
