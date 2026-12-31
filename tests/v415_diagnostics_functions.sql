-- # The diagnostics functions are vsql extensions (V415-01 to V415-41) that
-- # read the diagnostics area of the previous statement of the connection.

-- # ROW_COUNT is the number of rows that the previous statement inserted,
-- # updated, deleted or merged. It's the same value as SQLRowCount in libvsql.

-- # It's 0 before the first statement.
/* types */
VALUES ROW_COUNT();
-- COL1: 0 (BIGINT)

CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (NULL), (NULL), (NULL);
VALUES ROW_COUNT();
UPDATE t SET x = 2 WHERE x IS NULL;
VALUES ROW_COUNT();
DELETE FROM t WHERE x = 2;
VALUES ROW_COUNT();
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- COL1: 4
-- msg: UPDATE 3
-- COL1: 3
-- msg: DELETE 3
-- COL1: 3

CREATE TABLE t (x INT, y INT);
INSERT INTO t VALUES (1, 1);
MERGE INTO t USING (VALUES 1, 2, 3) AS s (x) ON t.x = s.x
WHEN MATCHED THEN UPDATE SET y = 2
WHEN NOT MATCHED THEN INSERT VALUES (s.x, 0);
VALUES ROW_COUNT();
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: MERGE 3
-- COL1: 3

-- # A statement that doesn't change any rows is 0.
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1);
UPDATE t SET x = 2 WHERE x > 5;
VALUES ROW_COUNT();
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- warning 02000: no data
-- msg: UPDATE 0
-- COL1: 0

-- # It's 0 after any other statement, such as DDL, a query (even ROW_COUNT()
-- # itself) or a statement that fails, even when it can't be parsed.
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (2);
CREATE TABLE u (y INT);
VALUES ROW_COUNT();
INSERT INTO t VALUES (3), (4);
SELECT * FROM t WHERE x < 2;
VALUES ROW_COUNT();
INSERT INTO t VALUES (5), (6);
VALUES ROW_COUNT();
VALUES ROW_COUNT();
INSERT INTO t VALUES (7), (8);
INSERT INTO t VALUES (9), (1 / 0);
VALUES ROW_COUNT();
INSERT INTO t VALUES (9);
INSRT INTO t VALUES (9);
VALUES ROW_COUNT();
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: CREATE TABLE 1
-- COL1: 0
-- msg: INSERT 2
-- X: 1
-- COL1: 0
-- msg: INSERT 2
-- COL1: 2
-- COL1: 0
-- msg: INSERT 2
-- error 22012: division by zero
-- COL1: 0
-- msg: INSERT 1
-- error 42601: syntax error: unexpected identifier at line 1, column 1 near "INSRT INTO"
-- COL1: 0

-- # It's the row count of the previous statement while a statement runs, so an
-- # INSERT can record it.
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (2), (3);
INSERT INTO t VALUES (ROW_COUNT());
SELECT * FROM t WHERE x > 2;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: INSERT 1
-- X: 3
-- X: 3

-- # TRANSACTION_ACTIVE is 1 when there's an SQL-transaction after the
-- # previous statement, otherwise 0. Without START TRANSACTION each statement
-- # is a transaction of its own, which has ended.
/* types */
VALUES TRANSACTION_ACTIVE();
START TRANSACTION;
VALUES TRANSACTION_ACTIVE();
VALUES TRANSACTION_ACTIVE();
COMMIT;
VALUES TRANSACTION_ACTIVE();
-- COL1: 0 (BIGINT)
-- msg: START TRANSACTION
-- COL1: 1 (BIGINT)
-- COL1: 1 (BIGINT)
-- msg: COMMIT
-- COL1: 0 (BIGINT)

