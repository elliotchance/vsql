-- # A temporary translation is in a schema, and the schema cannot have a different
-- # translation with the same name. A USING without a schema does not find it.
/* extensions V020-10 V128-01 */
CREATE TRANSLATION p FOR utf8 TO utf8 FROM lowercase;
CREATE TEMPORARY TRANSLATION p FOR utf8 TO utf8 FROM uppercase;
CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
VALUES TRANSLATE('Ab' USING public.up) || TRANSLATE('Ab' USING public.p);
VALUES TRANSLATE('Ab' USING up);
CREATE TEMPORARY TRANSLATION copy1 FOR utf8 TO utf8 FROM public.up;
CREATE TEMPORARY TRANSLATION copy2 FOR utf8 TO utf8 FROM public.p;
VALUES TRANSLATE('Ab' USING public.copy1) || TRANSLATE('Ab' USING public.copy2);
CREATE TRANSLATION copy3 FOR utf8 TO utf8 FROM public.copy1;
COMMENT ON TRANSLATION up IS 'c';
SELECT object_name, character_value FROM vsql.object_properties;
SELECT translation_schema, translation_name, translation_source_name FROM information_schema.translations WHERE translation_schema = 'PUBLIC';
CREATE SCHEMA s;
CREATE TEMPORARY TRANSLATION s.up FOR utf8 TO utf8 FROM lowercase;
VALUES TRANSLATE('Ab' USING s.up);
CREATE TEMPORARY TRANSLATION nope.up FOR utf8 TO utf8 FROM uppercase;
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
DROP TRANSLATION up;
DROP TRANSLATION up;
VALUES TRANSLATE('Ab' USING public.up);
VALUES TRANSLATE('Ab' USING public.copy1);
-- msg: CREATE TRANSLATION 1
-- error 42710: duplicate translation: ":memory:".PUBLIC.P
-- msg: CREATE TRANSLATION 1
-- error 42710: duplicate translation: ":memory:".PUBLIC.UP
-- error 42710: duplicate translation: ":memory:".PUBLIC.UP
-- COL1: ABab
-- error 42704: no such translation: ":memory:".INFORMATION_SCHEMA.UP
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- COL1: ABab
-- error 42704: no such translation: PUBLIC.COPY1
-- msg: COMMENT
-- OBJECT_NAME: "PUBLIC"."UP" CHARACTER_VALUE: c
-- TRANSLATION_SCHEMA: PUBLIC TRANSLATION_NAME: P TRANSLATION_SOURCE_NAME: LOWERCASE
-- TRANSLATION_SCHEMA: PUBLIC TRANSLATION_NAME: COPY1 TRANSLATION_SOURCE_NAME: UPPERCASE
-- TRANSLATION_SCHEMA: PUBLIC TRANSLATION_NAME: COPY2 TRANSLATION_SOURCE_NAME: LOWERCASE
-- TRANSLATION_SCHEMA: PUBLIC TRANSLATION_NAME: UP TRANSLATION_SOURCE_NAME: UPPERCASE
-- msg: CREATE SCHEMA 1
-- msg: CREATE TRANSLATION 1
-- COL1: ab
-- error 3F000: invalid schema name: NOPE
-- error 2BP01: dependent objects still exist on S
-- msg: DROP SCHEMA 1
-- msg: DROP TRANSLATION 1
-- error 42704: no such translation: ":memory:".PUBLIC.UP
-- error 42704: no such translation: ":memory:".PUBLIC.UP
-- COL1: AB

-- # The definition of a permanent object cannot use a temporary translation.
/* extensions V128-01 */
CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE TABLE t (x VARCHAR(5) CHECK (TRANSLATE(x USING public.up) = 'A'));
CREATE TABLE t (x VARCHAR(5), y VARCHAR(5) GENERATED ALWAYS AS (TRANSLATE(x USING public.up)));
CREATE VIEW v (x) AS VALUES TRANSLATE('a' USING public.up);
CREATE DOMAIN d AS VARCHAR(5) CHECK (TRANSLATE(VALUE USING public.up) = 'A');
CREATE FUNCTION f(a VARCHAR(5)) RETURNS VARCHAR(5) CONTAINS SQL RETURN TRANSLATE(a USING public.up);
CREATE TABLE t (x VARCHAR(5));
ALTER TABLE t ADD CHECK (TRANSLATE(x USING public.up) = 'A');
-- msg: CREATE TRANSLATION 1
-- error 42704: no such translation: ":memory:".PUBLIC.UP
-- error 42704: no such translation: ":memory:".PUBLIC.UP
-- error 42704: no such translation: ":memory:".PUBLIC.UP
-- error 42704: no such translation: ":memory:".PUBLIC.UP
-- error 42704: no such translation: ":memory:".PUBLIC.UP
-- msg: CREATE TABLE 1
-- error 42704: no such translation: ":memory:".PUBLIC.UP

