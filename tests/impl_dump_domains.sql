-- # The dump has all of the domains before the tables, because a table can use
-- # a domain of a schema that comes after its own schema.
CREATE SCHEMA a;
CREATE SCHEMA z CREATE DOMAIN d AS SMALLINT;
CREATE DOMAIN i4 AS INTEGER;
CREATE DOMAIN dt AS DATE;
CREATE TABLE a.t (x z.d, y public.i4 DEFAULT 4);
INSERT INTO a.t (x) VALUES (1);
/* out */
/* in */
/* types */
SELECT * FROM a.t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE SCHEMA 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- #out CREATE SCHEMA "A";
-- #out CREATE SCHEMA "Z";
-- #out CREATE DOMAIN "PUBLIC"."DT" AS DATE;
-- #out CREATE DOMAIN "PUBLIC"."I4" AS INTEGER;
-- #out CREATE DOMAIN "Z"."D" AS SMALLINT;
-- #out CREATE TABLE "A"."T" (
-- #out   "X" "Z"."D",
-- #out   "Y" "PUBLIC"."I4" DEFAULT 4
-- #out );
-- #out INSERT INTO "A"."T" ("X", "Y") VALUES (1, 4);
-- X: 1 (SMALLINT) Y: 4 (INTEGER)

-- # The table in the dump does not have the constraints that come from the
-- # domain, because the domain adds them again.
/* extensions V124-02 */
CREATE DOMAIN pos AS INTEGER DEFAULT 1 CONSTRAINT n NOT NULL CONSTRAINT c CHECK (VALUE > 0);
CREATE TABLE p (x pos, y pos DEFAULT 2, CHECK (x > 0), CHECK (y < 9));
INSERT INTO p DEFAULT VALUES;
/* out */
/* in */
SELECT * FROM p;
SELECT check_clause FROM information_schema.check_constraints;
SELECT domain_default FROM information_schema.domains;
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- #out CREATE DOMAIN "PUBLIC"."POS" AS INTEGER DEFAULT 1 CONSTRAINT "N" NOT NULL CONSTRAINT "C" CHECK ("VALUE" > 0);
-- #out CREATE TABLE "PUBLIC"."P" (
-- #out   "X" "PUBLIC"."POS" DEFAULT 1 NOT NULL,
-- #out   "Y" "PUBLIC"."POS" DEFAULT 2 NOT NULL,
-- #out   CONSTRAINT "P_CHECK_3" CHECK (X > 0),
-- #out   CONSTRAINT "P_CHECK_4" CHECK (Y < 9)
-- #out );
-- #out INSERT INTO "PUBLIC"."P" ("X", "Y") VALUES (1, 2);
-- X: 1 Y: 2
-- CHECK_CLAUSE: X IS NOT NULL
-- CHECK_CLAUSE: Y IS NOT NULL
-- CHECK_CLAUSE: X > 0
-- CHECK_CLAUSE: Y > 0
-- CHECK_CLAUSE: X > 0
-- CHECK_CLAUSE: Y < 9
-- CHECK_CLAUSE: "VALUE" IS NOT NULL
-- CHECK_CLAUSE: "VALUE" > 0
-- DOMAIN_DEFAULT: 1

-- # A domain comes after the domains and the functions that it uses, and a
-- # function comes after the domains that it uses.
CREATE DOMAIN small AS SMALLINT;
CREATE FUNCTION f(a INTEGER) RETURNS INTEGER DETERMINISTIC CONTAINS SQL RETURN CAST(a AS small);
CREATE DOMAIN pos AS INTEGER CHECK (f(VALUE) > 0);
CREATE FUNCTION g(a INTEGER) RETURNS INTEGER DETERMINISTIC CONTAINS SQL RETURN CAST(a AS pos);
CREATE TABLE t (x pos);
/* out */
/* in */
INSERT INTO t VALUES (0);
-- msg: CREATE DOMAIN 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- #out CREATE DOMAIN "PUBLIC"."SMALL" AS SMALLINT;
-- #out CREATE FUNCTION "PUBLIC"."F"("A" INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN CAST(a AS small);
-- #out CREATE DOMAIN "PUBLIC"."POS" AS INTEGER CHECK (F("VALUE") > 0);
-- #out CREATE FUNCTION "PUBLIC"."G"("A" INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN CAST(a AS pos);
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "X" "PUBLIC"."POS"
-- #out );
-- error 23514: violates check constraint: CHECK (F(X) > 0) on ":memory:".PUBLIC.T
