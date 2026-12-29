-- # The names of the PostgreSQL types are temporary domains of the extension pg.
/* postgresql */
SELECT domain_name, data_type, character_maximum_length AS len, datetime_precision AS prec FROM information_schema.domains;
-- DOMAIN_NAME: BOOL DATA_TYPE: BOOLEAN LEN: NULL PREC: NULL
-- DOMAIN_NAME: DATETIME DATA_TYPE: TIMESTAMP LEN: NULL PREC: 6
-- DOMAIN_NAME: FLOAT4 DATA_TYPE: REAL LEN: NULL PREC: NULL
-- DOMAIN_NAME: FLOAT8 DATA_TYPE: DOUBLE PRECISION LEN: NULL PREC: NULL
-- DOMAIN_NAME: INT2 DATA_TYPE: SMALLINT LEN: NULL PREC: NULL
-- DOMAIN_NAME: INT4 DATA_TYPE: INTEGER LEN: NULL PREC: NULL
-- DOMAIN_NAME: INT8 DATA_TYPE: BIGINT LEN: NULL PREC: NULL
-- DOMAIN_NAME: NAME DATA_TYPE: CHARACTER VARYING LEN: 255 PREC: NULL
-- DOMAIN_NAME: OID DATA_TYPE: INTEGER LEN: NULL PREC: NULL
-- DOMAIN_NAME: REGCLASS DATA_TYPE: CHARACTER VARYING LEN: 255 PREC: NULL
-- DOMAIN_NAME: REGNAMESPACE DATA_TYPE: CHARACTER VARYING LEN: 255 PREC: NULL
-- DOMAIN_NAME: REGPROC DATA_TYPE: CHARACTER VARYING LEN: 255 PREC: NULL
-- DOMAIN_NAME: REGTYPE DATA_TYPE: CHARACTER VARYING LEN: 255 PREC: NULL
-- DOMAIN_NAME: TEXT DATA_TYPE: CHARACTER VARYING LEN: 10485760 PREC: NULL
-- DOMAIN_NAME: TIMESTAMPTZ DATA_TYPE: TIMESTAMP WITH TIME ZONE LEN: NULL PREC: 6
-- DOMAIN_NAME: TIMETZ DATA_TYPE: TIME WITH TIME ZONE LEN: NULL PREC: 6

/* postgresql */
/* types */
/* extensions V303-01 */
VALUES ROW(1::int2, 1::int4, 1::int8, 1::oid);
-- COL1: 1 (SMALLINT) COL2: 1 (INTEGER) COL3: 1 (BIGINT) COL4: 1 (INTEGER)

/* postgresql */
/* types */
/* extensions V303-01 */
VALUES ROW(1.5::float4, 1.5::float8, TRUE::bool, 'a'::text);
-- COL1: 1.5e0 (REAL) COL2: 1.5e0 (DOUBLE PRECISION) COL3: TRUE (BOOLEAN) COL4: a (CHARACTER VARYING(10485760))

/* postgresql */
/* types */
/* extensions V303-01 */
VALUES ROW('a'::name, 'b'::regclass, 'c'::regtype, 'd'::regproc, 'e'::regnamespace);
-- COL1: a (CHARACTER VARYING(255)) COL2: b (CHARACTER VARYING(255)) COL3: c (CHARACTER VARYING(255)) COL4: d (CHARACTER VARYING(255)) COL5: e (CHARACTER VARYING(255))

/* postgresql */
/* types */
/* extensions V303-01 */
VALUES ROW('TIME ''01:02:03.5+00:00'''::timetz, 'TIMESTAMP ''2024-01-02 03:04:05.5+00:00'''::timestamptz);
-- COL1: 01:02:03.500000+0000 (TIME(6) WITH TIME ZONE) COL2: 2024-01-02T03:04:05.500000+0000 (TIMESTAMP(6) WITH TIME ZONE)

-- # DATETIME is not a type of PostgreSQL, but MySQL and SQLite have it. The name
-- # is not reserved.
/* postgresql */
/* types */
/* extensions V303-01 */
VALUES '2024-01-02 03:04:05.5'::datetime;
CREATE TABLE t (datetime DATETIME);
INSERT INTO t (datetime) VALUES (TIMESTAMP '2024-01-02 03:04:05.123456');
SELECT datetime FROM t;
-- COL1: 2024-01-02T03:04:05.500000 (TIMESTAMP(6) WITHOUT TIME ZONE)
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- DATETIME: 2024-01-02T03:04:05.123456 (TIMESTAMP(6) WITHOUT TIME ZONE)

-- # A permanent table has the standard types.
/* postgresql */
/* extensions V013-01 */
CREATE TABLE t (a int4, b bool, c text, d timestamptz);
SHOW CREATE TABLE t;
-- msg: CREATE TABLE 1
-- DEFINITION: CREATE TABLE "PUBLIC"."T" (
--   "A" INTEGER,
--   "B" BOOLEAN,
--   "C" CHARACTER VARYING(10485760),
--   "D" TIMESTAMP(6) WITH TIME ZONE
-- );

-- # A permanent view cannot use the names. The names are only in the schema that was
-- # the current schema.
/* postgresql */
/* extensions V303-01 */
CREATE VIEW v (x) AS VALUES 1::int8;
CREATE SCHEMA s;
SET SCHEMA 'S';
VALUES 1::int8;
VALUES 1::public.int8;
-- error 42704: no such data type: INT8
-- msg: CREATE SCHEMA 1
-- msg: SET SCHEMA 1
-- error 42704: no such data type: INT8
-- COL1: 1

-- # A connection without the extension does not have the names.
/* extensions V303-01 */
VALUES 1::int4;
VALUES 'a'::text;
-- error 42704: no such data type: INT4
-- error 42704: no such data type: TEXT
