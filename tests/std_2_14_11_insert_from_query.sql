/* setup */
CREATE TABLE t (x INT, y VARCHAR(10));
INSERT INTO t (x, y) VALUES (1, 'a'), (2, 'b');

/* define ids */
CREATE TABLE ids (id INT GENERATED ALWAYS AS IDENTITY, x INT);

/* define parent */
CREATE TABLE parent (id INT NOT NULL PRIMARY KEY);
CREATE TABLE child (id INT, CONSTRAINT fk FOREIGN KEY (id) REFERENCES parent (id));

-- # An implicit <insert column list> is every column in the order of the table.
INSERT INTO t VALUES (3, 'c');
INSERT INTO t VALUES (4, 'd'), (5, DEFAULT), (6, NULL);
SELECT * FROM t;
-- msg: INSERT 1
-- msg: INSERT 3
-- X: 1 Y: a
-- X: 2 Y: b
-- X: 3 Y: c
-- X: 4 Y: d
-- X: 5 Y: NULL
-- X: 6 Y: NULL

INSERT INTO t VALUES (1);
INSERT INTO t VALUES (1, 'a', 2);
-- error 42601: syntax error: INSERT has less values than columns
-- error 42601: syntax error: INSERT has more values than columns

CREATE TABLE required (x INT NOT NULL, y INT DEFAULT 7);
INSERT INTO required VALUES (NULL, 1);
-- msg: CREATE TABLE 1
-- error 23502: violates non-null constraint: column X

CREATE TABLE required (x INT NOT NULL, y INT DEFAULT 7);
INSERT INTO required VALUES (1, DEFAULT);
SELECT * FROM required;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 1 Y: 7

-- # A query that reads the table doesn't see the rows that it's inserting.
INSERT INTO t (x) SELECT x + 10 FROM t;
SELECT * FROM t;
-- msg: INSERT 2
-- X: 1 Y: a
-- X: 2 Y: b
-- X: 11 Y: NULL
-- X: 12 Y: NULL

INSERT INTO t SELECT x + 10, y FROM t;
SELECT * FROM t;
-- msg: INSERT 2
-- X: 1 Y: a
-- X: 2 Y: b
-- X: 11 Y: a
-- X: 12 Y: b

INSERT INTO t SELECT * FROM t;
SELECT COUNT(*) FROM t;
-- msg: INSERT 2
-- COL1: 4

-- # The columns of the query are assigned by position, not by name.
CREATE TABLE required (x INT NOT NULL, y INT DEFAULT 7);
INSERT INTO t (y, x) SELECT y, x FROM t WHERE x = 1;
INSERT INTO required (y, x) SELECT 8 AS x, 9 AS y FROM t WHERE x = 1;
SELECT * FROM t;
SELECT * FROM required;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 2
-- X: 1 Y: a
-- X: 2 Y: b
-- X: 1 Y: a
-- X: 9 Y: 8
-- X: 9 Y: 8

-- # A column of the query can have the same name as another.
CREATE TABLE u (a INT, b INT);
INSERT INTO u (a, b) SELECT x, x + 1 AS x FROM t;
INSERT INTO u SELECT x, x FROM t WHERE x = 1;
INSERT INTO u SELECT x, x FROM t WHERE x = 2 UNION SELECT x, x FROM t WHERE x = 2;
SELECT * FROM u;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 1
-- msg: INSERT 1
-- A: 1 B: 2
-- A: 2 B: 3
-- A: 1 B: 1
-- A: 2 B: 2

/* include parent */
CREATE TABLE u (a INT, b INT);
INSERT INTO u SELECT * FROM parent INNER JOIN parent AS p2 ON parent.id = p2.id;
INSERT INTO parent VALUES (5);
INSERT INTO u SELECT * FROM parent INNER JOIN parent AS p2 ON parent.id = p2.id;
SELECT * FROM u;
-- msg: CREATE TABLE 1
-- warning 02000: no data
-- msg: INSERT 0
-- msg: INSERT 1
-- msg: INSERT 1
-- A: 5 B: 5

-- # A column that isn't listed gets its default.
CREATE TABLE required (x INT NOT NULL, y INT DEFAULT 7);
INSERT INTO required (x) SELECT x FROM t;
SELECT * FROM required;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- X: 1 Y: 7
-- X: 2 Y: 7

