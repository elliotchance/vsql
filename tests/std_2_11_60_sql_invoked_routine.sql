-- # An "external_function" directive registers a CREATE FUNCTION, whose result
-- # is the number of arguments that are NULL (see docs/testing.rst).
/* external_function CREATE FUNCTION count_nulls(x INTEGER, y INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
VALUES count_nulls(1, 2), count_nulls(1, CAST(NULL AS INTEGER)), count_nulls(CAST(NULL AS INTEGER), CAST(NULL AS INTEGER));
-- COL1: 0
-- COL1: 1
-- COL1: 2

-- # CALLED ON NULL INPUT is the default, and RETURNS NULL ON NULL INPUT doesn't
-- # call the function when an argument is NULL.
/* external_function CREATE FUNCTION always_called(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL CALLED ON NULL INPUT EXTERNAL */
/* external_function CREATE FUNCTION not_called(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL RETURNS NULL ON NULL INPUT EXTERNAL */
VALUES ROW(always_called(CAST(NULL AS INTEGER)), not_called(CAST(NULL AS INTEGER)), not_called(1));
-- COL1: 1 COL2: NULL COL3: 0

-- # A function is a routine of the VSQL schema, and the characteristics can be
-- # in any order.
/* external_function CREATE FUNCTION vsql.qualified() RETURNS INTEGER NO SQL NOT DETERMINISTIC LANGUAGE C EXTERNAL */
VALUES ROW(qualified(), vsql.qualified());
-- COL1: 0 COL2: 0

-- # A function with no parameters can return an exact numeric type.
/* external_function CREATE FUNCTION no_args_numeric() RETURNS NUMERIC(5, 2) LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION no_args_decimal() RETURNS DECIMAL(5, 2) LANGUAGE C NO SQL EXTERNAL */
VALUES ROW(no_args_numeric(), no_args_decimal());
-- COL1: 0.00 COL2: 0.00

-- # The parameters don't need names.
/* external_function CREATE FUNCTION unnamed(INTEGER, VARCHAR(10)) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
VALUES unnamed(1, CAST(NULL AS VARCHAR(10)));
-- COL1: 1

-- # A character string can be passed to a CHARACTER LARGE OBJECT parameter,
-- # and a binary string to a BINARY LARGE OBJECT parameter.
/* external_function CREATE FUNCTION lobs(CLOB, BLOB) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
VALUES lobs('xyz', X'0304'), lobs(CAST('xyz' AS VARCHAR(10)), CAST(NULL AS VARBINARY(5)));
-- COL1: 0
-- COL1: 1

-- # A parameter can be an interval, with its qualifier and precisions (the
-- # leading field precision is 2 when it isn't given).
/* external_function CREATE FUNCTION intervals(x INTERVAL YEAR TO MONTH, y INTERVAL DAY(2) TO SECOND(3), z INTERVAL HOUR) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
VALUES intervals(INTERVAL '1-2' YEAR TO MONTH, CAST(NULL AS INTERVAL DAY TO SECOND), INTERVAL '3' HOUR);
-- COL1: 1
SELECT ordinal_position, data_type, interval_type, interval_precision, datetime_precision FROM information_schema.parameters WHERE specific_name LIKE 'INTERVALS%' ORDER BY ordinal_position;
-- ORDINAL_POSITION: 1 DATA_TYPE: INTERVAL INTERVAL_TYPE: YEAR TO MONTH INTERVAL_PRECISION: 2 DATETIME_PRECISION: 0
-- ORDINAL_POSITION: 2 DATA_TYPE: INTERVAL INTERVAL_TYPE: DAY TO SECOND INTERVAL_PRECISION: 2 DATETIME_PRECISION: 3
-- ORDINAL_POSITION: 3 DATA_TYPE: INTERVAL INTERVAL_TYPE: HOUR INTERVAL_PRECISION: 2 DATETIME_PRECISION: 0

-- # The routines view describes the CREATE FUNCTION.
/* external_function CREATE FUNCTION named(x INTEGER) RETURNS INTEGER LANGUAGE C PARAMETER STYLE SQL NO SQL RETURNS NULL ON NULL INPUT EXTERNAL NAME c_named */
/* external_function CREATE FUNCTION quoted(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL NAME 'quoted_fn' PARAMETER STYLE SQL EXTERNAL SECURITY DEFINER */
/* external_function CREATE FUNCTION invoker(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL EXTERNAL SECURITY INVOKER */
/* external_function CREATE FUNCTION implementation(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL EXTERNAL SECURITY IMPLEMENTATION DEFINED */
SELECT routine_name, external_name, external_language, parameter_style, sql_data_access, is_null_call FROM information_schema.routines WHERE routine_name IN ('NAMED', 'QUOTED', 'INVOKER', 'IMPLEMENTATION') ORDER BY routine_name;
-- ROUTINE_NAME: IMPLEMENTATION EXTERNAL_NAME: IMPLEMENTATION EXTERNAL_LANGUAGE: C PARAMETER_STYLE: SQL SQL_DATA_ACCESS: NO SQL IS_NULL_CALL: NO
-- ROUTINE_NAME: INVOKER EXTERNAL_NAME: INVOKER EXTERNAL_LANGUAGE: C PARAMETER_STYLE: SQL SQL_DATA_ACCESS: NO SQL IS_NULL_CALL: NO
-- ROUTINE_NAME: NAMED EXTERNAL_NAME: C_NAMED EXTERNAL_LANGUAGE: C PARAMETER_STYLE: SQL SQL_DATA_ACCESS: NO SQL IS_NULL_CALL: YES
-- ROUTINE_NAME: QUOTED EXTERNAL_NAME: quoted_fn EXTERNAL_LANGUAGE: C PARAMETER_STYLE: SQL SQL_DATA_ACCESS: NO SQL IS_NULL_CALL: NO

