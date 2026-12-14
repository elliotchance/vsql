-- # A collation is a copy of an existing collation, with its pad characteristic
-- # (Syntax Rules, 6). The existing collation is in INFORMATION_SCHEMA when it
-- # has no schema.
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE COLLATION ci_no_pad FOR utf8 FROM ucs_basic_ci NO PAD;
CREATE COLLATION basic_pad FOR information_schema.utf8 FROM ucs_basic_no_pad PAD SPACE;
CREATE COLLATION copied FOR utf8 FROM public.ci_no_pad;
SELECT * FROM information_schema.collations;
-- msg: CREATE COLLATION 1
-- msg: CREATE COLLATION 1
-- msg: CREATE COLLATION 1
-- msg: CREATE COLLATION 1
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC PAD_ATTRIBUTE: PAD SPACE
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC_NO_PAD PAD_ATTRIBUTE: NO PAD
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC_CI PAD_ATTRIBUTE: PAD SPACE
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: PUBLIC COLLATION_NAME: BASIC_PAD PAD_ATTRIBUTE: PAD SPACE
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: PUBLIC COLLATION_NAME: CI PAD_ATTRIBUTE: PAD SPACE
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: PUBLIC COLLATION_NAME: CI_NO_PAD PAD_ATTRIBUTE: NO PAD
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: PUBLIC COLLATION_NAME: COPIED PAD_ATTRIBUTE: NO PAD

-- # Each collation is for UTF8, the only character set.
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
SELECT * FROM information_schema.collation_character_set_applicability;
-- msg: CREATE COLLATION 1
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: UTF8
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC_NO_PAD CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: UTF8
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: INFORMATION_SCHEMA COLLATION_NAME: UCS_BASIC_CI CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: UTF8
-- COLLATION_CATALOG: :memory: COLLATION_SCHEMA: PUBLIC COLLATION_NAME: CI CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: UTF8

-- # A column can use the new collation, with its schema.
CREATE COLLATION ci_no_pad FOR utf8 FROM ucs_basic_ci NO PAD;
CREATE TABLE t (x VARCHAR(10) COLLATE public.ci_no_pad);
INSERT INTO t (x) VALUES ('a'), ('A '), ('B');
SELECT x FROM t WHERE x = 'A';
SELECT x FROM t WHERE x = 'a ';
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- X: a
-- X: A

-- # A collation without a schema is in the default schema.
CREATE SCHEMA s;
SET SCHEMA 's';
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
SELECT collation_schema, collation_name FROM information_schema.collations
WHERE collation_schema <> 'INFORMATION_SCHEMA';
-- msg: CREATE SCHEMA 1
-- msg: SET SCHEMA 1
-- msg: CREATE COLLATION 1
-- COLLATION_SCHEMA: S COLLATION_NAME: CI

-- # The name must be new (Syntax Rules, 3).
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE COLLATION ci FOR utf8 FROM ucs_basic;
-- msg: CREATE COLLATION 1
-- error 42710: duplicate collation: ":memory:".PUBLIC.CI

-- # The existing collation must exist (Syntax Rules, 4).
CREATE COLLATION ci FOR utf8 FROM foo;
CREATE COLLATION ci FOR utf8 FROM public.foo;
-- error 42704: no such collation: INFORMATION_SCHEMA.FOO
-- error 42704: no such collation: PUBLIC.FOO

-- # The only character set is UTF8 (Syntax Rules, 5).
CREATE COLLATION ci FOR latin1 FROM ucs_basic;
CREATE COLLATION ci FOR foo.utf8 FROM ucs_basic;
-- error 2C000: invalid character set name: LATIN1
-- error 2C000: invalid character set name: FOO.UTF8

-- # INFORMATION_SCHEMA cannot have a new collation, and the schema must exist.
CREATE COLLATION information_schema.ci FOR utf8 FROM ucs_basic;
CREATE COLLATION foo.ci FOR utf8 FROM ucs_basic;
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only
-- error 3F000: invalid schema name: FOO

EXPLAIN CREATE COLLATION ci FOR utf8 FROM ucs_basic;
-- error 42601: syntax error: Cannot EXPLAIN CREATE COLLATION

-- # The collation is stored in the file, so a different connection has it.
/* connection 1 */
CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
CREATE TABLE t (x VARCHAR(10) COLLATE public.ci PRIMARY KEY);
INSERT INTO t (x) VALUES ('a');
/* connection 2 */
INSERT INTO t (x) VALUES ('A');
SELECT * FROM information_schema.collations WHERE collation_schema = 'PUBLIC';
SELECT x FROM t WHERE x = 'A';
-- 1: msg: CREATE COLLATION 1
-- 1: msg: CREATE TABLE 1
-- 1: msg: INSERT 1
-- 2: error 23505: violates unique constraint: PRIMARY KEY on "test".PUBLIC.T
-- 2: COLLATION_CATALOG: test COLLATION_SCHEMA: PUBLIC COLLATION_NAME: CI PAD_ATTRIBUTE: PAD SPACE
-- 2: X: a

-- # A collation can be in a CREATE SCHEMA, before a table that uses it. Its
-- # schema must be the new schema (Syntax Rules, 2).
CREATE SCHEMA s CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci CREATE TABLE t (x VARCHAR(10) COLLATE s.ci);
INSERT INTO s.t (x) VALUES ('a');
SELECT x FROM s.t WHERE x = 'A';
CREATE SCHEMA r CREATE COLLATION public.ci FOR utf8 FROM ucs_basic_ci;
-- msg: CREATE SCHEMA 1
-- msg: INSERT 1
-- X: a
-- error 42601: syntax error: PUBLIC.CI must be in schema R