-- # An empty query is no data.
INSERT INTO t SELECT * FROM t WHERE x > 100;
-- warning 02000: no data
-- msg: INSERT 0

-- # The degree of the query must be the number of columns, even if it's empty.
INSERT INTO t SELECT x FROM t;
INSERT INTO t (x) SELECT x, y FROM t;
INSERT INTO t (x) SELECT x, y FROM t WHERE x > 100;
INSERT INTO t (x, y) SELECT x FROM t WHERE x > 100;
-- error 42601: syntax error: INSERT has less values than columns
-- error 42601: syntax error: INSERT has more values than columns
-- error 42601: syntax error: INSERT has more values than columns
-- error 42601: syntax error: INSERT has less values than columns

-- # A column can't be listed twice (Syntax Rules, 8), and the listed columns,
-- # the table and the columns of the query must exist.
INSERT INTO t (x, x) SELECT x, x FROM t;
INSERT INTO t (nope) SELECT x FROM t;
INSERT INTO t (nope) SELECT x FROM t WHERE x > 100;
INSERT INTO nope SELECT x FROM t;
INSERT INTO t SELECT * FROM nope;
INSERT INTO t (x) SELECT nope FROM t;
-- error 42601: syntax error: column X is specified more than once
-- error 42703: no such column: NOPE
-- error 42703: no such column: NOPE
-- error 42P01: no such table: ":memory:".PUBLIC.NOPE
-- error 42P01: no such table: ":memory:".PUBLIC.NOPE
-- error 42703: no such column: ":memory:".PUBLIC.NOPE

-- # The same assignment errors as VALUES. A type that isn't assignable is an
-- # error even when the query has no rows (9.2, Syntax Rules, 3), but a value
-- # that's out of range or too long is found when its row is stored.
CREATE TABLE small (x SMALLINT, s VARCHAR(3), b BOOLEAN, d DATE, n NUMERIC(4, 1));
INSERT INTO small (x) VALUES ('a');
INSERT INTO small (x) SELECT 'a' FROM t;
INSERT INTO small (x) SELECT y FROM t WHERE x > 100;
INSERT INTO small (s) VALUES (1);
INSERT INTO small (s) SELECT x FROM t WHERE x > 100;
INSERT INTO small (b) VALUES (1);
INSERT INTO small (b) SELECT x FROM t WHERE x > 100;
INSERT INTO small (x) VALUES (TRUE);
INSERT INTO small (x) SELECT TRUE FROM t WHERE x > 100;
INSERT INTO small (d) VALUES (TIMESTAMP '2022-06-30 12:00:00');
-- msg: CREATE TABLE 1
-- error 42846: cannot coerce CHARACTER(1) to SMALLINT
-- error 42846: cannot coerce CHARACTER(1) to SMALLINT
-- error 42846: cannot coerce CHARACTER VARYING(10) to SMALLINT
-- error 42846: cannot coerce INTEGER to CHARACTER VARYING(3)
-- error 42846: cannot coerce INTEGER to CHARACTER VARYING(3)
-- error 42846: cannot coerce INTEGER to BOOLEAN
-- error 42846: cannot coerce INTEGER to BOOLEAN
-- error 42846: cannot coerce BOOLEAN to SMALLINT
-- error 42846: cannot coerce BOOLEAN to SMALLINT
-- error 42846: cannot coerce TIMESTAMP(0) WITHOUT TIME ZONE to DATE

CREATE TABLE small (x SMALLINT, s VARCHAR(3), b BOOLEAN, d DATE, n NUMERIC(4, 1));
INSERT INTO small (d) SELECT TIMESTAMP '2022-06-30 12:00:00' FROM t WHERE x > 100;
INSERT INTO small (x) VALUES (100000);
INSERT INTO small (x) SELECT x + 100000 FROM t;
INSERT INTO small (s) VALUES ('abcd');
INSERT INTO small (s) SELECT y || 'abcd' FROM t;
-- msg: CREATE TABLE 1
-- error 42846: cannot coerce TIMESTAMP(0) WITHOUT TIME ZONE to DATE
-- error 22003: numeric value out of range
-- error 22003: numeric value out of range
-- error 22001: string data right truncation for CHARACTER VARYING(3)
-- error 22001: string data right truncation for CHARACTER VARYING(3)

