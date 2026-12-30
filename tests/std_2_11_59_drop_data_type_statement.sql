-- # DROP TYPE drops a distinct type. RESTRICT is the default.
CREATE TYPE d AS INTEGER;
CREATE TYPE e AS INTEGER;
DROP TYPE d;
DROP TYPE public.e RESTRICT;
DROP TYPE d;
DROP TYPE missing.d;
DROP TYPE information_schema.d;
CREATE TYPE d AS VARCHAR(5);
EXPLAIN DROP TYPE d;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: DROP TYPE 1
-- msg: DROP TYPE 1
-- error 42704: no such type: ":memory:".PUBLIC.D
-- error 3F000: invalid schema name: MISSING
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only
-- msg: CREATE TYPE 1
-- error 42601: syntax error: Cannot EXPLAIN DROP TYPE

-- # DROP TYPE does not drop a domain, and DROP DOMAIN does not drop a type.
CREATE TYPE d AS INTEGER;
CREATE DOMAIN dom AS INTEGER;
DROP TYPE dom;
DROP DOMAIN d;
-- msg: CREATE TYPE 1
-- msg: CREATE DOMAIN 1
-- error 42704: no such type: ":memory:".PUBLIC.DOM
-- error 42704: no such domain: ":memory:".PUBLIC.D

-- # RESTRICT fails if a column uses the type. CASCADE drops the column, and the
-- # objects that use the column.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d, y d GENERATED ALWAYS AS (x), z INTEGER, CHECK (x > CAST(0 AS d)));
CREATE TABLE u (a INTEGER, b d);
CREATE VIEW v AS SELECT x FROM t;
INSERT INTO t (x, z) VALUES (1, 2);
DROP TYPE d;
DROP TYPE d CASCADE;
SELECT * FROM t;
SELECT * FROM u;
SELECT * FROM v;
VALUES CAST(1 AS d);
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: INSERT 1
-- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.D: column ":memory:".PUBLIC.T.X
-- msg: DROP TYPE 1
-- Z: 2
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- error 42704: no such data type: D

-- # A table must have a column that CASCADE does not drop.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d);
DROP TYPE d CASCADE;
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- error 42601: syntax error: cannot drop the only column of ":memory:".PUBLIC.T

-- # RESTRICT fails if a CAST in a view uses the type. CASCADE drops the view, and
-- # the views that use it.
CREATE TYPE d AS INTEGER;
CREATE VIEW v AS VALUES CAST(1 AS d);
CREATE VIEW w AS SELECT * FROM v;
DROP TYPE d RESTRICT;
DROP TYPE d CASCADE;
SELECT * FROM v;
SELECT * FROM w;
-- msg: CREATE TYPE 1
-- error 42601: syntax error: column 1 of the query needs a name, or a view column list is needed
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- msg: DROP TYPE 1
-- error 42704: no such type: ":memory:".PUBLIC.D
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- error 42P01: no such table: ":memory:".PUBLIC.W

-- # RESTRICT fails if a function uses the type. CASCADE drops the function, and
-- # the objects that use it.
CREATE TYPE a AS INTEGER;
CREATE TYPE b AS INTEGER;
CREATE TYPE c AS INTEGER;
CREATE FUNCTION fa(x a) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE FUNCTION fb() RETURNS b CONTAINS SQL RETURN 1;
CREATE FUNCTION fc() RETURNS BOOLEAN CONTAINS SQL RETURN CAST(1 AS c) = CAST(1 AS c);
CREATE FUNCTION fd() RETURNS BOOLEAN CONTAINS SQL RETURN fc();
CREATE VIEW v AS VALUES fd();
DROP TYPE a;
DROP TYPE b;
DROP TYPE c;
DROP TYPE a CASCADE;
DROP TYPE b CASCADE;
DROP TYPE c CASCADE;
SELECT routine_name FROM information_schema.routines WHERE routine_schema = 'PUBLIC';
SELECT * FROM v;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- error 42601: syntax error: column 1 of the query needs a name, or a view column list is needed
-- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.A: function ":memory:".PUBLIC.FA
-- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.B: function ":memory:".PUBLIC.FB
-- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.C: function ":memory:".PUBLIC.FC
-- msg: DROP TYPE 1
-- msg: DROP TYPE 1
-- msg: DROP TYPE 1
-- error 42P01: no such table: ":memory:".PUBLIC.V

-- # CASCADE does not drop a CHECK or a domain, or a generated column of another
-- # type, that uses the type or a function of the type.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x INTEGER, CHECK (CAST(x AS d) = CAST(1 AS d)));
DROP TYPE d CASCADE;
DROP TABLE t RESTRICT;
CREATE DOMAIN dom AS INTEGER CHECK (CAST(VALUE AS d) = CAST(1 AS d));
DROP TYPE d CASCADE;
DROP DOMAIN dom RESTRICT;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER DETERMINISTIC CONTAINS SQL RETURN CAST(CAST(x AS d) AS INTEGER);
CREATE TABLE t (x INTEGER, y INTEGER GENERATED ALWAYS AS (f(x)));
DROP TYPE d CASCADE;
DROP TABLE t RESTRICT;
DROP TYPE d CASCADE;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.D: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: CREATE DOMAIN 1
-- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.D: domain ":memory:".PUBLIC.DOM
-- msg: DROP DOMAIN 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.F: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: DROP TYPE 1

-- # DROP SCHEMA RESTRICT fails for a schema that has a type. CASCADE drops the
-- # type and the objects in other schemas that use it.
CREATE SCHEMA s CREATE TYPE d AS INTEGER;
CREATE TABLE t (x s.d, y INTEGER);
CREATE FUNCTION f(x s.d) RETURNS INTEGER CONTAINS SQL RETURN 1;
INSERT INTO t VALUES (1, 2);
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
SELECT * FROM t;
SELECT COUNT(*) FROM information_schema.user_defined_types;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE FUNCTION 1
-- msg: INSERT 1
-- error 2BP01: dependent objects still exist on S
-- msg: DROP SCHEMA 1
-- Y: 2
-- COL1: 0

-- # The type is only dropped in its catalog.
/* create_catalog FOO */
CREATE TYPE d AS INTEGER;
CREATE TYPE foo.public.d AS INTEGER;
CREATE TABLE t (x d);
DROP TYPE foo.public.d RESTRICT;
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: DROP TYPE 1