-- # RETURNED_SQLSTATE and MESSAGE_TEXT are the SQLSTATE and message of a
-- # condition (an error or warning) of the previous statement, which is
-- # condition 1 by default. They're NULL when there isn't one, such as after a
-- # statement that succeeded without a warning.
/* types */
VALUES ROW(RETURNED_SQLSTATE(), MESSAGE_TEXT());
VALUES 1 / 0;
VALUES ROW(RETURNED_SQLSTATE(), MESSAGE_TEXT(), RETURNED_SQLSTATE(1), MESSAGE_TEXT(1), RETURNED_SQLSTATE(2), MESSAGE_TEXT(2));
-- COL1: NULL (CHARACTER VARYING) COL2: NULL (CHARACTER VARYING)
-- error 22012: division by zero
-- COL1: 22012 (CHARACTER VARYING) COL2: division by zero (CHARACTER VARYING) COL3: 22012 (CHARACTER VARYING) COL4: division by zero (CHARACTER VARYING) COL5: NULL (CHARACTER VARYING) COL6: NULL (CHARACTER VARYING)

-- # A statement that can't be parsed or prepared has a condition too.
SELEC 1;
VALUES RETURNED_SQLSTATE();
SELECT * FROM missing;
VALUES RETURNED_SQLSTATE();
-- error 42601: syntax error: unexpected identifier at line 1, column 1 near "SELEC 1"
-- COL1: 42601
-- error 42P01: no such table: ":memory:".PUBLIC.MISSING
-- COL1: 42P01

-- # A warning is a condition, and no data (02000) is condition 1.
CREATE TABLE t (x INT);
UPDATE t SET x = 1;
VALUES ROW(RETURNED_SQLSTATE(), MESSAGE_TEXT());
VALUES CAST('abcde' AS CHARACTER(3)) || CAST('abcde' AS CHARACTER(3));
VALUES ROW(RETURNED_SQLSTATE(1), RETURNED_SQLSTATE(2), RETURNED_SQLSTATE(3));
-- msg: CREATE TABLE 1
-- warning 02000: no data
-- msg: UPDATE 0
-- COL1: 02000 COL2: no data
-- warning 01004: string data, right truncation
-- warning 01004: string data, right truncation
-- COL1: abcabc
-- COL1: 01004 COL2: 01004 COL3: NULL

-- # A condition number less than 1 is never a condition.
/* extensions V415-26 */
VALUES RETURNED_SQLSTATE(0);
VALUES MESSAGE_TEXT(-1);
VALUES DIAGNOSTICS(MESSAGE_TEXT, 0);
-- error 35000: invalid condition number
-- error 35000: invalid condition number
-- error 35000: invalid condition number

-- # DIAGNOSTICS reads any item of the diagnostics area, by its name in GET
-- # DIAGNOSTICS. An exact numeric item is a BIGINT, and the others are
-- # CHARACTER VARYING.
/* extensions V415-05 V415-06 V415-07 V415-08 V415-09 V415-10 V415-11 V415-12 V415-13 V415-14 */
/* types */
CREATE TABLE t (x INT);
INSERT INTO t VALUES (1), (2);
VALUES ROW(DIAGNOSTICS(NUMBER), DIAGNOSTICS(MORE), DIAGNOSTICS(COMMAND_FUNCTION), DIAGNOSTICS(COMMAND_FUNCTION_CODE), DIAGNOSTICS(DYNAMIC_FUNCTION), DIAGNOSTICS(DYNAMIC_FUNCTION_CODE), DIAGNOSTICS(ROW_COUNT), DIAGNOSTICS(TRANSACTIONS_COMMITTED), DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK), DIAGNOSTICS(TRANSACTION_ACTIVE));
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: 0 (BIGINT) COL2: N (CHARACTER VARYING) COL3: INSERT (CHARACTER VARYING) COL4: 50 (BIGINT) COL5:  (CHARACTER VARYING) COL6: 0 (BIGINT) COL7: 2 (BIGINT) COL8: 0 (BIGINT) COL9: 0 (BIGINT) COL10: 0 (BIGINT)

-- # COMMIT commits an SQL-transaction, and ROLLBACK (or an error that ends
-- # the SQL-transaction) rolls one back.
/* extensions V415-05 V415-13 V415-14 */
START TRANSACTION;
COMMIT;
VALUES ROW(DIAGNOSTICS(TRANSACTIONS_COMMITTED), DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK), DIAGNOSTICS(command_function));
START TRANSACTION;
ROLLBACK;
VALUES ROW(DIAGNOSTICS(TRANSACTIONS_COMMITTED), DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK));
-- msg: START TRANSACTION
-- msg: COMMIT
-- COL1: 1 COL2: 0 COL3: COMMIT WORK
-- msg: START TRANSACTION
-- msg: ROLLBACK
-- COL1: 0 COL2: 1