-- # Each value is converted to the type of its column, and a NUMERIC is
-- # truncated to its scale. A null value of any type is stored as NULL.
CREATE TABLE small (x SMALLINT, s VARCHAR(3), b BOOLEAN, d DATE, n NUMERIC(4, 1));
INSERT INTO small (x, n) SELECT x, x + 0.25 FROM t;
INSERT INTO small (x, s, b, d, n) SELECT CAST(NULL AS BIGINT), CAST(NULL AS VARCHAR(100)), CAST(NULL AS BOOLEAN), CAST(NULL AS DATE), CAST(NULL AS DOUBLE PRECISION) FROM t WHERE x = 1;
SELECT * FROM small;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 1
-- X: 1 S: NULL B: UNKNOWN D: NULL N: 1.2
-- X: 2 S: NULL B: UNKNOWN D: NULL N: 2.2
-- X: NULL S: NULL B: UNKNOWN D: NULL N: NULL

-- # A null value of a column of the other side of an outer join.
/* include parent */
CREATE TABLE required (x INT NOT NULL, y INT DEFAULT 7);
INSERT INTO required (x) SELECT p.id FROM t LEFT JOIN parent AS p ON t.x = p.id;
-- msg: CREATE TABLE 1
-- error 23502: violates non-null constraint: column X

CREATE TABLE required (x INT NOT NULL, y INT DEFAULT 7);
INSERT INTO required (x) SELECT CAST(NULL AS INT) FROM t;
-- msg: CREATE TABLE 1
-- error 23502: violates non-null constraint: column X

-- # None of the rows are inserted when one of them fails.
CREATE TABLE positive (x INT, CONSTRAINT pos CHECK (x > 0));
INSERT INTO positive VALUES (1);
INSERT INTO positive SELECT x - 1 FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.POSITIVE

CREATE TABLE positive (x INT, CONSTRAINT pos CHECK (x > 0));
INSERT INTO positive SELECT x + 1 FROM t;
SELECT * FROM positive;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- X: 2
-- X: 3

/* include parent */
INSERT INTO child SELECT x FROM t;
-- error 23503: violates foreign key constraint: FOREIGN KEY (ID) REFERENCES ":memory:".PUBLIC.PARENT (ID) on ":memory:".PUBLIC.CHILD

/* include parent */
INSERT INTO parent SELECT x FROM t;
INSERT INTO child SELECT x FROM t;
SELECT * FROM child;
-- msg: INSERT 2
-- msg: INSERT 2
-- ID: 1
-- ID: 2

/* include parent */
INSERT INTO parent SELECT x FROM t;
INSERT INTO parent SELECT x FROM t;
-- msg: INSERT 2
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.PARENT

-- # A query of the table being inserted into is evaluated before any row is
-- # inserted (General Rules, 5), so it doesn't see the new keys.
/* include parent */
INSERT INTO parent VALUES (1);
INSERT INTO parent SELECT id + 1 FROM parent;
INSERT INTO parent SELECT id + 2 FROM parent;
SELECT * FROM parent;
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 2
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 4

-- # A generated column can't be given a value in VALUES, even without a column
-- # list (Syntax Rules, 10).
CREATE TABLE gen (x INT, doubled INT GENERATED ALWAYS AS (x * 2));
INSERT INTO gen VALUES (1, 2);
-- msg: CREATE TABLE 1
-- error 428C9: cannot assign a value other than DEFAULT to column DOUBLED, which is GENERATED ALWAYS

CREATE TABLE gen (x INT, doubled INT GENERATED ALWAYS AS (x * 2));
INSERT INTO gen VALUES (1, DEFAULT);
SELECT * FROM gen;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- X: 1 DOUBLED: 2

-- # In a query, the value for a generated column only has to be assignable.
-- # It isn't used, the column is always generated.
CREATE TABLE gen (x INT, doubled INT GENERATED ALWAYS AS (x * 2));
INSERT INTO gen SELECT x, 100 FROM t;
SELECT * FROM gen;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- X: 1 DOUBLED: 2
-- X: 2 DOUBLED: 4