-- # Temporary objects can use it. DROP TRANSLATION is then an error for a table,
-- # view or domain.
/* extensions V103-04 V104-01 V119-01 V122-02 V123-01 V124-01 V128-01 */
CREATE TRANSLATION p FOR utf8 TO utf8 FROM uppercase;
CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE TEMPORARY TABLE t (x VARCHAR(5) CHECK (TRANSLATE(x USING public.up) <> 'BAD'));
CREATE TEMPORARY TABLE u (x VARCHAR(5) CHECK (TRANSLATE(x USING public.p) <> 'BAD'));
INSERT INTO t VALUES ('Bad');
INSERT INTO t VALUES ('ok');
INSERT INTO u VALUES ('Bad');
DROP TRANSLATION up;
DROP TABLE t;
CREATE TEMPORARY VIEW v (x) AS VALUES TRANSLATE('a' USING public.up);
SELECT * FROM v;
DROP TRANSLATION up;
DROP VIEW v;
CREATE TEMPORARY DOMAIN d AS VARCHAR(5) CHECK (TRANSLATE(VALUE USING public.up) = 'A');
VALUES CAST('a' AS d);
VALUES CAST('b' AS d);
DROP TRANSLATION up;
DROP DOMAIN d;
CREATE TEMPORARY FUNCTION f(a VARCHAR(5)) RETURNS VARCHAR(5) CONTAINS SQL RETURN TRANSLATE(a USING public.up);
VALUES f('a');
START TRANSACTION;
CREATE TEMPORARY TRANSLATION other FOR utf8 TO utf8 FROM uppercase;
ROLLBACK;
VALUES TRANSLATE('a' USING public.other);
DROP TRANSLATION up;
DROP FUNCTION f RESTRICT;
DROP TRANSLATION up;
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 23514: violates check constraint: CHECK (TRANSLATE(X USING PUBLIC.UP) <> 'BAD') on ":memory:".PUBLIC.T
-- msg: INSERT 1
-- error 23514: violates check constraint: CHECK (TRANSLATE(X USING PUBLIC.P) <> 'BAD') on ":memory:".PUBLIC.U
-- error 2BP01: dependent objects still exist on translation ":memory:".PUBLIC.UP: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: CREATE VIEW 1
-- X: A
-- error 2BP01: dependent objects still exist on translation ":memory:".PUBLIC.UP: view PUBLIC.V
-- msg: DROP VIEW 1
-- msg: CREATE DOMAIN 1
-- COL1: a
-- error 23514: violates check constraint: CHECK (TRANSLATE("VALUE" USING PUBLIC.UP) = 'A') on domain ":memory:".PUBLIC.D
-- error 2BP01: dependent objects still exist on translation ":memory:".PUBLIC.UP: domain ":memory:".PUBLIC.D
-- msg: DROP DOMAIN 1
-- msg: CREATE FUNCTION 1
-- COL1: A
-- msg: START TRANSACTION
-- msg: CREATE TRANSLATION 1
-- msg: ROLLBACK
-- error 42704: no such translation: ":memory:".PUBLIC.OTHER
-- error 2BP01: dependent objects still exist on translation ":memory:".PUBLIC.UP: function ":memory:".PUBLIC.F
-- msg: DROP FUNCTION 1
-- msg: DROP TRANSLATION 1

-- # A domain that uses a permanent translation also prevents DROP TRANSLATION.
CREATE TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
CREATE DOMAIN d AS VARCHAR(5) CHECK (TRANSLATE(VALUE USING public.up) = 'A');
DROP TRANSLATION up;
-- msg: CREATE TRANSLATION 1
-- msg: CREATE DOMAIN 1
-- error 2BP01: dependent objects still exist on translation ":memory:".PUBLIC.UP: domain ":memory:".PUBLIC.D

