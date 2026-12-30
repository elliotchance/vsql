-- # CREATE TYPE defines a distinct type, which is a different data type from
-- # its source type. A value is stored the same as a value of the source type.
CREATE TYPE euros AS NUMERIC(10, 2);
CREATE TABLE t (x euros, y public.euros);
INSERT INTO t VALUES (CAST(1.5 AS euros), 2);
/* types */
SELECT * FROM t;
SELECT CAST(x AS NUMERIC(10, 2)) + 1 FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 1.50 ("PUBLIC"."EUROS") Y: 2.00 ("PUBLIC"."EUROS")
-- COL1: 2.50 (NUMERIC(11, 2))

-- # Two values of the same distinct type can be compared. A distinct type cannot
-- # be compared with its source type, or with a different distinct type.
CREATE TYPE a AS INTEGER;
CREATE TYPE b AS INTEGER;
VALUES CAST(1 AS a) = CAST(1 AS a);
VALUES CAST(1 AS a) < CAST(2 AS a);
VALUES CAST(1 AS a) = 1;
VALUES CAST(1 AS a) = CAST(1 AS b);
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- COL1: TRUE
-- COL1: TRUE
-- error 42883: cannot compare "PUBLIC"."A" and INTEGER
-- error 42883: cannot compare "PUBLIC"."A" and "PUBLIC"."B"

-- # A distinct type has no operators and no functions of its source type.
CREATE TYPE a AS INTEGER;
CREATE TYPE s AS VARCHAR(5);
VALUES CAST(1 AS a) + 1;
VALUES 1 + CAST(1 AS a);
VALUES ABS(CAST(1 AS a));
VALUES UPPER(CAST('a' AS s));
SELECT SUM(x) FROM (VALUES CAST(1 AS a)) AS t (x);
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- error 42883: no operator for "PUBLIC"."A" and INTEGER
-- error 42883: no operator for INTEGER and "PUBLIC"."A"
-- error 42883: function does not exist: ABS("PUBLIC"."A")
-- error 42883: function does not exist: UPPER("PUBLIC"."S")
-- error 42883: function does not exist: SUM("PUBLIC"."A")

-- # A value of the source type can be assigned to a distinct type. This is also
-- # possible for a type that has the source type in its type precedence list,
-- # such as a SMALLINT for an INTEGER.
CREATE TYPE i AS INTEGER;
CREATE TYPE s AS SMALLINT;
CREATE TABLE t (i i, s s);
INSERT INTO t (i) VALUES (1);
INSERT INTO t (i) VALUES (CAST(2 AS SMALLINT));
INSERT INTO t (i) VALUES (CAST(2 AS BIGINT));
INSERT INTO t (i) VALUES ('2');
INSERT INTO t (s) VALUES (3);
INSERT INTO t (s) VALUES (CAST(3 AS SMALLINT));
INSERT INTO t (i) VALUES (CAST(4 AS s));
UPDATE t SET i = 5 WHERE i = CAST(1 AS i);
UPDATE t SET i = NULL WHERE i = CAST(2 AS i);
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- error 42846: cannot coerce BIGINT to "PUBLIC"."I"
-- error 42846: cannot coerce CHARACTER(1) to "PUBLIC"."I"
-- error 42846: cannot coerce INTEGER to "PUBLIC"."S"
-- msg: INSERT 1
-- error 42846: cannot coerce INTEGER to "PUBLIC"."S"
-- msg: UPDATE 1
-- msg: UPDATE 1
-- I: 5 S: NULL
-- I: NULL S: NULL
-- I: NULL S: 3

-- # A value of a distinct type can be assigned only to its exact source type.
CREATE TYPE i AS NUMERIC(5, 1);
CREATE TABLE t (a NUMERIC(5, 1), b NUMERIC(6, 1), c INTEGER);
INSERT INTO t (a) VALUES (CAST(1 AS i));
INSERT INTO t (b) VALUES (CAST(1 AS i));
INSERT INTO t (c) VALUES (CAST(1 AS i));
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 42846: cannot coerce "PUBLIC"."I" to NUMERIC(6, 1)
-- error 42846: cannot coerce "PUBLIC"."I" to INTEGER
-- A: 1.0 B: NULL C: NULL

