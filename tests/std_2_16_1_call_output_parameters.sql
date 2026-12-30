/* setup */
CREATE TABLE sales (region VARCHAR(10), amount INTEGER);
INSERT INTO sales (region, amount) VALUES ('EU', 10), ('EU', 20), ('US', 5);
CREATE PROCEDURE total(r VARCHAR(10), OUT o INTEGER) READS SQL DATA
  SELECT SUM(amount) INTO o FROM sales WHERE region = r;
CREATE PROCEDURE bump(INOUT x INTEGER) READS SQL DATA
  SELECT x + 1 INTO x FROM sales WHERE region = 'US';

CREATE PROCEDURE eu_total(INOUT t SMALLINT, OUT other INTEGER) READS SQL DATA
  CALL total('EU', t);
/* params 1 2 */
CALL eu_total(?, ?);
/* params */
CALL total('US', 5);
CALL total('US', o);
CALL total('US');
CALL total(?, ?);
/* params 'US' */
CALL total(?, ?);
CALL total(UPPER(?), ?);
-- msg: CREATE PROCEDURE 1
-- #params CALL eu_total(1.0e0, 2.0e0)
-- msg: CALL
-- T: 30 OTHER: NULL
-- error 42601: syntax error: argument 2 of TOTAL must be a ?, because parameter O is OUT
-- error 42601: syntax error: argument 2 of TOTAL must be a ?, because parameter O is OUT
-- error 42883: ":memory:".PUBLIC.TOTAL has 1 argument but needs 2 parameters
-- error 42P02: parameter does not exist: ?1
-- #params CALL total('US', ?)
-- msg: CALL
-- O: 5
-- #params CALL total(UPPER('US'), ?)
-- msg: CALL
-- O: 5

CREATE PROCEDURE bump_small(INOUT s SMALLINT) READS SQL DATA
  CALL bump(s);
/* params 41 */
CALL bump_small(?);
/* params 32767 */
CALL bump_small(?);
/* params 'a' */
CALL bump(?);
-- msg: CREATE PROCEDURE 1
-- #params CALL bump_small(41.0e0)
-- msg: CALL
-- S: 42
-- #params CALL bump_small(32767.0e0)
-- error 22003: numeric value out of range
-- #params CALL bump('a')
-- error 22018: invalid character value for cast

CREATE PROCEDURE c1(IN i INTEGER) READS SQL DATA CALL bump(i);
CREATE PROCEDURE c2(INOUT i INTEGER) READS SQL DATA CALL bump(i + 1);
CREATE PROCEDURE c3(INOUT i VARCHAR(5)) READS SQL DATA CALL bump(i);
CREATE PROCEDURE c4(OUT i VARCHAR(5)) READS SQL DATA CALL total('EU', i);
CREATE PROCEDURE c5(OUT i INTEGER) READS SQL DATA CALL total('EU', zz);
CREATE PROCEDURE c6(OUT i INTEGER) CONTAINS SQL CALL total('EU', i);
-- error 42601: syntax error: parameter I must be OUT or INOUT to get a value
-- error 42601: syntax error: argument 1 of BUMP must be a parameter, because parameter X is INOUT
-- error 42846: cannot coerce INTEGER to CHARACTER VARYING(5)
-- error 42846: cannot coerce INTEGER to CHARACTER VARYING(5)
-- error 42703: no such column: ZZ
-- error 42601: syntax error: a procedure with a CALL must be READS SQL DATA or MODIFIES SQL DATA, not CONTAINS SQL

CREATE PROCEDURE add_sale(a INTEGER) MODIFIES SQL DATA
  INSERT INTO sales (region, amount) VALUES ('US', a);
CREATE PROCEDURE c7(OUT i INTEGER) READS SQL DATA CALL add_sale(1);
CREATE PROCEDURE c8(OUT i INTEGER) MODIFIES SQL DATA CALL add_sale(1);
CALL c8(?);
CREATE PROCEDURE c9(OUT i INTEGER) MODIFIES SQL DATA CALL total('US', i);
CALL c9(?);
-- msg: CREATE PROCEDURE 1
-- error 42601: syntax error: a READS SQL DATA procedure cannot call ADD_SALE, which is MODIFIES SQL DATA
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- I: NULL
-- msg: CREATE PROCEDURE 1
-- msg: CALL
-- I: 6