CREATE TABLE gen (x INT, doubled INT GENERATED ALWAYS AS (x * 2));
INSERT INTO gen (x) SELECT x FROM t;
INSERT INTO gen SELECT * FROM gen;
SELECT * FROM gen;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 2
-- X: 1 DOUBLED: 2
-- X: 2 DOUBLED: 4
-- X: 1 DOUBLED: 2
-- X: 2 DOUBLED: 4

CREATE TABLE gen (x INT, doubled INT GENERATED ALWAYS AS (x * 2));
INSERT INTO gen SELECT x, y FROM t WHERE x > 100;
-- msg: CREATE TABLE 1
-- error 42846: cannot coerce CHARACTER VARYING(10) to INTEGER

-- # An identity column that's GENERATED ALWAYS needs an <override clause> when
-- # a query gives it a value, even if the query is empty (Syntax Rules,
-- # 11.b.i).
/* include ids */
INSERT INTO ids SELECT x, x FROM t;
INSERT INTO ids SELECT x, x FROM t WHERE x > 100;
INSERT INTO ids (id, x) SELECT x, x FROM t;
-- error 428C9: cannot assign a value other than DEFAULT to column ID, which is GENERATED ALWAYS
-- error 428C9: cannot assign a value other than DEFAULT to column ID, which is GENERATED ALWAYS
-- error 428C9: cannot assign a value other than DEFAULT to column ID, which is GENERATED ALWAYS

/* include ids */
INSERT INTO ids (x) SELECT x FROM t;
SELECT * FROM ids;
-- msg: INSERT 2
-- ID: 1 X: 1
-- ID: 2 X: 2

-- # In VALUES, DEFAULT gives the next value. OVERRIDING SYSTEM VALUE stores the
-- # given value and OVERRIDING USER VALUE ignores it and uses the next value
-- # (General Rules, 7.e.iii). The same applies to a query.
/* include ids */
INSERT INTO ids VALUES (DEFAULT, 5);
SELECT * FROM ids;
-- msg: INSERT 1
-- ID: 1 X: 5

/* include ids */
INSERT INTO ids VALUES (1, 5);
-- error 428C9: cannot assign a value other than DEFAULT to column ID, which is GENERATED ALWAYS

/* include ids */
INSERT INTO ids OVERRIDING SYSTEM VALUE VALUES (9, 5);
INSERT INTO ids OVERRIDING USER VALUE VALUES (9, 6);
SELECT * FROM ids;
-- msg: INSERT 1
-- msg: INSERT 1
-- ID: 9 X: 5
-- ID: 1 X: 6

/* include ids */
INSERT INTO ids OVERRIDING SYSTEM VALUE SELECT x + 100, x FROM t;
INSERT INTO ids (id, x) OVERRIDING SYSTEM VALUE SELECT x + 200, x FROM t;
INSERT INTO ids OVERRIDING USER VALUE SELECT x + 100, x FROM t;
INSERT INTO ids (id, x) OVERRIDING USER VALUE SELECT x + 100, x FROM t;
SELECT * FROM ids;
-- msg: INSERT 2
-- msg: INSERT 2
-- msg: INSERT 2
-- msg: INSERT 2
-- ID: 101 X: 1
-- ID: 102 X: 2
-- ID: 201 X: 1
-- ID: 202 X: 2
-- ID: 1 X: 1
-- ID: 2 X: 2
-- ID: 3 X: 1
-- ID: 4 X: 2

-- # An <override clause> needs an identity column in the column list (Syntax
-- # Rules, 11.e), and OVERRIDING SYSTEM VALUE can't be used for one that's
-- # GENERATED BY DEFAULT (Syntax Rules, 11.c).
/* include ids */
INSERT INTO ids (x) OVERRIDING SYSTEM VALUE SELECT x FROM t;
-- error 42601: syntax error: OVERRIDING SYSTEM VALUE cannot be used without an identity column

INSERT INTO t OVERRIDING USER VALUE SELECT x, y FROM t;
INSERT INTO t OVERRIDING USER VALUE VALUES (1, 'a');
-- error 42601: syntax error: OVERRIDING USER VALUE cannot be used without an identity column
-- error 42601: syntax error: OVERRIDING USER VALUE cannot be used without an identity column

CREATE TABLE soft_ids (id INT GENERATED BY DEFAULT AS IDENTITY, x INT);
INSERT INTO soft_ids OVERRIDING SYSTEM VALUE SELECT x, x FROM t;
-- msg: CREATE TABLE 1
-- error 42601: syntax error: OVERRIDING SYSTEM VALUE cannot be used for identity column ID, which is GENERATED BY DEFAULT

