-- # The parts of PostgreSQL's system catalog that clients read to list the
-- # schemas and tables are registered for PostgreSQL clients. Each object has
-- # an oid from its position: the schemas (by name), then the tables. The
-- # built-in types are in pg_catalog.
/* postgresql */
SELECT * FROM pg_namespace;
-- OID: 11 NSPNAME: pg_catalog NSPOWNER: 10 NSPACL: NULL
-- OID: 16384 NSPNAME: INFORMATION_SCHEMA NSPOWNER: 10 NSPACL: NULL
-- OID: 16385 NSPNAME: PUBLIC NSPOWNER: 10 NSPACL: NULL
-- OID: 16386 NSPNAME: VSQL NSPOWNER: 10 NSPACL: NULL

/* postgresql */
CREATE SCHEMA s1;
CREATE TABLE s1.t1 (x INT);
CREATE TABLE t2 (x INT);
SELECT oid, nspname FROM pg_namespace;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- OID: 11 NSPNAME: pg_catalog
-- OID: 16384 NSPNAME: INFORMATION_SCHEMA
-- OID: 16385 NSPNAME: PUBLIC
-- OID: 16386 NSPNAME: S1
-- OID: 16387 NSPNAME: VSQL

-- # A table is 'r' and a view of the INFORMATION_SCHEMA is 'v'. The number of
-- # rows isn't known.
/* postgresql */
CREATE SCHEMA s1;
CREATE TABLE s1.t1 (x INT);
CREATE TABLE t2 (x INT);
SELECT n.nspname, c.relname, c.relkind, c.relowner, c.reltuples
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname <> 'INFORMATION_SCHEMA' OR c.relname = 'TABLES';
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- NSPNAME: INFORMATION_SCHEMA RELNAME: TABLES RELKIND: v RELOWNER: 10 RELTUPLES: -1
-- NSPNAME: PUBLIC RELNAME: T2 RELKIND: r RELOWNER: 10 RELTUPLES: -1
-- NSPNAME: S1 RELNAME: T1 RELKIND: r RELOWNER: 10 RELTUPLES: -1

-- # Every table has its own oid, after the schemas.
/* postgresql */
CREATE TABLE t1 (x INT);
CREATE TABLE t2 (x INT);
SELECT COUNT(*) = COUNT(DISTINCT oid), MIN(oid) > 16385 FROM pg_class;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- COL1: TRUE COL2: TRUE

-- # pg_statio_user_tables has the tables, but not the views.
/* postgresql */
CREATE SCHEMA s1;
CREATE TABLE s1.t1 (x INT);
SELECT s.schemaname, s.relname, s.relid = c.oid
FROM pg_statio_user_tables s JOIN pg_class c ON c.relname = s.relname;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- SCHEMANAME: S1 RELNAME: T1 COL3: TRUE

