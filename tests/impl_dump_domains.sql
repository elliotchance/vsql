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
-- #out CREATE DOMAIN "PUBLIC"."DT" AS DATE;
-- #out CREATE DOMAIN "PUBLIC"."I4" AS INTEGER;
-- #out CREATE SCHEMA "Z";
-- #out CREATE DOMAIN "Z"."D" AS SMALLINT;
-- #out CREATE TABLE "A"."T" (
-- #out   "X" "Z"."D",
-- #out   "Y" "PUBLIC"."I4" DEFAULT 4
-- #out );
-- #out INSERT INTO "A"."T" ("X", "Y") VALUES (1, 4);
-- X: 1 (SMALLINT) Y: 4 (INTEGER)
