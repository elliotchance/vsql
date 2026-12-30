-- # A parameter of a procedure can be a distinct type. CALL assigns the argument to
-- # it, so a value of the source type does not need a CAST.
CREATE TYPE euros AS NUMERIC(10, 2);
CREATE TYPE dollars AS NUMERIC(10, 2);
CREATE TABLE prices (id INTEGER, amount euros);
CREATE PROCEDURE add_price(id INTEGER, amount public.euros) MODIFIES SQL DATA
  INSERT INTO prices VALUES (id, amount);
CALL add_price(1, 9.5);
CALL add_price(2, CAST(8 AS euros));
CALL add_price(3, CAST(NULL AS euros));
CALL add_price(4, CAST(8 AS dollars));
CALL add_price(5, 'a');
SELECT * FROM prices;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: CALL
-- msg: CALL
-- error 42846: cannot coerce "PUBLIC"."DOLLARS" to "PUBLIC"."EUROS"
-- error 42846: cannot coerce CHARACTER(1) to "PUBLIC"."EUROS"
-- ID: 1 AMOUNT: 9.50
-- ID: 2 AMOUNT: 8.00
-- ID: 3 AMOUNT: NULL

-- # The body has the rules of the distinct type. A CAST in the body can use it.
CREATE TYPE a AS INTEGER;
CREATE TYPE b AS INTEGER;
CREATE TABLE t (x a);
CREATE TABLE u (x INTEGER);
CREATE PROCEDURE p1(x b) MODIFIES SQL DATA INSERT INTO t VALUES (x);
CREATE PROCEDURE p2(x b) MODIFIES SQL DATA INSERT INTO t VALUES (CAST(CAST(x AS INTEGER) AS a));
CREATE PROCEDURE p3(x b) MODIFIES SQL DATA INSERT INTO u VALUES (x + 1);
CREATE PROCEDURE p4(x b) MODIFIES SQL DATA INSERT INTO u VALUES (x);
CALL p2(3);
CALL p4(4);
SELECT * FROM t;
SELECT * FROM u;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 42846: cannot coerce "PUBLIC"."B" to "PUBLIC"."A"
-- msg: CREATE PROCEDURE 1
-- error 42883: no operator for "PUBLIC"."B" and INTEGER
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: CALL
-- X: 3
-- X: 4

-- # DROP PROCEDURE can have the types.
CREATE TYPE a AS INTEGER;
CREATE TABLE t (x INTEGER);
CREATE PROCEDURE p(x a) MODIFIES SQL DATA INSERT INTO t VALUES (1);
DROP PROCEDURE p (INTEGER) RESTRICT;
DROP PROCEDURE p (missing) RESTRICT;
DROP PROCEDURE p (a) RESTRICT;
CALL p(1);
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P(INTEGER)
-- error 42704: no such data type: MISSING
-- msg: DROP PROCEDURE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P

-- # A parameter cannot be a domain, and its type must exist.
CREATE DOMAIN d AS INTEGER;
CREATE TABLE t (x INTEGER);
CREATE PROCEDURE p(x d) MODIFIES SQL DATA INSERT INTO t VALUES (1);
CREATE PROCEDURE p(x missing) MODIFIES SQL DATA INSERT INTO t VALUES (1);
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- error 42601: syntax error: a parameter or result of a routine cannot be the domain ":memory:".PUBLIC.D
-- error 42704: no such data type: MISSING

-- # A procedure cannot use a type of a different catalog.
/* create_catalog FOO */
CREATE TYPE foo.public.d AS INTEGER;
CREATE TABLE t (x INTEGER);
CREATE PROCEDURE p(x foo.public.d) MODIFIES SQL DATA INSERT INTO t VALUES (1);
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- error 42601: syntax error: procedure P cannot use a type of a different catalog: FOO.PUBLIC.D