-- # A cast has the same rules as an assignment.
CREATE TYPE i AS INTEGER;
CREATE TYPE j AS INTEGER;
VALUES CAST('7' AS i);
VALUES CAST(CAST(7 AS SMALLINT) AS i);
VALUES CAST(NULL AS i);
VALUES CAST(CAST(7 AS i) AS i);
VALUES CAST(CAST(7 AS i) AS INTEGER);
VALUES CAST(CAST(7 AS i) AS BIGINT);
VALUES CAST(CAST(7 AS i) AS VARCHAR(5));
VALUES CAST(CAST(7 AS i) AS j);
VALUES CAST(1 AS missing);
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- error 42846: cannot coerce CHARACTER(1) to "PUBLIC"."I"
-- COL1: 7
-- COL1: NULL
-- COL1: 7
-- COL1: 7
-- error 42846: cannot coerce "PUBLIC"."I" to BIGINT
-- error 42846: cannot coerce "PUBLIC"."I" to CHARACTER VARYING(5)
-- error 42846: cannot coerce "PUBLIC"."I" to "PUBLIC"."J"
-- error 42704: no such data type: MISSING

-- # The types that can be cast to a distinct type of a character string, a
-- # binary string, a datetime, an approximate numeric or a DECFLOAT.
CREATE TYPE c AS CHARACTER(3);
CREATE TYPE v AS VARCHAR(3);
CREATE TYPE cl AS CLOB;
VALUES (CAST('abc' AS c), CAST('abc' AS v), CAST('abc' AS cl));
VALUES CAST(CAST('abc' AS VARCHAR(3)) AS c);
VALUES CAST(CAST('abc' AS VARCHAR(3)) AS cl);
VALUES CAST(CAST('abc' AS CLOB) AS v);
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- COL1: abc COL2: abc COL3: abc
-- error 42846: cannot coerce CHARACTER VARYING(3) to "PUBLIC"."C"
-- COL1: abc
-- error 42846: cannot coerce CHARACTER LARGE OBJECT to "PUBLIC"."V"

CREATE TYPE b AS BINARY(1);
CREATE TYPE v AS VARBINARY(1);
CREATE TYPE bl AS BLOB;
VALUES (CAST(X'AB' AS b), CAST(X'AB' AS v), CAST(X'AB' AS bl));
VALUES CAST(CAST(X'AB' AS VARBINARY(1)) AS b);
VALUES CAST(CAST(X'AB' AS VARBINARY(1)) AS bl);
VALUES CAST(CAST(X'AB' AS BLOB) AS v);
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- COL1: AB COL2: AB COL3: AB
-- error 42846: cannot coerce BINARY VARYING(1) to "PUBLIC"."B"
-- COL1: AB
-- error 42846: cannot coerce BINARY LARGE OBJECT to "PUBLIC"."V"

CREATE TYPE d AS DATE;
CREATE TYPE tm AS TIME;
CREATE TYPE ts AS TIMESTAMP;
VALUES (CAST(DATE '2020-01-02' AS d), CAST(DATE '2020-01-02' AS ts));
VALUES (CAST(TIME '10:00:00' AS tm), CAST(TIMESTAMP '2020-01-02 10:00:00' AS ts));
VALUES CAST(TIMESTAMP '2020-01-02 10:00:00' AS d);
VALUES CAST(TIMESTAMP '2020-01-02 10:00:00' AS tm);
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- COL1: 2020-01-02 COL2: 2020-01-02T00:00:00.000000
-- COL1: 10:00:00 COL2: 2020-01-02T10:00:00.000000
-- error 42846: cannot coerce TIMESTAMP(0) WITHOUT TIME ZONE to "PUBLIC"."D"
-- error 42846: cannot coerce TIMESTAMP(0) WITHOUT TIME ZONE to "PUBLIC"."TM"

