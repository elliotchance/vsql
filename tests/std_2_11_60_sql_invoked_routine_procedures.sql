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

-- # The mode of a parameter is IN, OUT or INOUT. Without a mode, it is IN.
CREATE TABLE dst (x INTEGER);
CREATE PROCEDURE out_param(OUT x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE inout_param(INOUT x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE in_param(IN x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE unnamed(INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (1);
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 42601: syntax error: parameter 1 of a procedure needs a name

-- # A procedure cannot have a dynamic parameter in its body, and a parameter
-- # of the CALL is not a dynamic parameter of the body.
CREATE TABLE dst (x INTEGER);
CREATE PROCEDURE body_param(x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (?);
-- msg: CREATE TABLE 1
-- error 42601: syntax error: a procedure can't contain a parameter

-- # The body is an INSERT, which changes SQL-data, so the SQL-data access
-- # indication must be MODIFIES SQL DATA. A query without INTO cannot be a body.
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
-- error 42601: syntax error: unexpected end of statement at line 1, column 66 near "SQL DATA SELECT x"

-- # CREATE PROCEDURE checks the target table, its columns and the types of the
-- # values, without inserting anything.
CREATE TABLE typed (x INTEGER, s VARCHAR(10));
CREATE PROCEDURE bad_table(x INTEGER) MODIFIES SQL DATA INSERT INTO no_such_table (x) VALUES (x);
CREATE PROCEDURE bad_column(x INTEGER) MODIFIES SQL DATA INSERT INTO typed (nope) VALUES (x);
CREATE PROCEDURE bad_type(x INTEGER) MODIFIES SQL DATA INSERT INTO typed (s) VALUES (UPPER(x));
CREATE PROCEDURE bad_assign(x INTEGER) MODIFIES SQL DATA INSERT INTO typed (s) VALUES (x);
CREATE PROCEDURE bad_degree(x INTEGER) MODIFIES SQL DATA INSERT INTO typed (x, s) VALUES (x);
CREATE PROCEDURE checked_body(x INTEGER) MODIFIES SQL DATA INSERT INTO typed (x) VALUES (x);
SELECT COUNT(*) FROM typed;
-- msg: CREATE TABLE 1
-- error 42P01: no such table: ":memory:".PUBLIC.NO_SUCH_TABLE
-- error 42703: no such column: NOPE
-- error 42883: function does not exist: UPPER(INTEGER)
-- error 42846: cannot coerce INTEGER to CHARACTER VARYING(10)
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
-- ID: 1
-- ID: 2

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

-- # A procedure with a CAST to a domain prevents DROP DOMAIN. DROP SCHEMA drops
-- # its procedures before its domains.
CREATE SCHEMA ds;
CREATE DOMAIN ds.d AS INTEGER;
CREATE TABLE ds.t (x INTEGER);
CREATE PROCEDURE ds.casts(x VARCHAR(10)) MODIFIES SQL DATA INSERT INTO t (x) VALUES (CAST(x AS d));
CALL ds.casts('12');
SELECT * FROM ds.t;
DROP DOMAIN ds.d CASCADE;
DROP SCHEMA ds RESTRICT;
DROP SCHEMA ds CASCADE;
-- msg: CREATE SCHEMA 1
-- msg: CREATE DOMAIN 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- X: 12
-- error 2BP01: dependent objects still exist on domain ":memory:".DS.D: procedure ":memory:".DS.CASTS
-- error 2BP01: dependent objects still exist on DS
-- msg: DROP SCHEMA 1

-- # DROP SCHEMA also drops a procedure of a different schema that uses one of
-- # its tables.
CREATE SCHEMA other;
CREATE TABLE other.t (x INTEGER);
CREATE PROCEDURE uses_other() MODIFIES SQL DATA INSERT INTO other.t (x) VALUES (1);
DROP SCHEMA other CASCADE;
CALL uses_other();
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: DROP SCHEMA 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.USES_OTHER

-- # A procedure cannot have the name of a temporary function. The body of a
-- # procedure does not use temporary objects, because the procedure is
-- # permanent.
/* extensions V103-04 V122-02 */
CREATE TABLE dst (x INTEGER);
CREATE TEMPORARY FUNCTION tf() RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE PROCEDURE tf() MODIFIES SQL DATA INSERT INTO dst (x) VALUES (1);
DROP PROCEDURE tf RESTRICT;
CREATE PROCEDURE p() MODIFIES SQL DATA INSERT INTO dst (x) VALUES (2);
CREATE TEMPORARY FUNCTION p() RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE TEMPORARY TABLE tt (x INTEGER);
CREATE PROCEDURE uses_tt() MODIFIES SQL DATA INSERT INTO tt (x) VALUES (1);
CREATE PROCEDURE uses_tf() MODIFIES SQL DATA INSERT INTO dst (x) VALUES (tf());
-- msg: CREATE TABLE 1
-- msg: CREATE FUNCTION 1
-- error 42723: duplicate routine: ":memory:".PUBLIC.TF
-- error 42883: procedure does not exist: ":memory:".PUBLIC.TF
-- msg: CREATE PROCEDURE 1
-- error 42723: duplicate routine: ":memory:".PUBLIC.P
-- msg: CREATE TABLE 1
-- error 42P01: no such table: ":memory:".PUBLIC.TT
-- error 42883: function does not exist: TF()

-- # CREATE PROCEDURE does not evaluate the body. Thus, a body that fails for
-- # some values is valid, and the error is in the CALL.
CREATE TABLE r (x INTEGER, s VARCHAR(3));
CREATE PROCEDURE divides(x INTEGER) MODIFIES SQL DATA INSERT INTO r (x) VALUES (COALESCE(x, 1 / 0));
CREATE PROCEDURE too_long() MODIFIES SQL DATA INSERT INTO r (s) VALUES ('long');
CREATE PROCEDURE null_argument(x INTEGER) MODIFIES SQL DATA INSERT INTO r (x) VALUES (x);
CALL divides(1);
CALL divides(CAST(NULL AS INTEGER));
CALL too_long();
CALL null_argument(CAST(NULL AS INTEGER));
SELECT x FROM r;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- error 22012: division by zero
-- error 22001: string data right truncation for CHARACTER VARYING(3)
-- msg: CALL
-- X: 1
-- X: NULL

-- # A table that has a procedure cannot be dropped with RESTRICT, also when a
-- # CALL of the procedure is an error now (the subquery has two rows).
CREATE TABLE r (x INTEGER);
CREATE PROCEDURE reads_r() MODIFIES SQL DATA INSERT INTO r (x) VALUES ((SELECT x FROM r));
INSERT INTO r VALUES 1, 2;
CALL reads_r();
DROP TABLE r RESTRICT;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: INSERT 2
-- error 21000: cardinality violation: more than one row returned by a subquery used as an expression
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.R

-- # A DROP finds the procedures that use the table, but it does not take a value
-- # of the identity column.
CREATE TABLE ident (id INTEGER GENERATED ALWAYS AS IDENTITY, x INTEGER);
CREATE PROCEDURE add_ident(x INTEGER) MODIFIES SQL DATA INSERT INTO ident (id, x) VALUES (DEFAULT, x);
CREATE TABLE other (x INTEGER);
DROP TABLE other CASCADE;
CALL add_ident(7);
SELECT * FROM ident;
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE TABLE 1
-- msg: DROP TABLE 1
-- msg: CALL
-- ID: 1 X: 7

-- # A rights clause is after the characteristics. DEFINER is implicit.
CREATE TABLE dst (x INTEGER);
/* flags */
CREATE PROCEDURE invoker(x INTEGER) MODIFIES SQL DATA SQL SECURITY INVOKER INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE definer(x INTEGER) MODIFIES SQL DATA SQL SECURITY DEFINER INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE implicit(x INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
CREATE PROCEDURE bad(x INTEGER) SQL SECURITY INVOKER MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
CALL invoker(1);
SELECT ROUTINE_NAME, SECURITY_TYPE, ROUTINE_DEFINITION, CREATED FROM INFORMATION_SCHEMA.ROUTINES
  WHERE ROUTINE_TYPE = 'PROCEDURE' ORDER BY ROUTINE_NAME;
/* out */
-- #flags
-- msg: CREATE TABLE 1
-- #flags T321, T324
-- msg: CREATE PROCEDURE 1
-- #flags T321, T324
-- msg: CREATE PROCEDURE 1
-- #flags T321
-- msg: CREATE PROCEDURE 1
-- error 42601: syntax error: unexpected MODIFIES at line 1, column 54 near "SQL SECURITY INVOKER MODIFIES SQL"
-- #flags T321
-- msg: CALL
-- #flags F391, T011
-- ROUTINE_NAME: DEFINER SECURITY_TYPE: DEFINER ROUTINE_DEFINITION: INSERT INTO dst (x) VALUES (x) CREATED: NULL
-- ROUTINE_NAME: IMPLICIT SECURITY_TYPE: DEFINER ROUTINE_DEFINITION: INSERT INTO dst (x) VALUES (x) CREATED: NULL
-- ROUTINE_NAME: INVOKER SECURITY_TYPE: INVOKER ROUTINE_DEFINITION: INSERT INTO dst (x) VALUES (x) CREATED: NULL
-- #out CREATE TABLE "PUBLIC"."DST" (
-- #out   "X" INTEGER
-- #out );
-- #out INSERT INTO "PUBLIC"."DST" ("X") VALUES (1);
-- #out CREATE PROCEDURE "PUBLIC"."DEFINER"("X" INTEGER) MODIFIES SQL DATA SQL SECURITY DEFINER INSERT INTO dst (x) VALUES (x);
-- #out CREATE PROCEDURE "PUBLIC"."IMPLICIT"("X" INTEGER) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (x);
-- #out CREATE PROCEDURE "PUBLIC"."INVOKER"("X" INTEGER) MODIFIES SQL DATA SQL SECURITY INVOKER INSERT INTO dst (x) VALUES (x);

-- # ROLLBACK and ROLLBACK TO SAVEPOINT remove a procedure, or put it back.
CREATE TABLE dst (x INTEGER);
START TRANSACTION;
CREATE PROCEDURE p() MODIFIES SQL DATA INSERT INTO dst (x) VALUES (1);
SAVEPOINT a;
DROP PROCEDURE p RESTRICT;
ROLLBACK TO SAVEPOINT a;
CALL p();
ROLLBACK;
CALL p();
SELECT COUNT(*) FROM dst;
-- msg: CREATE TABLE 1
-- msg: START TRANSACTION
-- msg: CREATE PROCEDURE 1
-- msg: SAVEPOINT
-- msg: DROP PROCEDURE 1
-- msg: ROLLBACK
-- msg: CALL
-- msg: ROLLBACK
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P
-- COL1: 0

-- # NEXT VALUE FOR is not supported in a procedure.
CREATE SEQUENCE seq;
CREATE TABLE dst (x INTEGER);
CREATE PROCEDURE p() MODIFIES SQL DATA INSERT INTO dst (x) VALUES (NEXT VALUE FOR seq);
-- msg: CREATE SEQUENCE 1
-- msg: CREATE TABLE 1
-- error 42601: syntax error: NEXT VALUE FOR cannot be used in a procedure

-- # A collation that a procedure uses cannot be dropped with RESTRICT, and
-- # CASCADE drops the procedure too.
CREATE COLLATION c FOR utf8 FROM ucs_basic_ci;
CREATE TABLE dst (x VARCHAR(10));
CREATE PROCEDURE p(x VARCHAR(10)) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (CASE WHEN x COLLATE public.c = 'A' THEN 'y' ELSE 'n' END);
DROP COLLATION c RESTRICT;
DROP COLLATION c CASCADE;
CALL p('a');
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on PUBLIC.C
-- msg: DROP COLLATION 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P

-- # A procedure that uses a character set or a translation prevents a DROP of it.
CREATE SCHEMA cs;
CREATE CHARACTER SET cs.names AS GET UTF8;
CREATE TRANSLATION cs.up FOR UTF8 TO UTF8 FROM uppercase;
CREATE TABLE dst (x VARCHAR(10));
CREATE PROCEDURE in_set(x VARCHAR(10) CHARACTER SET cs.names) MODIFIES SQL DATA INSERT INTO dst (x) VALUES ('a');
CREATE PROCEDURE translates(x VARCHAR(10)) MODIFIES SQL DATA INSERT INTO dst (x) VALUES (TRANSLATE(x USING cs.up));
DROP CHARACTER SET cs.names;
DROP TRANSLATION cs.up;
DROP PROCEDURE in_set RESTRICT;
DROP PROCEDURE translates RESTRICT;
DROP SCHEMA cs CASCADE;
-- msg: CREATE SCHEMA 1
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TRANSLATION 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on character set ":memory:".CS.NAMES: procedure ":memory:".PUBLIC.IN_SET
-- error 2BP01: dependent objects still exist on translation ":memory:".CS.UP: procedure ":memory:".PUBLIC.TRANSLATES
-- msg: DROP PROCEDURE 1
-- msg: DROP PROCEDURE 1
-- msg: DROP SCHEMA 1

-- # The body can use a user-defined cast (S211), also an AS ASSIGNMENT cast that
-- # is implicit. Then the procedure depends on the cast.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
CREATE TABLE t (x INTEGER);
CREATE PROCEDURE p1(v VARCHAR(10)) MODIFIES SQL DATA INSERT INTO t (x) VALUES (v);
CREATE PROCEDURE p2(v VARCHAR(10)) MODIFIES SQL DATA INSERT INTO t (x) SELECT v FROM (VALUES 1) AS y (z);
CREATE PROCEDURE p3(v VARCHAR(10)) MODIFIES SQL DATA INSERT INTO t (x) VALUES (CAST(v AS INTEGER) + 1);
CREATE PROCEDURE p4(v INTEGER) MODIFIES SQL DATA INSERT INTO t (x) VALUES (v);
CALL p1('abc');
CALL p2('abcd');
CALL p3('abcd');
SELECT * FROM t;
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP PROCEDURE p1 RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
CALL p2('abcd');
CALL p3('abcd');
CALL p4(9);
CREATE PROCEDURE p5(v VARCHAR(10)) MODIFIES SQL DATA INSERT INTO t (x) VALUES (v);
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- msg: CALL
-- msg: CALL
-- X: 3
-- X: 4
-- X: 5
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: procedure ":memory:".PUBLIC.P1
-- msg: DROP PROCEDURE 1
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: procedure ":memory:".PUBLIC.P2
-- msg: DROP CAST 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P2
-- error 42883: procedure does not exist: ":memory:".PUBLIC.P3
-- msg: CALL
-- error 42846: cannot coerce CHARACTER VARYING(10) to INTEGER

-- # A procedure does not use a temporary cast (V121-02), because another
-- # connection can also call the procedure.
/* extensions V121-01 V121-02 */
CREATE TEMPORARY CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
CREATE TABLE t (x INTEGER);
INSERT INTO t (x) VALUES ('abc');
CREATE PROCEDURE p1(v VARCHAR(10)) MODIFIES SQL DATA INSERT INTO t (x) VALUES (v);
SELECT * FROM t;
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 42846: cannot coerce CHARACTER VARYING(10) to INTEGER
-- X: 3
