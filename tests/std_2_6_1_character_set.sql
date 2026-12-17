-- # The CHARACTER SET clause of a data type names a character set (F461). vsql
-- # has four character sets: UTF8, which is the character set of every value,
-- # and SQL_CHARACTER, SQL_TEXT and SQL_IDENTIFIER (see std_2_10_5_character_set_specification.v).
-- # It does not change the type.
CREATE TABLE t (x CHARACTER(3) CHARACTER SET UTF8, y VARCHAR(4) CHARACTER SET UTF8, z CLOB CHARACTER SET UTF8);
INSERT INTO t (x, y, z) VALUES ('a', 'bc', 'def');
SELECT x, y, z, CHARACTER_LENGTH(x) FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: a   Y: bc Z: def COL4: 3

-- # SQL_TEXT and SQL_IDENTIFIER are implementation-defined character sets,
-- # which vsql makes the same as UTF8 (10.5, Syntax Rules 3 and 4).
CREATE TABLE t (x CHAR(2) CHARACTER SET SQL_TEXT, y VARCHAR(2) CHARACTER SET SQL_IDENTIFIER);
INSERT INTO t (x, y) VALUES ('ä', 'b');
SELECT * FROM t;
VALUES CAST('ä' AS VARCHAR(3) CHARACTER SET SQL_TEXT);
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: ä  Y: b
-- COL1: ä

-- # A regular identifier is in upper case (its normal form). The schema of a
-- # character set name is INFORMATION_SCHEMA when it is not specified (5.4,
-- # Syntax Rule 12.a), and a schema name can be delimited.
CREATE TABLE t (x CHAR(2) CHARACTER SET utf8, y CHAR(2) CHARACTER SET INFORMATION_SCHEMA.UTF8, z CHAR(2) CHARACTER SET "INFORMATION_SCHEMA".SQL_TEXT);
-- msg: CREATE TABLE 1

-- # A <character set name> is [ <schema name> <period> ] <SQL language
-- # identifier>, and an <SQL language identifier> is only simple Latin
-- # letters, digits and underscores. So a delimited identifier is a syntax
-- # error (5.4, Syntax Rules 1-3).
CREATE TABLE t (x CHAR(2) CHARACTER SET "UTF8");
VALUES CAST('abc' AS VARCHAR(3) CHARACTER SET "UTF8");
VALUES CAST('abc' AS VARCHAR(3) CHARACTER SET INFORMATION_SCHEMA."UTF8");
-- error 42601: syntax error: invalid character set name: "UTF8"
-- error 42601: syntax error: invalid character set name: "UTF8"
-- error 42601: syntax error: invalid character set name: "UTF8"

-- # A schema that is not INFORMATION_SCHEMA does not have a character set
-- # (2C000). vsql does not look up the catalog of a name, so a name with a
-- # catalog is not one of its character sets.
CREATE TABLE t (x CHAR(2) CHARACTER SET PUBLIC.UTF8);
CREATE TABLE t (x CHAR(2) CHARACTER SET c.INFORMATION_SCHEMA.UTF8);
-- error 2C000: invalid character set name: PUBLIC.UTF8
-- error 2C000: invalid character set name: C.INFORMATION_SCHEMA.UTF8

-- # Any other name is invalid character set name (2C000).
CREATE TABLE t (x CHAR(2) CHARACTER SET LATIN1);
CREATE TABLE t (x CHAR(2) CHARACTER SET UTF16);
-- error 2C000: invalid character set name: LATIN1
-- error 2C000: invalid character set name: UTF16

-- # Only a character string type has a character set, and a national character
-- # string type does not have one (6.1).
CREATE TABLE t (x INTEGER CHARACTER SET UTF8);
CREATE TABLE t (x NCHAR(2) CHARACTER SET UTF8);
CREATE TABLE t (x NATIONAL CHARACTER VARYING(2) CHARACTER SET UTF8);
-- error 42601: syntax error: unexpected CHARACTER at line 1, column 27 near "(x INTEGER CHARACTER SET"
-- error 42601: syntax error: unexpected CHARACTER at line 1, column 28 near "(2) CHARACTER SET"
-- error 42601: syntax error: unexpected CHARACTER at line 1, column 49 near "(2) CHARACTER SET"

-- # SQL_CHARACTER is the <standard character set name>, and its repertoire is
-- # only the <SQL language character>s (4.3.7). A CAST to it checks the
-- # characters (22021), and NULL has none.
VALUES CAST('Abc 1+2=3;' AS VARCHAR(20) CHARACTER SET SQL_CHARACTER);
VALUES CAST('café' AS VARCHAR(10) CHARACTER SET SQL_CHARACTER);
VALUES CAST('a!' AS VARCHAR(10) CHARACTER SET SQL_CHARACTER);
VALUES CAST(NULL AS VARCHAR(10) CHARACTER SET SQL_CHARACTER);
-- COL1: Abc 1+2=3;
-- error 22021: character not in repertoire: U+00E9 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER
-- error 22021: character not in repertoire: U+0021 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER
-- COL1: NULL

-- # The introducer of a literal is also a <character set specification>
-- # (5.3, Syntax Rules 16.b and 18.a).
VALUES _UTF8'abc';
VALUES _INFORMATION_SCHEMA.SQL_TEXT'äbc';
VALUES _SQL_IDENTIFIER'abc';
VALUES _utf8'abc';
VALUES _UTF8 'abc';
VALUES _UTF8 U&'\0041';
VALUES _"INFORMATION_SCHEMA".UTF8'abc';
-- COL1: abc
-- COL1: äbc
-- COL1: abc
-- COL1: abc
-- COL1: abc
-- COL1: A
-- COL1: abc