CREATE TYPE r AS REAL;
CREATE TYPE f AS DOUBLE PRECISION;
CREATE TYPE df AS DECFLOAT(16);
VALUES (CAST(1 AS f), CAST(1.5 AS f), CAST(1 AS df));
VALUES CAST(1.5e0 AS r);
VALUES CAST(CAST(1 AS DECFLOAT(16)) AS f);
VALUES CAST(CAST(1 AS DECFLOAT(16)) AS df);
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- COL1: 1e0 COL2: 1.5e0 COL3: 1
-- error 42846: cannot coerce DOUBLE PRECISION to "PUBLIC"."R"
-- error 42846: cannot coerce DECFLOAT(16) to "PUBLIC"."F"
-- COL1: 1

-- # A distinct type can be the type of a dynamic parameter.
CREATE TYPE i AS INTEGER;
CREATE TABLE t (x i);
/* params 1 */
INSERT INTO t VALUES (?);
/* params 1 */
SELECT * FROM t WHERE x = ?;
/* params 1 */
VALUES CAST(? AS i);
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- #params INSERT INTO t VALUES (1.0e0)
-- msg: INSERT 1
-- #params SELECT * FROM t WHERE x = 1.0e0
-- X: 1
-- #params VALUES CAST(1.0e0 AS i)
-- COL1: 1

-- # The types of a schema have different names, and a domain is also a type.
CREATE TYPE n AS INTEGER;
CREATE TYPE n AS INTEGER;
CREATE DOMAIN n AS INTEGER;
CREATE DOMAIN m AS INTEGER;
CREATE TYPE m AS INTEGER;
CREATE TYPE missing.n AS INTEGER;
CREATE TYPE information_schema.n AS INTEGER;
-- msg: CREATE TYPE 1
-- error 42710: duplicate type: ":memory:".PUBLIC.N
-- error 42710: duplicate type: ":memory:".PUBLIC.N
-- msg: CREATE DOMAIN 1
-- error 42710: duplicate domain: ":memory:".PUBLIC.M
-- error 3F000: invalid schema name: MISSING
-- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only

-- # A distinct type and a domain must have a predefined type.
CREATE TYPE n AS INTEGER;
CREATE DOMAIN m AS INTEGER;
CREATE TYPE o AS n;
CREATE TYPE o AS m;
CREATE DOMAIN o AS n;
CREATE TYPE o AS VARCHAR(0);
CREATE TYPE o AS CHARACTER(5) CHARACTER SET missing;
-- msg: CREATE TYPE 1
-- msg: CREATE DOMAIN 1
-- error 42601: syntax error: unexpected identifier at line 1, column 18 near "TYPE o AS n"
-- error 42601: syntax error: unexpected M at line 1, column 18 near "TYPE o AS m"
-- error 42601: syntax error: unexpected identifier at line 1, column 20 near "DOMAIN o AS n"
-- error 42601: syntax error: CHARACTER VARYING length must be greater than 0
-- error 2C000: invalid character set name: MISSING

-- # FINAL is implicit, and a distinct type cannot be NOT FINAL.
CREATE TYPE a AS INTEGER FINAL;
CREATE TYPE b AS INTEGER NOT FINAL;
EXPLAIN CREATE TYPE b AS INTEGER;
-- msg: CREATE TYPE 1
-- error 42601: syntax error: unexpected NOT at line 1, column 26 near "b AS INTEGER NOT FINAL"
-- error 42601: syntax error: Cannot EXPLAIN CREATE TYPE

-- # CREATE SCHEMA can define a type, which must be in the new schema. The other
-- # elements can use the type.
/* flags */
CREATE SCHEMA s CREATE TYPE s.d AS INTEGER CREATE TABLE t (x d) CREATE TABLE u (x INTEGER);
CREATE SCHEMA s2 CREATE TYPE public.d AS INTEGER;
INSERT INTO s.t VALUES (1);
SELECT CAST(x AS INTEGER), x = CAST(1 AS s.d) FROM s.t;
VALUES CAST(1 AS d);
-- #flags F171, S011
-- msg: CREATE SCHEMA 1
-- #flags F171, S011
-- error 42601: syntax error: PUBLIC.D must be in schema S2
-- #flags
-- msg: INSERT 1
-- #flags S011, T031
-- COL1: 1 COL2: TRUE
-- #flags F251, F641, F661
-- error 42704: no such data type: D

