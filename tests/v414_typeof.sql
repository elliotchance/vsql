-- # TYPEOF(expression) is a vsql extension (V414-03) that returns the declared
-- # type of an expression as a CHARACTER VARYING, such as 'INTEGER'.

VALUES TYPEOF(1);
VALUES TYPEOF(1.50);
VALUES TYPEOF(1.5E0);
VALUES TYPEOF('abc');
VALUES TYPEOF(CAST(NULL AS INTEGER));
-- COL1: INTEGER
-- COL1: NUMERIC(3, 2)
-- COL1: DOUBLE PRECISION
-- COL1: CHARACTER(3)
-- COL1: INTEGER

-- # The result is a CHARACTER VARYING with the length of the name.
/* types */
VALUES TYPEOF('abc');
-- COL1: CHARACTER(3) (CHARACTER VARYING(12))

-- # The modifiers of a type are in the result.
VALUES TYPEOF(CAST(1 AS DECIMAL(10, 2)));
VALUES TYPEOF(CAST('a' AS VARCHAR(5)));
VALUES TYPEOF(CAST('a' AS CHARACTER VARYING(5 OCTETS)));
VALUES TYPEOF(CAST('12:00:00' AS TIME(0) WITHOUT TIME ZONE));
VALUES TYPEOF(CAST('2020-01-01 12:00:00' AS TIMESTAMP(6) WITH TIME ZONE));
VALUES TYPEOF(CAST('1-2' AS INTERVAL DAY TO SECOND(6)));
-- COL1: DECIMAL(10, 2)
-- COL1: CHARACTER VARYING(5)
-- COL1: CHARACTER VARYING(5 OCTETS)
-- COL1: TIME(0) WITHOUT TIME ZONE
-- COL1: TIMESTAMP(6) WITH TIME ZONE
-- COL1: INTERVAL DAY(2) TO SECOND(6)

-- # It's the type, not the value, so a NULL still has its type.
VALUES TYPEOF(CAST(NULL AS DATE));
-- COL1: DATE

-- # The argument isn't evaluated.
VALUES TYPEOF(1 / 0);
-- COL1: INTEGER

-- # Thus, NEXT VALUE FOR in the argument does not advance the sequence.
CREATE SEQUENCE s;
SELECT TYPEOF(NEXT VALUE FOR s) FROM (VALUES 1) AS t;
SELECT NEXT VALUE FOR s FROM (VALUES 1) AS t;
-- msg: CREATE SEQUENCE 1
-- COL1: BIGINT
-- COL1: 1

-- # A subquery in the argument isn't evaluated, so more than one row is not a
-- # 21000 error.
CREATE TABLE t (a INTEGER);
INSERT INTO t VALUES (1), (2);
VALUES TYPEOF((SELECT a FROM t));
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: INTEGER

-- # A bare NULL has no type, so the parser needs a cast after it.
VALUES TYPEOF(NULL);
-- error 42601: syntax error: unexpected ")" at line 1, column 19 near "TYPEOF(NULL)", expecting "::"

-- # It needs one argument.
VALUES TYPEOF();
VALUES TYPEOF(1, 2);
-- error 42883: TYPEOF has 0 arguments but needs 1 argument
-- error 42883: TYPEOF has 2 arguments but needs 1 argument

-- # It is not an aggregate function.
VALUES TYPEOF(DISTINCT 1);
-- error 42601: syntax error: TYPEOF is not an aggregate function

-- # Arithmetic, aggregates and a column of a table.
CREATE TABLE items (price DECIMAL(7, 2), qty INTEGER);
INSERT INTO items (price, qty) VALUES (1.25, 3), (2.50, 4);
SELECT TYPEOF(price), TYPEOF(qty + 1), TYPEOF(SUM(qty)) FROM items;
-- # A column in the argument doesn't have to be a grouping column, because the
-- # argument isn't evaluated.
SELECT TYPEOF(price) AS t, COUNT(*) FROM items GROUP BY price;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: DECIMAL(7, 2) COL2: INTEGER COL3: BIGINT
-- T: DECIMAL(7, 2) COL2: 1
-- T: DECIMAL(7, 2) COL2: 1

-- # CASE and UNION have the type of their result.
VALUES TYPEOF(CASE WHEN TRUE THEN 1 ELSE 2.5 END);
/* extensions V201-01 */
SELECT TYPEOF(x) FROM (SELECT 1 AS x UNION ALL SELECT 2.5) AS s;
-- COL1: NUMERIC(11, 1)
-- COL1: NUMERIC(11, 1)
-- COL1: NUMERIC(11, 1)

-- # It is a VSQL function, like ERROR: the VSQL schema finds it, and
-- # VSQL.FUNCTIONS lists it with its result type.
VALUES VSQL.TYPEOF(1);
SELECT routine_schema, data_type FROM vsql.functions WHERE routine_name = 'TYPEOF';
-- COL1: INTEGER
-- ROUTINE_SCHEMA: VSQL DATA_TYPE: CHARACTER VARYING

/* flags */
CREATE TABLE f (x INT);
SELECT TYPEOF(x) FROM f;
-- #flags
-- msg: CREATE TABLE 1
-- #flags V414-03
