-- # A COLLATE after the constraints of a column is the collation of the
-- # column (F692).
/* flags */
CREATE TABLE t (x VARCHAR(10) NOT NULL PRIMARY KEY COLLATE ucs_basic_ci);
-- #flags F690, F692
-- msg: CREATE TABLE 1

-- # It is the same as the COLLATE of the data type.
CREATE TABLE t (x VARCHAR(10) PRIMARY KEY COLLATE ucs_basic_ci);
INSERT INTO t (x) VALUES ('a');
INSERT INTO t (x) VALUES ('A');
SELECT x FROM t WHERE x = 'A ';
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- X: a

-- # INFORMATION_SCHEMA has the collation of the column.
CREATE TABLE t (x CHAR(3) DEFAULT 'x' NOT NULL COLLATE ucs_basic_no_pad, y VARCHAR(5));
SELECT column_name, collation_name FROM information_schema.columns
WHERE table_name = 'T' ORDER BY column_name;
-- msg: CREATE TABLE 1
-- COLUMN_NAME: X COLLATION_NAME: UCS_BASIC_NO_PAD
-- COLUMN_NAME: Y COLLATION_NAME: UCS_BASIC

-- # A collation of a schema.
CREATE COLLATION public.ci FOR utf8 FROM ucs_basic_ci NO PAD;
CREATE TABLE t (x VARCHAR(10) UNIQUE COLLATE public.ci);
INSERT INTO t (x) VALUES ('a');
INSERT INTO t (x) VALUES ('A');
-- msg: CREATE COLLATION 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23505: violates unique constraint: UNIQUE (X) on ":memory:".PUBLIC.T

-- # ALTER TABLE ADD COLUMN can have one too.
CREATE TABLE t (id INT);
INSERT INTO t (id) VALUES (1);
ALTER TABLE t ADD COLUMN x VARCHAR(10) DEFAULT 'a' NOT NULL COLLATE ucs_basic_ci;
SELECT x = 'A' AS c FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: ALTER TABLE 1
-- C: TRUE

-- # The data type must be a character string.
CREATE TABLE t (x INT NOT NULL COLLATE ucs_basic_ci);
-- error 42804: data type mismatch COLLATE needs a character string: expected CHARACTER VARYING but got INTEGER

-- # The data type cannot also have a COLLATE.
CREATE TABLE t (x VARCHAR(10) COLLATE ucs_basic NOT NULL COLLATE ucs_basic_ci);
-- error 42601: syntax error: the column X already has a COLLATE in its data type

-- # A generated column needs a data type.
CREATE TABLE t (y VARCHAR(10), x GENERATED ALWAYS AS (UPPER(y)) COLLATE ucs_basic_ci);
-- error 42601: syntax error: COLLATE ucs_basic_ci needs a data type for the column X

-- # A generated column with a data type.
CREATE TABLE t (y VARCHAR(10), x VARCHAR(10) GENERATED ALWAYS AS (UPPER(y)) COLLATE ucs_basic_ci);
INSERT INTO t (y) VALUES ('a');
SELECT x = 'a' AS c FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- C: TRUE

-- # A collation that does not exist.
CREATE TABLE t (x VARCHAR(10) NOT NULL COLLATE foo);
-- error 42704: no such collation: INFORMATION_SCHEMA.FOO
