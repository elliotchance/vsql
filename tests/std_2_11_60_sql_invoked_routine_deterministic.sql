
-- # A CHECK constraint and a generated column can call a DETERMINISTIC function.
CREATE FUNCTION double_it(x INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN x * 2;
CREATE TABLE t (x INTEGER CHECK (double_it(x) < 10), y INTEGER GENERATED ALWAYS AS (double_it(x)));
INSERT INTO t (x) VALUES (4);
INSERT INTO t (x) VALUES (5);
SELECT * FROM t;
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23514: violates check constraint: CHECK (DOUBLE_IT(X) < 10) on ":memory:".PUBLIC.T
-- X: 4 Y: 8

-- # The characteristics can be in any order.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER DETERMINISTIC RETURNS NULL ON NULL INPUT CONTAINS SQL RETURN COALESCE(x, 1);
VALUES ROW(f(5), f(CAST(NULL AS INTEGER)));
CREATE FUNCTION g(x INTEGER) RETURNS INTEGER DETERMINISTIC NOT DETERMINISTIC CONTAINS SQL RETURN x;
-- msg: CREATE FUNCTION 1
-- COL1: 5 COL2: NULL
-- error 42601: syntax error: CREATE FUNCTION can only have one <deterministic characteristic>

-- # The body cannot have a potential source of non-determinism.
CREATE FUNCTION now_is() RETURNS TIMESTAMP(6) WITH TIME ZONE CONTAINS SQL DETERMINISTIC RETURN CURRENT_TIMESTAMP;
CREATE FUNCTION dice() RETURNS DOUBLE PRECISION CONTAINS SQL DETERMINISTIC RETURN RANDOM();
CREATE FUNCTION uno() RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE FUNCTION dos() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN uno() + 1;
CREATE FUNCTION three() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 3;
CREATE FUNCTION six() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN three() * 2;
CREATE FUNCTION seven() RETURNS INTEGER CONTAINS SQL RETURN six() + uno();
VALUES ROW(six(), seven());
-- error 42601: syntax error: CURRENT_TIMESTAMP(6) cannot be used in a DETERMINISTIC function
-- error 42601: syntax error: non-deterministic function RANDOM cannot be used in a DETERMINISTIC function
-- msg: CREATE FUNCTION 1
-- error 42601: syntax error: non-deterministic function UNO cannot be used in a DETERMINISTIC function
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: 6 COL2: 7

-- # An external function can be DETERMINISTIC too.
/* extensions V001-01 */
/* external_function CREATE FUNCTION plus_one(x INTEGER) RETURNS INTEGER NO SQL DETERMINISTIC LANGUAGE C EXTERNAL */
CREATE TABLE t (x INTEGER CHECK (plus_one(x) > 0));
SELECT specific_name, is_deterministic FROM information_schema.routines WHERE specific_name = 'PLUS_ONE_1';
EXPLAIN SELECT plus_one(1) FROM t;
-- msg: CREATE TABLE 1
-- SPECIFIC_NAME: PLUS_ONE_1 IS_DETERMINISTIC: YES
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Calculate COL1 from step 1

-- # IS_DETERMINISTIC of the ROUTINES view.
CREATE FUNCTION a() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 1;
CREATE FUNCTION b() RETURNS INTEGER CONTAINS SQL RETURN 1;
SELECT routine_name, is_deterministic FROM information_schema.routines WHERE routine_schema = 'PUBLIC' ORDER BY routine_name;
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- ROUTINE_NAME: A IS_DETERMINISTIC: YES
-- ROUTINE_NAME: B IS_DETERMINISTIC: NO

-- # The query of a view WITH CHECK OPTION must be deterministic.
CREATE TABLE t (x INTEGER);
CREATE FUNCTION limit_1() RETURNS INTEGER CONTAINS SQL RETURN 5;
CREATE FUNCTION limit_2() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 5;
CREATE VIEW v AS SELECT x FROM t WHERE x < limit_1() WITH CHECK OPTION;
CREATE VIEW v AS SELECT x FROM t WHERE x < limit_2() WITH CHECK OPTION;
INSERT INTO v (x) VALUES (1);
INSERT INTO v (x) VALUES (6);
-- msg: CREATE TABLE 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- error 42601: syntax error: non-deterministic function LIMIT_1 cannot be used in a view with CHECK OPTION
-- msg: CREATE VIEW 1
-- msg: INSERT 1
-- error 44000: with check option violation: ":memory:".PUBLIC.V

-- # A table finds a function in its own schema, not in the current schema of the
-- # statement.
CREATE SCHEMA other;
CREATE FUNCTION max_x() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 10;
CREATE FUNCTION other.max_x() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 100;
CREATE TABLE t (x INTEGER CHECK (x < max_x()), y INTEGER GENERATED ALWAYS AS (COALESCE(x, 0) + NULLIF(max_x(), 0)));
CREATE TABLE other.t (x INTEGER CHECK (x < max_x()), y INTEGER GENERATED ALWAYS AS (other.max_x()));
CREATE TABLE u (x INTEGER CHECK (x < CASE WHEN x > 0 THEN other.max_x() ELSE COALESCE(max_x(), 1) END));
SET SCHEMA 'OTHER';
INSERT INTO public.t (x) VALUES (50);
INSERT INTO other.t (x) VALUES (50);
INSERT INTO public.t (x) VALUES (5);
INSERT INTO public.u (x) VALUES (50);
SELECT * FROM public.t;
SELECT * FROM other.t;
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: SET SCHEMA 1
-- error 23514: violates check constraint: CHECK (X < MAX_X()) on ":memory:".PUBLIC.T
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- X: 5 Y: 15
-- X: 50 Y: 100

-- # A function that a table calls (also through a different function) cannot be
-- # dropped or replaced.
/* extensions V122-01 */
CREATE FUNCTION base() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 10;
CREATE FUNCTION top() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN base() * 2;
CREATE FUNCTION unused() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 1;
CREATE TABLE t (x INTEGER, CONSTRAINT small CHECK (x < top()));
CREATE TABLE no_calls (x INTEGER CHECK (x > 0));
DROP FUNCTION top RESTRICT;
DROP FUNCTION top CASCADE;
DROP FUNCTION base CASCADE;
CREATE OR REPLACE FUNCTION top() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 5;
CREATE OR REPLACE FUNCTION base() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 5;
DROP FUNCTION unused RESTRICT;
INSERT INTO t (x) VALUES (15);
ALTER TABLE t DROP CONSTRAINT small RESTRICT;
CREATE OR REPLACE FUNCTION base() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 5;
DROP FUNCTION base CASCADE;
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.TOP: table ":memory:".PUBLIC.T
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.TOP: table ":memory:".PUBLIC.T
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.BASE: table ":memory:".PUBLIC.T
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.TOP: table ":memory:".PUBLIC.T
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.BASE: table ":memory:".PUBLIC.T
-- msg: DROP FUNCTION 1
-- msg: INSERT 1
-- msg: ALTER TABLE 1
-- msg: CREATE FUNCTION 1
-- msg: DROP FUNCTION 1

-- # A generated column is the same.
/* extensions V104-01 */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN x + 1;
CREATE TABLE t (x INTEGER, y INTEGER GENERATED ALWAYS AS (f(x)));
DROP FUNCTION f CASCADE;
DROP TABLE t;
DROP FUNCTION f RESTRICT;
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.F: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- msg: DROP FUNCTION 1

-- # A function that a DETERMINISTIC function or a view calls stays DETERMINISTIC.
/* extensions V122-01 */
CREATE FUNCTION f() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 1;
CREATE FUNCTION g() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN f();
CREATE OR REPLACE FUNCTION f() RETURNS INTEGER CONTAINS SQL RETURN 2;
CREATE OR REPLACE FUNCTION f() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 2;
CREATE OR REPLACE FUNCTION g() RETURNS INTEGER CONTAINS SQL RETURN 3;
VALUES ROW(f(), g());
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- error 2BP01: dependent objects still exist on PUBLIC.F
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: 2 COL2: 3

-- # DROP SCHEMA with a function that a table in a different schema calls.
/* extensions V104-01 */
CREATE SCHEMA s;
CREATE FUNCTION s.f() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 10;
CREATE TABLE s.own (x INTEGER CHECK (x < f()));
CREATE TABLE t (x INTEGER CHECK (x < s.f()));
DROP SCHEMA s CASCADE;
INSERT INTO s.own (x) VALUES (1);
DROP TABLE t;
DROP SCHEMA s CASCADE;
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on function ":memory:".S.F: table ":memory:".PUBLIC.T
-- msg: INSERT 1
-- msg: DROP TABLE 1
-- msg: DROP SCHEMA 1

-- # The dump has the functions before the tables that call them.
CREATE SCHEMA zoo;
CREATE FUNCTION zoo.top() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 10;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURNS NULL ON NULL INPUT RETURN x + zoo.top();
CREATE TABLE t (x INTEGER CHECK (f(x) < 20));
CREATE TABLE zoo.t (x INTEGER CHECK (x < top()));
CREATE VIEW v AS SELECT f(x) AS y FROM t;
INSERT INTO t (x) VALUES (1);
/* out */
/* in */
INSERT INTO t (x) VALUES (10);
INSERT INTO zoo.t (x) VALUES (10);
SELECT * FROM v;
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: INSERT 1
-- #out CREATE SCHEMA "ZOO";
-- #out CREATE FUNCTION "ZOO"."TOP"() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 10;
-- #out CREATE FUNCTION "PUBLIC"."F"("X" INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURNS NULL ON NULL INPUT RETURN x + zoo.top();
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "X" INTEGER,
-- #out   CHECK (F(X) < 20)
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("X") VALUES (1);
-- #out SET SCHEMA '"ZOO"';
-- #out CREATE TABLE "ZOO"."T" (
-- #out   "X" INTEGER,
-- #out   CHECK (X < TOP())
-- #out );
-- #out SET SCHEMA 'PUBLIC';
-- #out CREATE VIEW "PUBLIC"."V" ("Y") AS SELECT f(x) AS y FROM t;
-- error 23514: violates check constraint: CHECK (F(X) < 20) on ":memory:".PUBLIC.T
-- error 23514: violates check constraint: CHECK (X < TOP()) on ":memory:".ZOO.T
-- Y: 11

-- # Two calls of a DETERMINISTIC function with the same arguments are the same
-- # expression. Thus, a sort key of SELECT DISTINCT can be the call in the
-- # select list, also when the text is different. vsql does not know this for a
-- # function that is NOT DETERMINISTIC.
CREATE TABLE t (x INTEGER);
INSERT INTO t (x) VALUES (2), (1), (2);
CREATE FUNCTION twice(n INTEGER) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN n * 2;
CREATE FUNCTION thrice(n INTEGER) RETURNS INTEGER CONTAINS SQL NOT DETERMINISTIC RETURN n * 3;
SELECT DISTINCT twice(x) AS a FROM t ORDER BY twice(t.x);
SELECT DISTINCT thrice(x) AS a FROM t ORDER BY thrice(t.x);
SELECT DISTINCT twice(x) AS a FROM t ORDER BY twice(t.x + 1);
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- A: 2
-- A: 4
-- error 42P10: column T.X must be in the select list to be used in ORDER BY with SELECT DISTINCT
-- error 42P10: column T.X must be in the select list to be used in ORDER BY with SELECT DISTINCT

-- # This is also true for a DETERMINISTIC function of create_function.
/* external_function CREATE FUNCTION nulls(a INTEGER) RETURNS INTEGER NO SQL DETERMINISTIC LANGUAGE C EXTERNAL */
/* external_function CREATE FUNCTION nulls_now(a INTEGER) RETURNS INTEGER NO SQL LANGUAGE C EXTERNAL */
CREATE TABLE t (x INTEGER);
INSERT INTO t (x) VALUES (2), (NULL), (2);
SELECT DISTINCT nulls(x) AS a FROM t ORDER BY nulls(t.x);
SELECT DISTINCT nulls_now(x) AS a FROM t ORDER BY nulls_now(t.x);
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- A: 0
-- A: 1
-- error 42P10: column T.X must be in the select list to be used in ORDER BY with SELECT DISTINCT
