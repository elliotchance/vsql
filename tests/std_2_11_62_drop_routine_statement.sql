-- # DROP FUNCTION drops an SQL function. The types of its parameters can be
-- # given.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION g(x INTEGER, y VARCHAR(10)) RETURNS INTEGER CONTAINS SQL RETURN x;
DROP FUNCTION f RESTRICT;
DROP FUNCTION public.g (INTEGER, VARCHAR(20)) CASCADE;
VALUES f(1);
SELECT routine_name FROM information_schema.routines WHERE routine_schema = 'PUBLIC';
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: DROP FUNCTION 1
-- msg: DROP FUNCTION 1
-- error 42883: function does not exist: F(INTEGER)

-- # The function must exist, with those types.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
DROP FUNCTION g RESTRICT;
DROP FUNCTION f (BOOLEAN) RESTRICT;
DROP FUNCTION f () RESTRICT;
DROP FUNCTION f (INTEGER, INTEGER) RESTRICT;
DROP FUNCTION nope.f RESTRICT;
-- msg: CREATE FUNCTION 1
-- error 42883: function does not exist: ":memory:".PUBLIC.G
-- error 42883: function does not exist: ":memory:".PUBLIC.F(BOOLEAN)
-- error 42883: function does not exist: ":memory:".PUBLIC.F()
-- error 42883: function does not exist: ":memory:".PUBLIC.F(INTEGER, INTEGER)
-- error 3F000: invalid schema name: NOPE

-- # A function of the VSQL schema can't be dropped.
DROP FUNCTION vsql.gcd RESTRICT;
-- error 42501: insufficient privilege: VSQL is read-only

-- # The drop behavior must be given, and CASCADE is flagged with F032.
DROP FUNCTION f;
-- error 42601: syntax error: unexpected end of statement at line 1, column 16 near "DROP FUNCTION f", expecting "." or "(" or CASCADE or RESTRICT

/* flags */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
DROP FUNCTION f CASCADE;
-- #flags
-- msg: CREATE FUNCTION 1
-- #flags F032
-- msg: DROP FUNCTION 1

EXPLAIN DROP FUNCTION f RESTRICT;
-- error 42601: syntax error: Cannot EXPLAIN DROP FUNCTION

-- # RESTRICT can't drop a function that a view or another function uses.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION g(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f(x) + 1;
CREATE VIEW v AS SELECT f(1) AS y FROM (VALUES 1) AS t;
DROP FUNCTION f RESTRICT;
DROP VIEW v RESTRICT;
DROP FUNCTION f RESTRICT;
DROP FUNCTION g RESTRICT;
DROP FUNCTION f RESTRICT;
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.F
-- msg: DROP VIEW 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.F
-- msg: DROP FUNCTION 1
-- msg: DROP FUNCTION 1

-- # CASCADE also drops the views and functions that use the function, and the
-- # views and functions that use them.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION g(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f(x) + 1;
CREATE FUNCTION h(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE VIEW v1 AS SELECT g(1) AS y FROM (VALUES 1) AS t;
CREATE VIEW v2 AS SELECT * FROM v1;
CREATE VIEW v3 AS SELECT h(1) AS y FROM (VALUES 1) AS t;
DROP FUNCTION f CASCADE;
SELECT routine_name FROM information_schema.routines WHERE routine_schema = 'PUBLIC';
SELECT table_name FROM information_schema.views WHERE table_schema = 'PUBLIC';
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE VIEW 1
-- msg: CREATE VIEW 1
-- msg: CREATE VIEW 1
-- msg: DROP FUNCTION 1
-- ROUTINE_NAME: H
-- TABLE_NAME: V3

-- # DROP SCHEMA drops the functions of the schema. RESTRICT can't drop a
-- # schema that has a function, and CASCADE also drops the views and functions
-- # of other schemas that use them.
CREATE SCHEMA s;
CREATE FUNCTION s.f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION g(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN s.f(x);
CREATE VIEW v AS SELECT s.f(1) AS y FROM (VALUES 1) AS t;
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
SELECT routine_schema, routine_name FROM information_schema.routines WHERE routine_schema <> 'VSQL';
SELECT table_name FROM information_schema.views WHERE table_schema = 'PUBLIC';
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on S
-- msg: DROP SCHEMA 1

-- # A DROP FUNCTION in a transaction that is rolled back doesn't happen.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
START TRANSACTION;
DROP FUNCTION f RESTRICT;
ROLLBACK;
VALUES f(5);
-- msg: CREATE FUNCTION 1
-- msg: START TRANSACTION
-- msg: DROP FUNCTION 1
-- msg: ROLLBACK
-- COL1: 5

-- # DROP FUNCTION changes the database, so it can't be in a READ ONLY
-- # transaction.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
START TRANSACTION READ ONLY;
DROP FUNCTION f RESTRICT;
-- msg: CREATE FUNCTION 1
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute DROP FUNCTION

-- # A function that calls a routine that another connection doesn't have (see
-- # create_function) doesn't use anything on that connection. Thus, the
-- # connection can drop the functions that it calls, the same as for a view.
/* connection 1 */
/* external_function CREATE FUNCTION count_nulls(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION g(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN count_nulls(x) + f(x);
/* connection 2 */
VALUES g(1);
DROP FUNCTION f RESTRICT;
-- 1: msg: CREATE FUNCTION 1
-- 1: msg: CREATE FUNCTION 1
-- 2: error 42883: function does not exist: COUNT_NULLS(INTEGER)
-- 2: msg: DROP FUNCTION 1

-- # A view that calls a routine that another connection does not have does not
-- # use anything on that connection. Thus, the connection can drop the function
-- # that it calls.
/* connection 1 */
/* external_function CREATE FUNCTION count_nulls(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE VIEW v AS SELECT count_nulls(x) + f(x) AS y FROM (VALUES 1) AS t(x);
/* connection 2 */
SELECT y FROM v;
DROP FUNCTION f RESTRICT;
-- 1: msg: CREATE FUNCTION 1
-- 1: msg: CREATE VIEW 1
-- 2: error 42883: function does not exist: COUNT_NULLS(INTEGER)
-- 2: msg: DROP FUNCTION 1