-- # An identity column that's GENERATED BY DEFAULT stores the given value
-- # unless OVERRIDING USER VALUE is specified (General Rules, 7.e.iv). It's
-- # NOT NULL, so the given value can't be NULL.
CREATE TABLE soft_ids (id INT GENERATED BY DEFAULT AS IDENTITY, x INT);
INSERT INTO soft_ids SELECT x + 100, x FROM t;
INSERT INTO soft_ids OVERRIDING USER VALUE SELECT x + 100, x FROM t;
INSERT INTO soft_ids (x) SELECT x FROM t;
SELECT * FROM soft_ids;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 2
-- msg: INSERT 2
-- ID: 101 X: 1
-- ID: 102 X: 2
-- ID: 1 X: 1
-- ID: 2 X: 2
-- ID: 3 X: 1
-- ID: 4 X: 2

CREATE TABLE soft_ids (id INT GENERATED BY DEFAULT AS IDENTITY, x INT);
INSERT INTO soft_ids SELECT CAST(NULL AS INT), x FROM t;
-- msg: CREATE TABLE 1
-- error 23502: violates non-null constraint: column ID

-- # UNION and EXCEPT, with and without parentheses.
INSERT INTO t SELECT x, y FROM t UNION ALL SELECT x + 1, y FROM t;
SELECT COUNT(*) FROM t;
-- msg: INSERT 4
-- COL1: 6

INSERT INTO t (x) SELECT x FROM t UNION SELECT x FROM t;
INSERT INTO t (x) SELECT x FROM t EXCEPT SELECT x FROM t WHERE x = 1;
SELECT COUNT(*) FROM t;
-- msg: INSERT 2
-- msg: INSERT 1
-- COL1: 5

INSERT INTO t (x) (SELECT 100 FROM t WHERE x = 1);
INSERT INTO t (x) ((SELECT 200 FROM t WHERE x = 1));
INSERT INTO t (SELECT 300, 'c' FROM t WHERE x = 1);
INSERT INTO t ((SELECT 400, 'd' FROM t WHERE x = 1));
SELECT * FROM t WHERE x >= 100;
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- X: 100 Y: NULL
-- X: 200 Y: NULL
-- X: 300 Y: c
-- X: 400 Y: d

INSERT INTO t (x) (SELECT 100 FROM t WHERE x = 1) UNION SELECT 200 FROM t WHERE x = 1;
INSERT INTO t (x) SELECT 300 FROM t WHERE x = 1 UNION (SELECT 400 FROM t WHERE x = 1);
INSERT INTO t (SELECT 500, 'e' FROM t WHERE x = 1) UNION ALL (SELECT 600, 'f' FROM t WHERE x = 1);
INSERT INTO t (x) (SELECT x + 700 FROM t WHERE x < 3 ORDER BY x DESC FETCH FIRST 1 ROW ONLY) UNION SELECT 800 FROM t WHERE x = 1;
SELECT * FROM t WHERE x >= 100 ORDER BY x;
-- msg: INSERT 2
-- msg: INSERT 2
-- msg: INSERT 2
-- msg: INSERT 2
-- X: 100 Y: NULL
-- X: 200 Y: NULL
-- X: 300 Y: NULL
-- X: 400 Y: NULL
-- X: 500 Y: e
-- X: 600 Y: f
-- X: 702 Y: NULL
-- X: 800 Y: NULL

-- # A query can start with VALUES, but it's only a query when it's in
-- # parentheses or it isn't only the VALUES (Syntax Rules, 16).
INSERT INTO t (x) (VALUES 100);
INSERT INTO t (x) (VALUES 200, 300);
INSERT INTO t (VALUES ROW(400, 'd'));
SELECT * FROM t WHERE x >= 100;
-- msg: INSERT 1
-- msg: INSERT 2
-- msg: INSERT 1
-- X: 100 Y: NULL
-- X: 200 Y: NULL
-- X: 300 Y: NULL
-- X: 400 Y: d