-- # pg_type has the built-in types (in pg_catalog), and format_type() is the
-- # SQL name of each. There are no user-defined types, enums or functions.
/* postgresql */
SELECT oid, typname, typnamespace, typlen, typbyval, typcategory, format_type(oid, -1) FROM pg_type;
-- OID: 16 TYPNAME: bool TYPNAMESPACE: 11 TYPLEN: 1 TYPBYVAL: TRUE TYPCATEGORY: B COL7: boolean
-- OID: 20 TYPNAME: int8 TYPNAMESPACE: 11 TYPLEN: 8 TYPBYVAL: TRUE TYPCATEGORY: N COL7: bigint
-- OID: 21 TYPNAME: int2 TYPNAMESPACE: 11 TYPLEN: 2 TYPBYVAL: TRUE TYPCATEGORY: N COL7: smallint
-- OID: 23 TYPNAME: int4 TYPNAMESPACE: 11 TYPLEN: 4 TYPBYVAL: TRUE TYPCATEGORY: N COL7: integer
-- OID: 25 TYPNAME: text TYPNAMESPACE: 11 TYPLEN: -1 TYPBYVAL: FALSE TYPCATEGORY: S COL7: text
-- OID: 700 TYPNAME: float4 TYPNAMESPACE: 11 TYPLEN: 4 TYPBYVAL: TRUE TYPCATEGORY: N COL7: real
-- OID: 701 TYPNAME: float8 TYPNAMESPACE: 11 TYPLEN: 8 TYPBYVAL: TRUE TYPCATEGORY: N COL7: double precision
-- OID: 1042 TYPNAME: bpchar TYPNAMESPACE: 11 TYPLEN: -1 TYPBYVAL: FALSE TYPCATEGORY: S COL7: character
-- OID: 1043 TYPNAME: varchar TYPNAMESPACE: 11 TYPLEN: -1 TYPBYVAL: FALSE TYPCATEGORY: S COL7: character varying
-- OID: 1082 TYPNAME: date TYPNAMESPACE: 11 TYPLEN: 4 TYPBYVAL: TRUE TYPCATEGORY: D COL7: date
-- OID: 1083 TYPNAME: time TYPNAMESPACE: 11 TYPLEN: 8 TYPBYVAL: TRUE TYPCATEGORY: D COL7: time without time zone
-- OID: 1114 TYPNAME: timestamp TYPNAMESPACE: 11 TYPLEN: 8 TYPBYVAL: TRUE TYPCATEGORY: D COL7: timestamp without time zone
-- OID: 1184 TYPNAME: timestamptz TYPNAMESPACE: 11 TYPLEN: 8 TYPBYVAL: TRUE TYPCATEGORY: D COL7: timestamp with time zone
-- OID: 1266 TYPNAME: timetz TYPNAMESPACE: 11 TYPLEN: 12 TYPBYVAL: FALSE TYPCATEGORY: D COL7: time with time zone
-- OID: 1700 TYPNAME: numeric TYPNAMESPACE: 11 TYPLEN: -1 TYPBYVAL: FALSE TYPCATEGORY: N COL7: numeric

/* postgresql */
SELECT * FROM pg_enum;
SELECT * FROM pg_proc;

-- # Every object is owned by the only user, and there are no functions to have
-- # arguments.
/* postgresql */
/* types */
VALUES (pg_get_userbyid(10), pg_get_function_identity_arguments(0));
-- COL1: vsql (CHARACTER VARYING(10485760)) COL2:  (CHARACTER VARYING(10485760))

-- # There are no comments, and the sizes aren't known.
/* postgresql */
/* types */
VALUES (obj_description(1, 'pg_class'), pg_total_relation_size(1), pg_table_size(1), pg_indexes_size(1));
-- COL1: NULL (CHARACTER VARYING(10485760)) COL2: NULL (BIGINT) COL3: NULL (BIGINT) COL4: NULL (BIGINT)

-- # A query can use all of the tables and functions.
/* postgresql */
VALUES (pg_get_function_identity_arguments(0), version(), current_setting('server_version_num'), pg_get_userbyid(10), obj_description(1, 'pg_class'), pg_total_relation_size(1), pg_table_size(1), pg_indexes_size(1));
-- COL1:  COL2: PostgreSQL 9.3.10 on x86_64-unknown-linux-gnu, compiled by gcc (Ubuntu 4.8.2-19ubuntu1) 4.8.2, 64-bit COL3: 90310 COL4: vsql COL5: NULL COL6: NULL COL7: NULL COL8: NULL

/* postgresql */
SELECT COUNT(*) FROM pg_database, pg_namespace, pg_class, pg_statio_user_tables, pg_type, pg_enum, pg_proc;
-- COL1: 0

/* postgresql */
SELECT COUNT(*) FROM pg_attribute, pg_attrdef, pg_roles, pg_tablespace, pg_settings, pg_description, pg_shdescription, pg_depend, pg_conversion, pg_collation, pg_am, pg_language;
-- COL1: 0

/* postgresql */
SELECT COUNT(*) FROM pg_inherits, pg_constraint, pg_index, pg_trigger, pg_rewrite, pg_aggregate, pg_default_acl, pg_extension, pg_available_extensions, pg_event_trigger, pg_foreign_data_wrapper, pg_foreign_server;
-- COL1: 0

