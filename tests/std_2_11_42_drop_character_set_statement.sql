-- # The character set must exist, and not be in the INFORMATION_SCHEMA (Syntax
-- # Rules, 1 to 3). The name is in the default schema when it has no schema.
CREATE CHARACTER SET latin GET utf8;
DROP CHARACTER SET latin;
DROP CHARACTER SET latin;
DROP CHARACTER SET public.latin;
DROP CHARACTER SET nosuch.latin;
DROP CHARACTER SET utf8;
DROP CHARACTER SET information_schema.utf8;
-- msg: CREATE CHARACTER SET 1
-- msg: DROP CHARACTER SET 1
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 3F000: invalid schema name: NOSUCH
-- error 2C000: invalid character set name: PUBLIC.UTF8
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only

-- # A character set that a column uses can't be dropped (Syntax Rule 4.a).
CREATE CHARACTER SET latin GET utf8;
CREATE TABLE t (a INT, b VARCHAR(3) CHARACTER SET public.latin);
DROP CHARACTER SET latin;
DROP TABLE t RESTRICT;
DROP CHARACTER SET latin;
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: DROP CHARACTER SET 1

-- # The same for a CHECK constraint (Syntax Rule 4.f), and the query of a view
-- # (Syntax Rule 4.e), also with an introducer.
CREATE CHARACTER SET latin GET utf8;
CREATE TABLE t (a VARCHAR(3) CHECK (CAST(a AS VARCHAR(3) CHARACTER SET public.latin) <> 'x'));
DROP CHARACTER SET latin;
DROP TABLE t RESTRICT;
CREATE VIEW v AS SELECT _public.latin'a' AS x FROM (VALUES 1) AS t (y);
DROP CHARACTER SET latin;
DROP VIEW v RESTRICT;
CREATE VIEW v AS SELECT CAST('a' AS VARCHAR(1) CHARACTER SET public.latin) AS x FROM (VALUES 1) AS t (y);
DROP CHARACTER SET latin;
DROP VIEW v RESTRICT;
DROP CHARACTER SET latin;
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: view PUBLIC.V
-- msg: DROP VIEW 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: view PUBLIC.V
-- msg: DROP VIEW 1
-- msg: DROP CHARACTER SET 1

-- # Another character set with the same name, or a column or string that
-- # starts with an underscore, isn't a use of it.
CREATE SCHEMA s;
CREATE CHARACTER SET latin GET utf8;
CREATE CHARACTER SET s.latin GET utf8;
CREATE TABLE t (_public INT, b VARCHAR(3) CHARACTER SET s.latin, c VARCHAR(20) DEFAULT 'public.latin');
CREATE VIEW v AS SELECT t._public, _s.latin'a' AS x FROM t;
DROP CHARACTER SET latin;
-- msg: CREATE SCHEMA 1
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: DROP CHARACTER SET 1

-- # The character set of SET NAMES can't be dropped (General Rule 1).
CREATE CHARACTER SET latin GET utf8;
SET NAMES 'public.latin';
DROP CHARACTER SET latin;
SET NAMES 'public.nope';
DROP CHARACTER SET latin;
SET NAMES 'utf8';
DROP CHARACTER SET ":memory:".public.latin;
-- msg: CREATE CHARACTER SET 1
-- msg: SET NAMES
-- error 2C000: invalid character set name: ":memory:".PUBLIC.LATIN is the character set of SET NAMES
-- error 2C000: invalid character set name: public.nope
-- error 2C000: invalid character set name: ":memory:".PUBLIC.LATIN is the character set of SET NAMES
-- msg: SET NAMES
-- msg: DROP CHARACTER SET 1

-- # A ROLLBACK puts it back.
CREATE CHARACTER SET latin GET utf8;
START TRANSACTION;
DROP CHARACTER SET latin;
ROLLBACK;
CREATE TABLE t (a VARCHAR(3) CHARACTER SET public.latin);
-- msg: CREATE CHARACTER SET 1
-- msg: START TRANSACTION
-- msg: DROP CHARACTER SET 1
-- msg: ROLLBACK
-- msg: CREATE TABLE 1

EXPLAIN DROP CHARACTER SET latin;
-- error 42601: syntax error: Cannot EXPLAIN DROP CHARACTER SET

/* flags */
CREATE CHARACTER SET latin GET utf8;
DROP CHARACTER SET latin;
-- #flags F451, F461
-- msg: CREATE CHARACTER SET 1
-- #flags F451
-- msg: DROP CHARACTER SET 1

-- # DROP SCHEMA RESTRICT can't drop a schema with a character set (11.2,
-- # Syntax Rule 4.g). CASCADE drops it like DROP CHARACTER SET (11.2, General
-- # Rule 7), which fails when another schema uses it.
CREATE SCHEMA s;
CREATE CHARACTER SET s.latin GET utf8;
DROP SCHEMA s RESTRICT;
CREATE TABLE public.t (a VARCHAR(3) CHARACTER SET s.latin);
DROP SCHEMA s CASCADE;
DROP TABLE public.t RESTRICT;
CREATE TABLE s.t (a VARCHAR(3) CHARACTER SET s.latin);
DROP SCHEMA s CASCADE;
SELECT COUNT(*) FROM information_schema.character_sets WHERE character_set_schema = 'S';
-- msg: CREATE SCHEMA 1
-- msg: CREATE CHARACTER SET 1
-- error 2BP01: dependent objects still exist on S
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on character set ":memory:".S.LATIN: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: CREATE TABLE 1
-- msg: DROP SCHEMA 1
-- COL1: 0

-- # A function that has the character set in a parameter, in its RETURNS or in its
-- # body prevents the DROP.
CREATE CHARACTER SET names AS GET utf8;
CREATE FUNCTION f(x VARCHAR(10) CHARACTER SET public.names) RETURNS INTEGER CONTAINS SQL RETURN 1;
DROP CHARACTER SET names;
DROP FUNCTION f RESTRICT;
CREATE FUNCTION g(x INTEGER) RETURNS VARCHAR(10) CHARACTER SET public.names CONTAINS SQL RETURN 'a';
DROP CHARACTER SET names;
DROP FUNCTION g RESTRICT;
CREATE FUNCTION h(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN CHARACTER_LENGTH(CAST(x AS VARCHAR(10) CHARACTER SET public.names));
DROP CHARACTER SET names;
DROP FUNCTION h RESTRICT;
DROP CHARACTER SET names;
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE FUNCTION 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.NAMES: function ":memory:".PUBLIC.F
-- msg: DROP FUNCTION 1
-- msg: CREATE FUNCTION 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.NAMES: function ":memory:".PUBLIC.G
-- msg: DROP FUNCTION 1
-- msg: CREATE FUNCTION 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.NAMES: function ":memory:".PUBLIC.H
-- msg: DROP FUNCTION 1
-- msg: DROP CHARACTER SET 1
