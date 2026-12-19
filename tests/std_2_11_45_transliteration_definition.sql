-- # A translation can be a copy of a transliteration of the INFORMATION_SCHEMA.
-- # Its name is in the default schema when it has no schema (5.4, Syntax Rule
-- # 13.a.ii), but the existing transliteration is in the INFORMATION_SCHEMA.
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE TRANSLATION public.up2 FOR utf8 TO sql_text FROM information_schema.uppercase;
VALUES TRANSLATE('héllo' USING public.up);
VALUES TRANSLATE('héllo' USING public.up2);
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- COL1: HÉLLO
-- COL1: HÉLLO

-- # Or a function (Syntax Rule 6). FUNCTION can have the argument types, or
-- # not when there is only one function with the name. SPECIFIC FUNCTION has
-- # the specific name. ROUTINE is the same as FUNCTION. The schema of the
-- # function is VSQL.
/* external_function CREATE FUNCTION show_args(x VARCHAR(10)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM FUNCTION show_args(VARCHAR(10));
CREATE TRANSLATION t2 FOR utf8 TO utf8 FROM FUNCTION vsql.show_args;
CREATE TRANSLATION t3 FOR utf8 TO utf8 FROM SPECIFIC FUNCTION show_args_1;
CREATE TRANSLATION t4 FOR utf8 TO utf8 FROM ROUTINE show_args;
CREATE TRANSLATION t5 FOR utf8 TO utf8 FROM SPECIFIC ROUTINE vsql.show_args_1;
CREATE TRANSLATION t6 FOR utf8 TO utf8 FROM public.t1;
VALUES TRANSLATE('ab' USING public.t1);
VALUES TRANSLATE('ab' USING public.t6);
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- COL1: [ab]
-- COL1: [ab]

-- # The function must exist, have one character string parameter of the
-- # source character set, and return a character string of the target
-- # character set (Syntax Rule 6.b).
/* external_function CREATE FUNCTION show_args(x VARCHAR(10)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION show_args(x CHARACTER(3), y INTEGER) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION count_nulls(x VARCHAR(10)) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION tag(x VARCHAR(10) CHARACTER SET sql_text) RETURNS VARCHAR(50) CHARACTER SET sql_identifier LANGUAGE C NO SQL EXTERNAL */
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM FUNCTION nope;
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM FUNCTION public.show_args;
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM FUNCTION show_args;
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM FUNCTION show_args(INTEGER);
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM SPECIFIC FUNCTION show_args_3;
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM SPECIFIC FUNCTION show_args_2;
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM FUNCTION count_nulls;
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM FUNCTION tag;
CREATE TRANSLATION t1 FOR sql_text TO utf8 FROM FUNCTION tag;
CREATE TRANSLATION t1 FOR sql_text TO sql_identifier FROM FUNCTION tag;
VALUES TRANSLATE('ab' USING public.t1);
-- error 42883: function does not exist: NOPE
-- error 42883: function does not exist: PUBLIC.SHOW_ARGS
-- error 42601: syntax error: FUNCTION SHOW_ARGS is ambiguous, it needs its argument types
-- error 42883: function does not exist: SHOW_ARGS
-- error 42883: function does not exist: SHOW_ARGS_3
-- error 42601: syntax error: FUNCTION VSQL.SHOW_ARGS(CHARACTER(3), INTEGER) must have one character string parameter of character set "INFORMATION_SCHEMA".UTF8, and return a character string of character set "INFORMATION_SCHEMA".UTF8
-- error 42601: syntax error: FUNCTION VSQL.COUNT_NULLS(CHARACTER VARYING(10)) must have one character string parameter of character set "INFORMATION_SCHEMA".UTF8, and return a character string of character set "INFORMATION_SCHEMA".UTF8
-- error 42601: syntax error: FUNCTION VSQL.TAG(CHARACTER VARYING(10) CHARACTER SET SQL_TEXT) must have one character string parameter of character set "INFORMATION_SCHEMA".UTF8, and return a character string of character set "INFORMATION_SCHEMA".UTF8
-- error 42601: syntax error: FUNCTION VSQL.TAG(CHARACTER VARYING(10) CHARACTER SET SQL_TEXT) must have one character string parameter of character set "INFORMATION_SCHEMA".SQL_TEXT, and return a character string of character set "INFORMATION_SCHEMA".UTF8
-- msg: CREATE TRANSLATION 1
-- COL1: [ab]