CREATE PROCEDURE two_modes(INOUT a INTEGER, b DATE) MODIFIES SQL DATA CALL bump(a);
SELECT specific_name, ordinal_position, parameter_mode, parameter_name
FROM information_schema.parameters
WHERE specific_schema = 'PUBLIC' AND specific_name IN ('TOTAL_1', 'TWO_MODES_1')
ORDER BY specific_name, ordinal_position;
SELECT routine_name, sql_data_access FROM information_schema.routines
WHERE routine_schema = 'PUBLIC' ORDER BY routine_name;
EXPLAIN CALL total('US', ?);
-- msg: CREATE PROCEDURE 1
-- SPECIFIC_NAME: TOTAL_1 ORDINAL_POSITION: 1 PARAMETER_MODE: IN PARAMETER_NAME: R
-- SPECIFIC_NAME: TOTAL_1 ORDINAL_POSITION: 2 PARAMETER_MODE: OUT PARAMETER_NAME: O
-- SPECIFIC_NAME: TWO_MODES_1 ORDINAL_POSITION: 1 PARAMETER_MODE: INOUT PARAMETER_NAME: A
-- SPECIFIC_NAME: TWO_MODES_1 ORDINAL_POSITION: 2 PARAMETER_MODE: IN PARAMETER_NAME: B
-- ROUTINE_NAME: BUMP SQL_DATA_ACCESS: READS SQL DATA
-- ROUTINE_NAME: TOTAL SQL_DATA_ACCESS: READS SQL DATA
-- ROUTINE_NAME: TWO_MODES SQL_DATA_ACCESS: MODIFIES SQL DATA
-- error 42601: syntax error: Cannot EXPLAIN CALL

-- # An OUT and an INOUT parameter can have a distinct type.
CREATE TYPE a AS INTEGER FINAL;
CREATE TYPE b AS INTEGER FINAL;
CREATE TABLE t (x a, y INTEGER);
INSERT INTO t (x, y) VALUES (7, 1);
CREATE PROCEDURE p(OUT r a, INOUT s INTEGER) READS SQL DATA SELECT x, y + s INTO r, s FROM t;
CREATE PROCEDURE bad(OUT r b) READS SQL DATA SELECT x INTO r FROM t;
CREATE PROCEDURE q(OUT r a, INOUT s INTEGER) READS SQL DATA CALL p(r, s);
CREATE PROCEDURE bad(OUT r b, INOUT s INTEGER) READS SQL DATA CALL p(r, s);
CREATE PROCEDURE io(INOUT r a) READS SQL DATA SELECT x INTO r FROM t WHERE x = r;
/* params 0 2 */
CALL q(?, ?);
/* params 7 */
CALL io(?);
/* params */
DROP TYPE a CASCADE;
SELECT routine_name FROM information_schema.routines WHERE routine_schema = 'PUBLIC';
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE PROCEDURE 1
-- error 42846: cannot coerce "PUBLIC"."A" to "PUBLIC"."B"
-- msg: CREATE PROCEDURE 1
-- error 42846: cannot coerce "PUBLIC"."A" to "PUBLIC"."B"
-- msg: CREATE PROCEDURE 1
-- #params CALL q(0.0e0, 2.0e0)
-- msg: CALL
-- R: 7 S: 3
-- #params CALL io(7.0e0)
-- msg: CALL
-- R: 7
-- msg: DROP TYPE 1
-- ROUTINE_NAME: BUMP
-- ROUTINE_NAME: TOTAL

-- # The assignment to an OUT or INOUT parameter can use an AS ASSIGNMENT cast,
-- # which is then a dependency of the procedure.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
CREATE PROCEDURE name(OUT v VARCHAR(10)) READS SQL DATA SELECT MAX(region) INTO v FROM sales;
CREATE PROCEDURE len(OUT n INTEGER) READS SQL DATA SELECT MAX(region) INTO n FROM sales;
CREATE PROCEDURE len2(OUT n INTEGER) READS SQL DATA CALL name(n);
/* params 0 */
CALL name(?);
CALL len(?);
CALL len2(?);
/* params */
DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
DROP CAST (CHARACTER VARYING AS INTEGER) CASCADE;
SELECT routine_name FROM information_schema.routines WHERE routine_schema = 'PUBLIC';
-- msg: CREATE CAST 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- msg: CREATE PROCEDURE 1
-- #params CALL name(0.0e0)
-- msg: CALL
-- V: US
-- #params CALL len(0.0e0)
-- msg: CALL
-- N: 2
-- #params CALL len2(0.0e0)
-- msg: CALL
-- N: 2
-- error 2BP01: dependent objects still exist on cast CHARACTER VARYING AS INTEGER: procedure ":memory:".PUBLIC.LEN
-- msg: DROP CAST 1
-- ROUTINE_NAME: BUMP
-- ROUTINE_NAME: NAME
-- ROUTINE_NAME: TOTAL