-- # DIAGNOSTICS SIZE is the most conditions that are kept, and then MORE is Y.
/* extensions V415-09 V415-10 */
SET TRANSACTION DIAGNOSTICS SIZE 1;
VALUES CAST('abcde' AS CHARACTER(3)) || CAST('abcde' AS CHARACTER(3));
VALUES ROW(DIAGNOSTICS(NUMBER), DIAGNOSTICS(MORE));
-- msg: SET TRANSACTION
-- warning 01004: string data, right truncation
-- COL1: abcabc
-- COL1: 1 COL2: Y

-- # A condition information item is of condition n. It's NULL when there
-- # isn't that condition.
/* extensions V415-16 V415-18 V415-19 V415-23 V415-24 V415-25 V415-26 V415-29 V415-30 V415-32 V415-37 */
/* types */
VALUES 1 / 0;
VALUES ROW(DIAGNOSTICS(RETURNED_SQLSTATE, 1), DIAGNOSTICS(MESSAGE_TEXT, 1), DIAGNOSTICS(MESSAGE_LENGTH, 1), DIAGNOSTICS(MESSAGE_OCTET_LENGTH, 1), DIAGNOSTICS(CONDITION_NUMBER, 1), DIAGNOSTICS(CLASS_ORIGIN, 1), DIAGNOSTICS(SUBCLASS_ORIGIN, 1), DIAGNOSTICS(CURSOR_NAME, 1), DIAGNOSTICS(CONNECTION_NAME, 1), DIAGNOSTICS(ROUTINE_NAME, 1), DIAGNOSTICS(PARAMETER_ORDINAL_POSITION, 1), DIAGNOSTICS(MESSAGE_TEXT, 2), DIAGNOSTICS(MESSAGE_LENGTH, 2));
-- error 22012: division by zero
-- COL1: 22012 (CHARACTER VARYING) COL2: division by zero (CHARACTER VARYING) COL3: 16 (BIGINT) COL4: 16 (BIGINT) COL5: 1 (BIGINT) COL6: ISO 9075 (CHARACTER VARYING) COL7: ISO 9075 (CHARACTER VARYING) COL8:  (CHARACTER VARYING) COL9:  (CHARACTER VARYING) COL10:  (CHARACTER VARYING) COL11: 0 (BIGINT) COL12: NULL (CHARACTER VARYING) COL13: NULL (BIGINT)

-- # An SQLSTATE that isn't defined by the standard has an origin of vsql.
/* extensions V415-15 V415-16 V415-34 V415-37 V415-38 */
SELECT * FROM missing;
VALUES ROW(DIAGNOSTICS(CLASS_ORIGIN, 1), DIAGNOSTICS(SUBCLASS_ORIGIN, 1), DIAGNOSTICS(SCHEMA_NAME, 1), DIAGNOSTICS(TABLE_NAME, 1), DIAGNOSTICS(CATALOG_NAME, 1) <> '');
-- error 42P01: no such table: ":memory:".PUBLIC.MISSING
-- COL1: ISO 9075 COL2: vsql COL3: PUBLIC COL4: MISSING COL5: TRUE

-- # The constraint of an integrity constraint violation, and the column that
-- # doesn't exist.
/* extensions V415-17 V415-20 V415-21 V415-22 V415-38 */
CREATE TABLE t (x INT CONSTRAINT one_x UNIQUE);
INSERT INTO t VALUES (1);
INSERT INTO t VALUES (1);
VALUES ROW(DIAGNOSTICS(CONSTRAINT_NAME, 1), DIAGNOSTICS(CONSTRAINT_SCHEMA, 1), DIAGNOSTICS(CONSTRAINT_CATALOG, 1) <> '', DIAGNOSTICS(TABLE_NAME, 1));
SELECT y FROM t;
VALUES ROW(DIAGNOSTICS(TABLE_NAME, 1), DIAGNOSTICS(COLUMN_NAME, 1));
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23505: violates unique constraint: UNIQUE (X) on ":memory:".PUBLIC.T
-- COL1: ONE_X COL2: PUBLIC COL3: TRUE COL4: T
-- error 42703: no such column: ":memory:".PUBLIC.Y
-- COL1:  COL2: Y

