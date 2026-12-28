-- # A function with RETURN is an SQL function. Its body can use a parameter by
-- # its name, or with the name of the function as the qualifier.
CREATE FUNCTION add_tax(amount NUMERIC(10, 2)) RETURNS NUMERIC(10, 2) CONTAINS SQL RETURN amount * 1.1;
CREATE FUNCTION add_one(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN add_one.x + 1;
VALUES ROW(add_tax(10), add_one(1), public.add_one(2), "PUBLIC"."ADD_ONE"(3));
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: 11.00 COL2: 2 COL3: 3 COL4: 4

-- # The arguments are assigned to the types of the parameters, and the value of
-- # the body is assigned to the type of the result.
CREATE FUNCTION pad(s CHARACTER(5)) RETURNS CHARACTER VARYING(10) CONTAINS SQL RETURN s || '|';
CREATE FUNCTION half(x NUMERIC(10, 2)) RETURNS INTEGER CONTAINS SQL RETURN x / 2;
VALUES ROW(pad('ab'), half(7), half(CAST(3 AS SMALLINT)));
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: ab   | COL2: 3 COL3: 1

CREATE FUNCTION too_long(s VARCHAR(20)) RETURNS VARCHAR(3) CONTAINS SQL RETURN s;
VALUES too_long('abcdef');
-- msg: CREATE FUNCTION 1
-- error 22001: string data right truncation for CHARACTER VARYING(3)

CREATE FUNCTION short(s VARCHAR(2)) RETURNS VARCHAR(10) CONTAINS SQL RETURN s;
VALUES short('abc');
-- msg: CREATE FUNCTION 1
-- error 22001: string data right truncation for CHARACTER VARYING(2)

-- # CALLED ON NULL INPUT is the default, and RETURNS NULL ON NULL INPUT returns
-- # NULL without the body when an argument is NULL. RETURN NULL is a NULL of
-- # the type of the result.
CREATE FUNCTION on_null(x INTEGER) RETURNS VARCHAR(10) CONTAINS SQL RETURN COALESCE(CAST(x AS VARCHAR(10)), 'none');
CREATE FUNCTION not_called(x INTEGER) RETURNS VARCHAR(10) CONTAINS SQL RETURNS NULL ON NULL INPUT RETURN COALESCE(CAST(x AS VARCHAR(10)), 'none');
CREATE FUNCTION nothing(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN NULL;
VALUES ROW(on_null(CAST(NULL AS INTEGER)), not_called(CAST(NULL AS INTEGER)), not_called(1), nothing(1));
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: none COL2: NULL COL3: 1 COL4: NULL

-- # A function can have no parameters, and it can call other functions.
CREATE FUNCTION two() RETURNS INTEGER CONTAINS SQL RETURN 2;
CREATE FUNCTION times_two(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * two();
CREATE FUNCTION four() RETURNS INTEGER CONTAINS SQL RETURN times_two(two());
VALUES ROW(two(), times_two(5), four(), ABS(four() - 10));
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: 2 COL2: 10 COL3: 4 COL4: 6

-- # A function is NOT DETERMINISTIC by default, so a CHECK constraint can't call
-- # it. Its body can call a function that isn't deterministic (see
-- # std_2_11_60_sql_invoked_routine_deterministic.sql).
CREATE FUNCTION two() RETURNS INTEGER CONTAINS SQL RETURN 2;
CREATE FUNCTION later() RETURNS BOOLEAN CONTAINS SQL RETURN CURRENT_TIMESTAMP > TIMESTAMP '2000-01-01 00:00:00';
CREATE TABLE t (x INTEGER CHECK (x > two()));
VALUES later();
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- error 42601: syntax error: non-deterministic function TWO cannot be used in a CHECK constraint
-- COL1: TRUE

-- # A function is called for each row.
CREATE TABLE t (x INTEGER);
INSERT INTO t (x) VALUES (1), (2), (NULL);
CREATE FUNCTION square(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * x;
SELECT x, square(x) AS s FROM t WHERE square(x) < 4 OR x IS NULL ORDER BY square(x) DESC;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: CREATE FUNCTION 1
-- X: 1 S: 1
-- X: NULL S: NULL

-- # A view can call a function.
CREATE TABLE t (x INTEGER);
INSERT INTO t (x) VALUES (3);
CREATE FUNCTION square(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * x;
CREATE VIEW v AS SELECT square(x) AS s FROM t;
SELECT * FROM v;
SELECT * FROM information_schema.view_routine_usage;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE VIEW 1
-- S: 9
-- TABLE_CATALOG: :memory: TABLE_SCHEMA: PUBLIC TABLE_NAME: V SPECIFIC_CATALOG: :memory: SPECIFIC_SCHEMA: PUBLIC SPECIFIC_NAME: SQUARE_1

-- # A function is in the current schema. Its body uses the names of the schema
-- # of the function, also when the current schema is different. An unqualified
-- # call finds a function in the current schema.
CREATE SCHEMA s1;
CREATE SCHEMA s2;
SET SCHEMA 's1';
CREATE FUNCTION f() RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE FUNCTION g() RETURNS INTEGER CONTAINS SQL RETURN f() * 10;
SET SCHEMA 's2';
CREATE FUNCTION f() RETURNS INTEGER CONTAINS SQL RETURN 2;
VALUES ROW(f(), s1.f(), s1.g(), s2.f());
SET SCHEMA 'PUBLIC';
VALUES f();
-- msg: CREATE SCHEMA 1
-- msg: CREATE SCHEMA 1
-- msg: SET SCHEMA 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: SET SCHEMA 1
-- msg: CREATE FUNCTION 1
-- COL1: 2 COL2: 1 COL3: 10 COL4: 2
-- msg: SET SCHEMA 1
-- error 42883: function does not exist: F()

-- # A standard function always comes first, and an unqualified call finds a
-- # function of the current schema before a routine of the VSQL schema.
CREATE FUNCTION "ABS"(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 100;
CREATE FUNCTION gcd(x INTEGER, y INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 100;
VALUES ROW(ABS(-1), public."ABS"(-1), gcd(4, 6), vsql.gcd(4, 6));
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: 1 COL2: 100 COL3: 100 COL4: 2

-- # The arguments must have the types of the parameters, or types that can be
-- # implicitly cast to them.
CREATE FUNCTION f(x DOUBLE PRECISION) RETURNS DOUBLE PRECISION CONTAINS SQL RETURN x;
VALUES ROW(f(1), f(CAST(1.5 AS REAL)));
VALUES f('a');
VALUES f(1, 2);
VALUES s9.f(1);
-- msg: CREATE FUNCTION 1
-- COL1: 1e0 COL2: 1.5e0
-- error 42883: function does not exist: F(CHARACTER(1))
-- error 42883: function does not exist: F(INTEGER, INTEGER)
-- error 3F000: invalid schema name: S9

-- # A function with the same name as another function of the schema is a
-- # duplicate, because there is no overloading. A function in the VSQL schema
-- # or the INFORMATION_SCHEMA can't be created.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION f(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE FUNCTION vsql.f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION information_schema.f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
CREATE FUNCTION nope.f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
-- msg: CREATE FUNCTION 1
-- error 42723: duplicate function: ":memory:".PUBLIC.F
-- error 42501: insufficient privilege: VSQL is read-only
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only
-- error 3F000: invalid schema name: NOPE

-- # The body must be valid when the function is created.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN y;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN missing(x);
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 'a';
CREATE FUNCTION f(x INTEGER) RETURNS BOOLEAN CONTAINS SQL RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f(x);
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN SUM(x);
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN (SELECT y FROM (VALUES 1) AS t (y));
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x + ?;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN NEXT VALUE FOR seq;
-- error 42703: no such column: ":memory:".PUBLIC.Y
-- error 42883: function does not exist: MISSING(INTEGER)
-- error 42804: data type mismatch in RETURN of ":memory:".PUBLIC.F: expected INTEGER but got CHARACTER(1)
-- error 42804: data type mismatch in RETURN of ":memory:".PUBLIC.F: expected BOOLEAN but got INTEGER
-- error 42883: function does not exist: F(INTEGER)
-- error 42601: syntax error: an aggregate function cannot be used in a function
-- error 0A000: a subquery cannot be used in a function, because it can only be CONTAINS SQL
-- error 42601: syntax error: a function can't contain a parameter
-- error 42601: syntax error: NEXT VALUE FOR cannot be used in a function

-- # The characteristics of a function with RETURN.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER NO SQL RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER READS SQL DATA RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER MODIFIES SQL DATA RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER LANGUAGE C CONTAINS SQL RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL PARAMETER STYLE SQL RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL SPECIFIC f_1 RETURN x;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL CONTAINS SQL RETURN x;
CREATE FUNCTION f(INTEGER) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE FUNCTION f(x INTEGER, x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
-- error 42601: syntax error: CREATE FUNCTION must have an <SQL-data access indication>, such as CONTAINS SQL
-- error 42601: syntax error: a function with RETURN cannot be NO SQL
-- error 0A000: READS SQL DATA is not supported for a function with RETURN, only CONTAINS SQL
-- error 0A000: MODIFIES SQL DATA is not supported for a function with RETURN, only CONTAINS SQL
-- error 42601: syntax error: a function with RETURN must be LANGUAGE SQL, not LANGUAGE C
-- error 42601: syntax error: a function with RETURN cannot have a <parameter style clause>
-- error 0A000: SPECIFIC is not supported for CREATE FUNCTION
-- error 42601: syntax error: CREATE FUNCTION can only have one <SQL-data access indication>
-- error 42601: syntax error: parameter 1 of a function with RETURN needs a name
-- error 42601: syntax error: CREATE FUNCTION has more than one parameter named X

-- # The other characteristics can be given, in any order.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER NOT DETERMINISTIC LANGUAGE SQL CALLED ON NULL INPUT CONTAINS SQL RETURN x;
VALUES f(1);
EXPLAIN CREATE FUNCTION g(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
-- msg: CREATE FUNCTION 1
-- COL1: 1
-- error 42601: syntax error: Cannot EXPLAIN CREATE FUNCTION

-- # LANGUAGE SQL is Feature B128. Without a LANGUAGE, the function is also
-- # LANGUAGE SQL, but it isn't flagged.
/* flags */
CREATE FUNCTION lang_sql(x INTEGER) RETURNS INTEGER LANGUAGE SQL CONTAINS SQL RETURN x;
CREATE FUNCTION lang_none(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
-- #flags B128
-- msg: CREATE FUNCTION 1
-- #flags
-- msg: CREATE FUNCTION 1

-- # A function in a transaction that is rolled back doesn't exist.
START TRANSACTION;
CREATE FUNCTION f() RETURNS INTEGER CONTAINS SQL RETURN 1;
VALUES f();
ROLLBACK;
VALUES f();
-- msg: START TRANSACTION
-- msg: CREATE FUNCTION 1
-- COL1: 1
-- msg: ROLLBACK
-- error 42883: function does not exist: F()

START TRANSACTION;
SAVEPOINT a;
CREATE FUNCTION f() RETURNS INTEGER CONTAINS SQL RETURN 1;
ROLLBACK TO SAVEPOINT a;
VALUES f();
COMMIT;
-- msg: START TRANSACTION
-- msg: SAVEPOINT
-- msg: CREATE FUNCTION 1
-- msg: ROLLBACK
-- error 42883: function does not exist: F()
-- msg: COMMIT

-- # CREATE FUNCTION changes the database, so it can't be in a READ ONLY
-- # transaction.
START TRANSACTION READ ONLY;
CREATE FUNCTION f() RETURNS INTEGER CONTAINS SQL RETURN 1;
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute CREATE FUNCTION

-- # Other connections see a function after it is committed.
/* connection 1 */
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 3;
/* connection 2 */
VALUES f(2);
-- 1: msg: CREATE FUNCTION 1
-- 2: COL1: 6

-- # A prepared statement uses the function that exists when it runs.
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 3;
/* params 2 */
VALUES f(CAST(? AS INTEGER));
DROP FUNCTION f RESTRICT;
CREATE FUNCTION f(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 4;
VALUES f(CAST(? AS INTEGER));
-- msg: CREATE FUNCTION 1
-- #params VALUES f(CAST(2.0e0 AS INTEGER))
-- COL1: 6
-- msg: DROP FUNCTION 1
-- msg: CREATE FUNCTION 1
-- #params VALUES f(CAST(2.0e0 AS INTEGER))
-- COL1: 8

-- # A parameter reference can be qualified with the routine name (feature
-- # T325), with or without its schema. A wrong name is an error.
/* flags */
CREATE FUNCTION f(x INTEGER, y INTEGER) RETURNS INTEGER CONTAINS SQL RETURN f.x + y;
/* flags */
VALUES f(1, 2);
/* flags */
CREATE FUNCTION g(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN public.g.x;
/* flags */
VALUES g(4);
/* flags */
CREATE FUNCTION plain(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
/* flags */
CREATE FUNCTION h(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN h.y;
/* flags */
CREATE FUNCTION i(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN other.x;
-- #flags T325
-- msg: CREATE FUNCTION 1
-- #flags F641, F661
-- COL1: 3
-- #flags T325
-- msg: CREATE FUNCTION 1
-- #flags F641, F661
-- COL1: 4
-- #flags
-- msg: CREATE FUNCTION 1
-- #flags
-- error 42703: no such column: ":memory:".PUBLIC.H.Y
-- #flags
-- error 42P01: no such table: ":memory:".PUBLIC.OTHER
/* flags */
CREATE FUNCTION j(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN other.j.x;
/* flags */
CREATE FUNCTION k(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN other.public.k.x;
-- #flags
-- error 42P01: no such table: ":memory:".OTHER.J
-- #flags
-- error 42P01: no such table: OTHER.PUBLIC.K

-- # The body cannot see the columns of the query that calls it.
CREATE TABLE t (x INTEGER);
CREATE FUNCTION k() RETURNS INTEGER CONTAINS SQL RETURN t.x;
-- msg: CREATE TABLE 1
-- error 42P01: no such table: ":memory:".PUBLIC.T

-- # A rights clause is SQL SECURITY INVOKER or DEFINER, which is Feature T324.
/* flags */
CREATE FUNCTION invoker(x INTEGER) RETURNS INTEGER CONTAINS SQL SQL SECURITY INVOKER RETURN x;
CREATE FUNCTION definer(x INTEGER) RETURNS INTEGER CONTAINS SQL SQL SECURITY DEFINER RETURN x;
-- #flags T324
-- msg: CREATE FUNCTION 1
-- #flags T324
-- msg: CREATE FUNCTION 1

-- # The ROUTINES view has the security of the function, and a dump has the
-- # rights clause.
CREATE FUNCTION invoker(x INTEGER) RETURNS INTEGER CONTAINS SQL SQL SECURITY INVOKER RETURN x;
CREATE FUNCTION definer(x INTEGER) RETURNS INTEGER CONTAINS SQL SQL SECURITY DEFINER RETURN x;
CREATE FUNCTION implicit(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
VALUES ROW(invoker(1), definer(2), implicit(3));
SELECT ROUTINE_NAME, SECURITY_TYPE FROM INFORMATION_SCHEMA.ROUTINES WHERE ROUTINE_NAME IN ('DEFINER', 'IMPLICIT', 'INVOKER') ORDER BY ROUTINE_NAME;
/* out */
/* in */
VALUES ROW(invoker(1), definer(2), implicit(3));
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- COL1: 1 COL2: 2 COL3: 3
-- ROUTINE_NAME: DEFINER SECURITY_TYPE: DEFINER
-- ROUTINE_NAME: IMPLICIT SECURITY_TYPE: DEFINER
-- ROUTINE_NAME: INVOKER SECURITY_TYPE: INVOKER
-- #out CREATE FUNCTION "PUBLIC"."DEFINER"("X" INTEGER) RETURNS INTEGER CONTAINS SQL SQL SECURITY DEFINER RETURN x;
-- #out CREATE FUNCTION "PUBLIC"."IMPLICIT"("X" INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x;
-- #out CREATE FUNCTION "PUBLIC"."INVOKER"("X" INTEGER) RETURNS INTEGER CONTAINS SQL SQL SECURITY INVOKER RETURN x;
-- COL1: 1 COL2: 2 COL3: 3

-- # A rights clause is only in an <SQL routine spec>, so an external function
-- # cannot have one (it has an external security clause instead).
CREATE FUNCTION ext(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL SQL SECURITY INVOKER EXTERNAL;
-- error 42601: syntax error: a rights clause needs an SQL routine body, not an external body reference

-- # A rights clause must be after all of the routine characteristics.
CREATE FUNCTION early(x INTEGER) RETURNS INTEGER SQL SECURITY INVOKER CONTAINS SQL RETURN x;
-- error 42601: syntax error: unexpected CONTAINS at line 1, column 71 near "SQL SECURITY INVOKER CONTAINS SQL"
