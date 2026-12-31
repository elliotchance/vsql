/* setup */
CREATE TABLE t (id INT PRIMARY KEY, name VARCHAR(10), n INT);
CREATE TABLE s (id INT, name VARCHAR(10), n INT);
INSERT INTO t (id, name, n) VALUES (1, 'a', 10);
INSERT INTO t (id, name, n) VALUES (2, 'b', 20);
INSERT INTO s (id, name, n) VALUES (2, 'B', 5);
INSERT INTO s (id, name, n) VALUES (3, 'c', 30);

-- # A row of the source that matches a row of the target updates it, and a
-- # row that does not match is inserted (General Rules, 6).
/* flags */
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = t.n + s.n, name = s.name
WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.name, s.n);
SELECT * FROM t;
-- #flags F312
-- msg: MERGE 2
-- #flags
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: B N: 25
-- ID: 3 NAME: c N: 30

-- # The source can be a derived table, and the target can have a correlation
-- # name, which is then the only name of the target (Syntax Rules, 8 and 9).
MERGE INTO t AS x USING (VALUES (1, 100)) AS v (id, n) ON x.id = v.id
WHEN MATCHED THEN UPDATE SET n = x.n + v.n;
SELECT * FROM t;
MERGE INTO t AS x USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = 1;
-- msg: MERGE 1
-- ID: 1 NAME: a N: 110
-- ID: 2 NAME: b N: 20
-- error 42703: no such column: ":memory:".PUBLIC.T.ID

-- # Only one row of the source can match a row of the target (General Rules,
-- # 6.a.i.1.B.II). The error changes nothing.
MERGE INTO t USING (VALUES 2, 2) AS v (id) ON t.id = v.id
WHEN MATCHED THEN UPDATE SET n = 0;
SELECT * FROM t;
-- error 21000: cardinality violation: more than one row of the source matches the same row of ":memory:".PUBLIC.T
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 20

-- # Without a <merge when not matched clause>, a row of the source that
-- # does not match does nothing, and neither does a row that matches without a
-- # <merge when matched clause>. The row count is only for the clauses that the
-- # statement has. It includes a row whose values do not change, such as a NULL
-- # that stays NULL.
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 20;
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id + 10, s.n);
MERGE INTO t USING (VALUES 13) AS v (id) ON t.id = v.id
WHEN MATCHED THEN UPDATE SET name = NULL;
SELECT * FROM t;
-- msg: MERGE 1
-- msg: MERGE 1
-- msg: MERGE 1
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 20
-- ID: 13 NAME: NULL N: 30

-- # An empty source is no data (General Rules, 8).
MERGE INTO t USING (SELECT * FROM s WHERE id > 99) AS v ON t.id = v.id
WHEN MATCHED THEN UPDATE SET n = 0;
-- warning 02000: no data
-- msg: MERGE 0

-- # The new key of an updated row can be the old key of a different row, and an
-- # inserted row can have the old key of an updated row. vsql checks the PRIMARY
-- # KEY after all of the rows change.
MERGE INTO t USING (VALUES 1, 2, 3) AS v (id) ON t.id = v.id
WHEN MATCHED THEN UPDATE SET id = t.id + 1
WHEN NOT MATCHED THEN INSERT (id, name) VALUES (v.id - 2, 'new');
SELECT * FROM t;
-- msg: MERGE 3
-- ID: 1 NAME: new N: NULL
-- ID: 2 NAME: a N: 10
-- ID: 3 NAME: b N: 20

-- # The checks of the constraints are the same as for an UPDATE and an INSERT.
MERGE INTO t USING s ON t.name = s.name
WHEN NOT MATCHED THEN INSERT (id, n) VALUES (1, s.n);
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (id) VALUES (NULL);
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET id = NULL;
SELECT * FROM t;
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- error 23502: violates non-null constraint: column ID
-- error 23502: violates non-null constraint: column ID
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 20

-- # A column can be one time in the SET (14.15, Syntax Rules, 8) and one time in
-- # an <insert column list> (Syntax Rules, 17). The values of an INSERT can only reference the
-- # source (7.6, Syntax Rules, 20.b), and vsql must be able to assign a value to its column.
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = 1, n = 2;
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (id, id) VALUES (1, 2);
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (id) VALUES (t.id);
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = 'x';
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, 'x');
-- error 42601: syntax error: column N is set more than once
-- error 42601: syntax error: column ID is specified more than once
-- error 42703: no such column: ":memory:".PUBLIC.T.ID
-- error 42846: cannot coerce CHARACTER(1) to INTEGER
-- error 42846: cannot coerce CHARACTER(1) to INTEGER