-- # The name of a data type is flagged with S011 for a distinct type, and with
-- # F251 for a domain.
/* flags */
CREATE TYPE d AS INTEGER;
/* flags */
CREATE TABLE t (x d, y INTEGER);
/* flags */
VALUES CAST(1 AS d);
/* flags */
CREATE DOMAIN dom AS INTEGER;
/* flags */
VALUES CAST(1 AS dom);
/* flags */
DROP TYPE d CASCADE;
-- #flags S011
-- msg: CREATE TYPE 1
-- #flags S011
-- msg: CREATE TABLE 1
-- #flags F641, F661, S011
-- COL1: 1
-- #flags F251
-- msg: CREATE DOMAIN 1
-- #flags F251, F641, F661
-- COL1: 1
-- #flags S011
-- msg: DROP TYPE 1

-- # A prepared statement and a view find the type when they run.
CREATE SCHEMA s;
CREATE TYPE d AS INTEGER;
CREATE TYPE s.d AS NUMERIC(5, 2);
CREATE VIEW v AS VALUES CAST(1 AS d);
SET SCHEMA 'S';
/* types */
VALUES CAST(1 AS d);
/* types */
SELECT * FROM public.v;
SET SCHEMA 'PUBLIC';
/* types */
VALUES CAST(1 AS d);
-- msg: CREATE SCHEMA 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- error 42601: syntax error: column 1 of the query needs a name, or a view column list is needed
-- msg: SET SCHEMA 1
-- COL1: 1.00 ("S"."D")
-- error 42P01: no such table: ":memory:".PUBLIC.V
-- msg: SET SCHEMA 1
-- COL1: 1 ("PUBLIC"."D")

-- # ORDER BY, GROUP BY, DISTINCT and the aggregate functions that are for all
-- # types keep the distinct type.
/* extensions V405-01 */
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d, y INTEGER);
INSERT INTO t VALUES (2, 1), (1, 1), (2, 2);
/* types */
SELECT x, COUNT(*) FROM t GROUP BY x ORDER BY x;
/* types */
SELECT DISTINCT x FROM t ORDER BY x;
/* types */
SELECT MAX(x), MIN(x), COUNT(x), ANY_VALUE(x) FROM t;
/* types */
SELECT MODE() WITHIN GROUP (ORDER BY x) FROM t;
SELECT PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY x) FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- X: 1 ("PUBLIC"."D") COL2: 1 (INTEGER)
-- X: 2 ("PUBLIC"."D") COL2: 2 (INTEGER)
-- X: 1 ("PUBLIC"."D")
-- X: 2 ("PUBLIC"."D")
-- COL1: 2 ("PUBLIC"."D") COL2: 1 ("PUBLIC"."D") COL3: 3 (INTEGER) COL4: 2 ("PUBLIC"."D")
-- COL1: 2 ("PUBLIC"."D")
-- error 42883: function does not exist: PERCENTILE_CONT(NUMERIC(2, 1)) WITHIN GROUP (ORDER BY "PUBLIC"."D")

-- # A combination of types can have only the same distinct type.
/* extensions V201-01 */
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d, y INTEGER);
INSERT INTO t VALUES (1, 1), (2, 2);
/* types */
SELECT CASE WHEN y = 1 THEN x ELSE CAST(0 AS d) END FROM t ORDER BY y;
SELECT CASE WHEN y = 1 THEN x ELSE 0 END FROM t ORDER BY y;
/* types */
SELECT CASE x WHEN CAST(1 AS d) THEN 'one' END FROM t ORDER BY y;
/* types */
SELECT x FROM t UNION SELECT CAST(3 AS d) ORDER BY x;
SELECT x FROM t UNION SELECT 1;
/* types */
SELECT * FROM (VALUES CAST(1 AS d), CAST(2 AS d)) AS v (x) ORDER BY x;
SELECT * FROM (VALUES CAST(1 AS d), 2) AS v (x);
/* types */
VALUES (COALESCE(CAST(NULL AS d), CAST(2 AS d)), NULLIF(CAST(1 AS d), CAST(2 AS d)));
VALUES COALESCE(CAST(1 AS d), 2);
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- COL1: 1 ("PUBLIC"."D")
-- COL1: 0 ("PUBLIC"."D")
-- error 42804: data type mismatch in CASE: expected "PUBLIC"."D" but got INTEGER
-- COL1: one (CHARACTER(3))
-- COL1: NULL (CHARACTER)
-- X: 1 ("PUBLIC"."D")
-- X: 2 ("PUBLIC"."D")
-- X: 3 ("PUBLIC"."D")
-- error 42804: data type mismatch in column 1 of UNION: expected "PUBLIC"."D" but got INTEGER
-- X: 1 ("PUBLIC"."D")
-- X: 2 ("PUBLIC"."D")
-- error 42804: data type mismatch in row 2, column 1 of VALUES: expected "PUBLIC"."D" but got INTEGER
-- COL1: 2 ("PUBLIC"."D") COL2: 1 ("PUBLIC"."D")
-- error 42804: data type mismatch in argument 2 of COALESCE: expected "PUBLIC"."D" but got INTEGER

