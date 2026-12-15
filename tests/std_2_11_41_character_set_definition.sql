-- # A character set is a copy of another one with a new name (General Rules,
-- # 1 to 3). Its name is in the default schema when it has no schema (5.4,
-- # Syntax Rule 12.b), but the name of the source is in the INFORMATION_SCHEMA
-- # (5.4, Syntax Rule 12.a). AS is optional.
CREATE CHARACTER SET latin GET utf8;
CREATE CHARACTER SET public.text2 AS GET SQL_TEXT;
SELECT * FROM information_schema.character_sets;
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE CHARACTER SET 1
-- CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: UTF8 CHARACTER_REPERTOIRE: UCS FORM_OF_USE: UTF8 DEFAULT_COLLATE_CATALOG: :memory: DEFAULT_COLLATE_SCHEMA: INFORMATION_SCHEMA DEFAULT_COLLATE_NAME: UCS_BASIC
-- CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: SQL_CHARACTER CHARACTER_REPERTOIRE: SQL_CHARACTER FORM_OF_USE: UTF8 DEFAULT_COLLATE_CATALOG: :memory: DEFAULT_COLLATE_SCHEMA: INFORMATION_SCHEMA DEFAULT_COLLATE_NAME: UCS_BASIC
-- CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: SQL_TEXT CHARACTER_REPERTOIRE: UCS FORM_OF_USE: UTF8 DEFAULT_COLLATE_CATALOG: :memory: DEFAULT_COLLATE_SCHEMA: INFORMATION_SCHEMA DEFAULT_COLLATE_NAME: UCS_BASIC
-- CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: SQL_IDENTIFIER CHARACTER_REPERTOIRE: UCS FORM_OF_USE: UTF8 DEFAULT_COLLATE_CATALOG: :memory: DEFAULT_COLLATE_SCHEMA: INFORMATION_SCHEMA DEFAULT_COLLATE_NAME: UCS_BASIC
-- CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: LATIN CHARACTER_REPERTOIRE: UCS FORM_OF_USE: UTF8 DEFAULT_COLLATE_CATALOG: :memory: DEFAULT_COLLATE_SCHEMA: INFORMATION_SCHEMA DEFAULT_COLLATE_NAME: UCS_BASIC
-- CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: TEXT2 CHARACTER_REPERTOIRE: UCS FORM_OF_USE: UTF8 DEFAULT_COLLATE_CATALOG: :memory: DEFAULT_COLLATE_SCHEMA: INFORMATION_SCHEMA DEFAULT_COLLATE_NAME: UCS_BASIC

-- # A user-defined character set must have its schema when it's used, because
-- # a name without a schema is in the INFORMATION_SCHEMA.
CREATE CHARACTER SET latin GET utf8;
CREATE TABLE t (a VARCHAR(10) CHARACTER SET public.latin, b CHAR(2) CHARACTER SET latin);
CREATE TABLE t (a VARCHAR(10) CHARACTER SET public.latin, b CHAR(2) CHARACTER SET "PUBLIC".LATIN);
INSERT INTO t VALUES ('hello', _public.latin'hi');
SELECT a, b, a || b, CAST(a AS VARCHAR(20) CHARACTER SET public.latin) FROM t;
SELECT column_name, character_set_schema, character_set_name FROM information_schema.columns WHERE table_name = 'T' ORDER BY column_name;
-- msg: CREATE CHARACTER SET 1
-- error 2C000: invalid character set name: LATIN
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: hello B: hi COL3: hellohi COL4: hello
-- COLUMN_NAME: A CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: LATIN
-- COLUMN_NAME: B CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: LATIN

-- # A copy of SQL_CHARACTER is not supported, because only SQL_CHARACTER
-- # itself limits its characters.
CREATE CHARACTER SET sqlc GET sql_character;
-- error 0A000: a copy of INFORMATION_SCHEMA.SQL_CHARACTER is not supported

-- # A character set in a different schema can have the name of a predefined
-- # one. It is a copy, so it does not limit its characters like SQL_CHARACTER.
CREATE CHARACTER SET sql_character GET utf8;
VALUES _public.sql_character'é', _sql_character'e';
VALUES _sql_character'é';
-- msg: CREATE CHARACTER SET 1
-- COL1: é
-- COL1: e
-- error 22021: character not in repertoire: U+00E9 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER

-- # The name can have its catalog.
CREATE CHARACTER SET ":memory:".public.latin GET utf8;
SELECT character_set_name FROM information_schema.character_sets WHERE character_set_schema = 'PUBLIC';
-- msg: CREATE CHARACTER SET 1
-- CHARACTER_SET_NAME: LATIN