-- # The names are found when the MERGE is prepared.
MERGE INTO nope USING s ON nope.id = s.id
WHEN MATCHED THEN UPDATE SET n = 1;
MERGE INTO t USING nope ON t.id = nope.id
WHEN MATCHED THEN UPDATE SET n = 1;
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET nope = 1;
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (nope) VALUES (1);
-- error 42P01: no such table: ":memory:".PUBLIC.NOPE
-- error 42P01: no such table: ":memory:".PUBLIC.NOPE
-- error 42703: no such column: NOPE
-- error 42703: no such column: NOPE

-- # A generated column, and a GENERATED ALWAYS identity column, can only be
-- # DEFAULT, also when no row matches. An <override clause> needs an identity
-- # column, and an INSERT has a value for each column (Syntax Rules, 18).
CREATE TABLE g (id INT GENERATED ALWAYS AS IDENTITY, x INT, y INT GENERATED ALWAYS AS (x * 2));
INSERT INTO g (x) VALUES (1);
MERGE INTO g USING s ON g.x = s.id
WHEN NOT MATCHED THEN INSERT (id, x, y) VALUES (DEFAULT, s.id, DEFAULT);
MERGE INTO g USING s ON g.x = s.id
WHEN MATCHED THEN UPDATE SET x = 1, y = DEFAULT, id = DEFAULT;
SELECT * FROM g;
MERGE INTO g USING s ON g.x = s.id
WHEN MATCHED THEN UPDATE SET y = 1;
MERGE INTO g USING s ON g.x = s.id
WHEN NOT MATCHED THEN INSERT (id, x) VALUES (9, s.id);
MERGE INTO g USING s ON g.x = s.id
WHEN NOT MATCHED THEN INSERT (x, y) VALUES (s.id, 9);
MERGE INTO g USING s ON g.x = s.id
WHEN NOT MATCHED THEN INSERT (id, x) OVERRIDING SYSTEM VALUE VALUES (9, s.id);
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (id) OVERRIDING USER VALUE VALUES (s.id);
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id);
SELECT * FROM g;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: MERGE 2
-- msg: MERGE 2
-- ID: 1 X: 1 Y: 2
-- ID: 4 X: 1 Y: 2
-- ID: 5 X: 1 Y: 2
-- error 428C9: cannot assign a value other than DEFAULT to column Y, which is GENERATED ALWAYS
-- error 428C9: cannot assign a value other than DEFAULT to column ID, which is GENERATED ALWAYS
-- error 428C9: cannot assign a value other than DEFAULT to column Y, which is GENERATED ALWAYS
-- msg: MERGE 2
-- error 42601: syntax error: OVERRIDING USER VALUE cannot be used without an identity column
-- error 42601: syntax error: INSERT has less values than columns
-- ID: 1 X: 1 Y: 2
-- ID: 4 X: 1 Y: 2
-- ID: 5 X: 1 Y: 2
-- ID: 9 X: 2 Y: 4
-- ID: 9 X: 3 Y: 6

-- # A CHECK constraint, and a FOREIGN KEY, are checked for each new row.
CREATE TABLE c (id INT PRIMARY KEY, x INT CHECK (x > 0), p INT REFERENCES t (id));
MERGE INTO c USING s ON c.id = s.id
WHEN NOT MATCHED THEN INSERT (id, x) VALUES (s.id, 0 - s.n);
MERGE INTO c USING s ON c.id = s.id
WHEN NOT MATCHED THEN INSERT (id, x, p) VALUES (s.id, s.n, 99);
MERGE INTO c USING s ON c.id = s.id
WHEN NOT MATCHED THEN INSERT (id, x, p) VALUES (s.id, s.n, 1);
MERGE INTO c USING s ON c.id = s.id
WHEN MATCHED THEN UPDATE SET x = 0;
MERGE INTO c USING s ON c.id = s.id
WHEN MATCHED THEN UPDATE SET p = 99;
-- msg: CREATE TABLE 1
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.C
-- error 23503: violates foreign key constraint: FOREIGN KEY (P) REFERENCES ":memory:".PUBLIC.T (ID) on ":memory:".PUBLIC.C
-- msg: MERGE 2
-- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.C
-- error 23503: violates foreign key constraint: FOREIGN KEY (P) REFERENCES ":memory:".PUBLIC.T (ID) on ":memory:".PUBLIC.C