CREATE TYPE d AS INTEGER;
/* types */
VALUES GREATEST(CAST(1 AS d), CAST(2 AS d));
VALUES GREATEST(CAST(1 AS d), 2);
-- msg: CREATE TYPE 1
-- COL1: 2 ("PUBLIC"."D")
-- error 42804: data type mismatch in argument 2 of GREATEST: expected "PUBLIC"."D" but got INTEGER

-- # The columns of a view and of CREATE TABLE AS have the distinct type.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d);
INSERT INTO t VALUES (1);
CREATE VIEW v AS SELECT x FROM t;
CREATE TABLE u AS (SELECT x FROM v) WITH DATA;
CREATE TABLE w (LIKE t);
INSERT INTO w SELECT x FROM u;
/* types */
SELECT * FROM w;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE VIEW 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 1 ("PUBLIC"."D")

-- # A PRIMARY KEY, a FOREIGN KEY, a CHECK and an index can use a distinct type.
-- # Both sides of a FOREIGN KEY must have the same type.
/* extensions V002-01 */
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d PRIMARY KEY, y d UNIQUE, CHECK (y > CAST(0 AS d)));
CREATE TABLE u (x d REFERENCES t (x));
CREATE TABLE w (x INTEGER REFERENCES t (x));
CREATE INDEX i ON u (x);
INSERT INTO t VALUES (1, 1), (2, 2);
INSERT INTO t VALUES (1, 3);
INSERT INTO t VALUES (3, 0);
INSERT INTO u VALUES (1);
INSERT INTO u VALUES (3);
SELECT * FROM u WHERE x = CAST(1 AS d);
SELECT t.y FROM t JOIN u ON t.x = u.x;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- error 42804: data type mismatch in FOREIGN KEY: expected "PUBLIC"."D" but got INTEGER
-- msg: CREATE INDEX 1
-- msg: INSERT 2
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- error 23514: violates check constraint: CHECK (Y > CAST(0 AS "D")) on ":memory:".PUBLIC.T
-- msg: INSERT 1
-- error 23503: violates foreign key constraint: FOREIGN KEY (X) REFERENCES ":memory:".PUBLIC.T (X) on ":memory:".PUBLIC.U
-- X: 1
-- Y: 1

-- # An identity column can have a distinct type of an exact numeric type with a
-- # scale of 0. A sequence cannot.
CREATE TYPE i AS INTEGER;
CREATE TYPE n AS NUMERIC(5, 1);
CREATE TABLE t (x i GENERATED ALWAYS AS IDENTITY, y INTEGER);
INSERT INTO t (y) VALUES (10), (20);
UPDATE t SET x = DEFAULT WHERE y = 10;
/* types */
SELECT * FROM t;
CREATE TABLE w (y INTEGER);
INSERT INTO w VALUES (1);
ALTER TABLE w ADD COLUMN x i GENERATED BY DEFAULT AS IDENTITY;
INSERT INTO w (y, x) VALUES (2, DEFAULT), (3, 30);
SELECT * FROM w;
CREATE TABLE u (x n GENERATED ALWAYS AS IDENTITY);
CREATE SEQUENCE s AS i;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: UPDATE 1
-- X: 3 ("PUBLIC"."I") Y: 10 (INTEGER)
-- X: 2 ("PUBLIC"."I") Y: 20 (INTEGER)
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: ALTER TABLE 1
-- msg: INSERT 2
-- Y: 1 (INTEGER) X: 1 ("PUBLIC"."I")
-- Y: 2 (INTEGER) X: 2 ("PUBLIC"."I")
-- Y: 3 (INTEGER) X: 30 ("PUBLIC"."I")
-- error 42601: syntax error: identity column X must be an exact numeric with a scale of 0, not "PUBLIC"."N"
-- error 42601: syntax error: unexpected identifier at line 1, column 22 near "SEQUENCE s AS i"