/* postgresql */
VALUES (current_database() IS NOT NULL, pg_database_size(1), format_type(23, -1), pg_get_expr('x', 1), pg_get_expr('x', 1, TRUE), pg_tablespace_location(1663), pg_encoding_to_char(6), pg_relation_size(1), pg_stat_get_numscans(1), pg_get_indexdef(1, 0, TRUE), pg_get_constraintdef(1), pg_get_constraintdef(1, TRUE), pg_get_ruledef(1), shobj_description(1, 'pg_database'));
-- COL1: TRUE COL2: NULL COL3: integer COL4: x COL5: x COL6:  COL7: UTF8 COL8: NULL COL9: NULL COL10:  COL11:  COL12:  COL13:  COL14: NULL

-- # pg_class describes each table, and pg_attribute each of its columns (from
-- # 1), with the PostgreSQL type and the type modifier: the length of a
-- # character string, or the precision and scale of a number (each plus 4), or
-- # the precision of a TIME or TIMESTAMP.
/* postgresql */
CREATE TABLE t1 (a INT PRIMARY KEY, b VARCHAR(20) DEFAULT 'x' NOT NULL, c CHAR(3), d DECIMAL(10, 2), e NUMERIC, f BOOLEAN, g BIGINT, h SMALLINT, i REAL, j DOUBLE PRECISION, k DATE, l TIME, m TIME WITH TIME ZONE, n TIMESTAMP, o TIMESTAMP WITH TIME ZONE, p VARBINARY(4), q VARCHAR);
SELECT c.relname, c.relkind, c.relnatts, c.relhasindex, c.relhaspkey, c.relpersistence FROM pg_class c WHERE c.relname = 'T1';
SELECT a.attnum, a.attname, a.atttypid, a.attlen, a.atttypmod, a.attnotnull, a.atthasdef, format_type(a.atttypid, a.atttypmod), pg_get_expr(ad.adbin, ad.adrelid) FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid LEFT JOIN pg_attrdef ad ON ad.adrelid = a.attrelid AND ad.adnum = a.attnum WHERE c.relname = 'T1' ORDER BY a.attnum;
-- msg: CREATE TABLE 1
-- RELNAME: T1 RELKIND: r RELNATTS: 17 RELHASINDEX: TRUE RELHASPKEY: TRUE RELPERSISTENCE: p
-- ATTNUM: 1 ATTNAME: A ATTTYPID: 23 ATTLEN: 4 ATTTYPMOD: -1 ATTNOTNULL: TRUE ATTHASDEF: FALSE COL8: integer COL9: NULL
-- ATTNUM: 2 ATTNAME: B ATTTYPID: 1043 ATTLEN: -1 ATTTYPMOD: 24 ATTNOTNULL: TRUE ATTHASDEF: TRUE COL8: character varying(20) COL9: 'x'
-- ATTNUM: 3 ATTNAME: C ATTTYPID: 1042 ATTLEN: -1 ATTTYPMOD: 7 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: character(3) COL9: NULL
-- ATTNUM: 4 ATTNAME: D ATTTYPID: 1700 ATTLEN: -1 ATTTYPMOD: 655366 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: numeric(10,2) COL9: NULL
-- ATTNUM: 5 ATTNAME: E ATTTYPID: 1700 ATTLEN: -1 ATTTYPMOD: -1 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: numeric COL9: NULL
-- ATTNUM: 6 ATTNAME: F ATTTYPID: 16 ATTLEN: 1 ATTTYPMOD: -1 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: boolean COL9: NULL
-- ATTNUM: 7 ATTNAME: G ATTTYPID: 20 ATTLEN: 8 ATTTYPMOD: -1 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: bigint COL9: NULL
-- ATTNUM: 8 ATTNAME: H ATTTYPID: 21 ATTLEN: 2 ATTTYPMOD: -1 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: smallint COL9: NULL
-- ATTNUM: 9 ATTNAME: I ATTTYPID: 700 ATTLEN: 4 ATTTYPMOD: -1 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: real COL9: NULL
-- ATTNUM: 10 ATTNAME: J ATTTYPID: 701 ATTLEN: 8 ATTTYPMOD: -1 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: double precision COL9: NULL
-- ATTNUM: 11 ATTNAME: K ATTTYPID: 1082 ATTLEN: 4 ATTTYPMOD: -1 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: date COL9: NULL
-- ATTNUM: 12 ATTNAME: L ATTTYPID: 1083 ATTLEN: 8 ATTTYPMOD: 0 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: time(0) without time zone COL9: NULL
-- ATTNUM: 13 ATTNAME: M ATTTYPID: 1266 ATTLEN: 12 ATTTYPMOD: 0 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: time(0) with time zone COL9: NULL
-- ATTNUM: 14 ATTNAME: N ATTTYPID: 1114 ATTLEN: 8 ATTTYPMOD: 6 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: timestamp(6) without time zone COL9: NULL
-- ATTNUM: 15 ATTNAME: O ATTTYPID: 1184 ATTLEN: 8 ATTTYPMOD: 6 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: timestamp(6) with time zone COL9: NULL
-- ATTNUM: 16 ATTNAME: P ATTTYPID: 25 ATTLEN: -1 ATTTYPMOD: -1 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: text COL9: NULL
-- ATTNUM: 17 ATTNAME: Q ATTTYPID: 1043 ATTLEN: -1 ATTTYPMOD: 10485764 ATTNOTNULL: FALSE ATTHASDEF: FALSE COL8: character varying(10485760) COL9: NULL

