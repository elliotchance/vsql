-- # A temporary character set is in a schema, and the schema cannot have a different
-- # character set with the same name. A name without a schema does not find it.
/* extensions V020-08 V126-01 */
CREATE CHARACTER SET p GET utf8;
CREATE TEMPORARY CHARACTER SET p GET utf8;
CREATE TEMPORARY CHARACTER SET latin GET sql_text;
CREATE CHARACTER SET latin GET utf8;
CREATE TEMPORARY CHARACTER SET latin GET utf8;
VALUES _public.latin'a' || _public.p'b';
VALUES _latin'a';
VALUES CAST('a' AS VARCHAR(5) CHARACTER SET public.latin);
VALUES CAST('a' AS VARCHAR(5) CHARACTER SET public.nope);
CREATE TEMPORARY CHARACTER SET x GET public.latin;
CREATE TEMPORARY CHARACTER SET y GET public.p;
CREATE CHARACTER SET z GET public.x;
COMMENT ON CHARACTER SET latin IS 'c';
SELECT object_name, character_value FROM vsql.object_properties;
SELECT character_set_schema, character_set_name FROM information_schema.character_sets WHERE character_set_schema = 'PUBLIC';
SET NAMES 'public.latin';
VALUES 'a';
CREATE TABLE t AS (SELECT 'a' AS x FROM information_schema.schemata) WITH NO DATA;
SET NAMES 'latin';
SET NAMES 'utf8';
CREATE SCHEMA s;
CREATE TEMPORARY CHARACTER SET s.latin GET utf8;
VALUES _s.latin'a';
CREATE TEMPORARY CHARACTER SET nope.latin GET utf8;
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
DROP CHARACTER SET latin;
DROP CHARACTER SET latin;
VALUES _public.latin'a';
-- msg: CREATE CHARACTER SET 1
-- error 42710: duplicate character set: ":memory:".PUBLIC.P
-- msg: CREATE CHARACTER SET 1
-- error 42710: duplicate character set: ":memory:".PUBLIC.LATIN
-- error 42710: duplicate character set: ":memory:".PUBLIC.LATIN
-- COL1: ab
-- error 2C000: invalid character set name: LATIN
-- COL1: a
-- error 2C000: invalid character set name: PUBLIC.NOPE
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE CHARACTER SET 1
-- error 2C000: invalid character set name: PUBLIC.X
-- msg: COMMENT
-- OBJECT_NAME: "PUBLIC"."LATIN" CHARACTER_VALUE: c
-- CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: P
-- CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: LATIN
-- CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: X
-- CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: Y
-- msg: SET NAMES
-- COL1: a
-- msg: CREATE TABLE 1
-- error 2C000: invalid character set name: latin
-- msg: SET NAMES
-- msg: CREATE SCHEMA 1
-- msg: CREATE CHARACTER SET 1
-- COL1: a
-- error 3F000: invalid schema name: NOPE
-- error 2BP01: dependent objects still exist on S
-- msg: DROP SCHEMA 1
-- msg: DROP CHARACTER SET 1
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN

-- # The definition of a permanent object cannot use a temporary character set.
/* extensions V103-04 V126-01 */
CREATE TEMPORARY CHARACTER SET latin GET utf8;
CREATE TABLE t (x VARCHAR(5) CHARACTER SET public.latin);
CREATE TABLE t (x VARCHAR(5) CHECK (x <> _public.latin'a'));
CREATE VIEW v (x) AS VALUES _public.latin'a';
CREATE FUNCTION f(a VARCHAR(5)) RETURNS VARCHAR(5) CONTAINS SQL RETURN _public.latin'a';
CREATE DOMAIN d AS VARCHAR(5) CHARACTER SET public.latin;
CREATE SCHEMA s DEFAULT CHARACTER SET public.latin;
CREATE TRANSLATION tr FOR public.latin TO utf8 FROM uppercase;
CREATE TABLE t (x VARCHAR(5));
ALTER TABLE t ADD COLUMN y VARCHAR(5) CHARACTER SET public.latin;
CREATE TEMPORARY TABLE tt (x VARCHAR(5) CHARACTER SET public.latin);
CREATE TABLE u AS (SELECT x FROM tt) WITH NO DATA;
CREATE TABLE u (LIKE tt);
CREATE TEMPORARY TABLE u (LIKE tt);
-- msg: CREATE CHARACTER SET 1
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- msg: CREATE TABLE 1
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- msg: CREATE TABLE 1
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- msg: CREATE TABLE 1