-- # RESTRICT fails if a procedure uses the type as a parameter or in a CAST.
-- # CASCADE drops the procedure.
CREATE TYPE a AS INTEGER;
CREATE TYPE b AS INTEGER;
CREATE TABLE t (x INTEGER);
CREATE PROCEDURE pa(x a) MODIFIES SQL DATA INSERT INTO t VALUES (1);
CREATE PROCEDURE pb() MODIFIES SQL DATA INSERT INTO t VALUES (CAST(CAST(1 AS b) AS INTEGER));
CREATE PROCEDURE pc() MODIFIES SQL DATA INSERT INTO t VALUES (1);
DROP TYPE a;
DROP TYPE b;
DROP TYPE a CASCADE;
DROP TYPE b CASCADE;
SELECT routine_name FROM information_schema.routines WHERE routine_schema = 'PUBLIC';
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.A: procedure ":memory:".PUBLIC.PA
-- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.B: procedure ":memory:".PUBLIC.PB
-- msg: DROP TYPE 1
-- msg: DROP TYPE 1
-- ROUTINE_NAME: PC

-- # CASCADE also drops a procedure that uses a column, a function or a view of the
-- # type.
CREATE TYPE a AS INTEGER;
CREATE TABLE t (x a, y INTEGER);
CREATE TABLE u (y INTEGER);
CREATE FUNCTION f(x a) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE VIEW v (z) AS VALUES CAST(1 AS a);
CREATE PROCEDURE p1(x a) MODIFIES SQL DATA INSERT INTO t (x) VALUES (x);
CREATE PROCEDURE p2() MODIFIES SQL DATA INSERT INTO t (x) VALUES (2);
CREATE PROCEDURE p3() MODIFIES SQL DATA INSERT INTO u VALUES (f(CAST(NULL AS a)));
CREATE PROCEDURE p4() MODIFIES SQL DATA INSERT INTO u SELECT 1 FROM v;
CREATE PROCEDURE p5() MODIFIES SQL DATA INSERT INTO t (y) VALUES (5);
CALL p5();
DROP TYPE a CASCADE;
SELECT routine_name FROM information_schema.routines WHERE routine_schema = 'PUBLIC';
CALL p5();
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE VIEW 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: DROP TYPE 1
-- ROUTINE_NAME: P5
-- msg: CALL
-- Y: 5
-- Y: 5

-- # DROP SCHEMA CASCADE drops a procedure in a different schema that uses a type of
-- # the schema.
CREATE SCHEMA s CREATE TYPE d AS INTEGER;
CREATE TABLE t (x INTEGER);
CREATE PROCEDURE p(x s.d) MODIFIES SQL DATA INSERT INTO t VALUES (x);
CREATE PROCEDURE s.q(x s.d) MODIFIES SQL DATA INSERT INTO public.t VALUES (x);
CALL s.q(1);
DROP SCHEMA s CASCADE;
CALL p(2);
SELECT * FROM t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: DROP SCHEMA 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P
-- X: 1

-- # The procedure is flagged with S011.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x INTEGER);
/* flags */
CREATE PROCEDURE p(x d) MODIFIES SQL DATA INSERT INTO t VALUES (x);
/* flags */
DROP PROCEDURE p (d) RESTRICT;
-- #flags S011
-- msg: CREATE TYPE 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags S011, T321
-- msg: CREATE PROCEDURE 1
-- #flags S011
-- msg: DROP PROCEDURE 1

-- # The PARAMETERS view has the name of the distinct type.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x INTEGER);
CREATE PROCEDURE p(x d, y INTEGER) MODIFIES SQL DATA INSERT INTO t VALUES (y);
SELECT parameter_name, data_type, udt_schema, udt_name
FROM information_schema.parameters WHERE specific_schema = 'PUBLIC' ORDER BY ordinal_position;
SELECT data_type, type_udt_name FROM information_schema.routines WHERE routine_schema = 'PUBLIC';
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- PARAMETER_NAME: X DATA_TYPE: USER-DEFINED UDT_SCHEMA: PUBLIC UDT_NAME: D
-- PARAMETER_NAME: Y DATA_TYPE: INTEGER UDT_SCHEMA: NULL UDT_NAME: NULL
-- DATA_TYPE: NULL TYPE_UDT_NAME: NULL