-- # format_type() of NULL is NULL, and an unknown type is "???".
/* postgresql */
VALUES (format_type(CAST(NULL AS INTEGER), -1), format_type(23, CAST(NULL AS INTEGER)), format_type(0, -1));
-- COL1: NULL COL2: integer COL3: ???

-- # The only user, tablespace and encoding, the collations, the index access
-- # method and the languages.
/* postgresql */
SELECT oid, rolname, rolsuper, rolcanlogin FROM pg_roles;
SELECT oid, spcname, spcowner FROM pg_tablespace;
SELECT contoencoding, pg_encoding_to_char(contoencoding) FROM pg_conversion;
SELECT oid, collname FROM pg_collation;
SELECT oid, amname FROM pg_am;
SELECT oid, lanname, lanpltrusted FROM pg_language;
-- OID: 10 ROLNAME: vsql ROLSUPER: TRUE ROLCANLOGIN: TRUE
-- OID: 1663 SPCNAME: pg_default SPCOWNER: 10
-- CONTOENCODING: 6 COL2: UTF8
-- OID: 100 COLLNAME: default
-- OID: 12100 COLLNAME: UCS_BASIC
-- OID: 12101 COLLNAME: UCS_BASIC_CI
-- OID: 12102 COLLNAME: UCS_BASIC_NO_PAD
-- OID: 403 AMNAME: btree
-- OID: 12 LANNAME: internal LANPLTRUSTED: FALSE
-- OID: 13 LANNAME: c LANPLTRUSTED: FALSE
-- OID: 14 LANNAME: sql LANPLTRUSTED: TRUE

-- # pg_settings has the run-time parameters that are reported when a client
-- # connects, and the search_path.
/* postgresql */
SELECT name, setting, reset_val FROM pg_settings;
-- NAME: server_version SETTING: 9.3.10 RESET_VAL: 9.3.10
-- NAME: server_encoding SETTING: UTF8 RESET_VAL: UTF8
-- NAME: client_encoding SETTING: UTF8 RESET_VAL: UTF8
-- NAME: DateStyle SETTING: ISO, MDY RESET_VAL: ISO, MDY
-- NAME: TimeZone SETTING: UTC RESET_VAL: UTC
-- NAME: integer_datetimes SETTING: on RESET_VAL: on
-- NAME: standard_conforming_strings SETTING: on RESET_VAL: on
-- NAME: is_superuser SETTING: on RESET_VAL: on
-- NAME: session_authorization SETTING: vsql RESET_VAL: vsql
-- NAME: search_path SETTING: PUBLIC RESET_VAL: PUBLIC

-- # A classoid (of a comment) is the name of the table, which is what a
-- # regclass is cast to.
/* postgresql */
SELECT n.nspname, d.description FROM pg_namespace n LEFT JOIN pg_description d ON d.objoid = n.oid AND d.objsubid = 0 AND d.classoid = CAST('pg_namespace' AS VARCHAR(255)) WHERE n.nspname = 'PUBLIC';
-- NSPNAME: PUBLIC DESCRIPTION: NULL

