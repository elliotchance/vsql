-- # A user-defined cast (S211) is a function from a source data type to a
-- # target data type. An explicit CAST uses it in place of a built-in cast,
-- # also between types that CAST cannot convert. AS ASSIGNMENT and AS IMPLICIT
-- # also let a store assignment use it. A cast between predefined types is a
-- # vsql extension (V121-01, see sql-flagging).

-- # The cast function must be deterministic (11.63 SR 10.d), so a function
-- # that CREATE FUNCTION ... EXTERNAL registered is an error (it is NOT
-- # DETERMINISTIC).
/* external_function CREATE FUNCTION int_to_text(x INTEGER) RETURNS VARCHAR(10) LANGUAGE C NO SQL EXTERNAL */
/* extensions V121-01 V121-03 */
CREATE CAST (INTEGER AS VARCHAR(10)) WITH FUNCTION int_to_text;
-- error 42601: syntax error: the cast function INT_TO_TEXT must be deterministic

-- # The cast function can be a built-in function, such as CHAR_LENGTH, which
-- # takes a CHARACTER VARYING and returns an INTEGER.
/* extensions V121-01 V121-03 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
VALUES CAST('abcd' AS INTEGER);
-- msg: CREATE CAST 1
-- COL1: 4

-- # The function must exist, with one parameter of the source type...
/* external_function CREATE FUNCTION int_to_text(x INTEGER) RETURNS VARCHAR(10) LANGUAGE C NO SQL EXTERNAL */
/* extensions V121-01 V121-03 */
CREATE CAST (INTEGER AS VARCHAR(10)) WITH FUNCTION no_such_function;
CREATE CAST (BOOLEAN AS VARCHAR(10)) WITH FUNCTION int_to_text;
-- error 42883: function does not exist: NO_SUCH_FUNCTION(INTEGER)
-- error 42883: function does not exist: INT_TO_TEXT(BOOLEAN)

-- # ... and its result must be the target type.
/* extensions V121-01 V121-03 */
CREATE CAST (CHARACTER VARYING AS BOOLEAN) WITH FUNCTION "CHAR_LENGTH";
-- error 42804: data type mismatch for the result of cast function "CHAR_LENGTH": expected BOOLEAN but got INTEGER

-- # The source and target type must be different.
/* extensions V121-01 V121-03 */
CREATE CAST (INTEGER AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
-- error 42601: syntax error: the source and target data type of a cast must be different: INTEGER

-- # A cast is unique by its source and target type.
/* extensions V121-01 V121-03 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
-- msg: CREATE CAST 1
-- error 42P07: duplicate cast: CHARACTER VARYING AS INTEGER

-- # AS ASSIGNMENT lets a store assignment use the cast, such as an INSERT of a
-- # CHARACTER VARYING into an INTEGER column.
/* extensions V121-01 V121-03 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
CREATE TABLE t (i INTEGER);
INSERT INTO t (i) VALUES ('abcd');
SELECT i FROM t;
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- I: 4

-- # AS IMPLICIT also lets a store assignment use the cast (V121-02).
/* extensions V121-01 V121-02 V121-03 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS IMPLICIT;
CREATE TABLE t (i INTEGER);
INSERT INTO t (i) VALUES ('abcde');
SELECT i FROM t;
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- I: 5

-- # Without AS ASSIGNMENT or AS IMPLICIT, the cast is only for an explicit
-- # CAST, so the INSERT is an error.
/* extensions V121-01 V121-03 */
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

-- # DROP CAST removes the cast. Without CASCADE or RESTRICT, the behavior is
-- # RESTRICT (V120-01).
/* extensions V121-01 V121-03 V120-01 */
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
/* extensions V121-01 V121-03 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE VIEW v (x) AS VALUES CAST('abcd' AS INTEGER);
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
SELECT * FROM v;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
SELECT * FROM v;
-- msg: CREATE CAST 1
-- msg: CREATE VIEW 1
-- error 2BP01: dependent objects still exist on view ":memory:".PUBLIC.V
-- X: 4
-- msg: DROP CAST 1
-- error 42P01: no such table: ":memory:".PUBLIC.V

-- # A function that uses the cast is a dependent too (SR 7.a), so DROP CAST is
-- # an error with RESTRICT, and CASCADE drops the function.
/* extensions V121-01 V121-03 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE FUNCTION cast_function(x VARCHAR(10)) RETURNS INTEGER CONTAINS SQL RETURN CAST(x AS INTEGER);
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
VALUES cast_function('abcd');
-- msg: CREATE CAST 1
-- msg: CREATE FUNCTION 1
-- error 2BP01: dependent objects still exist on function ":memory:".PUBLIC.CAST_FUNCTION
-- msg: DROP CAST 1
-- error 42883: function does not exist: CAST_FUNCTION(CHARACTER(4))

-- # A CHECK constraint that uses the cast is a dependent too (SR 7.c), also
-- # for CASCADE, which cannot drop it.
/* extensions V121-01 V121-03 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE TABLE t (x INT, CONSTRAINT c CHECK (CAST('abcd' AS INTEGER) > 0));
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- error 2BP01: dependent objects still exist on constraint C on ":memory:".PUBLIC.T

-- # A ROLLBACK removes an uncommitted cast from the cache.
/* extensions V121-01 V121-03 */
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
-- error 42P01: no such cast: INTEGER AS CHARACTER VARYING

-- # A dump keeps the casts, and loads them into a new database.
/* extensions V121-01 V121-03 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
/* out */
/* in */
VALUES CAST('abcde' AS INTEGER);
-- msg: CREATE CAST 1
-- #out CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
-- COL1: 5

-- # CREATE CAST is flagged with S211, V121-01 and (without a parameter list)
-- # V121-03. AS IMPLICIT is V121-02. A DROP CAST without a drop behavior is
-- # V120-01.
/* extensions V120-01 V121-01 V121-02 V121-03 */
/* flags */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS IMPLICIT;
DROP CAST (CHARACTER VARYING AS INTEGER);
-- #flags S211, T081, V121-01, V121-03
-- msg: CREATE CAST 1
-- #flags S211, T081
-- msg: DROP CAST 1
-- #flags S211, T081, V121-01, V121-02, V121-03
-- msg: CREATE CAST 1
-- #flags S211, T081, V120-01
-- msg: DROP CAST 1

-- # A dump sorts the casts by their source and target data type.
/* extensions V121-01 V121-03 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE CAST (CHARACTER VARYING AS BIGINT) WITH FUNCTION "PARSE_SIZE";
CREATE CAST (BIGINT AS VARCHAR(5)) WITH FUNCTION "CHR";
/* out */
-- msg: CREATE CAST 1
-- msg: CREATE CAST 1
-- msg: CREATE CAST 1
-- #out CREATE CAST (BIGINT AS CHARACTER VARYING) WITH FUNCTION "CHR";
-- #out CREATE CAST (CHARACTER VARYING AS BIGINT) WITH FUNCTION "PARSE_SIZE";
-- #out CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";

-- # A NULL value is not passed to the cast function.
/* extensions V121-01 V121-03 */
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
/* extensions V121-01 V121-03 */
CREATE CAST (SMALLINT AS VARCHAR(5)) WITH FUNCTION "CHR";
-- error 42804: data type mismatch for the parameter of cast function CHR: expected SMALLINT but got BIGINT
