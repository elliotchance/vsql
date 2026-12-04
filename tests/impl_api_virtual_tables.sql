-- # A "virtual_table" directive registers a virtual table, which has its rows
-- # provided when it's read (see docs/language-v.rst, Virtual Tables).
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT, name VARCHAR(10)) AS VALUES ROW(1, 'kiwi'), ROW(2, 'pear') */
/* extensions V001-01 */
SELECT * FROM fruits;
EXPLAIN SELECT * FROM fruits;
-- ID: 1 NAME: kiwi
-- ID: 2 NAME: pear
-- EXPLAIN: VIRTUAL TABLE PUBLIC.FRUITS (ID INTEGER, NAME CHARACTER VARYING(10))
-- EXPLAIN: EXPR (":memory:".PUBLIC.FRUITS.ID INTEGER, ":memory:".PUBLIC.FRUITS.NAME CHARACTER VARYING(10))

/* virtual_table CREATE VIRTUAL TABLE fruits (id INT, name VARCHAR(10)) AS VALUES ROW(1, 'kiwi'), ROW(2, 'pear'), ROW(3, 'plum') */
SELECT name FROM fruits WHERE id > 1 ORDER BY name DESC;
-- NAME: plum
-- NAME: pear

-- # Each SELECT reads the rows again.
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT, name VARCHAR(10)) AS VALUES ROW(1, 'kiwi'), ROW(2, 'pear') */
SELECT COUNT(*) AS c FROM fruits;
SELECT COUNT(*) AS c FROM fruits;
-- C: 2
-- C: 2

-- # A virtual table without any rows.
/* virtual_table CREATE VIRTUAL TABLE nothing (x INT) AS SELECT * FROM (VALUES 1) AS t (x) WHERE x > 1 */
SELECT * FROM nothing;
SELECT COUNT(*) AS c FROM nothing;
-- C: 0

-- # Any type, and NULL.
/* virtual_table CREATE VIRTUAL TABLE t (a INT, b VARCHAR(20), c DOUBLE PRECISION, d BOOLEAN, e DATE) AS VALUES ROW(1, 'x', 1.5e0, TRUE, DATE '2022-06-30'), ROW(CAST(NULL AS INT), CAST(NULL AS VARCHAR(20)), CAST(NULL AS DOUBLE PRECISION), CAST(NULL AS BOOLEAN), CAST(NULL AS DATE)) */
SELECT * FROM t;
-- A: 1 B: x C: 1.5e0 D: TRUE E: 2022-06-30
-- A: NULL B: NULL C: NULL D: UNKNOWN E: NULL

-- # Each value is converted to the type of its column, like an INSERT.
/* types */
/* virtual_table CREATE VIRTUAL TABLE t (a BIGINT, b VARCHAR(20), c NUMERIC(5, 2)) AS VALUES ROW(1, 'x', 1.5) */
SELECT * FROM t;
-- A: 1 (BIGINT) B: x (CHARACTER VARYING(20)) C: 1.50 (NUMERIC(5, 2))

/* virtual_table CREATE VIRTUAL TABLE t (b VARCHAR(2)) AS VALUES 'abc' */
SELECT * FROM t;
-- error 22001: string data right truncation for CHARACTER VARYING(2)

/* virtual_table CREATE VIRTUAL TABLE t (a INT) AS VALUES 'x' */
SELECT * FROM t;
-- error 42846: cannot coerce CHARACTER(1) to INTEGER

-- # Each row must have a value for each column.
/* virtual_table CREATE VIRTUAL TABLE t (a INT, b INT) AS VALUES 1 */
SELECT * FROM t;
-- error 42601: syntax error: virtual table PUBLIC.T has 2 columns, but a row has 1 value

-- # A virtual table can't have the same name as a table, or another virtual
-- # table.
CREATE TABLE fruits (id INT);
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT) AS VALUES 1 */
SELECT * FROM fruits;
-- msg: CREATE TABLE 1
-- error 42P07: duplicate table: ":memory:".PUBLIC.FRUITS

-- # Either way round, the second one is an error and the first one stays.
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT) AS VALUES 1 */
CREATE TABLE fruits (id INT);
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT) AS VALUES 2 */
SELECT * FROM fruits;
-- error 42P07: duplicate table: ":memory:".PUBLIC.FRUITS
-- error 42P07: duplicate table: ":memory:".PUBLIC.FRUITS
-- ID: 1

-- # A virtual table can be joined with a real table.
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT, name VARCHAR(10)) AS VALUES ROW(1, 'kiwi'), ROW(2, 'pear') */
CREATE TABLE prices (fruit_id INT, price INT);
INSERT INTO prices (fruit_id, price) VALUES (1, 30), (2, 45);
SELECT name, price FROM fruits JOIN prices ON id = fruit_id ORDER BY price DESC;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- NAME: pear PRICE: 45
-- NAME: kiwi PRICE: 30

