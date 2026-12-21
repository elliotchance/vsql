-- # A procedure is a schema object. CALL runs its body, which is a query, and
-- # returns the result. A parameter is a column of the procedure, which the
-- # body can use by its name or with the name of the procedure as the qualifier.
/* extensions V123-01 V201-01 */
/* flags */
CREATE PROCEDURE add_one(x INTEGER) CONTAINS SQL SELECT x + 1;
/* flags */
CALL add_one(1);
CALL add_one(10);
/* params 7 */
CALL add_one(?);
-- #flags T321, V123-01, V201-01
-- msg: CREATE PROCEDURE 1
-- #flags T321, V123-01
-- COL1: 2
-- #flags T321, V123-01
-- COL1: 11
-- #params CALL add_one(7.0e0)
-- #flags B031, B033, T321, V123-01
-- COL1: 8

/* extensions V123-01 V201-01 */
CREATE PROCEDURE qualified(x INTEGER) CONTAINS SQL SELECT qualified.x + 1, public.qualified.x + 2;
CALL qualified(1);
-- msg: CREATE PROCEDURE 1
-- COL1: 2 COL2: 3

-- # A column of the query hides a parameter with the same name, which is what
-- # the standard says (the parameter is in a scope around the query).
/* extensions V123-01 */
CREATE TABLE t (x INTEGER);
INSERT INTO t VALUES 5;
CREATE PROCEDURE shadow(x INTEGER) CONTAINS SQL SELECT x FROM t;
CREATE PROCEDURE shadow_where(x INTEGER) CONTAINS SQL SELECT count(*) FROM t WHERE x = shadow_where.x;
CALL shadow(99);
CALL shadow_where(5);
CALL shadow_where(6);
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- X: 5
-- COL1: 1
-- COL1: 0

-- # A parameter is visible in a subquery of the body.
/* extensions V123-01 V201-01 */
CREATE PROCEDURE nested(x INTEGER) CONTAINS SQL SELECT (SELECT x + 1), (SELECT (SELECT x + 2));
CALL nested(3);
-- msg: CREATE PROCEDURE 1
-- COL1: 4 COL2: 5

-- # A parameter can be a condition of HAVING.
/* extensions V123-01 */
CREATE TABLE lim (x INTEGER);
INSERT INTO lim VALUES 1;
INSERT INTO lim VALUES 2;
INSERT INTO lim VALUES 1;
CREATE PROCEDURE grouped(min_count INTEGER) CONTAINS SQL SELECT x FROM lim GROUP BY x HAVING count(*) > min_count;
CALL grouped(0);
CALL grouped(1);
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: CREATE PROCEDURE 1
-- X: 1
-- X: 2
-- X: 1

-- # A procedure can have no parameters, and its body can read a view.
/* extensions V123-01 V201-01 */
CREATE VIEW v AS SELECT 7 AS seven;
CREATE PROCEDURE seven() CONTAINS SQL SELECT seven FROM v;
CALL seven();
-- msg: CREATE VIEW 1
-- msg: CREATE PROCEDURE 1
-- SEVEN: 7

-- # The body resolves its names in the schema of the procedure, at CREATE and
-- # at CALL.
/* extensions V123-01 */
CREATE SCHEMA s;
CREATE TABLE s.u (y INTEGER);
INSERT INTO s.u VALUES 8;
SET SCHEMA 's';
CREATE PROCEDURE read_u() CONTAINS SQL SELECT y FROM u;
SET SCHEMA 'PUBLIC';
CALL s.read_u();
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: SET SCHEMA 1
-- msg: CREATE PROCEDURE 1
-- msg: SET SCHEMA 1
-- Y: 8