-- # A function with the same name and parameter types can't be registered
-- # twice.
/* external_function CREATE FUNCTION twice(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION twice(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL */
-- error 42723: duplicate function: TWICE(INTEGER)

-- # Only a CREATE FUNCTION can be registered.
/* external_function CREATE TABLE t (x INTEGER) */
-- error 42601: syntax error: must provide a CREATE FUNCTION statement

-- # CREATE FUNCTION can't be run as a statement, since there's no C function.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL;
-- error 0A000: CREATE FUNCTION can only register a C function, see VSQLCreateFunction

-- # LANGUAGE C is Feature B122, and EXTERNAL SECURITY is T323.
/* flags */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL EXTERNAL SECURITY DEFINER;
-- #flags B122, T323
-- error 0A000: CREATE FUNCTION can only register a C function, see VSQLCreateFunction

EXPLAIN CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL;
-- error 42601: syntax error: Cannot EXPLAIN CREATE FUNCTION

-- # Each characteristic can only be given once.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C LANGUAGE C NO SQL EXTERNAL;
-- error 42601: syntax error: CREATE FUNCTION can only have one <language clause>

CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C PARAMETER STYLE SQL NO SQL EXTERNAL PARAMETER STYLE SQL;
-- error 42601: syntax error: CREATE FUNCTION can only have one <parameter style clause>