-- # The cursor of an invalid cursor state.
/* extensions V108-01 V109-01 V110-01 V415-23 */
CREATE TABLE t (x INT);
DECLARE c CURSOR FOR SELECT * FROM t;
OPEN c;
FETCH c;
VALUES DIAGNOSTICS(CURSOR_NAME, 1);
-- msg: CREATE TABLE 1
-- msg: DECLARE CURSOR
-- msg: OPEN
-- error 24000: invalid cursor state: cursor C is not open
-- COL1: C

-- # The item is a name, so a column with the same name isn't used. A
-- # statement information item can't have a condition number, and a condition
-- # information item needs one, which must be exact numeric.
/* extensions V415-11 V415-26 */
CREATE TABLE t (row_count INT, x DOUBLE PRECISION);
INSERT INTO t VALUES (5, 1.5);
SELECT DIAGNOSTICS(row_count) FROM t;
VALUES DIAGNOSTICS(nope);
VALUES DIAGNOSTICS('ROW_COUNT');
VALUES DIAGNOSTICS(ROW_COUNT, 1);
VALUES DIAGNOSTICS(MESSAGE_TEXT);
SELECT DIAGNOSTICS(MESSAGE_TEXT, x) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: 1
-- error 42601: syntax error: DIAGNOSTICS has no item nope
-- error 42601: syntax error: unexpected string at line 1, column 20 near "VALUES DIAGNOSTICS('ROW_COUNT')"
-- error 42601: syntax error: DIAGNOSTICS(ROW_COUNT) is a statement information item, so it cannot have a condition number
-- error 42601: syntax error: DIAGNOSTICS(MESSAGE_TEXT, n) is a condition information item, so it needs a condition number
-- error 42804: data type mismatch in the condition number of DIAGNOSTICS(MESSAGE_TEXT, n): expected SMALLINT, INTEGER or BIGINT but got DOUBLE PRECISION

-- # DIAGNOSTICS is still a name everywhere else.
/* extensions V001-01 V415-11 V415-24 */
CREATE TABLE diagnostics (diagnostics INT);
INSERT INTO diagnostics VALUES (1);
SELECT diagnostics FROM diagnostics;
EXPLAIN SELECT * FROM diagnostics WHERE diagnostics = DIAGNOSTICS(ROW_COUNT) OR diagnostics = DIAGNOSTICS(MESSAGE_LENGTH, 1);
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- DIAGNOSTICS: 1
-- STEP: 1 DESCRIPTION: Read all of DIAGNOSTICS
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where DIAGNOSTICS = DIAGNOSTICS(ROW_COUNT) OR DIAGNOSTICS = DIAGNOSTICS(MESSAGE_LENGTH, 1)
-- STEP: 3 DESCRIPTION: Calculate DIAGNOSTICS from step 2

-- # The condition number can be any exact numeric expression, and the result
-- # is NULL when it's NULL.
/* extensions V415-30 */
VALUES 1 / 0;
VALUES ROW(DIAGNOSTICS(RETURNED_SQLSTATE, 3 - 2), DIAGNOSTICS(RETURNED_SQLSTATE, CAST(NULL AS INT)));
-- error 22012: division by zero
-- COL1: 22012 COL2: NULL

-- # ROW_COUNT and TRANSACTION_ACTIVE don't have arguments.
VALUES ROW_COUNT('x');
-- error 42883: function does not exist: ROW_COUNT(CHARACTER(1))

