-- # A procedure is a schema object. CALL runs an INSERT, which changes
-- # SQL-data and returns no result. A parameter is a column of the procedure,
-- # which the body can use by its name or with the name of the procedure as the
-- # qualifier.
CREATE TABLE items (id INTEGER, name VARCHAR(20));
/* flags */
CREATE PROCEDURE add_item(id INTEGER, name VARCHAR(20)) MODIFIES SQL DATA
  INSERT INTO items (id, name) VALUES (id, UPPER(name));
/* flags */
CALL add_item(1, 'apple');
CALL add_item(2, 'pear');
SELECT * FROM items ORDER BY id;
-- #flags
-- msg: CREATE TABLE 1
-- #flags T321
-- msg: CREATE PROCEDURE 1
-- #flags T321
-- msg: CALL
-- #flags T321
-- msg: CALL
-- #flags
-- ID: 1 NAME: APPLE
-- ID: 2 NAME: PEAR

-- # A qualified parameter refers to the table of parameters of the procedure.
CREATE TABLE q (a INTEGER, b INTEGER);
CREATE PROCEDURE qualified(x INTEGER) MODIFIES SQL DATA
  INSERT INTO q (a, b) VALUES (qualified.x, public.qualified.x + 1);
CALL qualified(5);
SELECT * FROM q;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- A: 5 B: 6

-- # A column of the INSERT's query hides a parameter with the same name, which
-- # is what the standard says (the parameter is in a scope around the body).
CREATE TABLE src (x INTEGER);
INSERT INTO src VALUES 10;
CREATE TABLE dst (x INTEGER);
CREATE PROCEDURE shadow(x INTEGER) MODIFIES SQL DATA
  INSERT INTO dst (x) SELECT x FROM src;
CREATE PROCEDURE shadow_where(x INTEGER) MODIFIES SQL DATA
  INSERT INTO dst (x) SELECT x FROM src WHERE x = shadow_where.x;
CALL shadow(99);
CALL shadow_where(10);
CALL shadow_where(11);
SELECT COUNT(*) FROM dst;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: CALL
-- warning 02000: no data
-- msg: CALL
-- COL1: 2

-- # A parameter is visible in a subquery of the VALUES and in the HAVING of
-- # the query of an INSERT.
/* extensions V201-01 */
CREATE TABLE nested_dst (x INTEGER);
CREATE PROCEDURE nested(x INTEGER) MODIFIES SQL DATA
  INSERT INTO nested_dst (x) VALUES ((SELECT x + 1));
CALL nested(3);
CREATE TABLE lim (x INTEGER);
INSERT INTO lim VALUES 1;
INSERT INTO lim VALUES 2;
INSERT INTO lim VALUES 1;
CREATE PROCEDURE grouped(min_count INTEGER) MODIFIES SQL DATA
  INSERT INTO nested_dst (x) SELECT x FROM lim GROUP BY x HAVING count(*) >= grouped.min_count;
CALL grouped(2);
SELECT * FROM nested_dst ORDER BY x;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- X: 1
-- X: 4

-- # A parameter is not visible in a CHECK constraint of the table that the
-- # body inserts into: the CHECK sees its own column, not the parameter.
CREATE TABLE checked (x INTEGER CHECK (x > 0));
CREATE PROCEDURE chk(x INTEGER) MODIFIES SQL DATA INSERT INTO checked (x) VALUES (x);
CALL chk(5);
CALL chk(-1);
SELECT * FROM checked;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.CHECKED
-- X: 5

-- # A parameter is not visible in a view that the body uses.
CREATE TABLE vt (x INTEGER);
CREATE VIEW v AS SELECT x FROM vt;
CREATE PROCEDURE vp(x INTEGER) MODIFIES SQL DATA INSERT INTO vt (x) SELECT x FROM v;
CALL vp(99);
SELECT COUNT(*) FROM vt;
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: CREATE PROCEDURE 1
-- warning 02000: no data
-- msg: CALL
-- COL1: 0

-- # The body resolves its names in the schema of the procedure, at CREATE and
-- # at CALL.
CREATE SCHEMA s;
CREATE TABLE s.u (y INTEGER);
SET SCHEMA 's';
CREATE PROCEDURE ins_u(y INTEGER) MODIFIES SQL DATA INSERT INTO u (y) VALUES (y);
SET SCHEMA 'PUBLIC';
CALL s.ins_u(8);
SELECT * FROM s.u;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: SET SCHEMA 1
-- msg: CREATE PROCEDURE 1
-- msg: SET SCHEMA 1
-- msg: CALL
-- Y: 8

