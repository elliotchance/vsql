-- # The dump has all of the distinct types before the functions and the tables,
-- # because they can use a type of a schema that comes after their own schema.
CREATE SCHEMA a;
CREATE SCHEMA z CREATE TYPE d AS INTEGER;
CREATE TYPE e AS NUMERIC(5, 2);
CREATE TABLE a.t (x z.d, y public.e);
CREATE FUNCTION a.f(x z.d) RETURNS z.d CONTAINS SQL RETURN x;
INSERT INTO a.t VALUES (1, 2.5), (NULL, NULL);
/* out */
/* in */
/* types */
SELECT a.f(x), y FROM a.t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE SCHEMA 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: CREATE FUNCTION 1
-- msg: INSERT 2
-- #out CREATE SCHEMA "A";
-- #out CREATE SCHEMA "Z";
-- #out CREATE TYPE "PUBLIC"."E" AS NUMERIC(5, 2);
-- #out CREATE TYPE "Z"."D" AS INTEGER;
-- #out CREATE TABLE "A"."T" (
-- #out   "X" "Z"."D",
-- #out   "Y" "PUBLIC"."E"
-- #out );
-- #out INSERT INTO "A"."T" ("X", "Y") VALUES (1, 2.50);
-- #out INSERT INTO "A"."T" ("X", "Y") VALUES (NULL, NULL);
-- #out CREATE FUNCTION "A"."F"("X" "Z"."D") RETURNS "Z"."D" CONTAINS SQL RETURN x;
-- COL1: 1 ("Z"."D") Y: 2.50 ("PUBLIC"."E")
-- COL1: NULL ("Z"."D") Y: NULL ("PUBLIC"."E")

-- # A value of each type is the same after the dump is loaded. The dump has a
-- # CAST when the type of the literal cannot be assigned to the distinct type.
CREATE TYPE s AS SMALLINT;
CREATE TYPE i AS INTEGER;
CREATE TYPE b AS BIGINT;
CREATE TYPE n AS NUMERIC(5, 2);
CREATE TYPE r AS REAL;
CREATE TYPE dp AS DOUBLE PRECISION;
CREATE TYPE df AS DECFLOAT(16);
CREATE TABLE t (s s, i i, b b, n n, r r, dp dp, df df);
INSERT INTO t VALUES (CAST(1 AS SMALLINT), 2, 3, 4.5, CAST(5.5 AS REAL), 6.5e0, 7.5);
INSERT INTO t (i, b) VALUES (CAST('-2147483648' AS INTEGER), CAST('-9223372036854775808' AS BIGINT));
/* out */
/* in */
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- #out CREATE TYPE "PUBLIC"."B" AS BIGINT;
-- #out CREATE TYPE "PUBLIC"."DF" AS DECFLOAT(16);
-- #out CREATE TYPE "PUBLIC"."DP" AS DOUBLE PRECISION;
-- #out CREATE TYPE "PUBLIC"."I" AS INTEGER;
-- #out CREATE TYPE "PUBLIC"."N" AS NUMERIC(5, 2);
-- #out CREATE TYPE "PUBLIC"."R" AS REAL;
-- #out CREATE TYPE "PUBLIC"."S" AS SMALLINT;
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "S" "PUBLIC"."S",
-- #out   "I" "PUBLIC"."I",
-- #out   "B" "PUBLIC"."B",
-- #out   "N" "PUBLIC"."N",
-- #out   "R" "PUBLIC"."R",
-- #out   "DP" "PUBLIC"."DP",
-- #out   "DF" "PUBLIC"."DF"
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("S", "I", "B", "N", "R", "DP", "DF") VALUES (CAST(1 AS SMALLINT), 2, 3, 4.50, CAST(5.5e0 AS REAL), 6.5e0, CAST('7.5' AS DECFLOAT(16)));
-- #out INSERT INTO "PUBLIC"."T" ("S", "I", "B", "N", "R", "DP", "DF") VALUES (NULL, CAST(-2147483648 AS INTEGER), CAST(-9223372036854775808 AS BIGINT), NULL, NULL, NULL, NULL);
-- S: 1 I: 2 B: 3 N: 4.50 R: 5.5e0 DP: 6.5e0 DF: 7.5
-- S: NULL I: -2147483648 B: -9223372036854775808 N: NULL R: NULL DP: NULL DF: NULL

