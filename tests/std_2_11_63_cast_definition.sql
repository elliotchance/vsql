-- # A user-defined cast (S211) is a function from a source data type to a
-- # target data type. An explicit CAST uses it in place of a built-in cast,
-- # also between types that CAST cannot convert. With AS ASSIGNMENT, a store
-- # assignment that is not possible without it also uses it. A cast between
-- # predefined types is a vsql extension (V121-01, see sql-flagging).

-- # The cast function must be deterministic (11.63 SR 10.d). A function without
-- # DETERMINISTIC is NOT DETERMINISTIC.
/* external_function CREATE FUNCTION int_to_text(x INTEGER) RETURNS VARCHAR(10) LANGUAGE C NO SQL EXTERNAL */
/* extensions V121-01 */
CREATE CAST (INTEGER AS VARCHAR(10)) WITH FUNCTION int_to_text;
-- error 42601: syntax error: the cast function INT_TO_TEXT must be deterministic

-- # The cast function can be a built-in function, such as CHAR_LENGTH, which
-- # takes a CHARACTER VARYING and returns an INTEGER.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
VALUES CAST('abcd' AS INTEGER);
-- msg: CREATE CAST 1
-- COL1: 4

-- # The function must exist, with one parameter of the source type...
/* external_function CREATE FUNCTION int_to_text(x INTEGER) RETURNS VARCHAR(10) LANGUAGE C NO SQL EXTERNAL */
/* extensions V121-01 */
CREATE CAST (INTEGER AS VARCHAR(10)) WITH FUNCTION no_such_function;
CREATE CAST (BOOLEAN AS VARCHAR(10)) WITH FUNCTION int_to_text;
-- error 42883: function does not exist: NO_SUCH_FUNCTION(INTEGER)
-- error 42883: function does not exist: INT_TO_TEXT(BOOLEAN)

-- # ... and its result must be the target type.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS BOOLEAN) WITH FUNCTION "CHAR_LENGTH";
-- error 42804: data type mismatch for the result of cast function "CHAR_LENGTH": expected BOOLEAN but got INTEGER