INSERT INTO t (x) VALUES 100 UNION VALUES 200 UNION VALUES 300;
INSERT INTO t (x) SELECT 400 FROM t WHERE x = 1 UNION SELECT 500 FROM t WHERE x = 1 EXCEPT SELECT 400 FROM t WHERE x = 1;
SELECT * FROM t WHERE x >= 100 ORDER BY x;
-- msg: INSERT 3
-- msg: INSERT 1
-- X: 100 Y: NULL
-- X: 200 Y: NULL
-- X: 300 Y: NULL
-- X: 500 Y: NULL

INSERT INTO t (x) VALUES 100 UNION VALUES 200;
INSERT INTO t VALUES (300, 'c') UNION ALL VALUES ROW(400, 'd');
INSERT INTO t (x) (VALUES 500) UNION VALUES 600;
INSERT INTO t (x) VALUES 700, 800 ORDER BY COL1 DESC FETCH FIRST 1 ROW ONLY;
INSERT INTO t (x) VALUES 900 EXCEPT VALUES 900;
SELECT * FROM t WHERE x >= 100 ORDER BY x;
-- msg: INSERT 2
-- msg: INSERT 2
-- msg: INSERT 2
-- msg: INSERT 1
-- warning 02000: no data
-- msg: INSERT 0
-- X: 100 Y: NULL
-- X: 200 Y: NULL
-- X: 300 Y: c
-- X: 400 Y: d
-- X: 500 Y: NULL
-- X: 600 Y: NULL
-- X: 800 Y: NULL

-- # In a query, VALUES isn't contextually typed, so it can't contain NULL or
-- # DEFAULT.
INSERT INTO t (x) VALUES (NULL) UNION VALUES 1;
INSERT INTO t (x) VALUES DEFAULT UNION VALUES 1;
INSERT INTO t VALUES (1, DEFAULT) UNION VALUES ROW(2, 'a');
INSERT INTO t (x) (VALUES (DEFAULT));
-- error 42601: syntax error: NULL and DEFAULT cannot be used in the VALUES of a query
-- error 42601: syntax error: NULL and DEFAULT cannot be used in the VALUES of a query
-- error 42601: syntax error: NULL and DEFAULT cannot be used in the VALUES of a query
-- error 42601: syntax error: unexpected ")" at line 1, column 35 near "VALUES (DEFAULT))", expecting ","

-- # ORDER BY, OFFSET and FETCH FIRST decide the rows and their order.
INSERT INTO t (x) SELECT x + 10 FROM t ORDER BY x DESC;
SELECT * FROM t;
-- msg: INSERT 2
-- X: 1 Y: a
-- X: 2 Y: b
-- X: 12 Y: NULL
-- X: 11 Y: NULL

INSERT INTO t (x) SELECT x + 10 FROM t ORDER BY x OFFSET 1 ROW;
INSERT INTO t (x) SELECT x + 20 FROM t ORDER BY x FETCH FIRST 1 ROW ONLY;
INSERT INTO t (x) SELECT x + 30 FROM t OFFSET 1 ROW FETCH FIRST 1 ROW ONLY;
INSERT INTO t (x) SELECT x + 40 FROM t FETCH FIRST 1 ROW ONLY;
INSERT INTO t (x) SELECT x + 50 FROM t OFFSET 1 ROW;
SELECT COUNT(*) FROM t;
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 5
-- COL1: 11

-- # The other clauses of a query.
INSERT INTO t (x) SELECT MAX(x) FROM t;
INSERT INTO t (x) SELECT x FROM t GROUP BY x HAVING x = 2;
INSERT INTO t (x) SELECT (SELECT MAX(x) FROM t) FROM t WHERE x = 1;
INSERT INTO t (x) SELECT 1 + t2.x FROM t AS t2 WHERE t2.x = (SELECT MAX(x) FROM t);
SELECT x FROM t;
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: INSERT 4
-- X: 1
-- X: 2
-- X: 2
-- X: 2
-- X: 2
-- X: 3
-- X: 3
-- X: 3
-- X: 3

-- # Each row gets the next value of a sequence.
CREATE SEQUENCE seq;
INSERT INTO t (x) SELECT NEXT VALUE FOR seq FROM t;
SELECT * FROM t WHERE y IS NULL;
-- msg: CREATE SEQUENCE 1
-- msg: INSERT 2
-- X: 1 Y: NULL
-- X: 2 Y: NULL