CREATE TYPE c AS CHARACTER(3);
CREATE TYPE v AS VARCHAR(5);
CREATE TYPE cl AS CLOB;
CREATE TYPE b AS BINARY(1);
CREATE TYPE vb AS VARBINARY(2);
CREATE TYPE bl AS BLOB;
CREATE TYPE bo AS BOOLEAN;
CREATE TYPE js AS JSON;
CREATE TABLE t (c c, v v, cl cl, b b, vb vb, bl bl, bo bo, js js);
INSERT INTO t VALUES ('a', 'it''s', 'clob', X'01', X'02', X'03', TRUE, JSON('[1]'));
/* out */
/* in */
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- #out CREATE TYPE "PUBLIC"."B" AS BINARY(1);
-- #out CREATE TYPE "PUBLIC"."BL" AS BINARY LARGE OBJECT;
-- #out CREATE TYPE "PUBLIC"."BO" AS BOOLEAN;
-- #out CREATE TYPE "PUBLIC"."C" AS CHARACTER(3);
-- #out CREATE TYPE "PUBLIC"."CL" AS CHARACTER LARGE OBJECT;
-- #out CREATE TYPE "PUBLIC"."JS" AS JSON;
-- #out CREATE TYPE "PUBLIC"."V" AS CHARACTER VARYING(5);
-- #out CREATE TYPE "PUBLIC"."VB" AS BINARY VARYING(2);
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "C" "PUBLIC"."C",
-- #out   "V" "PUBLIC"."V",
-- #out   "CL" "PUBLIC"."CL",
-- #out   "B" "PUBLIC"."B",
-- #out   "VB" "PUBLIC"."VB",
-- #out   "BL" "PUBLIC"."BL",
-- #out   "BO" "PUBLIC"."BO",
-- #out   "JS" "PUBLIC"."JS"
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("C", "V", "CL", "B", "VB", "BL", "BO", "JS") VALUES ('a  ', 'it''s', 'clob', X'01', X'02', X'03', TRUE, JSON('[1]'));
-- C: a   V: it's CL: clob B: 01 VB: 02 BL: 03 BO: TRUE JS: [1]

CREATE TYPE d AS DATE;
CREATE TYPE tm AS TIME(3);
CREATE TYPE tmz AS TIME WITH TIME ZONE;
CREATE TYPE ts AS TIMESTAMP;
CREATE TYPE tsz AS TIMESTAMP WITH TIME ZONE;
CREATE TYPE ym AS INTERVAL YEAR TO MONTH;
CREATE TYPE ds AS INTERVAL DAY TO SECOND(2);
CREATE TABLE t (d d, tm tm, tmz tmz, ts ts, tsz tsz, ym ym, ds ds);
INSERT INTO t VALUES (DATE '2020-01-02', TIME '10:00:00.123', TIME '10:00:00+01:00', TIMESTAMP '2020-01-02 10:00:00',
  TIMESTAMP '2020-01-02 10:00:00+01:00', INTERVAL '1-2' YEAR TO MONTH, INTERVAL '1 02:03:04.05' DAY TO SECOND(2));