-- # There is no separator between the underscore and the name (5.3, Syntax
-- # Rules 10 and 16.b), so this is the identifier "_" and a literal.
VALUES _ UTF8'abc';
-- error 42601: syntax error: unexpected UTF8 at line 1, column 10 near "VALUES _ UTF8'abc'"

VALUES _LATIN1'abc';
VALUES _PUBLIC.UTF8'abc';
VALUES _"UTF8"'abc';
-- error 2C000: invalid character set name: LATIN1
-- error 2C000: invalid character set name: PUBLIC.UTF8
-- error 42601: syntax error: invalid character set name: "UTF8"

-- # A doubled quote is a quote in the delimited schema name of an introducer.
VALUES _"INFORMATION""SCHEMA".UTF8'abc';
-- error 2C000: invalid character set name: INFORMATION"SCHEMA.UTF8

-- # A delimited identifier without its last quote is not an introducer.
VALUES _"UTF8;
-- error 42601: syntax error: unterminated delimited identifier: "UTF8

-- # An <SQL language identifier> has fewer than 129 characters (5.4, Syntax
-- # Rule 1).
VALUES CAST('a' AS VARCHAR(3) CHARACTER SET ABBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB);
-- error 42601: syntax error: invalid character set name: ABBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB

-- # The literal of an introducer for SQL_CHARACTER can only have the characters
-- # of SQL_CHARACTER (5.3, Syntax Rule 16.b).
VALUES _SQL_CHARACTER'abc';
VALUES _SQL_CHARACTER'café';
-- COL1: abc
-- error 22021: character not in repertoire: U+00E9 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER

-- # An identifier that starts with an underscore is still an identifier when
-- # it is not followed by a literal.
CREATE TABLE t (_utf8 INT);
INSERT INTO t (_utf8) VALUES (1);
SELECT _utf8 FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- _UTF8: 1

/* flags */
VALUES _UTF8'abc';
-- #flags F461, F641, F661
-- COL1: abc

-- # A column keeps its character set, which the COLUMNS view shows. A column
-- # without a CHARACTER SET is UTF8 (10.5, General Rule 5).
CREATE TABLE t (a VARCHAR(5) CHARACTER SET sql_text, b CLOB CHARACTER SET information_schema.sql_identifier, c CHAR(2) CHARACTER SET utf8, d VARCHAR(5));
ALTER TABLE t ADD COLUMN e CHAR(1) CHARACTER SET sql_character;
SELECT column_name, character_set_catalog, character_set_schema, character_set_name FROM information_schema.columns WHERE table_name = 'T' ORDER BY ordinal_position;
-- msg: CREATE TABLE 1
-- msg: ALTER TABLE 1
-- COLUMN_NAME: A CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: SQL_TEXT
-- COLUMN_NAME: B CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: SQL_IDENTIFIER
-- COLUMN_NAME: C CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: UTF8
-- COLUMN_NAME: D CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: UTF8
-- COLUMN_NAME: E CHARACTER_SET_CATALOG: :memory: CHARACTER_SET_SCHEMA: INFORMATION_SCHEMA CHARACTER_SET_NAME: SQL_CHARACTER

-- # A column of SQL_CHARACTER can only store the characters of SQL_CHARACTER
-- # (10.5, General Rule 3), and NULL has none.
CREATE TABLE t (x VARCHAR(10) CHARACTER SET SQL_CHARACTER);
INSERT INTO t (x) VALUES ('abc');
INSERT INTO t (x) VALUES ('café');
INSERT INTO t (x) VALUES (NULL);
UPDATE t SET x = 'ä' WHERE x = 'abc';
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 22021: character not in repertoire: U+00E9 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER
-- msg: INSERT 1
-- error 22021: character not in repertoire: U+00E4 is not a character of INFORMATION_SCHEMA.SQL_CHARACTER
-- X: abc
-- X: NULL

-- # SET DATA TYPE keeps the character set of the column when the new type does
-- # not have one (11.19, Syntax Rule 12.a.i.2). A column can change to a
-- # character set that has all of its characters, but not to SQL_CHARACTER from
-- # another character set.
CREATE TABLE t (a VARCHAR(5) CHARACTER SET SQL_TEXT, b VARCHAR(5) CHARACTER SET SQL_CHARACTER, c VARCHAR(5));
ALTER TABLE t ALTER COLUMN a SET DATA TYPE VARCHAR(10);
ALTER TABLE t ALTER COLUMN b SET DATA TYPE VARCHAR(10) CHARACTER SET UTF8;
ALTER TABLE t ALTER COLUMN c SET DATA TYPE VARCHAR(10) CHARACTER SET SQL_CHARACTER;
SELECT column_name, character_maximum_length, character_set_name FROM information_schema.columns WHERE table_name = 'T' ORDER BY ordinal_position;
-- msg: CREATE TABLE 1
-- msg: ALTER TABLE 1
-- msg: ALTER TABLE 1
-- error 42601: syntax error: cannot change the data type of column C from CHARACTER VARYING(5) to CHARACTER VARYING(10) CHARACTER SET SQL_CHARACTER
-- COLUMN_NAME: A CHARACTER_MAXIMUM_LENGTH: 10 CHARACTER_SET_NAME: SQL_TEXT
-- COLUMN_NAME: B CHARACTER_MAXIMUM_LENGTH: 10 CHARACTER_SET_NAME: UTF8
-- COLUMN_NAME: C CHARACTER_MAXIMUM_LENGTH: 5 CHARACTER_SET_NAME: UTF8