-- # A PRIMARY KEY (or index) of the target finds the row that each row of the
-- # source matches.
/* extensions V001-04 */
EXPLAIN MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = 1;
-- STEP: 1 DESCRIPTION: Read all of S
-- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = S.ID
-- STEP: 3 DESCRIPTION: LEFT join each row of step 1 to the rows of T found by its primary key where T.ID = S.ID

-- # The source cannot be a joined table, and it cannot have the same name as the
-- # target (Syntax Rules, 11 and 12).
MERGE INTO t USING s JOIN s AS s2 ON s.id = s2.id ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = 1;
MERGE INTO t USING t ON t.id = t.id
WHEN MATCHED THEN UPDATE SET n = 1;
MERGE INTO t USING s AS t ON t.id = t.id
WHEN MATCHED THEN UPDATE SET n = 1;
-- error 42601: syntax error: unexpected JOIN at line 1, column 22 near "t USING s JOIN s"
-- error 42601: syntax error: table name ":memory:".PUBLIC.T specified more than once
-- error 42601: syntax error: table name T specified more than once

-- # A MERGE cannot be in a READ ONLY transaction (General Rules, 1).
START TRANSACTION READ ONLY;
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = 1;
ROLLBACK;
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute MERGE
-- msg: ROLLBACK

-- # A GENERATED BY DEFAULT identity column can have a value, and the only
-- # <override clause> for it is OVERRIDING USER VALUE (Syntax Rules, 18.h.iii).
CREATE TABLE d (id INT GENERATED BY DEFAULT AS IDENTITY, x INT);
MERGE INTO d USING s ON d.x = s.id
WHEN NOT MATCHED THEN INSERT (id, x) VALUES (s.id * 10, s.id);
MERGE INTO d USING s ON d.x = s.n
WHEN NOT MATCHED THEN INSERT OVERRIDING USER VALUE VALUES (99, s.n);
MERGE INTO d USING s ON d.x = s.n
WHEN NOT MATCHED THEN INSERT (id, x) OVERRIDING SYSTEM VALUE VALUES (99, s.n);
SELECT * FROM d;
-- msg: CREATE TABLE 1
-- msg: MERGE 2
-- msg: MERGE 2
-- error 42601: syntax error: OVERRIDING SYSTEM VALUE cannot be used for identity column ID, which is GENERATED BY DEFAULT
-- ID: 20 X: 2
-- ID: 30 X: 3
-- ID: 1 X: 5
-- ID: 2 X: 30

-- # A query that reads the target needs Feature F781 when it is the source, or in
-- # a condition or a SET. The target itself as the source, or a subquery of the
-- # VALUES, does not need it (Conformance Rules, 1.a and 2.a).
/* flags */
MERGE INTO t USING (SELECT id FROM t) AS v ON t.id = v.id
WHEN MATCHED THEN UPDATE SET n = 1;
MERGE INTO t USING t AS v ON t.id = v.id
WHEN MATCHED THEN UPDATE SET n = 2;
MERGE INTO t USING s ON t.id = (SELECT MAX(id) FROM t) AND s.id = 2
WHEN MATCHED THEN UPDATE SET n = 3;
-- #flags F312, F591, F781
-- msg: MERGE 2
-- #flags F312
-- msg: MERGE 2
-- #flags F312, F781
-- msg: MERGE 1

/* flags */
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = (SELECT COUNT(*) FROM t);
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (id) VALUES ((SELECT MAX(id) + 1 FROM t));
-- #flags F312, F781
-- msg: MERGE 1
-- #flags F312
-- msg: MERGE 1

