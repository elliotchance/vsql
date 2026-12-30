-- # A temporary function is in a schema, and the schema cannot have a different
-- # function with the same name. A standard function is still first.
/* extensions V122-01 V122-02 */
CREATE FUNCTION p(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN a + 1;
CREATE TEMPORARY FUNCTION p(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE OR REPLACE TEMPORARY FUNCTION p(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN p(a) * 10;
CREATE FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE OR REPLACE FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 1;
VALUES f(1);
VALUES public.f(1);
VALUES f('a', 1);
CREATE TEMPORARY FUNCTION "UPPER"(a VARCHAR(10)) RETURNS VARCHAR(10) CONTAINS SQL RETURN 'x';
VALUES UPPER('a');
CREATE SCHEMA s;
CREATE TEMPORARY FUNCTION s.f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN -a;
VALUES s.f(1);
CREATE TEMPORARY FUNCTION nope.f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE TEMPORARY FUNCTION g(a INTEGER) RETURNS INTEGER LANGUAGE C PARAMETER STYLE SQL NO SQL EXTERNAL;
DROP FUNCTION f(INTEGER) RESTRICT;
VALUES f(1);
VALUES s.f(1);
-- msg: CREATE FUNCTION 1
-- error 42723: duplicate function: ":memory:".PUBLIC.P
-- error 42723: duplicate function: ":memory:".PUBLIC.P
-- msg: CREATE FUNCTION 1
-- error 42723: duplicate function: ":memory:".PUBLIC.F
-- error 42723: duplicate function: ":memory:".PUBLIC.F
-- error 42723: duplicate function: ":memory:".PUBLIC.F
-- COL1: 20
-- COL1: 20
-- error 42883: function does not exist: F(CHARACTER(1), INTEGER)
-- msg: CREATE FUNCTION 1
-- COL1: A
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- COL1: -1
-- error 3F000: invalid schema name: NOPE
-- error 0A000: CREATE TEMPORARY FUNCTION is only supported for a function with RETURN
-- msg: DROP FUNCTION 1
-- error 42883: function does not exist: F(INTEGER)
-- COL1: -1

-- # The definition of a permanent object does not find a temporary function.
/* extensions V122-02 V123-01 */
CREATE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN a * 100;
CREATE VIEW v (x) AS VALUES f(1);
CREATE FUNCTION g(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f(a);
CREATE TABLE t (x INTEGER CHECK (f(x) < 10));
CREATE TABLE t (x INTEGER, g INTEGER GENERATED ALWAYS AS (f(x)));
CREATE TABLE t (x INTEGER);
ALTER TABLE t ADD CHECK (f(x) < 10);
CREATE TEMPORARY VIEW tv (x) AS VALUES f(1);
SELECT * FROM tv;
SELECT table_name, specific_catalog, specific_schema, specific_name FROM information_schema.view_routine_usage;
-- msg: CREATE FUNCTION 1
-- error 42883: function does not exist: F(INTEGER)
-- error 42883: function does not exist: F(INTEGER)
-- error 42883: function does not exist: F(INTEGER)
-- error 42883: function does not exist: F(INTEGER)
-- msg: CREATE TABLE 1
-- error 42883: function does not exist: F(INTEGER)
-- msg: CREATE VIEW 1
-- X: 100
-- TABLE_NAME: TV SPECIFIC_CATALOG: :memory: SPECIFIC_SCHEMA: PUBLIC SPECIFIC_NAME: F_1

-- # The names in a temporary function are in the schema of the function.
/* extensions V122-02 */
CREATE FUNCTION p(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN a + 1;
CREATE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN p(a);
CREATE SCHEMA s;
CREATE TEMPORARY FUNCTION s.g(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN p(a);
CREATE TEMPORARY FUNCTION s.g(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN public.f(a);
SET SCHEMA 'S';
VALUES ROW(public.f(1), g(1));
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE SCHEMA 1
-- error 42883: function does not exist: P(INTEGER)
-- msg: CREATE FUNCTION 1
-- msg: SET SCHEMA 1
-- COL1: 2 COL2: 2

-- # The CHECK and the generated columns of a temporary table.
/* extensions V103-04 V104-01 V122-02 */
CREATE FUNCTION p(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN a + 1;
CREATE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN a * 100;
CREATE TEMPORARY TABLE t (x INTEGER CHECK (p(x) < 10), g INTEGER GENERATED ALWAYS AS (f(x)));
INSERT INTO t (x) VALUES (2);
INSERT INTO t (x) VALUES (9);
SELECT * FROM t;
ALTER TABLE t ADD CHECK (f(x) < 500);
INSERT INTO t (x) VALUES (6);
ALTER TABLE t ADD CHECK (nope(x) < 5);
DROP FUNCTION f CASCADE;
DROP TABLE t;
DROP FUNCTION f CASCADE;
VALUES f(1);
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23514: violates check constraint: CHECK (P(X) < 10) on ":memory:".PUBLIC.T
-- X: 2 G: 200
-- msg: ALTER TABLE 1
-- error 23514: violates check constraint: CHECK (F(X) < 500) on ":memory:".PUBLIC.T
-- error 42883: function does not exist: NOPE(INTEGER)
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.F: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: DROP FUNCTION 1
-- error 42883: function does not exist: F(INTEGER)

-- # CREATE OR REPLACE, and DROP with dependents.
/* extensions V122-01 V122-02 V123-01 */
CREATE FUNCTION p(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN a;
CREATE OR REPLACE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN p(a) + 1;
CREATE OR REPLACE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN p(a) + 2;
CREATE OR REPLACE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f(a) + 2;
VALUES f(1);
CREATE TEMPORARY VIEW v (x) AS VALUES f(1);
CREATE TEMPORARY VIEW w (x) AS VALUES p(1);
CREATE TEMPORARY FUNCTION g(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f(a);
DROP FUNCTION f RESTRICT;
DROP FUNCTION f CASCADE;
SELECT * FROM w;
SELECT * FROM v;
VALUES g(1);
DROP FUNCTION p RESTRICT;
SELECT * FROM w;
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- error 0A000: function PUBLIC.F cannot call itself
-- COL1: 3
-- msg: CREATE VIEW 1
-- msg: CREATE VIEW 1
-- msg: CREATE FUNCTION 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.F
-- msg: DROP FUNCTION 1
-- X: 1
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- error 42883: function does not exist: G(INTEGER)
-- msg: DROP FUNCTION 1
-- error 42883: function does not exist: P(INTEGER)

-- # COMMENT, the properties, a ROLLBACK, DROP SCHEMA and the dump.
/* extensions V020-07 V122-02 */
CREATE SCHEMA s;
CREATE TEMPORARY FUNCTION s.g(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN a;
COMMENT ON FUNCTION s.g IS 'c';
SELECT routine_schema, routine_name FROM information_schema.routines WHERE routine_name = 'G';
SELECT object_type, object_name, character_value FROM vsql.object_properties WHERE character_value IS NOT NULL;
START TRANSACTION;
DROP FUNCTION s.g RESTRICT;
VALUES s.g(1);
ROLLBACK;
VALUES s.g(1);
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
VALUES s.g(1);
/* out */
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- msg: COMMENT
-- ROUTINE_SCHEMA: S ROUTINE_NAME: G
-- OBJECT_TYPE: FUNCTION OBJECT_NAME: "S"."G" CHARACTER_VALUE: c
-- msg: START TRANSACTION
-- msg: DROP FUNCTION 1
-- error 42883: function does not exist: S.G(INTEGER)
-- msg: ROLLBACK
-- COL1: 1
-- error 2BP01: dependent objects still exist on S
-- msg: DROP SCHEMA 1
-- error 3F000: invalid schema name: S

-- # A different connection cannot create a permanent function with the name.
/* extensions V122-01 V122-02 */
/* connection 1 */
CREATE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 1;
/* connection 2 */
CREATE FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 2;
CREATE OR REPLACE FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 2;
CREATE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 2;
VALUES f(0);
/* connection 1 */
VALUES f(0);
-- 1: msg: CREATE FUNCTION 1
-- 2: error 42723: duplicate function: "test".PUBLIC.F is a temporary object of another connection
-- 2: error 42723: duplicate function: "test".PUBLIC.F is a temporary object of another connection
-- 2: msg: CREATE FUNCTION 1
-- 2: COL1: 2
-- 1: COL1: 1

-- # The flagger.
/* extensions V122-02 */
/* flags */
CREATE TEMPORARY FUNCTION g(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN a;
-- #flags V122-02
-- msg: CREATE FUNCTION 1

-- # A dynamic parameter gets the type of the parameter of an SQL function.
/* extensions V122-02 */
/* types */
/* params 5 */
CREATE TEMPORARY FUNCTION f(a INTEGER) RETURNS INTEGER CONTAINS SQL RETURN a + 1;
VALUES f(?);
VALUES public.f(?);
VALUES nosuchschema.f(?);
VALUES f(?, 1);
-- msg: CREATE FUNCTION 1
-- #params VALUES f(5.0e0)
-- COL1: 6 (INTEGER)
-- #params VALUES public.f(5.0e0)
-- COL1: 6 (INTEGER)
-- #params VALUES nosuchschema.f(5.0e0)
-- error 3F000: invalid schema name: NOSUCHSCHEMA
-- #params VALUES f(5.0e0, 1)
-- error 42601: syntax error: the data type of ?1 cannot be determined