-- # A procedure and a function share their names in a schema.
/* extensions V123-01 V201-01 */
CREATE PROCEDURE dup(x INTEGER) CONTAINS SQL SELECT x;
CREATE FUNCTION dup(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE PROCEDURE dup(x INTEGER) CONTAINS SQL SELECT x;
DROP PROCEDURE dup RESTRICT;
DROP PROCEDURE dup RESTRICT;
-- msg: CREATE PROCEDURE 1
-- error 42723: duplicate routine: ":memory:".PUBLIC.DUP
-- error 42723: duplicate routine: ":memory:".PUBLIC.DUP
-- msg: DROP PROCEDURE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.DUP

-- # CALL checks the number and the types of the arguments.
/* extensions V123-01 V201-01 */
CREATE PROCEDURE needs_two(x INTEGER, y INTEGER) CONTAINS SQL SELECT x + y;
CALL needs_two(1);
CALL needs_two(1, 2, 3);
CALL needs_two('a', 2);
CALL does_not_exist();
CALL needs_two(1, 2);
-- msg: CREATE PROCEDURE 1
-- error 42883: ":memory:".PUBLIC.NEEDS_TWO has 1 argument but needs 2 parameters
-- error 42883: ":memory:".PUBLIC.NEEDS_TWO has 3 arguments but needs 2 parameters
-- error 42846: cannot coerce CHARACTER(1) to INTEGER
-- error 42883: procedure does not exist: ":memory:".PUBLIC.DOES_NOT_EXIST
-- COL1: 3

-- # Only IN parameters are supported.
/* extensions V123-01 V201-01 */
CREATE PROCEDURE out_param(OUT x INTEGER) CONTAINS SQL SELECT 1;
CREATE PROCEDURE in_param(IN x INTEGER) CONTAINS SQL SELECT x;
CREATE PROCEDURE unnamed(INTEGER) CONTAINS SQL SELECT 1;
-- error 0A000: OUT and INOUT parameters are not supported
-- msg: CREATE PROCEDURE 1
-- error 42601: syntax error: parameter 1 of a procedure needs a name

-- # A procedure cannot have a dynamic parameter in its body, and a parameter
-- # of the body is not a dynamic parameter of the CALL.
/* extensions V123-01 V201-01 */
CREATE PROCEDURE body_param(x INTEGER) CONTAINS SQL SELECT ? + x;
-- error 42601: syntax error: a procedure can't contain a parameter

-- # The ROUTINES and PARAMETERS views have the procedure.
/* extensions V123-01 V201-01 */
CREATE PROCEDURE rp(x INTEGER, y CHARACTER VARYING(10)) CONTAINS SQL SELECT x;
SELECT ROUTINE_NAME, ROUTINE_TYPE, ROUTINE_BODY, DATA_TYPE, IS_DETERMINISTIC, SQL_DATA_ACCESS, MAX_DYNAMIC_RESULT_SETS
	FROM INFORMATION_SCHEMA.ROUTINES WHERE ROUTINE_TYPE = 'PROCEDURE';
SELECT SPECIFIC_SCHEMA, SPECIFIC_NAME, ORDINAL_POSITION, PARAMETER_MODE, PARAMETER_NAME
	FROM INFORMATION_SCHEMA.PARAMETERS WHERE SPECIFIC_NAME = 'RP_1' ORDER BY ORDINAL_POSITION;
-- msg: CREATE PROCEDURE 1
-- ROUTINE_NAME: RP ROUTINE_TYPE: PROCEDURE ROUTINE_BODY: SQL DATA_TYPE: NULL IS_DETERMINISTIC: NO SQL_DATA_ACCESS: CONTAINS SQL MAX_DYNAMIC_RESULT_SETS: 0
-- SPECIFIC_SCHEMA: PUBLIC SPECIFIC_NAME: RP_1 ORDINAL_POSITION: 1 PARAMETER_MODE: IN PARAMETER_NAME: X
-- SPECIFIC_SCHEMA: PUBLIC SPECIFIC_NAME: RP_1 ORDINAL_POSITION: 2 PARAMETER_MODE: IN PARAMETER_NAME: Y

-- # DYNAMIC RESULT SETS 1 is the <returned result sets characteristic>
-- # (Feature T471). It is 0 without one.
/* extensions V123-01 V201-01 */
CREATE PROCEDURE one_result(x INTEGER) CONTAINS SQL DYNAMIC RESULT SETS 1 SELECT x + 1;
CALL one_result(1);
CREATE PROCEDURE two_results(x INTEGER) CONTAINS SQL DYNAMIC RESULT SETS 2 SELECT x + 1;
CREATE FUNCTION a_function(x INTEGER) RETURNS INTEGER CONTAINS SQL DYNAMIC RESULT SETS 1 RETURN x;
CREATE FUNCTION an_external(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL DYNAMIC RESULT SETS 1 EXTERNAL;
SELECT ROUTINE_NAME, MAX_DYNAMIC_RESULT_SETS FROM INFORMATION_SCHEMA.ROUTINES WHERE ROUTINE_NAME = 'ONE_RESULT';
-- msg: CREATE PROCEDURE 1
-- COL1: 2
-- error 0A000: only DYNAMIC RESULT SETS 1 is supported
-- error 42601: syntax error: a function cannot have a <returned result sets characteristic>
-- error 42601: syntax error: a function cannot have a <returned result sets characteristic>
-- ROUTINE_NAME: ONE_RESULT MAX_DYNAMIC_RESULT_SETS: 1

-- # A table that a procedure reads cannot be dropped with RESTRICT, and
-- # CASCADE drops the procedure too.
/* extensions V123-01 */
CREATE TABLE dep (x INTEGER);
CREATE PROCEDURE reads_dep() CONTAINS SQL SELECT * FROM dep;
DROP TABLE dep RESTRICT;
DROP TABLE dep CASCADE;
CALL reads_dep();
-- msg: CREATE TABLE 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.DEP
-- msg: DROP TABLE 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.READS_DEP

-- # A function that a procedure calls cannot be dropped with RESTRICT, and
-- # CASCADE drops the procedure too.
CREATE FUNCTION df() RETURNS INTEGER CONTAINS SQL RETURN 1;
/* extensions V123-01 V201-01 */
CREATE PROCEDURE calls_df() CONTAINS SQL SELECT df();
DROP FUNCTION df RESTRICT;
DROP FUNCTION df CASCADE;
CALL calls_df();
-- msg: CREATE FUNCTION 1
-- msg: CREATE PROCEDURE 1
-- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.DF
-- msg: DROP FUNCTION 1
-- error 42883: procedure does not exist: ":memory:".PUBLIC.CALLS_DF

-- # The dump has the procedure, and loading the dump creates it again.
/* extensions V123-01 V201-01 */
CREATE PROCEDURE dumped(x INTEGER) CONTAINS SQL SELECT x * 2;
CALL dumped(4);
/* out */
/* in */
CALL dumped(5);
-- msg: CREATE PROCEDURE 1
-- COL1: 8
-- #out CREATE PROCEDURE "PUBLIC"."DUMPED"("X" INTEGER) CONTAINS SQL SELECT x * 2;
-- COL1: 10

-- # EXPLAIN CALL describes the plan of the body.
/* extensions V123-01 V201-01 */
CREATE PROCEDURE explained(x INTEGER) CONTAINS SQL SELECT x + 1;
EXPLAIN CALL explained(1);
-- msg: CREATE PROCEDURE 1
-- STEP: 1 DESCRIPTION: Make one row without columns
-- STEP: 2 DESCRIPTION: Calculate COL1 from step 1

-- # The returned result sets characteristic is flagged with T471.
/* extensions V123-01 V201-01 */
/* flags */
CREATE PROCEDURE one_result(x INTEGER) CONTAINS SQL DYNAMIC RESULT SETS 1 SELECT x + 1;
-- #flags T321, T471, V123-01, V201-01
-- msg: CREATE PROCEDURE 1