-- # A generated column can have a distinct type.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x INTEGER, y d GENERATED ALWAYS AS (x), z GENERATED ALWAYS AS (CAST(x AS d)));
INSERT INTO t (x) VALUES (1);
/* types */
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 1 (INTEGER) Y: 1 ("PUBLIC"."D") Z: 1 ("PUBLIC"."D")

-- # Only NULL can be the default of a distinct type.
CREATE TYPE d AS INTEGER;
CREATE TABLE t (x d DEFAULT NULL);
CREATE TABLE u (x d DEFAULT 1);
INSERT INTO t DEFAULT VALUES;
SELECT * FROM t;
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- error 42601: syntax error: DEFAULT 1 is not valid for column X "PUBLIC"."D"
-- msg: INSERT 1
-- X: NULL

-- # ALTER TABLE can add a column of a distinct type, but it cannot change the
-- # data type of the column. A column cannot have a collation.
CREATE TYPE d AS VARCHAR(5);
CREATE TABLE t (x INTEGER);
INSERT INTO t VALUES (1);
ALTER TABLE t ADD COLUMN y d;
UPDATE t SET y = 'abc';
SELECT * FROM t;
ALTER TABLE t ALTER COLUMN y SET DATA TYPE VARCHAR(10);
CREATE TABLE u (x d COLLATE ucs_basic);
CREATE TABLE u (x missing);
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: ALTER TABLE 1
-- msg: UPDATE 1
-- X: 1 Y: abc
-- error 42601: syntax error: cannot change the data type of column Y, it is the distinct type "PUBLIC"."D"
-- error 42601: syntax error: COLLATE ucs_basic cannot be on a column that uses a domain or a distinct type: X
-- error 42704: no such data type: MISSING

-- # A temporary table cannot use a distinct type.
/* extensions V103-04 */
CREATE TYPE d AS INTEGER;
CREATE TEMPORARY TABLE t (x d);
CREATE TEMPORARY TABLE t (x) AS (VALUES CAST(1 AS d)) WITH DATA;
-- msg: CREATE TYPE 1
-- error 42601: syntax error: column X cannot be "PUBLIC"."D": a temporary table cannot use a distinct type
-- error 42601: syntax error: column X cannot be "PUBLIC"."D": a temporary table cannot use a distinct type

-- # A table cannot use a type of a different catalog, also when the catalog has
-- # a type with the same name.
/* create_catalog FOO */
CREATE TYPE d AS INTEGER;
CREATE TYPE foo.public.d AS INTEGER;
CREATE TABLE foo.public.t (x) AS (VALUES CAST(1 AS d)) WITH DATA;
CREATE TABLE foo.public.u (x d);
CREATE TABLE foo.public.u (x foo.public.d);
INSERT INTO foo.public.u VALUES (1);
SELECT x = CAST(1 AS foo.public.d) FROM foo.public.u;
SELECT x = CAST(1 AS d) FROM foo.public.u;
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- error 42601: syntax error: column X cannot be "PUBLIC"."D": the type is in a different catalog
-- error 42601: syntax error: column X cannot be "PUBLIC"."D": the type is in a different catalog
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: TRUE
-- error 42883: cannot compare "PUBLIC"."D" and "PUBLIC"."D"