-- # They depend on the connection, so they can't be in a CHECK constraint or a
-- # generated column.
/* extensions V415-10 */
CREATE TABLE c (a BIGINT, CHECK (a <> ROW_COUNT()));
CREATE TABLE c (a BIGINT, b BIGINT GENERATED ALWAYS AS (DIAGNOSTICS(NUMBER)));
-- error 42601: syntax error: non-deterministic function ROW_COUNT cannot be used in a CHECK constraint
-- error 42601: syntax error: non-deterministic function DIAGNOSTICS cannot be used in a generation expression

-- # The flagger. Each item of DIAGNOSTICS has its own code, from V415-05.
/* extensions V415-05 V415-06 V415-07 V415-08 V415-09 V415-10 V415-11 V415-12 V415-13 V415-14 V415-15 V415-16 V415-17 V415-18 V415-19 V415-20 V415-21 V415-22 V415-23 V415-24 V415-25 V415-26 V415-27 V415-28 V415-29 V415-30 V415-31 V415-32 V415-33 V415-34 V415-35 V415-36 V415-37 V415-38 V415-39 V415-40 V415-41 */
/* flags */
VALUES ROW(ROW_COUNT(), TRANSACTION_ACTIVE(), RETURNED_SQLSTATE(), MESSAGE_TEXT(1)) IS NULL;
VALUES ROW(DIAGNOSTICS(COMMAND_FUNCTION), DIAGNOSTICS(COMMAND_FUNCTION_CODE), DIAGNOSTICS(DYNAMIC_FUNCTION), DIAGNOSTICS(DYNAMIC_FUNCTION_CODE), DIAGNOSTICS(MORE), DIAGNOSTICS(NUMBER), DIAGNOSTICS(ROW_COUNT), DIAGNOSTICS(TRANSACTION_ACTIVE), DIAGNOSTICS(TRANSACTIONS_COMMITTED), DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK), DIAGNOSTICS(CATALOG_NAME, 1), DIAGNOSTICS(CLASS_ORIGIN, 1), DIAGNOSTICS(COLUMN_NAME, 1), DIAGNOSTICS(CONDITION_NUMBER, 1), DIAGNOSTICS(CONNECTION_NAME, 1), DIAGNOSTICS(CONSTRAINT_CATALOG, 1), DIAGNOSTICS(CONSTRAINT_NAME, 1), DIAGNOSTICS(CONSTRAINT_SCHEMA, 1), DIAGNOSTICS(CURSOR_NAME, 1), DIAGNOSTICS(MESSAGE_LENGTH, 1), DIAGNOSTICS(MESSAGE_OCTET_LENGTH, 1), DIAGNOSTICS(MESSAGE_TEXT, 1), DIAGNOSTICS(PARAMETER_MODE, 1), DIAGNOSTICS(PARAMETER_NAME, 1), DIAGNOSTICS(PARAMETER_ORDINAL_POSITION, 1), DIAGNOSTICS(RETURNED_SQLSTATE, 1), DIAGNOSTICS(ROUTINE_CATALOG, 1), DIAGNOSTICS(ROUTINE_NAME, 1), DIAGNOSTICS(ROUTINE_SCHEMA, 1), DIAGNOSTICS(SCHEMA_NAME, 1), DIAGNOSTICS(SERVER_NAME, 1), DIAGNOSTICS(SPECIFIC_NAME, 1), DIAGNOSTICS(SUBCLASS_ORIGIN, 1), DIAGNOSTICS(TABLE_NAME, 1), DIAGNOSTICS(TRIGGER_CATALOG, 1), DIAGNOSTICS(TRIGGER_NAME, 1), DIAGNOSTICS(TRIGGER_SCHEMA, 1)) IS NULL;
-- #flags F641, F661, T051, V415-01, V415-02, V415-03, V415-04
-- COL1: FALSE
-- #flags F641, F661, T051, V415-05, V415-06, V415-07, V415-08, V415-09, V415-10, V415-11, V415-12, V415-13, V415-14, V415-15, V415-16, V415-17, V415-18, V415-19, V415-20, V415-21, V415-22, V415-23, V415-24, V415-25, V415-26, V415-27, V415-28, V415-29, V415-30, V415-31, V415-32, V415-33, V415-34, V415-35, V415-36, V415-37, V415-38, V415-39, V415-40, V415-41
-- COL1: FALSE