-- # The source and target type must be different.
/* extensions V121-01 */
CREATE CAST (INTEGER AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
-- error 42601: syntax error: the source and target data type of a cast must be different: INTEGER

-- # A cast is unique by its source and target type.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
-- msg: CREATE CAST 1
-- error 42710: duplicate cast: CHARACTER VARYING AS INTEGER

-- # AS ASSIGNMENT lets a store assignment use the cast, such as an INSERT of a
-- # CHARACTER VARYING into an INTEGER column.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
CREATE TABLE t (i INTEGER);
INSERT INTO t (i) VALUES ('abcd');
SELECT i FROM t;
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- I: 4

-- # Without AS ASSIGNMENT, the cast is only for an explicit CAST, so the INSERT is
-- # an error.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE TABLE t (i INTEGER);
INSERT INTO t (i) VALUES ('9');
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- error 42846: cannot coerce CHARACTER(1) to INTEGER

-- # WITH FUNCTION can have the parameter list of the function, and WITH
-- # SPECIFIC FUNCTION names it by its specific name (CHAR_LENGTH_0 here).
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" (CHARACTER VARYING);
VALUES CAST('abcd' AS INTEGER);
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH SPECIFIC FUNCTION "CHAR_LENGTH_0";
VALUES CAST('abcde' AS INTEGER);
-- msg: CREATE CAST 1
-- COL1: 4
-- msg: DROP CAST 1
-- msg: CREATE CAST 1
-- COL1: 5

-- # The parameter list must be the source type of the cast.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" (INTEGER);
-- error 42804: data type mismatch for the parameter of cast function "CHAR_LENGTH": expected CHARACTER VARYING but got INTEGER

-- # The standard does not have AS IMPLICIT.
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS IMPLICIT;
-- error 42601: syntax error: unexpected identifier at line 1, column 75 near "FUNCTION "CHAR_LENGTH" AS IMPLICIT", expecting ASSIGNMENT

-- # DROP CAST removes the cast. Without CASCADE or RESTRICT, the behavior is
-- # RESTRICT (V120-01).
/* extensions V121-01 V120-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
VALUES CAST('abcd' AS INTEGER);
DROP CAST (CHARACTER VARYING AS INTEGER);
VALUES CAST('abcd' AS INTEGER);
-- msg: CREATE CAST 1
-- COL1: 4
-- msg: DROP CAST 1
-- error 22018: invalid character value for cast

-- # A view that uses the cast is a dependent, so DROP CAST is an error with
-- # RESTRICT (SR 7.b), and CASCADE drops the view.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE VIEW v (x) AS VALUES CAST('abcd' AS INTEGER);
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
SELECT * FROM v;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
SELECT * FROM v;
-- msg: CREATE CAST 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: view ":memory:".PUBLIC.V
-- X: 4
-- msg: DROP CAST 1
-- error 42P01: no such table: ":memory:".PUBLIC.V

-- # A function that uses the cast is a dependent too (SR 7.a), so DROP CAST is
-- # an error with RESTRICT, and CASCADE drops the function.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE FUNCTION cast_function(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL RETURN CAST(x AS INTEGER);
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
VALUES cast_function('abcd');
-- msg: CREATE CAST 1
-- msg: CREATE FUNCTION 1
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: function ":memory:".PUBLIC.CAST_FUNCTION
-- msg: DROP CAST 1
-- error 42883: function does not exist: CAST_FUNCTION(CHARACTER(4))

-- # A CHECK constraint that uses the cast is a dependent too (SR 7.c). CASCADE
-- # drops the table, a FOREIGN KEY that references it, and a view that reads it
-- # (GR 3).
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE TABLE t (x INT PRIMARY KEY, CONSTRAINT c CHECK (CAST('abcd' AS INTEGER) > 0));
CREATE TABLE u (x INT, FOREIGN KEY (x) REFERENCES t (x));
CREATE VIEW v AS SELECT x FROM t;
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
SELECT * FROM t;
SELECT * FROM v;
INSERT INTO u VALUES (1);
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: table ":memory:".PUBLIC.T
-- msg: DROP CAST 1
-- error 42P01: no such table: ":memory:".PUBLIC.T
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- msg: INSERT 1

-- # A CHECK constraint of a domain that uses the cast is also a dependent.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE DOMAIN d AS VARCHAR(5) CHECK (CAST(VALUE AS INTEGER) > 2);
VALUES CAST('abc' AS d);
VALUES CAST('9' AS d);
CREATE TABLE t (x d);
CREATE TABLE u (x INTEGER);
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP TABLE t RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
VALUES CAST('abc' AS d);
SELECT * FROM u;
-- msg: CREATE CAST 1
-- msg: CREATE DOMAIN 1
-- COL1: abc
-- error 23514: violates check constraint: CHECK (CAST("VALUE" AS INTEGER) > 2) on domain ":memory:".PUBLIC.D
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: table ":memory:".PUBLIC.T
-- msg: DROP TABLE 1
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: domain ":memory:".PUBLIC.D
-- msg: DROP CAST 1
-- error 42704: no such data type: D

-- # A ROLLBACK removes an uncommitted cast from the cache.
/* extensions V121-01 */
START TRANSACTION;
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
VALUES CAST('abcd' AS INTEGER);
ROLLBACK;
VALUES CAST('abcd' AS INTEGER);
-- msg: START TRANSACTION
-- msg: CREATE CAST 1
-- COL1: 4
-- msg: ROLLBACK
-- error 22018: invalid character value for cast

-- # A cast that does not exist is an error.
DROP CAST (INTEGER AS VARCHAR(10)) RESTRICT;
-- error 42704: no such cast: INTEGER AS CHARACTER VARYING

-- # A dump keeps the casts, and loads them into a new database.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
/* out */
/* in */
VALUES CAST('abcde' AS INTEGER);
-- msg: CREATE CAST 1
-- #out CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
-- COL1: 5

-- # CREATE CAST is flagged with S211 and V121-01. A DROP CAST without a drop
-- # behavior is V120-01.
/* extensions V120-01 V121-01 */
/* flags */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
DROP CAST (CHARACTER VARYING AS INTEGER);
-- #flags S211, T081, V121-01
-- msg: CREATE CAST 1
-- #flags S211, T081
-- msg: DROP CAST 1
-- #flags S211, T081, V121-01
-- msg: CREATE CAST 1
-- #flags S211, T081, V120-01
-- msg: DROP CAST 1

-- # A dump sorts the casts by their source and target data type.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE CAST (CHARACTER VARYING AS BIGINT) WITH FUNCTION "PARSE_SIZE";
CREATE CAST (BIGINT AS VARCHAR(5)) WITH FUNCTION "CHR";
/* out */
-- msg: CREATE CAST 1
-- msg: CREATE CAST 1
-- msg: CREATE CAST 1
-- #out CREATE CAST (BIGINT AS CHARACTER VARYING) WITH FUNCTION "VSQL"."CHR";
-- #out CREATE CAST (CHARACTER VARYING AS BIGINT) WITH FUNCTION "VSQL"."PARSE_SIZE";
-- #out CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";

-- # A NULL value is not passed to the cast function.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE TABLE t (x VARCHAR(10));
INSERT INTO t VALUES (NULL);
SELECT CAST(x AS INTEGER) FROM t;
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: NULL

-- # The parameter of the function must be the source type, not a type that
-- # it can convert to.
/* extensions V121-01 */
CREATE CAST (SMALLINT AS VARCHAR(5)) WITH FUNCTION "CHR";
-- error 42804: data type mismatch for the parameter of cast function CHR: expected SMALLINT but got BIGINT

-- # An EXTERNAL function that is DETERMINISTIC can be the cast function. The
-- # cast has the schema of the function (VSQL). Thus, an SQL function with the
-- # same name does not replace it.
/* external_function CREATE FUNCTION int_to_text(x INTEGER) RETURNS VARCHAR(10) LANGUAGE C NO SQL DETERMINISTIC EXTERNAL */
/* extensions V121-01 */
CREATE CAST (INTEGER AS VARCHAR(10)) WITH FUNCTION int_to_text;
CREATE FUNCTION int_to_text(x INTEGER) RETURNS VARCHAR(10) CONTAINS SQL DETERMINISTIC RETURN 'no';
VALUES CAST(7 AS VARCHAR(10)) = 'no';
/* out */
-- msg: CREATE CAST 1
-- msg: CREATE FUNCTION 1
-- COL1: FALSE
-- #out CREATE CAST (INTEGER AS CHARACTER VARYING) WITH FUNCTION "VSQL"."INT_TO_TEXT";
-- #out CREATE FUNCTION "PUBLIC"."INT_TO_TEXT"("X" INTEGER) RETURNS CHARACTER VARYING(10) CONTAINS SQL DETERMINISTIC RETURN 'no';

-- # The function cannot use the cast, because it would call itself.
/* extensions V121-01 */
CREATE FUNCTION f(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN CAST(x AS INTEGER);
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION f;
VALUES CAST('9' AS INTEGER);
-- msg: CREATE FUNCTION 1
-- error 0A000: the function of the cast CHARACTER VARYING AS INTEGER cannot use the cast
-- COL1: 9

-- # The function also cannot call a function that uses the cast.
/* extensions V121-01 */
CREATE FUNCTION g(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN CAST(x AS INTEGER);
CREATE FUNCTION f(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN g(x) + 1;
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION f;
-- msg: CREATE FUNCTION 1
-- msg: CREATE FUNCTION 1
-- error 0A000: the function of the cast CHARACTER VARYING AS INTEGER cannot use the cast

-- # An SQL function can be the cast function. A CREATE OR REPLACE FUNCTION changes
-- # the cast, but the new function must also be valid for the cast.
/* extensions V121-01 V122-01 */
CREATE FUNCTION f(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN CHAR_LENGTH(x) * 10;
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION f;
VALUES CAST('abc' AS INTEGER);
CREATE OR REPLACE FUNCTION f(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN CHAR_LENGTH(x) * 20;
VALUES CAST('abc' AS INTEGER);
CREATE OR REPLACE FUNCTION f(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN CAST(x AS INTEGER);
CREATE OR REPLACE FUNCTION f(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE OR REPLACE FUNCTION f(x VARCHAR(10)) RETURNS BIGINT CONTAINS SQL DETERMINISTIC RETURN 1;
VALUES CAST('abc' AS INTEGER);
/* out */
/* in */
VALUES CAST('abc' AS INTEGER);
-- msg: CREATE FUNCTION 1
-- msg: CREATE CAST 1
-- COL1: 30
-- msg: CREATE FUNCTION 1
-- COL1: 60
-- error 0A000: function PUBLIC.F cannot call itself
-- error 2BP01: dependent objects still exist on PUBLIC.F
-- error 2BP01: dependent objects still exist on PUBLIC.F
-- COL1: 60
-- #out CREATE FUNCTION "PUBLIC"."F"("X" CHARACTER VARYING(10)) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN CHAR_LENGTH(x) * 20;
-- #out CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "PUBLIC"."F";
-- COL1: 60

-- # An aggregate function cannot be a cast function.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "COUNT";
-- error 42601: syntax error: the cast function "COUNT" must be deterministic

-- # A SPECIFIC FUNCTION must exist.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH SPECIFIC FUNCTION no_such_function_1;
-- error 42704: no such function: NO_SUCH_FUNCTION_1

-- # A parameter list can have only the source type.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" (CHARACTER VARYING, INTEGER);
-- error 42804: data type mismatch for the parameter of cast function "CHAR_LENGTH": expected CHARACTER VARYING but got CHARACTER VARYING(10485760), INTEGER

-- # The result is converted to the length of the target of the CAST. The
-- # definition of a cast of a BINARY VARYING has the maximum length, because the
-- # type needs one.
/* extensions V121-01 */
CREATE CAST (BINARY VARYING(5) AS CHARACTER VARYING) WITH FUNCTION binary_to_hex;
VALUES CAST(X'0AFF' AS VARCHAR(10));
VALUES CAST(X'0AFF' AS VARCHAR(2));
/* out */
/* in */
VALUES CAST(X'0AFF' AS VARCHAR(10));
-- msg: CREATE CAST 1
-- COL1: 0AFF
-- warning 01004: string data, right truncation
-- COL1: 0A
-- #out CREATE CAST (BINARY VARYING(10485760) AS CHARACTER VARYING) WITH FUNCTION "VSQL"."BINARY_TO_HEX";
-- COL1: 0AFF

-- # An interval type keeps its qualifier, because the qualifier is a part of the
-- # value.
DROP CAST (INTERVAL YEAR AS INTEGER) RESTRICT;
-- error 42704: no such cast: INTERVAL YEAR(2) AS INTEGER

-- # A store assignment that is possible without a cast does not use the cast. The
-- # function would give 0.
/* external_function CREATE FUNCTION zero(x INTEGER) RETURNS BIGINT LANGUAGE C NO SQL DETERMINISTIC EXTERNAL */
/* extensions V121-01 */
CREATE CAST (INTEGER AS BIGINT) WITH FUNCTION zero AS ASSIGNMENT;
CREATE TABLE t (x BIGINT);
INSERT INTO t VALUES (5);
SELECT x, x + 1 AS y FROM t;
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 5 Y: 6

-- # INSERT ... SELECT and UPDATE also use an AS ASSIGNMENT cast. An UPDATE
-- # compares the result of the cast with the old value.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
CREATE TABLE s (x VARCHAR(10));
CREATE TABLE t (i INTEGER);
INSERT INTO s VALUES ('ab');
INSERT INTO t SELECT x FROM s;
SELECT i FROM t;
UPDATE t SET i = 'abcdef';
SELECT i FROM t;
UPDATE t SET i = NULL;
SELECT i FROM t;
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- I: 2
-- msg: UPDATE 1
-- I: 6
-- msg: UPDATE 1
-- I: NULL

-- # Without a cast option, the INSERT ... SELECT and UPDATE are errors.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE TABLE s (x VARCHAR(10));
CREATE TABLE t (i INTEGER);
INSERT INTO t VALUES (1);
INSERT INTO t SELECT x FROM s;
UPDATE t SET i = 'abcdef';
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 42846: cannot coerce CHARACTER VARYING(10) to INTEGER
-- error 42846: cannot coerce CHARACTER(6) to INTEGER

-- # The same user-defined cast in a query is the same expression.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
SELECT CAST(x AS INTEGER) AS n FROM (VALUES 'abc', 'abd') AS s (x) WHERE CAST(x AS INTEGER) = 3 ORDER BY CAST(x AS INTEGER);
-- msg: CREATE CAST 1
-- N: 3
-- N: 3

-- # A generated column that uses the cast is a dependent. DROP CAST is an error
-- # with RESTRICT and CASCADE.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE TABLE t (x VARCHAR(10), n INTEGER GENERATED ALWAYS AS (CAST(x AS INTEGER)));
INSERT INTO t (x) VALUES ('abc');
SELECT n FROM t;
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- N: 3
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: table ":memory:".PUBLIC.T
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: table ":memory:".PUBLIC.T

-- # A table that calls a function that uses the cast also stops CASCADE. Then the
-- # function is not dropped.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE FUNCTION f(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN CAST(x AS INTEGER);
CREATE TABLE t (x VARCHAR(10), CHECK (f(x) > 2));
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
INSERT INTO t VALUES ('abc');
-- msg: CREATE CAST 1
-- msg: CREATE FUNCTION 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: table ":memory:".PUBLIC.T
-- msg: INSERT 1

-- # The temporary objects of the connection are dependents too.
/* extensions V121-01 V123-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE TEMPORARY VIEW v (x) AS VALUES CAST('abcd' AS INTEGER);
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
SELECT * FROM v;
-- msg: CREATE CAST 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: view ":memory:".PUBLIC.V
-- msg: DROP CAST 1
-- error 42P01: no such table: ":memory:".PUBLIC.V

-- # A statement that fails does not change the casts.
/* extensions V121-01 */
START TRANSACTION;
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE TABLE t (x INTEGER, x INTEGER);
VALUES CAST('abcd' AS INTEGER);
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
ROLLBACK;
VALUES CAST('9' AS INTEGER);
-- msg: START TRANSACTION
-- msg: CREATE CAST 1
-- error 42601: syntax error: column X is defined more than once
-- COL1: 4
-- msg: DROP CAST 1
-- msg: ROLLBACK
-- COL1: 9

-- # A different connection uses the cast after the commit. Two connections cannot
-- # create the same cast at the same time.
/* extensions V121-01 */
/* connection 1 */
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
/* connection 2 */
VALUES CAST('9' AS INTEGER);
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
/* connection 1 */
COMMIT;
/* connection 2 */
VALUES CAST('abcd' AS INTEGER);
-- 1: msg: START TRANSACTION
-- 1: msg: CREATE CAST 1
-- 2: COL1: 9
-- 2: error 40001: serialization failure: avoiding concurrent write on cast CHARACTER VARYING AS INTEGER
-- 1: msg: COMMIT
-- 2: COL1: 4

-- # CASCADE needs F032.
/* flags */
DROP CAST (INTEGER AS BOOLEAN) CASCADE;
-- #flags F032, S211, T031
-- error 42704: no such cast: INTEGER AS BOOLEAN

-- # EXPLAIN does not support CREATE CAST and DROP CAST.
/* extensions V121-01 */
EXPLAIN CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" (CHARACTER VARYING);
EXPLAIN DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
-- error 42601: syntax error: Cannot EXPLAIN CREATE CAST
-- error 42601: syntax error: Cannot EXPLAIN DROP CAST