-- # The translation can use a function, and a temporary character set. A permanent
-- # translation cannot use a temporary character set.
/* external_function CREATE FUNCTION show_args(x VARCHAR(10)) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
/* extensions V126-01 V128-01 */
CREATE TEMPORARY TRANSLATION f1 FOR utf8 TO utf8 FROM FUNCTION show_args;
VALUES TRANSLATE('ab' USING public.f1);
CREATE TEMPORARY CHARACTER SET latin GET utf8;
CREATE TEMPORARY TRANSLATION tr FOR utf8 TO public.latin FROM uppercase;
VALUES TRANSLATE('a' USING public.tr);
CREATE TRANSLATION tr2 FOR utf8 TO public.latin FROM uppercase;
DROP CHARACTER SET latin;
-- msg: CREATE TRANSLATION 1
-- COL1: [ab]
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TRANSLATION 1
-- COL1: A
-- error 2C000: invalid character set name: PUBLIC.LATIN
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.LATIN: translation ":memory:".PUBLIC.TR

-- # A temporary schema can have the translation as an element.
/* extensions V101-02 V128-01 */
CREATE TEMPORARY SCHEMA a CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
VALUES TRANSLATE('a' USING a.up);
CREATE TRANSLATION a.up2 FOR utf8 TO utf8 FROM uppercase;
-- msg: CREATE SCHEMA 1
-- COL1: A
-- error 42601: syntax error: an object in a temporary schema must be TEMPORARY: ":memory:".A.UP2

-- # A different connection cannot create a permanent translation with the name.
/* extensions V128-01 */
/* connection 1 */
CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
/* connection 2 */
CREATE TRANSLATION up FOR utf8 TO utf8 FROM lowercase;
CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM lowercase;
VALUES TRANSLATE('Ab' USING public.up);
/* connection 1 */
VALUES TRANSLATE('Ab' USING public.up);
-- 1: msg: CREATE TRANSLATION 1
-- 2: error 42710: duplicate translation: "test".PUBLIC.UP is a temporary object of another connection
-- 2: msg: CREATE TRANSLATION 1
-- 2: COL1: ab
-- 1: COL1: AB

-- # A different connection can use the name after a ROLLBACK or a ROLLBACK TO
-- # SAVEPOINT removes the temporary translation.
/* extensions V128-01 */
/* connection 1 */
START TRANSACTION;
CREATE TEMPORARY TRANSLATION a FOR utf8 TO utf8 FROM uppercase;
ROLLBACK;
/* connection 2 */
CREATE TRANSLATION a FOR utf8 TO utf8 FROM uppercase;
/* connection 1 */
START TRANSACTION;
SAVEPOINT p;
CREATE TEMPORARY TRANSLATION b FOR utf8 TO utf8 FROM uppercase;
ROLLBACK TO SAVEPOINT p;
COMMIT;
/* connection 2 */
CREATE TRANSLATION b FOR utf8 TO utf8 FROM uppercase;
-- 1: msg: START TRANSACTION
-- 1: msg: CREATE TRANSLATION 1
-- 1: msg: ROLLBACK
-- 2: msg: CREATE TRANSLATION 1
-- 1: msg: START TRANSACTION
-- 1: msg: SAVEPOINT
-- 1: msg: CREATE TRANSLATION 1
-- 1: msg: ROLLBACK
-- 1: msg: COMMIT
-- 2: msg: CREATE TRANSLATION 1

-- # A different connection cannot use the name after a ROLLBACK or a ROLLBACK TO
-- # SAVEPOINT restores the temporary translation.
/* extensions V128-01 */
/* connection 1 */
CREATE TEMPORARY TRANSLATION a FOR utf8 TO utf8 FROM uppercase;
START TRANSACTION;
DROP TRANSLATION a;
ROLLBACK;
/* connection 2 */
CREATE TRANSLATION a FOR utf8 TO utf8 FROM uppercase;
/* connection 1 */
START TRANSACTION;
SAVEPOINT p;
DROP TRANSLATION a;
ROLLBACK TO SAVEPOINT p;
COMMIT;
/* connection 2 */
CREATE TRANSLATION a FOR utf8 TO utf8 FROM uppercase;
-- 1: msg: CREATE TRANSLATION 1
-- 1: msg: START TRANSACTION
-- 1: msg: DROP TRANSLATION 1
-- 1: msg: ROLLBACK
-- 2: error 42710: duplicate translation: "test".PUBLIC.A is a temporary object of another connection
-- 1: msg: START TRANSACTION
-- 1: msg: SAVEPOINT
-- 1: msg: DROP TRANSLATION 1
-- 1: msg: ROLLBACK
-- 1: msg: COMMIT
-- 2: error 42710: duplicate translation: "test".PUBLIC.A is a temporary object of another connection

-- # The flagger.
/* extensions V128-01 */
/* flags */
CREATE TEMPORARY TRANSLATION up FOR utf8 TO utf8 FROM uppercase;
-- #flags F695, V128-01
-- msg: CREATE TRANSLATION 1