-- # The name must not already be a translation of the schema (Syntax Rule 2),
-- # and the character sets and the existing transliteration must exist
-- # (Syntax Rules 3, 4 and 5.a).
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE TRANSLATION UP FOR utf8 TO utf8 FROM lowercase;
CREATE TRANSLATION up2 FOR latin TO utf8 FROM uppercase;
CREATE TRANSLATION up2 FOR utf8 TO public.latin FROM uppercase;
CREATE TRANSLATION up2 FOR utf8 TO utf8 FROM up;
CREATE TRANSLATION up2 FOR utf8 TO utf8 FROM nosuch.up;
CREATE TRANSLATION nosuch.up2 FOR utf8 TO utf8 FROM uppercase;
CREATE TRANSLATION information_schema.up2 FOR utf8 TO utf8 FROM uppercase;
-- msg: CREATE TRANSLATION 1
-- error 42710: duplicate translation: ":memory:".PUBLIC.UP
-- error 2C000: invalid character set name: LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 42704: no such translation: ":memory:".INFORMATION_SCHEMA.UP
-- error 42704: no such translation: ":memory:".NOSUCH.UP
-- error 3F000: invalid schema name: NOSUCH
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only

-- # A translation can be a copy of one in another schema, and it can use a
-- # character set that was created.
CREATE SCHEMA s;
CREATE CHARACTER SET latin GET utf8;
CREATE TRANSLATION s.lo FOR public.latin TO public.latin FROM lowercase;
CREATE TRANSLATION lo FOR utf8 TO public.latin FROM s.lo;
CREATE TABLE t AS (SELECT TRANSLATE('ABC' USING public.lo) AS x FROM (VALUES 1) AS v (y)) WITH DATA;
SELECT x, character_set_schema, character_set_name FROM t, information_schema.columns WHERE table_name = 'T';
-- msg: CREATE SCHEMA 1
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TABLE 1
-- X: abc CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: LATIN

-- # A translation is in the file, and a ROLLBACK removes it.
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
START TRANSACTION;
CREATE TRANSLATION up2 FOR utf8 TO utf8 FROM uppercase;
ROLLBACK;
SELECT translation_name FROM information_schema.translations WHERE translation_schema = 'PUBLIC';
-- msg: CREATE TRANSLATION 1
-- msg: START TRANSACTION
-- msg: CREATE TRANSLATION 1
-- msg: ROLLBACK
-- TRANSLATION_NAME: UP

-- # A translation can be an element of a schema, which is its schema (Syntax
-- # Rule 1).
CREATE SCHEMA s CREATE TABLE t (x VARCHAR(10) CHECK (TRANSLATE(x USING s.up) = x)) CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
INSERT INTO s.t VALUES ('A');
INSERT INTO s.t VALUES ('a');
CREATE SCHEMA s2 CREATE TRANSLATION public.up FOR utf8 TO utf8 FROM uppercase;
-- msg: CREATE SCHEMA 1
-- msg: INSERT 1
-- error 23514: violates check constraint: CHECK (TRANSLATE(X USING S.UP) = X) on ":memory:".S.T
-- error 42601: syntax error: PUBLIC.UP must be in schema S2

EXPLAIN CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
-- error 42601: syntax error: Cannot EXPLAIN CREATE TRANSLATION

/* flags */
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
-- #flags F695
-- msg: CREATE TRANSLATION 1