-- # It can be read in a derived table, like any other table.
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT, name VARCHAR(10)) AS VALUES ROW(1, 'kiwi'), ROW(2, 'pear') */
SELECT * FROM (SELECT name FROM fruits WHERE id = 2) AS t;
-- NAME: pear

-- # It can be in a schema other than PUBLIC.
CREATE SCHEMA s;
/* virtual_table CREATE VIRTUAL TABLE s.t (x INT) AS VALUES 1 */
SELECT * FROM s.t;
-- msg: CREATE SCHEMA 1
-- X: 1

-- # The schema must exist.
/* virtual_table CREATE VIRTUAL TABLE nope.t (x INT) AS VALUES 1 */
SELECT * FROM nope.t;
-- error 3F000: invalid schema name: NOPE
-- error 3F000: invalid schema name: NOPE

-- # Only a CREATE VIRTUAL TABLE can be registered.
/* virtual_table VALUES (1) AS VALUES 1 */
-- error 42601: syntax error: must provide a CREATE VIRTUAL TABLE statement

/* virtual_table CREATE TABLE fruits (id INT) AS VALUES 1 */
-- error 42601: syntax error: must provide a CREATE VIRTUAL TABLE statement

-- # A CREATE VIRTUAL TABLE only has the name and type of each column.
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT PRIMARY KEY) AS VALUES 1 */
-- error 42601: syntax error: unexpected PRIMARY at line 1, column 37 near "(id INT PRIMARY KEY", expecting "," or ")"

/* virtual_table CREATE VIRTUAL TABLE fruits (id INT NOT NULL) AS VALUES 1 */
-- error 42601: syntax error: unexpected NOT at line 1, column 37 near "(id INT NOT NULL", expecting "," or ")"

/* virtual_table CREATE VIRTUAL TABLE fruits (id INT DEFAULT 1) AS VALUES 1 */
-- error 42601: syntax error: unexpected DEFAULT at line 1, column 37 near "(id INT DEFAULT 1", expecting "," or ")"

/* virtual_table CREATE VIRTUAL TABLE fruits (id INT, UNIQUE (id)) AS VALUES 1 */
-- error 42601: syntax error: unexpected UNIQUE at line 1, column 38 near "id INT, UNIQUE ("

/* virtual_table CREATE VIRTUAL TABLE fruits (id) AS VALUES 1 */
-- error 42601: syntax error: unexpected ")" at line 1, column 32 near "fruits (id)"

/* virtual_table CREATE VIRTUAL TABLE fruits (LIKE t) AS VALUES 1 */
-- error 42601: syntax error: unexpected LIKE at line 1, column 30 near "TABLE fruits (LIKE t"

-- # SQLite's form, with USING and a module, isn't supported.
/* virtual_table CREATE VIRTUAL TABLE fruits USING fts5(id) AS VALUES 1 */
-- error 42601: syntax error: CREATE VIRTUAL TABLE has columns rather than USING, such as CREATE VIRTUAL TABLE t (x INTEGER)

-- # VIRTUAL is a non-reserved word.
/* virtual_table CREATE VIRTUAL TABLE virtual (virtual INT) AS VALUES 1 */
SELECT virtual FROM virtual;
-- VIRTUAL: 1

-- # A CREATE VIRTUAL TABLE can't be run as a statement, since there's no
-- # function to provide its rows.
/* extensions V005-01 */
/* flags */
CREATE VIRTUAL TABLE fruits (id INT);
-- #flags V005-01
-- error 42601: syntax error: CREATE VIRTUAL TABLE can only be used to register a virtual table

-- # A virtual table can only be read. INSERT, UPDATE, DELETE and DROP TABLE
-- # only look for tables stored in the catalog, so they don't find it, and
-- # its rows are unchanged.
/* virtual_table CREATE VIRTUAL TABLE fruits (id INT, name VARCHAR(10)) AS VALUES ROW(1, 'kiwi') */
INSERT INTO fruits (id, name) VALUES (2, 'pear');
UPDATE fruits SET name = 'pear';
DELETE FROM fruits;
DROP TABLE fruits RESTRICT;
SELECT * FROM fruits;
-- error 42P01: no such table: ":memory:".PUBLIC.FRUITS
-- error 42P01: no such table: ":memory:".PUBLIC.FRUITS
-- error 42P01: no such table: ":memory:".PUBLIC.FRUITS
-- error 42P01: no such table: ":memory:".PUBLIC.FRUITS
-- ID: 1 NAME: kiwi