-- # vsql finds an error in a clause also when the source has no rows. NULL and
-- # DEFAULT get the type of the column.
MERGE INTO t USING (SELECT * FROM s WHERE id > 99) AS v ON t.id = v.id
WHEN MATCHED THEN UPDATE SET n = 'x';
MERGE INTO t USING (SELECT * FROM s WHERE id > 99) AS v ON t.id = v.id
WHEN NOT MATCHED THEN INSERT (id, n) VALUES (1, 'x');
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = MAX(s.n);
MERGE INTO t USING s ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id) VALUES (MAX(s.id));
MERGE INTO t USING s ON MAX(t.id) = s.id WHEN MATCHED THEN UPDATE SET n = 1;
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = NULL, name = DEFAULT
WHEN NOT MATCHED THEN INSERT VALUES (s.id, DEFAULT, NULL);
SELECT * FROM t;
-- error 42846: cannot coerce CHARACTER(1) to INTEGER
-- error 42846: cannot coerce CHARACTER(1) to INTEGER
-- error 42601: syntax error: an aggregate function cannot be used in SET
-- error 42601: syntax error: an aggregate function cannot be used in VALUES
-- error 42601: syntax error: an aggregate function cannot be used in a join condition
-- msg: MERGE 2
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: NULL N: NULL
-- ID: 3 NAME: NULL N: NULL

-- # Without a PRIMARY KEY, each row of the target is a different row, also when
-- # the rows are equal. One row of the source can match all of them.
CREATE TABLE dup (a INT, b INT);
INSERT INTO dup VALUES (1, 1), (1, 1), (2, 2);
MERGE INTO dup USING (VALUES 1, 3) AS v (a) ON dup.a = v.a
WHEN MATCHED THEN UPDATE SET b = 5
WHEN NOT MATCHED THEN INSERT VALUES (v.a, 0);
SELECT * FROM dup ORDER BY a;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: MERGE 3
-- A: 1 B: 5
-- A: 1 B: 5
-- A: 2 B: 2
-- A: 3 B: 0

-- # A key can be a zero-length string or have two columns, and a NULL in the
-- # condition does not match.
CREATE TABLE k (a VARCHAR(5), b INT, c INT, PRIMARY KEY (a, b));
INSERT INTO k VALUES ('', 1, 1), ('x', 2, 2);
MERGE INTO k USING (VALUES ('', 1), ('x', 3), ('y', CAST(NULL AS INT))) AS v (a, b) ON k.a = v.a AND k.b = v.b
WHEN MATCHED THEN UPDATE SET c = 9
WHEN NOT MATCHED THEN INSERT VALUES (v.a, COALESCE(v.b, 0), 0);
SELECT * FROM k ORDER BY a, b;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: MERGE 3
-- A:  B: 1 C: 9
-- A: x B: 2 C: 2
-- A: x B: 3 C: 0
-- A: y B: 0 C: 0

-- # A dynamic parameter that is a value has the type of the column (20.7,
-- # General Rules, 5.a.xx).
/* params 1 '7' 3 '30' */
MERGE INTO t USING (VALUES CAST(? AS INT)) AS v (id) ON t.id = v.id
WHEN MATCHED THEN UPDATE SET n = ?
WHEN NOT MATCHED THEN INSERT (id, n) VALUES (?, ?);
SELECT * FROM t;
-- #params MERGE INTO t USING (VALUES CAST(1.0e0 AS INT)) AS v (id) ON t.id = v.id WHEN MATCHED THEN UPDATE SET n = '7' WHEN NOT MATCHED THEN INSERT (id, n) VALUES (3.0e0, '30')
-- msg: MERGE 1
-- ID: 1 NAME: a N: 7
-- ID: 2 NAME: b N: 20

-- # A JSON value that is equal but written in a different way is a new value, as
-- # in an UPDATE.
CREATE TABLE j (id INT, v JSON);
INSERT INTO j VALUES (1, JSON('1.5')), (2, NULL);
MERGE INTO j USING (VALUES (1, JSON('1.50')), (2, JSON('[]'))) AS s (id, v) ON j.id = s.id
WHEN MATCHED THEN UPDATE SET v = s.v;
SELECT id, JSON_SERIALIZE(v) AS v FROM j;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: MERGE 2
-- ID: 1 V: 1.50
-- ID: 2 V: []