CREATE FUNCTION f(x INTEGER, x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL;
-- error 42601: syntax error: CREATE FUNCTION has more than one parameter named X

-- # Without a LANGUAGE it's LANGUAGE SQL, which can't be EXTERNAL.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER NO SQL EXTERNAL;
-- error 42601: syntax error: an EXTERNAL function must have a LANGUAGE other than SQL, such as LANGUAGE C

CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL EXTERNAL;
-- error 42601: syntax error: an EXTERNAL function must have a LANGUAGE other than SQL, such as LANGUAGE C

-- # Only C is supported.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE ADA NO SQL EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE COBOL NO SQL EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE FORTRAN NO SQL EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE M NO SQL EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE MUMPS NO SQL EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE PASCAL NO SQL EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE PLI NO SQL EXTERNAL;
-- error 0A000: LANGUAGE ADA is not supported, only LANGUAGE C
-- error 0A000: LANGUAGE COBOL is not supported, only LANGUAGE C
-- error 0A000: LANGUAGE FORTRAN is not supported, only LANGUAGE C
-- error 0A000: LANGUAGE M is not supported, only LANGUAGE C
-- error 0A000: LANGUAGE MUMPS is not supported, only LANGUAGE C
-- error 0A000: LANGUAGE PASCAL is not supported, only LANGUAGE C
-- error 0A000: LANGUAGE PLI is not supported, only LANGUAGE C

-- # The SQL-data access must be given, and the C function can't use the
-- # database.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C EXTERNAL;
-- error 42601: syntax error: CREATE FUNCTION must have an <SQL-data access indication>, such as NO SQL

CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C CONTAINS SQL EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C READS SQL DATA EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C MODIFIES SQL DATA EXTERNAL;
-- error 0A000: CONTAINS SQL is not supported for an EXTERNAL function, only NO SQL
-- error 0A000: READS SQL DATA is not supported for an EXTERNAL function, only NO SQL
-- error 0A000: MODIFIES SQL DATA is not supported for an EXTERNAL function, only NO SQL

-- # The other characteristics that aren't supported.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL PARAMETER STYLE GENERAL;
-- error 0A000: PARAMETER STYLE GENERAL is not supported, only PARAMETER STYLE SQL

CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL SPECIFIC f_1 EXTERNAL;
-- error 0A000: SPECIFIC is not supported for CREATE FUNCTION

CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL DETERMINISTIC EXTERNAL;
-- error 0A000: DETERMINISTIC is not supported for CREATE FUNCTION

CREATE FUNCTION public.f(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL;
-- error 0A000: a function can only be in the VSQL schema

-- # CONTAINS SQL, a parameter mode and a parameter default aren't supported.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE SQL CONTAINS SQL RETURN x;
-- error 0A000: CONTAINS SQL is not supported for a function with an SQL body, only NO SQL

CREATE FUNCTION f(IN x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL;
-- error 42601: syntax error: unexpected IN at line 1, column 19 near "FUNCTION f(IN x"

CREATE FUNCTION f(x INTEGER DEFAULT 1) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL;
-- error 42601: syntax error: unexpected DEFAULT at line 1, column 29 near "(x INTEGER DEFAULT 1", expecting "," or ")"
-- # CREATE FUNCTION defines an SQL function, which can be called, and DROP
-- # FUNCTION drops it.

CREATE FUNCTION add_one(x INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN x + 1;
VALUES add_one(1);
VALUES add_one(1 + 1);
DROP FUNCTION add_one;
VALUES add_one(1);
-- msg: CREATE FUNCTION 1
-- COL1: 2
-- COL1: 3
-- msg: DROP FUNCTION 1
-- error 42883: function does not exist: ADD_ONE(INTEGER)

-- # Two functions can have parameters, and a parameter is used once even if
-- # the body uses it more than once.

CREATE FUNCTION add_all(a INTEGER, b INTEGER) RETURNS INTEGER
  LANGUAGE SQL NO SQL RETURN a + b * a;
VALUES add_all(2, 3);
-- msg: CREATE FUNCTION 1
-- COL1: 8

-- # A function is a schema object: it is in the dump, in the ROUTINES view, and
-- # a DROP SCHEMA drops it.

CREATE SCHEMA s;
CREATE FUNCTION s.twice(n INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN n * 2;
SELECT routine_schema, routine_name, routine_type, routine_body, data_type
FROM information_schema.routines WHERE routine_schema = 'S';
SELECT COUNT(*) FROM information_schema.parameters WHERE specific_schema = 'S';
DROP SCHEMA s RESTRICT;
DROP SCHEMA s CASCADE;
SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema = 'S';
-- msg: CREATE SCHEMA 1
-- msg: CREATE FUNCTION 1
-- ROUTINE_SCHEMA: S ROUTINE_NAME: TWICE ROUTINE_TYPE: FUNCTION ROUTINE_BODY: SQL DATA_TYPE: INTEGER
-- COL1: 1
-- error 2BP01: dependent objects still exist on S
-- msg: DROP SCHEMA 1
-- COL1: 0

-- # The dump has the SQL functions before the tables that use them.

CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN x + 1;
CREATE TABLE t (x INTEGER, y INTEGER, CHECK (f(x) > 0));
INSERT INTO t (x) VALUES (1);
/* out */
/* in */
SELECT * FROM t;
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- #out CREATE FUNCTION "PUBLIC"."F"("X" INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN X + 1;
-- #out CREATE TABLE "PUBLIC"."T" (
-- #out   "X" INTEGER,
-- #out   "Y" INTEGER,
-- #out   CHECK (F(X) > 0)
-- #out );
-- #out INSERT INTO "PUBLIC"."T" ("X", "Y") VALUES (1, NULL);
-- X: 1 Y: NULL

-- # A view that uses a function depends on it: DROP FUNCTION RESTRICT fails,
-- # and CASCADE drops the view.

CREATE FUNCTION g(x INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN x * 10;
CREATE VIEW v AS SELECT g(x) AS y FROM (VALUES 1) AS t (x);
SELECT * FROM v;
DROP FUNCTION g;
DROP FUNCTION g CASCADE;
SELECT * FROM v;
-- msg: CREATE FUNCTION 1
-- msg: CREATE VIEW 1
-- Y: 10
-- error 2BP01: dependent objects still exist on FUNCTION ":memory:".PUBLIC.G is used by PUBLIC.V
-- msg: DROP FUNCTION 1
-- error 42P01: no such table: ":memory:".PUBLIC.V

-- # A ROLLBACK removes a function that the transaction created.

START TRANSACTION;
CREATE FUNCTION h(x INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN x;
ROLLBACK;
SELECT COUNT(*) FROM information_schema.routines WHERE routine_name = 'H';
-- msg: START TRANSACTION
-- msg: CREATE FUNCTION 1
-- msg: ROLLBACK
-- COL1: 0

-- # Errors of CREATE FUNCTION, DROP FUNCTION and the invocation.

CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN x;
CREATE FUNCTION f(x VARCHAR(5)) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN 1;
CREATE FUNCTION g(x INTEGER) RETURNS VARCHAR(5) LANGUAGE SQL NO SQL RETURN x;
CREATE FUNCTION h(x INTEGER) RETURNS INTEGER LANGUAGE SQL RETURN x;
CREATE FUNCTION i(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL RETURN x;
CREATE FUNCTION j(x INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN y;
CREATE FUNCTION k(x INTEGER, x INTEGER) RETURNS INTEGER LANGUAGE SQL NO SQL RETURN x;
VALUES f('a');
VALUES f(1, 2);
DROP FUNCTION f(VARCHAR(5));
DROP FUNCTION missing;
-- msg: CREATE FUNCTION 1
-- error 42723: duplicate function: ":memory:".PUBLIC.F
-- error 42723: duplicate function: ":memory:".PUBLIC.F
-- error 42846: cannot coerce INTEGER to CHARACTER VARYING(5)
-- error 0A000: CONTAINS SQL is not supported for a function with an SQL body, only NO SQL
-- error 42601: syntax error: a function with an SQL body must be LANGUAGE SQL
-- error 42703: no such column: ":memory:".PUBLIC.Y
-- error 42601: syntax error: CREATE FUNCTION has more than one parameter named X
-- error 42846: cannot coerce CHARACTER(1) to INTEGER
-- error 42883: function does not exist: F(INTEGER, INTEGER)
-- error 42704: no such function: ":memory:".PUBLIC.F
-- error 42704: no such function: ":memory:".PUBLIC.MISSING