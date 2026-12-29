-- # A parameter that is AS LOCATOR gets a locator (an INTEGER) that identifies
-- # the value, not the value. A NULL has no locator.
/* external_function CREATE FUNCTION show_locators(a CLOB AS LOCATOR, b BLOB AS LOCATOR, c INTEGER) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
VALUES show_locators('abc', X'0102', 3);
VALUES show_locators(CAST(NULL AS CLOB), X'03', 4);
-- COL1: [1][2][3]
-- COL1: [NULL][3][4]

-- # A parameter that is AS LOCATOR also gets a locator with RETURNS NULL ON NULL
-- # INPUT, when no argument is NULL.
/* external_function CREATE FUNCTION strict_locators(a CLOB AS LOCATOR, b INTEGER) RETURNS VARCHAR(50) LANGUAGE C NO SQL RETURNS NULL ON NULL INPUT EXTERNAL */
/* external_function CREATE FUNCTION strict_clob(x CLOB AS LOCATOR) RETURNS CLOB(10) AS LOCATOR LANGUAGE C NO SQL RETURNS NULL ON NULL INPUT EXTERNAL */
VALUES strict_locators('abc', 7);
VALUES ROW(strict_locators(CAST(NULL AS CLOB), 7), strict_clob('hello'), strict_clob(CAST(NULL AS CLOB)));
-- COL1: [1][7]
-- COL1: NULL COL2: hello COL3: NULL

-- # A function that RETURNS ... AS LOCATOR returns a locator, and the result is
-- # the value that the locator identifies. It is assigned to the type of the
-- # result.
/* external_function CREATE FUNCTION same_clob(x CLOB AS LOCATOR) RETURNS CLOB(10) AS LOCATOR LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION same_blob(x BLOB AS LOCATOR) RETURNS BLOB AS LOCATOR LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION short_clob(x CLOB AS LOCATOR) RETURNS CLOB(2) AS LOCATOR LANGUAGE C NO SQL EXTERNAL */
VALUES ROW(same_clob('hello'), same_blob(X'00FF'), same_clob(CAST(NULL AS CLOB)));
VALUES short_clob('abc');
-- COL1: hello COL2: 00FF COL3: NULL
-- error 22001: string data right truncation for CHARACTER LARGE OBJECT(2)

-- # A locator is valid until the transaction ends, or until a rollback to a
-- # savepoint before it. A locator that isn't valid is a 0F001 error.
/* external_function CREATE FUNCTION keep(x CLOB AS LOCATOR) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION lob_at(x INTEGER) RETURNS CLOB AS LOCATOR LANGUAGE C NO SQL EXTERNAL */
START TRANSACTION;
VALUES keep('first');
SAVEPOINT s;
VALUES keep('second');
VALUES ROW(lob_at(1), lob_at(2));
ROLLBACK TO SAVEPOINT s;
VALUES lob_at(1);
VALUES lob_at(2);
COMMIT;
VALUES lob_at(1);
VALUES lob_at(CAST(NULL AS INTEGER));
-- msg: START TRANSACTION
-- COL1: [1]
-- msg: SAVEPOINT
-- COL1: [2]
-- COL1: first COL2: second
-- msg: ROLLBACK
-- COL1: first
-- error 0F001: invalid LOB locator: 2
-- msg: COMMIT
-- error 0F001: invalid LOB locator: 1
-- COL1: NULL

-- # Locators are not reused, so a locator from an older transaction is never
-- # valid again.
/* external_function CREATE FUNCTION keep(x CLOB AS LOCATOR) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
/* external_function CREATE FUNCTION lob_at(x INTEGER) RETURNS CLOB AS LOCATOR LANGUAGE C NO SQL EXTERNAL */
VALUES keep('a');
START TRANSACTION;
VALUES keep('b');
VALUES lob_at(1);
ROLLBACK;
VALUES lob_at(2);
-- COL1: [1]
-- msg: START TRANSACTION
-- COL1: [2]
-- error 0F001: invalid LOB locator: 1
-- msg: ROLLBACK
-- error 0F001: invalid LOB locator: 2

-- # The ROUTINES and PARAMETERS views show which result and parameters are AS
-- # LOCATOR.
/* external_function CREATE FUNCTION locators(a CLOB AS LOCATOR, b CLOB) RETURNS BLOB AS LOCATOR LANGUAGE C NO SQL EXTERNAL */
SELECT routine_name, data_type, as_locator FROM information_schema.routines WHERE routine_name = 'LOCATORS';
SELECT ordinal_position, data_type, as_locator FROM information_schema.parameters WHERE specific_name LIKE 'LOCATORS%' ORDER BY ordinal_position;
-- ROUTINE_NAME: LOCATORS DATA_TYPE: BINARY LARGE OBJECT AS_LOCATOR: YES
-- ORDINAL_POSITION: 1 DATA_TYPE: CHARACTER LARGE OBJECT AS_LOCATOR: YES
-- ORDINAL_POSITION: 2 DATA_TYPE: CHARACTER LARGE OBJECT AS_LOCATOR: NO

-- # A BLOB locator is Feature T049, and a CLOB locator is Feature T039.
/* flags */
CREATE FUNCTION f(x BLOB AS LOCATOR) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS CLOB AS LOCATOR LANGUAGE C NO SQL EXTERNAL;
-- #flags B122, T045, T049
-- error 0A000: CREATE FUNCTION can only register a C function, see VSQLCreateFunction
-- #flags B122, T039, T046
-- error 0A000: CREATE FUNCTION can only register a C function, see VSQLCreateFunction

-- # Only a large object can be AS LOCATOR, and only in an external function.
CREATE FUNCTION f(x INTEGER AS LOCATOR) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL;
CREATE FUNCTION f(x INTEGER) RETURNS VARCHAR(10) AS LOCATOR LANGUAGE C NO SQL EXTERNAL;
CREATE FUNCTION f(x CLOB AS LOCATOR) RETURNS INTEGER CONTAINS SQL RETURN 1;
CREATE FUNCTION f(x INTEGER) RETURNS CLOB AS LOCATOR CONTAINS SQL RETURN 'a';
-- error 42601: syntax error: only a BINARY LARGE OBJECT or CHARACTER LARGE OBJECT can be AS LOCATOR, not INTEGER
-- error 42601: syntax error: only a BINARY LARGE OBJECT or CHARACTER LARGE OBJECT can be AS LOCATOR, not CHARACTER VARYING(10)
-- error 42601: syntax error: a function with RETURN cannot have AS LOCATOR
-- error 42601: syntax error: a function with RETURN cannot have AS LOCATOR