-- # The inserted rows come after the referential actions of the other changes. A
-- # changed row can reference an inserted row, but an inserted row cannot
-- # reference a row that the MERGE changed the key of.
CREATE TABLE p (id INT PRIMARY KEY, up INT REFERENCES p (id) ON UPDATE CASCADE);
INSERT INTO p VALUES (1, NULL), (2, 1), (3, 2);
MERGE INTO p USING (VALUES 1, 9) AS v (id) ON p.id = v.id
WHEN MATCHED THEN UPDATE SET up = 9
WHEN NOT MATCHED THEN INSERT VALUES (9, 9);
MERGE INTO p USING (VALUES (2, 20), (8, 2)) AS v (id, k) ON p.id = v.id
WHEN MATCHED THEN UPDATE SET id = v.k
WHEN NOT MATCHED THEN INSERT VALUES (v.k, 20);
MERGE INTO p USING (VALUES (3, 30), (8, 8)) AS v (id, k) ON p.id = v.id
WHEN MATCHED THEN UPDATE SET id = v.k
WHEN NOT MATCHED THEN INSERT VALUES (v.k, 3);
SELECT * FROM p;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: MERGE 2
-- msg: MERGE 2
-- error 23503: violates foreign key constraint: FOREIGN KEY (UP) REFERENCES ":memory:".PUBLIC.P (ID) on ":memory:".PUBLIC.P
-- ID: 1 UP: 9
-- ID: 2 UP: 20
-- ID: 3 UP: 20
-- ID: 9 UP: 9
-- ID: 20 UP: 1

-- # A user-defined cast AS ASSIGNMENT converts a value, as in an INSERT.
/* extensions V121-01 */
CREATE FUNCTION yes_no(x VARCHAR(10)) RETURNS BOOLEAN DETERMINISTIC CONTAINS SQL RETURN x = 'yes';
CREATE CAST (VARCHAR(10) AS BOOLEAN) WITH FUNCTION yes_no(VARCHAR(10)) AS ASSIGNMENT;
CREATE TABLE b (id INT, ok BOOLEAN);
INSERT INTO b VALUES (1, FALSE);
MERGE INTO b USING (VALUES (1, CAST('yes' AS VARCHAR(10))), (2, CAST('no' AS VARCHAR(10)))) AS v (id, ok) ON b.id = v.id
WHEN MATCHED THEN UPDATE SET ok = v.ok
WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.ok);
SELECT * FROM b;
-- msg: CREATE FUNCTION 1
-- msg: CREATE CAST 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: MERGE 2
-- ID: 1 OK: TRUE
-- ID: 2 OK: FALSE

-- # The target can be a temporary table.
/* extensions V103-04 */
CREATE TEMPORARY TABLE tt (id INT, n INT);
INSERT INTO tt VALUES (2, 1);
MERGE INTO tt USING s ON tt.id = s.id
WHEN MATCHED THEN UPDATE SET n = tt.n + s.n
WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.n);
SELECT * FROM tt;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: MERGE 2
-- ID: 2 N: 6
-- ID: 3 N: 30

-- # The EXPLAIN function also plans a MERGE.
SELECT step, description FROM EXPLAIN('MERGE INTO t USING s ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 1');
-- STEP: 1 DESCRIPTION: Read all of S
-- STEP: 2 DESCRIPTION: Read T by its primary key where T.ID = S.ID
-- STEP: 3 DESCRIPTION: LEFT join each row of step 1 to the rows of T found by its primary key where T.ID = S.ID

-- # The values can use a sequence (6.14, Syntax Rules, 1.d and 1.e), but the
-- # condition of ON cannot.
CREATE SEQUENCE seq;
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = NEXT VALUE FOR seq
WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, NEXT VALUE FOR seq);
SELECT * FROM t;
MERGE INTO t USING s ON t.id = NEXT VALUE FOR seq WHEN MATCHED THEN UPDATE SET n = 1;
-- msg: CREATE SEQUENCE 1
-- msg: MERGE 2
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 1
-- ID: 3 NAME: NULL N: 2
-- error 42601: syntax error: NEXT VALUE FOR cannot be used in a join condition

-- # A target can have only generated columns.
CREATE TABLE only_generated (x INT GENERATED ALWAYS AS (1));
MERGE INTO only_generated USING s ON FALSE WHEN NOT MATCHED THEN INSERT VALUES (DEFAULT);
SELECT * FROM only_generated;
-- msg: CREATE TABLE 1
-- msg: MERGE 2
-- X: 1
-- X: 1
