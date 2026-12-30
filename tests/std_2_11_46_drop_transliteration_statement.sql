-- # The translation must exist, and not be in the INFORMATION_SCHEMA (Syntax
-- # Rules 1 and 3). The name is in the default schema when it has no schema.
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
DROP TRANSLATION up;
DROP TRANSLATION up;
DROP TRANSLATION public.up;
DROP TRANSLATION nosuch.up;
DROP TRANSLATION information_schema.uppercase;
VALUES TRANSLATE('a' USING public.up);
-- msg: CREATE TRANSLATION 1
-- msg: DROP TRANSLATION 1
-- error 42704: no such translation: ":memory:".PUBLIC.UP
-- error 42704: no such translation: ":memory:".PUBLIC.UP
-- error 3F000: invalid schema name: NOSUCH
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only
-- error 42704: no such translation: ":memory:".PUBLIC.UP

-- # A translation that a CHECK constraint (Syntax Rule 4.c), or the query of a
-- # view (Syntax Rule 4.b), uses can't be dropped.
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE TABLE t (a VARCHAR(3) CHECK (TRANSLATE(a USING public.up) = a));
DROP TRANSLATION up;
DROP TABLE t RESTRICT;
CREATE VIEW v AS SELECT TRANSLATE(LOWER(x) USING "PUBLIC"."UP") AS y FROM (VALUES 'a') AS t (x);
DROP TRANSLATION up;
DROP VIEW v RESTRICT;
DROP TRANSLATION up;
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on translation ":memory:".PUBLIC.UP: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on translation ":memory:".PUBLIC.UP: view PUBLIC.V
-- msg: DROP VIEW 1
-- msg: DROP TRANSLATION 1

-- # Another translation with the same name, another USING, or a translation
-- # that was copied from it, isn't a use of it.
CREATE SCHEMA s;
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE TRANSLATION s.up FOR utf8 TO utf8 FROM uppercase;
CREATE TRANSLATION up2 FOR utf8 TO utf8 FROM public.up;
CREATE VIEW v AS SELECT TRANSLATE(SUBSTRING(x FROM 1 USING CHARACTERS) USING s.up) AS y, CONVERT(x USING utf8) AS z FROM (VALUES 'a') AS t (x);
DROP TRANSLATION up;
VALUES TRANSLATE('a' USING public.up2);
-- msg: CREATE SCHEMA 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE VIEW 1
-- msg: DROP TRANSLATION 1
-- COL1: A

-- # A character set that a translation uses can't be dropped (11.42, Syntax
-- # Rule 4.h).
CREATE CHARACTER SET latin GET utf8;
CREATE TRANSLATION up FOR utf8 TO public.latin FROM uppercase;
DROP CHARACTER SET latin;
DROP TRANSLATION up;
DROP CHARACTER SET latin;
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TRANSLATION 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: translation ":memory:".PUBLIC.UP
-- msg: DROP TRANSLATION 1
-- msg: DROP CHARACTER SET 1

-- # A ROLLBACK puts it back.
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
START TRANSACTION;
DROP TRANSLATION up;
ROLLBACK;
VALUES TRANSLATE('a' USING public.up);
-- msg: CREATE TRANSLATION 1
-- msg: START TRANSACTION
-- msg: DROP TRANSLATION 1
-- msg: ROLLBACK
-- COL1: A

EXPLAIN DROP TRANSLATION up;
-- error 42601: syntax error: Cannot EXPLAIN DROP TRANSLATION

/* flags */
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
DROP TRANSLATION up;
-- #flags F695
-- msg: CREATE TRANSLATION 1
-- #flags F695
-- msg: DROP TRANSLATION 1

-- # DROP SCHEMA RESTRICT can't drop a schema with a translation (11.2, Syntax
-- # Rule 4.i). CASCADE drops it like DROP TRANSLATION (11.2, General Rule 6),
-- # before the character sets, which fails if a view in another schema uses it.
CREATE SCHEMA s;
CREATE CHARACTER SET s.latin GET utf8;
CREATE TRANSLATION s.up FOR s.latin TO s.latin FROM uppercase;
DROP SCHEMA s RESTRICT;
CREATE VIEW public.v AS SELECT TRANSLATE('a' USING s.up) AS x FROM (VALUES 1) AS t (y);
DROP SCHEMA s CASCADE;
DROP VIEW public.v RESTRICT;
DROP SCHEMA s CASCADE;
SELECT COUNT(*) FROM information_schema.translations WHERE translation_schema = 'S';
-- msg: CREATE SCHEMA 1
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TRANSLATION 1
-- error 2BP01: dependent objects still exist on S
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on translation ":memory:".S.UP: view PUBLIC.V
-- msg: DROP VIEW 1
-- msg: DROP SCHEMA 1
-- COL1: 0

-- # A function that uses the translation prevents the DROP.
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE FUNCTION f(x VARCHAR(10)) RETURNS VARCHAR(10) CONTAINS SQL RETURN TRANSLATE(x USING public.up);
DROP TRANSLATION up;
VALUES f('a');
DROP FUNCTION f RESTRICT;
DROP TRANSLATION up;
-- msg: CREATE TRANSLATION 1
-- msg: CREATE FUNCTION 1
-- error 2BP01: dependent objects still exist on translation ":memory:".PUBLIC.UP: function ":memory:".PUBLIC.F
-- COL1: A
-- msg: DROP FUNCTION 1
-- msg: DROP TRANSLATION 1