-- # A query can use tables in another schema.
CREATE SCHEMA other;
CREATE TABLE other.o (x INT);
INSERT INTO other.o SELECT x FROM t;
INSERT INTO t (x) SELECT x + 50 FROM other.o;
SELECT * FROM other.o;
SELECT x FROM t WHERE x > 50;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 2
-- X: 1
-- X: 2
-- X: 51
-- X: 52

-- # It's inside of the transaction.
START TRANSACTION;
INSERT INTO t SELECT x + 10, y FROM t;
INSERT INTO t SELECT x + 20, y FROM t;
SELECT COUNT(*) FROM t;
ROLLBACK;
SELECT COUNT(*) FROM t;
-- msg: START TRANSACTION
-- msg: INSERT 2
-- msg: INSERT 4
-- COL1: 8
-- msg: ROLLBACK
-- COL1: 2

-- # INSERT can't be explained, and it needs a source.
EXPLAIN INSERT INTO t SELECT * FROM t;
INSERT INTO t;
INSERT INTO t (x);
-- error 42601: syntax error: Cannot EXPLAIN INSERT
-- error 42601: syntax error: unexpected end of statement at line 1, column 14 near "INSERT INTO t"
-- error 42601: syntax error: unexpected end of statement at line 1, column 18 near "t (x)"

-- # A row of a boolean value, with or without parentheses, at the start of a
-- # query.
CREATE TABLE b (x BOOLEAN);
INSERT INTO b VALUES TRUE UNION ALL VALUES FALSE;
INSERT INTO b VALUES (TRUE) UNION ALL VALUES FALSE;
SELECT * FROM b;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 2
-- X: TRUE
-- X: FALSE
-- X: TRUE
-- X: FALSE

-- # A <from subquery> and an implicit column list are both Core SQL. Only the
-- # clauses of the query are flagged, and they aren't in another query. Reading
-- # the same table is F781.
/* flags */
INSERT INTO t SELECT x, y FROM t;
-- #flags F781
-- msg: INSERT 2

/* flags */
INSERT INTO t VALUES (1, 'a');
-- #flags
-- msg: INSERT 1

/* flags */
INSERT INTO t (x) (SELECT x FROM t);
-- #flags F781
-- msg: INSERT 2

/* flags */
INSERT INTO t (x) VALUES (1), (2);
-- #flags F641
-- msg: INSERT 2

/* flags */
INSERT INTO t (x) SELECT x FROM t ORDER BY x;
-- #flags F781, F850
-- msg: INSERT 2

/* flags */
INSERT INTO t (x) SELECT x FROM t OFFSET 1 ROW;
-- #flags F781, F861
-- msg: INSERT 1

/* flags */
INSERT INTO t (x) SELECT x FROM t FETCH FIRST 1 ROW ONLY;
-- #flags F781, F857
-- msg: INSERT 1

/* flags */
INSERT INTO t (x) (SELECT x FROM t ORDER BY x OFFSET 1 ROW FETCH FIRST 1 ROW ONLY) UNION ALL SELECT x FROM t;
-- #flags F781, F855, F856, F863
-- msg: INSERT 3

/* flags */
INSERT INTO t (x) VALUES (1) UNION ALL VALUES (2);
-- #flags F641, F661
-- msg: INSERT 2

/* flags */
INSERT INTO t (x) SELECT x FROM t UNION DISTINCT SELECT x FROM t;
-- #flags F781, T551
-- msg: INSERT 2

/* include ids */
/* flags */
INSERT INTO ids OVERRIDING USER VALUE SELECT x, x FROM t;
-- #flags S043
-- msg: INSERT 2

-- # A dynamic parameter in the query. It doesn't take the type of the column
-- # (only in a VALUES), so it needs a CAST.
/* params 5 */
INSERT INTO t (x) SELECT ? FROM t WHERE x = 1;
-- #params INSERT INTO t (x) SELECT 5.0e0 FROM t WHERE x = 1
-- error 42601: syntax error: the data type of ?1 cannot be determined

/* params 5 */
INSERT INTO t (x) SELECT CAST(? AS INT) FROM t WHERE x = 1;
SELECT x FROM t;
-- #params INSERT INTO t (x) SELECT CAST(5.0e0 AS INT) FROM t WHERE x = 1
-- msg: INSERT 1
-- X: 1
-- X: 2
-- X: 5
