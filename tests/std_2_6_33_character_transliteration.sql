-- # TRANSLATE with USING is a transliteration. A name without a schema is in
-- # the INFORMATION_SCHEMA (5.4, Syntax Rule 13.a.ii), which has UPPERCASE,
-- # LOWERCASE and NFC (General Rule 8.b). NFC composes e and U+0301 into é.
VALUES TRANSLATE('héllo Wörld' USING uppercase);
VALUES TRANSLATE('HÉLLO Wörld' USING information_schema.lowercase);
VALUES OCTET_LENGTH(TRANSLATE('e' || CHR(769) USING nfc));
VALUES TRANSLATE('a' USING nope);
VALUES TRANSLATE('a' USING public.nope);
VALUES TRANSLATE('a' USING nosuch.nope);
-- COL1: HÉLLO WÖRLD
-- COL1: héllo wörld
-- COL1: 2
-- error 42704: no such translation: ":memory:".INFORMATION_SCHEMA.NOPE
-- error 42704: no such translation: ":memory:".PUBLIC.NOPE
-- error 42704: no such translation: ":memory:".NOSUCH.NOPE

-- # The result is a CHARACTER VARYING, or a CHARACTER LARGE OBJECT for one, with
-- # the target character set (Syntax Rule 11.b and 11.c). NULL is NULL (General
-- # Rule 8.a).
/* types */
VALUES TRANSLATE(CAST('a' AS CHAR(3)) USING uppercase);
VALUES TRANSLATE(CAST('a' AS CLOB) USING uppercase);
VALUES TRANSLATE(CAST(NULL AS VARCHAR(3)) USING uppercase);
VALUES TRANSLATE(1 USING uppercase);
-- COL1: A   (CHARACTER VARYING(10485760))
-- COL1: A (CHARACTER LARGE OBJECT)
-- COL1: NULL (CHARACTER VARYING(10485760))
-- error 42883: function does not exist: TRANSLATE(INTEGER USING INFORMATION_SCHEMA.UPPERCASE)

-- # A function gets the value as its parameter type, and isn't called for
-- # NULL. It can't be used in a CHECK constraint, because it isn't
-- # deterministic.
/* external_function CREATE FUNCTION show_args(x VARCHAR(2)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM FUNCTION show_args;
VALUES TRANSLATE('ab' USING public.t1);
VALUES TRANSLATE('abc' USING public.t1);
VALUES TRANSLATE(CAST(NULL AS VARCHAR(3)) USING public.t1);
CREATE TABLE t (x VARCHAR(10) CHECK (TRANSLATE(x USING public.t1) <> ''));
-- msg: CREATE TRANSLATION 1
-- COL1: [ab]
-- error 22001: string data right truncation for CHARACTER VARYING(2)
-- COL1: NULL
-- error 42601: syntax error: TRANSLATE with FUNCTION VSQL.SHOW_ARGS(CHARACTER VARYING(2)) cannot be used in a CHECK constraint

-- # A function that the connection didn't register doesn't exist.
CREATE TRANSLATION t1 FOR utf8 TO utf8 FROM uppercase;
VALUES TRANSLATE('ab' USING public.t1);
-- msg: CREATE TRANSLATION 1
-- COL1: AB

-- # CONVERT with USING is a transcoding. Every <transcoding name> is in the
-- # INFORMATION_SCHEMA (5.4, Syntax Rule 11), and UTF8 is the only one.
/* types */
VALUES CONVERT('héllo' USING utf8);
VALUES CONVERT(CAST('a' AS CLOB) USING information_schema.utf8);
VALUES CONVERT(CAST(NULL AS VARCHAR(3)) USING utf8);
VALUES CONVERT('a' USING latin1);
VALUES CONVERT('a' USING public.utf8);
VALUES CONVERT(1 USING utf8);
-- COL1: héllo (CHARACTER VARYING(10485760))
-- COL1: a (CHARACTER LARGE OBJECT)
-- COL1: NULL (CHARACTER VARYING(10485760))
-- error 42704: no such transcoding: INFORMATION_SCHEMA.LATIN1
-- error 42601: syntax error: transcoding PUBLIC.UTF8 must be in INFORMATION_SCHEMA
-- error 42883: function does not exist: CONVERT(INTEGER USING UTF8)

-- # TRANSLATE with three arguments is still a vsql extension (V404-18).
VALUES TRANSLATE('abc', 'ab', 'xy');
-- COL1: xyc

/* flags */
VALUES TRANSLATE('a' USING uppercase);
VALUES CONVERT('a' USING utf8);
-- #flags F641, F661, F695
-- COL1: A
-- #flags F641, F661, F695
-- COL1: a