-- # A procedure and a function share their names in a schema.
CREATE TABLE dst (x INTEGER);
CREATE PROCEDURE dup(x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
CREATE FUNCTION dup(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE PROCEDURE dup(x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
DROP PROCEDURE dup RESTRICT;
DROP PROCEDURE dup RESTRICT;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- error 42723: duplicate routine: ":memory:".PUBLIC.DUP
-- error 42723: duplicate routine: ":memory:".PUBLIC.DUP
-- msg: DROP PROCEDURE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.DUP

-- # CALL checks the number and the types of the arguments.
CREATE TABLE q (a INTEGER, b INTEGER);
CREATE PROCEDURE needs_two(x INTEGER, y INTEGER) MODIFIES SQL DATA
  INSERT INTO q (a, b) VALUES (x, y);
CALL needs_two(1);
CALL needs_two(1, 2, 3);
CALL needs_two('a', 2);
CALL does_not_exist();
/* params 1 2 */
CALL needs_two(?, ?);
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- error 42883: ":memory:".PUBLIC.NEEDS_TWO has 1 argument but needs 2 parameters
-- error 42883: ":memory:".PUBLIC.NEEDS_TWO has 3 arguments but needs 2 parameters
-- error 42846: cannot coerce CHARACTER(1) to INTEGER
-- error 42883: procedure does not exist: ":memory:".PUBLIC.DOES_NOT_EXIST
-- #params CALL needs_two(1.0e0, 2.0e0)
-- msg: CALL

-- # Only IN parameters are supported.
CREATE TABLE dst (x INTEGER);
CREATE PROCEDURE out_param(OUT x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE in_param(IN x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE unnamed(INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (1);
-- msg: CREATE TABLE 1
-- error 0A000: OUT and INOUT parameters are not supported
-- msg: CREATE PROCEDURE 1
-- error 42601: syntax error: parameter 1 of a procedure needs a name

-- # A procedure cannot have a dynamic parameter in its body, and a parameter
-- # of the CALL is not a dynamic parameter of the body.
CREATE TABLE dst (x INTEGER);
CREATE PROCEDURE body_param(x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (?);
-- msg: CREATE TABLE 1
-- error 42601: syntax error: a procedure can't contain a parameter

-- # The body is an INSERT, which changes SQL-data, so the SQL-data access
-- # indication must be MODIFIES SQL DATA, and a query body is a syntax error.
CREATE TABLE dst (x INTEGER);
CREATE PROCEDURE contains_sql(x INTEGER) CONTAINS SQL INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE reads_sql(x INTEGER) READS SQL DATA INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE no_sql(x INTEGER) NO SQL INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE no_access(x INTEGER) INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE query_body(x INTEGER) MODIFIES SQL DATA SELECT x;
-- msg: CREATE TABLE 1
-- error 42601: syntax error: a procedure with an INSERT must be MODIFIES SQL DATA, not CONTAINS SQL
-- error 42601: syntax error: a procedure with an INSERT must be MODIFIES SQL DATA, not READS SQL DATA
-- error 42601: syntax error: a procedure with an INSERT must be MODIFIES SQL DATA, not NO SQL
-- error 42601: syntax error: CREATE PROCEDURE must have an <SQL-data access indication>, such as MODIFIES SQL DATA
-- error 42601: syntax error: unexpected SELECT at line 1, column 58 near "MODIFIES SQL DATA SELECT x"

-- # CREATE PROCEDURE checks the target table, its columns and the types of the
-- # values, without inserting anything.
CREATE TABLE typed (x INTEGER, s VARCHAR(10));
CREATE PROCEDURE bad_table(x INTEGER) MODIFIES SQL DATA INSERT INTO no_such_table (x) VALUES (x);
CREATE PROCEDURE bad_column(x INTEGER) MODIFIES SQL DATA INSERT INTO typed (nope) VALUES (x);
CREATE PROCEDURE bad_type(x INTEGER) MODIFIES SQL DATA INSERT INTO typed (s) VALUES (UPPER(x));
CREATE PROCEDURE bad_degree(x INTEGER) MODIFIES SQL DATA INSERT INTO typed (x, s) VALUES (x);
CREATE PROCEDURE checked_body(x INTEGER) MODIFIES SQL DATA INSERT INTO typed (x) VALUES (x);
SELECT COUNT(*) FROM typed;
-- msg: CREATE TABLE 1
-- error 42P01: no such table: ":memory:".PUBLIC.NO_SUCH_TABLE
-- error 42703: no such column: NOPE
-- error 42883: function does not exist: UPPER(INTEGER)
-- error 42601: syntax error: INSERT has less values than columns
-- msg: CREATE PROCEDURE 1
-- COL1: 0

-- # ROUTINES and PARAMETERS have the procedure.
CREATE TABLE typed (x INTEGER, s VARCHAR(10));
CREATE PROCEDURE rp(x INTEGER, y CHARACTER VARYING(10)) MODIFIES SQL DATA INSERT INTO typed (x, s) VALUES (x, y);
SELECT ROUTINE_NAME, ROUTINE_TYPE, ROUTINE_BODY, DATA_TYPE, IS_DETERMINISTIC, SQL_DATA_ACCESS, MAX_DYNAMIC_RESULT_SETS
  FROM INFORMATION_SCHEMA.ROUTINES WHERE ROUTINE_NAME = 'RP';
SELECT SPECIFIC_SCHEMA, SPECIFIC_NAME, ORDINAL_POSITION, PARAMETER_MODE, PARAMETER_NAME
  FROM INFORMATION_SCHEMA.PARAMETERS WHERE SPECIFIC_NAME = 'RP_1' ORDER BY ORDINAL_POSITION;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- ROUTINE_NAME: RP ROUTINE_TYPE: PROCEDURE ROUTINE_BODY: SQL DATA_TYPE: NULL IS_DETERMINISTIC: NO SQL_DATA_ACCESS: MODIFIES SQL DATA MAX_DYNAMIC_RESULT_SETS: 0
-- SPECIFIC_SCHEMA: PUBLIC SPECIFIC_NAME: RP_1 ORDINAL_POSITION: 1 PARAMETER_MODE: IN PARAMETER_NAME: X
-- SPECIFIC_SCHEMA: PUBLIC SPECIFIC_NAME: RP_1 ORDINAL_POSITION: 2 PARAMETER_MODE: IN PARAMETER_NAME: Y

-- # A CALL that fails leaves no rows behind.
CREATE TABLE atom (x INTEGER CHECK (x > 0));
CREATE PROCEDURE add_atom(x INTEGER, y INTEGER) MODIFIES SQL DATA
  INSERT INTO atom (x) VALUES (x), (y);
CALL add_atom(1, -1);
SELECT COUNT(*) FROM atom;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.ATOM
-- COL1: 0

-- # CALL changes SQL-data, so it cannot be in a READ ONLY transaction.
CREATE TABLE items (id INTEGER, name VARCHAR(20));
CREATE PROCEDURE add_item(id INTEGER, name VARCHAR(20)) MODIFIES SQL DATA
  INSERT INTO items (id, name) VALUES (id, name);
START TRANSACTION READ ONLY;
CALL add_item(3, 'orange');
ROLLBACK;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute CALL
-- msg: ROLLBACK

-- # A table that the body inserts into cannot be dropped with RESTRICT, and
-- # CASCADE drops the procedure too.
CREATE TABLE dep (x INTEGER);
CREATE PROCEDURE writes_dep() MODIFIES SQL DATA INSERT INTO dep (x) VALUES (1);
DROP TABLE dep RESTRICT;
DROP TABLE dep CASCADE;
CALL writes_dep();
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.DEP
-- msg: DROP TABLE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.WRITES_DEP

-- # A column that the body uses cannot be dropped with RESTRICT, and CASCADE
-- # drops the procedure too.
CREATE TABLE dep_col (a INTEGER, b INTEGER, c INTEGER);
CREATE PROCEDURE writes_col() MODIFIES SQL DATA INSERT INTO dep_col (a) VALUES (1);
ALTER TABLE dep_col DROP COLUMN b RESTRICT;
ALTER TABLE dep_col DROP COLUMN a RESTRICT;
ALTER TABLE dep_col DROP COLUMN a CASCADE;
CALL writes_col();
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: ALTER TABLE 1
-- error 2BP01: dependent objects still exist on procedure ":memory:".PUBLIC.WRITES_COL
-- msg: ALTER TABLE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.WRITES_COL

-- # A function that the body calls cannot be dropped with RESTRICT, and
-- # CASCADE drops the procedure too.
CREATE TABLE dst (x INTEGER);
CREATE FUNCTION df() RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE PROCEDURE calls_df() MODIFIES SQL DATA INSERT INTO dst (x) VALUES (df());
DROP FUNCTION df RESTRICT;
DROP FUNCTION df CASCADE;
CALL calls_df();
-- msg: CREATE TABLE 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.DF
-- msg: DROP FUNCTION 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.CALLS_DF

-- # A view that the body inserts into cannot be dropped with RESTRICT, and
-- # CASCADE drops the procedure too.
CREATE TABLE vb (x INTEGER);
CREATE VIEW vw AS SELECT x FROM vb;
CREATE PROCEDURE writes_vw() MODIFIES SQL DATA INSERT INTO vw (x) VALUES (1);
DROP VIEW vw RESTRICT;
DROP VIEW vw CASCADE;
CALL writes_vw();
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.VW
-- msg: DROP VIEW 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.WRITES_VW

-- # The dump has the procedure, and loading the dump creates it again.
CREATE TABLE dumped (x INTEGER);
CREATE PROCEDURE add_dumped(x INTEGER) MODIFIES SQL DATA INSERT INTO dumped (x) VALUES (x * 2);
CALL add_dumped(4);
/* out */
/* in */
CALL add_dumped(5);
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- #out CREATE TABLE "PUBLIC"."DUMPED" (
-- #out   "X" INTEGER
-- #out );
-- #out INSERT INTO "PUBLIC"."DUMPED" ("X") VALUES (8);
-- #out CREATE PROCEDURE "PUBLIC"."ADD_DUMPED"("X" INTEGER) MODIFIES SQL DATA INSERT INTO dumped (x) VALUES (x * 2);
-- msg: CALL

-- # EXPLAIN CALL is a syntax error: CALL does not return a plan.
CREATE TABLE dumped (x INTEGER);
CREATE PROCEDURE explained(x INTEGER) MODIFIES SQL DATA INSERT INTO dumped (x) VALUES (x + 1);
EXPLAIN CALL explained(1);
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- error 42601: syntax error: Cannot EXPLAIN CALL

-- # The body can use the whole INSERT statement: DEFAULT VALUES, no column
-- # list, generated columns, identity columns and OVERRIDING.
CREATE TABLE fll (a INTEGER DEFAULT 7, b INTEGER GENERATED ALWAYS AS (a + 1));
CREATE PROCEDURE p_default() MODIFIES SQL DATA INSERT INTO fll DEFAULT VALUES;
CREATE PROCEDURE p_no_columns(x INTEGER) MODIFIES SQL DATA INSERT INTO fll VALUES (x, DEFAULT);
CREATE PROCEDURE p_generated_bad(x INTEGER) MODIFIES SQL DATA INSERT INTO fll (a, b) VALUES (x, x);
CREATE PROCEDURE p_dup(x INTEGER) MODIFIES SQL DATA INSERT INTO fll (a, a) VALUES (x, x);
CALL p_default();
CALL p_no_columns(10);
CREATE TABLE ident (id INTEGER GENERATED ALWAYS AS IDENTITY);
CREATE TABLE src (x INTEGER);
INSERT INTO src VALUES 3;
CREATE PROCEDURE p_ident_default() MODIFIES SQL DATA INSERT INTO ident (id) VALUES (DEFAULT);
CREATE PROCEDURE p_ident_bad(x INTEGER) MODIFIES SQL DATA INSERT INTO ident (id) VALUES (x);
CREATE PROCEDURE p_ident_user(x INTEGER) MODIFIES SQL DATA INSERT INTO ident (id) OVERRIDING USER VALUE VALUES (x);
CREATE PROCEDURE p_ident_query(x INTEGER) MODIFIES SQL DATA INSERT INTO ident (id) SELECT x FROM src;
CREATE PROCEDURE p_ident_system(x INTEGER) MODIFIES SQL DATA INSERT INTO ident (id) OVERRIDING SYSTEM VALUE VALUES (x);
CALL p_ident_default();
CALL p_ident_user(5);
SELECT * FROM fll ORDER BY a;
SELECT * FROM ident ORDER BY id;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 428C9: cannot assign a value other than DEFAULT to column B, which is GENERATED ALWAYS
-- error 42601: syntax error: column A is specified more than once
-- msg: CALL
-- msg: CALL
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE PROCEDURE 1
-- error 428C9: cannot assign a value other than DEFAULT to column ID, which is GENERATED ALWAYS
-- msg: CREATE PROCEDURE 1
-- error 428C9: cannot assign a value other than DEFAULT to column ID, which is GENERATED ALWAYS
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: CALL
-- A: 7 B: 8
-- A: 10 B: 11
-- ID: 3
-- ID: 4

-- # An INSERT into a view can omit the insert column list.
CREATE TABLE vb2 (x INTEGER);
CREATE VIEW vw2 AS SELECT x FROM vb2;
CREATE PROCEDURE p_vw2(x INTEGER) MODIFIES SQL DATA INSERT INTO vw2 VALUES (x);
CALL p_vw2(3);
SELECT * FROM vb2;
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- X: 3