-- # A ROLLBACK removes a type that the transaction created, and restores a type
-- # that the transaction dropped.
CREATE TYPE a AS INTEGER;
START TRANSACTION;
CREATE TYPE b AS INTEGER;
SAVEPOINT p;
DROP TYPE a;
VALUES CAST(1 AS b);
ROLLBACK TO SAVEPOINT p;
VALUES CAST(1 AS a);
ROLLBACK;
START TRANSACTION;
DROP TYPE a;
ROLLBACK;
VALUES CAST(1 AS a);
VALUES CAST(1 AS b);
-- msg: CREATE TYPE 1
-- msg: START TRANSACTION
-- msg: CREATE TYPE 1
-- msg: SAVEPOINT
-- msg: DROP TYPE 1
-- COL1: 1
-- msg: ROLLBACK
-- COL1: 1
-- msg: ROLLBACK
-- msg: START TRANSACTION
-- msg: DROP TYPE 1
-- msg: ROLLBACK
-- COL1: 1
-- error 42704: no such data type: B

-- # A different connection sees the type after the COMMIT. Two transactions
-- # cannot create a type or a domain with the same name.
/* connection 1 */
START TRANSACTION;
CREATE TYPE d AS INTEGER;
/* connection 2 */
VALUES CAST(1 AS d);
CREATE DOMAIN d AS INTEGER;
CREATE TYPE d AS INTEGER;
/* connection 1 */
COMMIT;
/* connection 2 */
VALUES CAST(1 AS d);
-- 1: msg: START TRANSACTION
-- 1: msg: CREATE TYPE 1
-- 2: error 42704: no such data type: D
-- 2: error 40001: serialization failure: another connection has a transaction that must finish first
-- 2: error 40001: serialization failure: another connection has a transaction that must finish first
-- 1: msg: COMMIT
-- 2: COL1: 1

-- # A character set that a type uses cannot be dropped.
CREATE CHARACTER SET cs GET utf8;
CREATE TYPE d AS VARCHAR(5) CHARACTER SET public.cs;
DROP CHARACTER SET cs;
DROP TYPE d;
DROP CHARACTER SET cs;
-- msg: CREATE CHARACTER SET 1
-- msg: CREATE TYPE 1
-- error 2BP01: dependent objects still exist on character set ":memory:".PUBLIC.CS: type ":memory:".PUBLIC.D
-- msg: DROP TYPE 1
-- msg: DROP CHARACTER SET 1

-- # A distinct type does not use a user-defined cast (S211) of its source type. It
-- # has only the two casts that CREATE TYPE creates.
/* extensions V121-01 */
CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
CREATE TYPE d AS VARCHAR(5);
CREATE TYPE e AS INTEGER;
CREATE TABLE t (x INTEGER, y e);
VALUES CAST(CAST('abcd' AS d) AS INTEGER);
VALUES CAST(CAST('abcd' AS d) AS VARCHAR(5));
VALUES CAST('abcd' AS e);
INSERT INTO t (x) VALUES ('abcd');
INSERT INTO t (x) VALUES (CAST('abcd' AS d));
INSERT INTO t (y) VALUES ('abcd');
SELECT * FROM t;
-- msg: CREATE CAST 1
-- msg: CREATE TYPE 1
-- msg: CREATE TYPE 1
-- msg: CREATE TABLE 1
-- error 42846: cannot coerce "PUBLIC"."D" to INTEGER
-- COL1: abcd
-- error 42846: cannot coerce CHARACTER(4) to "PUBLIC"."E"
-- msg: INSERT 1
-- error 42846: cannot coerce "PUBLIC"."D" to INTEGER
-- error 42846: cannot coerce CHARACTER(4) to "PUBLIC"."E"
-- X: 4 Y: NULL

-- # A user-defined cast cannot be from or to a distinct type.
CREATE TYPE d AS VARCHAR(5);
CREATE CAST (d AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
CREATE CAST (INTEGER AS d) WITH FUNCTION "CHAR_LENGTH";
-- msg: CREATE TYPE 1
-- error 42601: syntax error: unexpected identifier at line 1, column 14 near "CREATE CAST (d AS"
-- error 42601: syntax error: unexpected identifier at line 1, column 25 near "(INTEGER AS d)"
