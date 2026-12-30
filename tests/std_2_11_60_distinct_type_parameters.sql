-- # A parameter and the result of an SQL function can be a distinct type. Only an
-- # argument of the distinct type matches the parameter.
CREATE TYPE euros AS NUMERIC(10, 2);
CREATE FUNCTION twice(x euros) RETURNS public.euros CONTAINS SQL
  RETURN CAST(CAST(x AS NUMERIC(10, 2)) * 2 AS NUMERIC(10, 2));
/* types */
VALUES twice(CAST(1.5 AS euros));
VALUES twice(1.5);
VALUES twice(CAST(NULL AS euros));
-- msg: CREATE TYPE 1
-- msg: CREATE FUNCTION 1
-- COL1: 3.00 ("PUBLIC"."EUROS")
-- error 42883: function does not exist: TWICE(NUMERIC(2, 1))
-- COL1: NULL ("PUBLIC"."EUROS")

-- # A function of the distinct type does not match a value of the source type, or
-- # of a different distinct type. DROP FUNCTION can have the types.
CREATE TYPE a AS INTEGER;
CREATE TYPE b AS INTEGER;
CREATE FUNCTION f(x a) RETURNS VARCHAR(10) CONTAINS SQL RETURN 'a';
CREATE FUNCTION g(x INTEGER) RETURNS VARCHAR(10) CONTAINS SQL RETURN 'integer';
VALUES (f(CAST(1 AS a)), g(1));
VALUES f(1);
VALUES f(CAST(1 AS b));
VALUES g(CAST(1 AS a));
DROP FUNCTION f (INTEGER) RESTRICT;
DROP FUNCTION f (b) RESTRICT;
DROP FUNCTION f (missing) RESTRICT;
DROP FUNCTION f (a) RESTRICT;
VALUES f(CAST(1 AS a));
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: a COL2: integer
-- error 42883: function does not exist: F(INTEGER)
-- error 42883: function does not exist: F("PUBLIC"."B")
-- error 42883: function does not exist: G("PUBLIC"."A")
-- error 42883: function does not exist: ":memory:".PUBLIC.F(INTEGER)
-- error 42883: function does not exist: ":memory:".PUBLIC.F("PUBLIC"."B")
-- error 42704: no such data type: MISSING
-- msg: DROP FUNCTION 1
-- error 42883: function does not exist: F("PUBLIC"."A")

-- # CREATE OR REPLACE FUNCTION can replace a function of a distinct type.
/* extensions V122-01 */
CREATE TYPE a AS INTEGER;
CREATE FUNCTION f(x a) RETURNS a CONTAINS SQL RETURN x;
CREATE OR REPLACE FUNCTION f(x a) RETURNS a CONTAINS SQL RETURN 2;
CREATE OR REPLACE FUNCTION f(x a) RETURNS INTEGER CONTAINS SQL RETURN 2;
VALUES f(CAST(1 AS a));
-- msg: CREATE TYPE 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: 2

-- # A parameter cannot be a domain, and its type must exist.
CREATE DOMAIN d AS INTEGER;
CREATE FUNCTION f(x d) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE FUNCTION f() RETURNS d CONTAINS SQL RETURN 1;
CREATE FUNCTION f(x missing) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE FUNCTION f(a) RETURNS INTEGER CONTAINS SQL RETURN 1;
-- msg: CREATE DOMAIN 1
-- error 42601: syntax error: a parameter or result of a routine cannot be the domain ":memory:".PUBLIC.D
-- error 42601: syntax error: a parameter or result of a routine cannot be the domain ":memory:".PUBLIC.D
-- error 42704: no such data type: MISSING
-- error 42601: syntax error: parameter 1 of a function with RETURN needs a name

-- # A temporary function cannot use a distinct type.
/* extensions V122-02 */
CREATE TYPE d AS INTEGER;
CREATE TEMPORARY FUNCTION f(x d) RETURNS INTEGER CONTAINS SQL RETURN 1;
-- msg: CREATE TYPE 1
-- error 42601: syntax error: a temporary function cannot use a distinct type: "PUBLIC"."D"

-- # A function cannot use a type of a different catalog.
/* create_catalog FOO */
CREATE TYPE foo.public.d AS INTEGER;
CREATE FUNCTION f(x foo.public.d) RETURNS INTEGER CONTAINS SQL RETURN 1;
-- msg: CREATE TYPE 1
-- error 42601: syntax error: function F cannot use a type of a different catalog: FOO.PUBLIC.D

-- # The function is flagged with S011.
CREATE TYPE d AS INTEGER;
/* flags */
CREATE FUNCTION f(x d) RETURNS d CONTAINS SQL RETURN x;
/* flags */
DROP FUNCTION f (d) RESTRICT;
/* flags */
CREATE FUNCTION f(x missing) RETURNS INTEGER CONTAINS SQL RETURN 1;
-- #flags S011
-- msg: CREATE TYPE 1
-- #flags S011
-- msg: CREATE FUNCTION 1
-- #flags S011
-- msg: DROP FUNCTION 1
-- #flags F251
-- error 42704: no such data type: MISSING

-- # The ROUTINES and PARAMETERS views have the name of the distinct type.
CREATE TYPE d AS INTEGER;
CREATE FUNCTION f(x d, y INTEGER) RETURNS d CONTAINS SQL RETURN x;
SELECT data_type, type_udt_catalog, type_udt_schema, type_udt_name FROM information_schema.routines
WHERE routine_schema = 'PUBLIC';
SELECT parameter_name, data_type, udt_catalog, udt_schema, udt_name, numeric_precision
FROM information_schema.parameters WHERE specific_schema = 'PUBLIC' ORDER BY ordinal_position;
-- msg: CREATE TYPE 1
-- msg: CREATE FUNCTION 1
-- DATA_TYPE: USER-DEFINED TYPE_UDT_CATALOG: :memory: TYPE_UDT_SCHEMA: PUBLIC TYPE_UDT_NAME: D
-- PARAMETER_NAME: X DATA_TYPE: USER-DEFINED UDT_CATALOG: :memory: UDT_SCHEMA: PUBLIC UDT_NAME: D NUMERIC_PRECISION: NULL
-- PARAMETER_NAME: Y DATA_TYPE: INTEGER UDT_CATALOG: NULL UDT_SCHEMA: NULL UDT_NAME: NULL NUMERIC_PRECISION: 32