-- # pg_collation has the default collation, and each collation (by schema and
-- # name). A column of a character string has its collation. UCS_BASIC is the
-- # default collation.
/* postgresql */
CREATE TABLE t (a VARCHAR(10), b VARCHAR(10) COLLATE ucs_basic_ci, c INT, d VARCHAR(10) COLLATE ucs_basic);
SELECT oid, collname, collnamespace, collprovider, collencoding FROM pg_collation;
SELECT a.attname, a.attcollation FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid WHERE c.relname = 'T';
-- msg: CREATE TABLE 1
-- OID: 100 COLLNAME: default COLLNAMESPACE: 11 COLLPROVIDER: d COLLENCODING: -1
-- OID: 12100 COLLNAME: UCS_BASIC COLLNAMESPACE: 16384 COLLPROVIDER: c COLLENCODING: 6
-- OID: 12101 COLLNAME: UCS_BASIC_CI COLLNAMESPACE: 16384 COLLPROVIDER: c COLLENCODING: 6
-- OID: 12102 COLLNAME: UCS_BASIC_NO_PAD COLLNAMESPACE: 16384 COLLPROVIDER: c COLLENCODING: 6
-- ATTNAME: A ATTCOLLATION: 100
-- ATTNAME: B ATTCOLLATION: 12101
-- ATTNAME: C ATTCOLLATION: 0
-- ATTNAME: D ATTCOLLATION: 100

-- # The views of the extension are in the INFORMATION_SCHEMA, but not in pg_class.
/* postgresql */
SELECT relname FROM pg_class WHERE relname LIKE 'PG%';
SELECT table_name FROM INFORMATION_SCHEMA.TABLES WHERE table_schema = 'PUBLIC' ORDER BY table_name;
-- TABLE_NAME: PG_ATTRDEF
-- TABLE_NAME: PG_ATTRIBUTE
-- TABLE_NAME: PG_CLASS
-- TABLE_NAME: PG_COLLATION
-- TABLE_NAME: PG_DATABASE
-- TABLE_NAME: PG_NAMESPACE
-- TABLE_NAME: PG_STATIO_USER_TABLES

-- # relchecks does not count a NOT NULL.
/* postgresql */
CREATE TABLE t1 (a INT PRIMARY KEY, b INT NOT NULL, c INT CHECK (c > 1), CHECK (a < b));
CREATE TABLE t2 (a INT);
SELECT relname, relnatts, relchecks, relhaspkey FROM pg_class WHERE relkind = 'r';
SELECT relname FROM pg_statio_user_tables;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- RELNAME: T1 RELNATTS: 3 RELCHECKS: 2 RELHASPKEY: TRUE
-- RELNAME: T2 RELNATTS: 1 RELCHECKS: 0 RELHASPKEY: FALSE
-- RELNAME: T1
-- RELNAME: T2

-- # The tables are in the schema that was the current schema when the extension
-- # was enabled.
/* postgresql */
CREATE SCHEMA s1;
SET SCHEMA 's1';
SELECT COUNT(*) FROM pg_type;
SELECT COUNT(*) FROM public.pg_type;
SELECT nspname FROM public.pg_namespace WHERE nspname = 'S1';
-- msg: CREATE SCHEMA 1
-- msg: SET SCHEMA 1
-- error 42P01: no such table: ":memory:".S1.PG_TYPE
-- COL1: 15
-- NSPNAME: S1

-- # A column of a distinct type has its source type.
/* postgresql */
CREATE TYPE money AS NUMERIC(10, 2);
CREATE TYPE label AS VARCHAR(20);
CREATE TABLE t1 (a money, b label, c INT);
SELECT attname, atttypid, format_type(atttypid, atttypmod) AS f FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid WHERE c.relname = 'T1';
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- ATTNAME: A ATTTYPID: 1700 F: numeric(10,2)
-- ATTNAME: B ATTTYPID: 1043 F: character varying(20)
-- ATTNAME: C ATTTYPID: 23 F: integer