-- # A copy of a copy is a copy of the predefined character set, so it doesn't
-- # depend on the character set that it was copied from.
CREATE CHARACTER SET a1 GET sql_text;
CREATE CHARACTER SET a2 GET public.a1;
DROP CHARACTER SET a1;
CREATE TABLE t (x VARCHAR(3) CHARACTER SET public.a2);
SELECT character_set_name FROM information_schema.columns WHERE table_name = 'T';
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE CHARACTER SET 1
-- msg: DROP CHARACTER SET 1
-- msg: CREATE TABLE 1
-- CHARACTER_SET_NAME: A2

-- # The name must not already be a character set of the schema (Syntax Rule
-- # 2), and the source must exist.
CREATE CHARACTER SET latin GET utf8;
CREATE CHARACTER SET LATIN GET utf8;
CREATE CHARACTER SET latin2 GET latin;
CREATE CHARACTER SET latin2 GET public.nope;
CREATE CHARACTER SET nosuch.latin2 GET utf8;
CREATE CHARACTER SET latin2 GET nosuch.latin;
CREATE CHARACTER SET information_schema.latin2 GET utf8;
-- msg: CREATE CHARACTER SET 1
-- error 42710: duplicate character set: ":memory:".PUBLIC.LATIN
-- error 2C000: invalid character set name: LATIN
-- error 2C000: invalid character set name: PUBLIC.NOPE
-- error 3F000: invalid schema name: NOSUCH
-- error 2C000: invalid character set name: NOSUCH.LATIN
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only

-- # The name is a <SQL language identifier>, which isn't a reserved word or a
-- # delimited identifier (5.4, Syntax Rules 1 and 3).
CREATE CHARACTER SET "latin" GET utf8;
CREATE CHARACTER SET "LATIN 1" GET utf8;
CREATE CHARACTER SET _latin GET utf8;
CREATE CHARACTER SET "SELECT" GET utf8;
CREATE CHARACTER SET "LATIN" GET utf8;
-- error 42601: syntax error: invalid character set name: "latin"
-- error 42601: syntax error: invalid character set name: "LATIN 1"
-- error 42601: syntax error: invalid character set name: _latin
-- error 42601: syntax error: invalid character set name: "SELECT"
-- error 42601: syntax error: invalid character set name: "LATIN"

-- # The <collate clause> needs collations (F690).
CREATE CHARACTER SET latin GET utf8 COLLATE ucs_basic;
-- error 42601: syntax error: unexpected COLLATE at line 1, column 37 near "latin GET utf8 COLLATE ucs_basic"

-- # A character set is in the file, and a ROLLBACK removes it.
CREATE CHARACTER SET latin GET utf8;
START TRANSACTION;
CREATE CHARACTER SET latin2 GET utf8;
ROLLBACK;
SELECT character_set_name FROM information_schema.character_sets WHERE character_set_schema = 'PUBLIC';
-- msg: CREATE CHARACTER SET 1
-- msg: START TRANSACTION
-- msg: CREATE CHARACTER SET 1
-- msg: ROLLBACK
-- CHARACTER_SET_NAME: LATIN

-- # A character set can be an element of a schema, which is its schema
-- # (Syntax Rule 1). A column of the schema can use it, also before it.
CREATE SCHEMA s CREATE TABLE t (x VARCHAR(3) CHARACTER SET s.latin) CREATE CHARACTER SET latin GET utf8;
SELECT character_set_schema, character_set_name FROM information_schema.columns WHERE table_name = 'T';
CREATE SCHEMA s2 CREATE CHARACTER SET public.latin GET utf8;
-- msg: CREATE SCHEMA 1
-- CHARACTER_SET_SCHEMA: S CHARACTER_SET_NAME: LATIN
-- error 42601: syntax error: PUBLIC.LATIN must be in schema S2

-- # The other character sets of the schema must exist.
CREATE SCHEMA s CREATE TABLE t (x VARCHAR(3) CHARACTER SET s.nope);
CREATE SCHEMA s CREATE TABLE t (x VARCHAR(3) CHARACTER SET public.nope) CREATE CHARACTER SET nope GET utf8;
-- error 2C000: invalid character set name: S.NOPE
-- error 2C000: invalid character set name: PUBLIC.NOPE

EXPLAIN CREATE CHARACTER SET latin GET utf8;
-- error 42601: syntax error: Cannot EXPLAIN CREATE CHARACTER SET

/* flags */
CREATE CHARACTER SET latin GET utf8;
-- #flags F451, F461
-- msg: CREATE CHARACTER SET 1