-- # Temporary objects can use it, and then you cannot drop it.
/* extensions V013-01 V103-04 V104-01 V119-01 V122-02 V123-01 V124-01 V126-01 */
CREATE CHARACTER SET p GET utf8;
CREATE TEMPORARY CHARACTER SET latin GET utf8;
CREATE TEMPORARY TABLE t (x VARCHAR(5) CHARACTER SET public.latin, y VARCHAR(5) CHARACTER SET public.p);
ALTER TABLE t ADD COLUMN z VARCHAR(5) CHARACTER SET public.latin;
INSERT INTO t VALUES ('a', 'b', 'c');
SELECT * FROM t WHERE x = 'a';
SHOW CREATE TABLE t;
SELECT column_name, character_set_schema, character_set_name FROM information_schema.columns WHERE table_schema = 'PUBLIC';
START TRANSACTION;
CREATE TEMPORARY CHARACTER SET other GET utf8;
ROLLBACK;
VALUES _public.other'a';
DROP CHARACTER SET latin;
DROP TABLE t;
CREATE TEMPORARY VIEW v (x) AS VALUES _public.latin'a';
SELECT * FROM v;
DROP CHARACTER SET latin;
DROP VIEW v;
CREATE TEMPORARY DOMAIN d AS VARCHAR(5) CHARACTER SET public.latin;
VALUES CAST('a' AS d);
DROP CHARACTER SET latin;
DROP DOMAIN d;
CREATE TEMPORARY FUNCTION f(a VARCHAR(5) CHARACTER SET public.latin) RETURNS VARCHAR(5) CONTAINS SQL RETURN a;
VALUES f('a');
DROP CHARACTER SET latin;
DROP FUNCTION f RESTRICT;
DROP CHARACTER SET latin;
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TABLE 1
-- msg: ALTER TABLE 1
-- msg: INSERT 1
-- X: a Y: b Z: c
-- DEFINITION: CREATE TEMPORARY TABLE "PUBLIC"."T" (
--   "X" CHARACTER VARYING(5) CHARACTER SET "PUBLIC".LATIN,
--   "Y" CHARACTER VARYING(5) CHARACTER SET "PUBLIC".P,
--   "Z" CHARACTER VARYING(5) CHARACTER SET "PUBLIC".LATIN
-- );
-- COLUMN_NAME: X CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: LATIN
-- COLUMN_NAME: Y CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: P
-- COLUMN_NAME: Z CHARACTER_SET_SCHEMA: PUBLIC CHARACTER_SET_NAME: LATIN
-- msg: START TRANSACTION
-- msg: CREATE CHARACTER SET 1
-- msg: ROLLBACK
-- error 2C000: invalid character set name: PUBLIC.OTHER
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: CREATE VIEW 1
-- X: a
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: view PUBLIC.V
-- msg: DROP VIEW 1
-- msg: CREATE DOMAIN 1
-- COL1: a
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: domain ":memory:".PUBLIC.D
-- msg: DROP DOMAIN 1
-- msg: CREATE FUNCTION 1
-- COL1: a
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: function ":memory:".PUBLIC.F
-- msg: DROP FUNCTION 1
-- msg: DROP CHARACTER SET 1

-- # A different connection cannot create a permanent character set with the name.
/* extensions V126-01 */
/* connection 1 */
CREATE TEMPORARY CHARACTER SET latin GET utf8;
/* connection 2 */
CREATE CHARACTER SET latin GET utf8;
CREATE TEMPORARY CHARACTER SET latin GET utf8;
VALUES _public.latin'a';
-- 1: msg: CREATE CHARACTER SET 1
-- 2: error 42710: duplicate character set: "test".PUBLIC.LATIN is a temporary object of another connection
-- 2: msg: CREATE CHARACTER SET 1
-- 2: COL1: a

-- # A different connection can use the name after a ROLLBACK or a ROLLBACK TO
-- # SAVEPOINT removes the temporary character set.
/* extensions V126-01 */
/* connection 1 */
START TRANSACTION;
CREATE TEMPORARY CHARACTER SET a GET utf8;
ROLLBACK;
/* connection 2 */
CREATE CHARACTER SET a GET utf8;
/* connection 1 */
START TRANSACTION;
SAVEPOINT p;
CREATE TEMPORARY CHARACTER SET b GET utf8;
ROLLBACK TO SAVEPOINT p;
COMMIT;
/* connection 2 */
CREATE CHARACTER SET b GET utf8;
-- 1: msg: START TRANSACTION
-- 1: msg: CREATE CHARACTER SET 1
-- 1: msg: ROLLBACK
-- 2: msg: CREATE CHARACTER SET 1
-- 1: msg: START TRANSACTION
-- 1: msg: SAVEPOINT
-- 1: msg: CREATE CHARACTER SET 1
-- 1: msg: ROLLBACK
-- 1: msg: COMMIT
-- 2: msg: CREATE CHARACTER SET 1

-- # A different connection cannot use the name after a ROLLBACK or a ROLLBACK TO
-- # SAVEPOINT restores the temporary character set.
/* extensions V126-01 */
/* connection 1 */
CREATE TEMPORARY CHARACTER SET a GET utf8;
START TRANSACTION;
DROP CHARACTER SET a;
ROLLBACK;
/* connection 2 */
CREATE CHARACTER SET a GET utf8;
/* connection 1 */
START TRANSACTION;
SAVEPOINT p;
DROP CHARACTER SET a;
ROLLBACK TO SAVEPOINT p;
COMMIT;
/* connection 2 */
CREATE CHARACTER SET a GET utf8;
-- 1: msg: CREATE CHARACTER SET 1
-- 1: msg: START TRANSACTION
-- 1: msg: DROP CHARACTER SET 1
-- 1: msg: ROLLBACK
-- 2: error 42710: duplicate character set: "test".PUBLIC.A is a temporary object of another connection
-- 1: msg: START TRANSACTION
-- 1: msg: SAVEPOINT
-- 1: msg: DROP CHARACTER SET 1
-- 1: msg: ROLLBACK
-- 1: msg: COMMIT
-- 2: error 42710: duplicate character set: "test".PUBLIC.A is a temporary object of another connection

-- # The flagger.
/* extensions V126-01 */
/* flags */
CREATE TEMPORARY CHARACTER SET latin GET utf8;
-- #flags F451, F461, V126-01
-- msg: CREATE CHARACTER SET 1