/* out */
/* in */
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- #out CREATE TYPE "PUBLIC"."D" AS DATE;
-- #out CREATE TYPE "PUBLIC"."DS" AS INTERVAL DAY(2) TO SECOND(2);
-- #out CREATE TYPE "PUBLIC"."TM" AS TIME(3) WITHOUT TIME ZONE;
-- #out CREATE TYPE "PUBLIC"."TMZ" AS TIME(0) WITH TIME ZONE;
-- #out CREATE TYPE "PUBLIC"."TS" AS TIMESTAMP(6) WITHOUT TIME ZONE;
-- #out CREATE TYPE "PUBLIC"."TSZ" AS TIMESTAMP(6) WITH TIME ZONE;
-- #out CREATE TYPE "PUBLIC"."YM" AS INTERVAL YEAR(2) TO MONTH;
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "D" "PUBLIC"."D",
-- #out   "TM" "PUBLIC"."TM",
-- #out   "TMZ" "PUBLIC"."TMZ",
-- #out   "TS" "PUBLIC"."TS",
-- #out   "TSZ" "PUBLIC"."TSZ",
-- #out   "YM" "PUBLIC"."YM",
-- #out   "DS" "PUBLIC"."DS"
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("D", "TM", "TMZ", "TS", "TSZ", "YM", "DS") VALUES (DATE '2020-01-02', TIME '10:00:00.123', TIME '10:00:00+01:00', TIMESTAMP '2020-01-02 10:00:00.000000', TIMESTAMP '2020-01-02 10:00:00.000000+01:00', INTERVAL '1-02' YEAR(2) TO MONTH, INTERVAL '1 02:03:04.05' DAY(2) TO SECOND(2));
-- D: 2020-01-02 TM: 10:00:00.123 TMZ: 10:00:00+0100 TS: 2020-01-02T10:00:00.000000 TSZ: 2020-01-02T10:00:00.000000+0100 YM: 1-02 DS: 1 02:03:04.05

-- # A character string that is not in NFC is an expression, which can need a
-- # CAST.
CREATE TYPE c AS CHARACTER(2);
CREATE TYPE v AS VARCHAR(5);
CREATE TABLE t (c c, v v);
INSERT INTO t VALUES (CAST(REPLACE('ea', 'a', U&'\0301') AS CHARACTER(2)), REPLACE('ea', 'a', U&'\0301'));
/* out */
/* in */
SELECT CHAR_LENGTH(CAST(c AS CHARACTER(2))), CHAR_LENGTH(CAST(v AS VARCHAR(5))) FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- #out CREATE TYPE "PUBLIC"."C" AS CHARACTER(2);
-- #out CREATE TYPE "PUBLIC"."V" AS CHARACTER VARYING(5);
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "C" "PUBLIC"."C",
-- #out   "V" "PUBLIC"."V"
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("C", "V") VALUES (CAST(REPLACE('e' || '~', '~', '́') AS CHARACTER(2)), REPLACE('e' || '~', '~', '́'));
-- COL1: 2 COL2: 2

-- # A PRIMARY KEY, an index, a CHECK and a generated column can use the type.
/* extensions V002-01 */
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d PRIMARY KEY, y d GENERATED ALWAYS AS (x), CHECK (x > CAST(0 AS d)));
INSERT INTO t (x) VALUES (1);
CREATE INDEX i ON t (y);
/* out */
/* in */
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE INDEX 1
-- #out CREATE TYPE "PUBLIC"."D" AS INTEGER;
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "X" "PUBLIC"."D" NOT NULL,
-- #out   "Y" "PUBLIC"."D" GENERATED ALWAYS AS (x),
-- #out   PRIMARY KEY ("X"),
-- #out   CHECK (X > CAST(0 AS "D"))
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("X") VALUES (1);
-- #out CREATE INDEX "I" ON "PUBLIC"."T" ("Y");
-- X: 1 Y: 1

-- # A procedure can use the type, also of a schema that comes after it.
CREATE SCHEMA z CREATE TYPE d AS INTEGER;
CREATE TABLE t (x z.d);
CREATE PROCEDURE p(x z.d) MODIFIES SQL DATA INSERT INTO t VALUES (x);
/* out */
/* in */
CALL p(1);
SELECT * FROM t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- #out CREATE SCHEMA "Z";
-- #out CREATE TYPE "Z"."D" AS INTEGER;
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "X" "Z"."D"
-- #out );
-- #out CREATE PROCEDURE "PUBLIC"."P"("X" "Z"."D") MODIFIES SQL DATA INSERT INTO t VALUES (x);
-- msg: CALL
-- X: 1
