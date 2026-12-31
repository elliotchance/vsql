/* setup */
CREATE TABLE t (id INT PRIMARY KEY, name VARCHAR(10), n INT);
CREATE TABLE s (id INT, name VARCHAR(10), n INT);
INSERT INTO t VALUES (1, 'a', 10), (2, 'b', 20), (3, 'c', 30);
INSERT INTO s VALUES (2, 'B', 5), (3, 'C', NULL), (4, 'd', 40), (5, 'e', NULL);

-- # A clause can have a condition, and there can be more than one clause of each
-- # kind (F313). Each row uses the first clause whose condition is true (General
-- # Rules, 6.a.i.1.A.II and 6.a.ii.5).
/* flags */
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED AND s.n > 100 THEN UPDATE SET n = 0
WHEN NOT MATCHED AND s.n > 100 THEN INSERT VALUES (s.id, 'big', s.n)
WHEN MATCHED AND s.n < 100 THEN UPDATE SET n = t.n + s.n
WHEN MATCHED THEN UPDATE SET name = 'last'
WHEN NOT MATCHED AND s.n < 100 THEN INSERT VALUES (s.id, s.name, s.n)
WHEN NOT MATCHED THEN INSERT (id, name) VALUES (s.id, 'last');
SELECT * FROM t;
-- #flags F312, F313
-- msg: MERGE 4
-- #flags
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 25
-- ID: 3 NAME: last N: 30
-- ID: 4 NAME: d N: 40
-- ID: 5 NAME: last N: NULL

-- # One condition also needs F313, and so do two clauses of the same kind without
-- # a condition (Conformance Rules, 5 and 6). The second one is never used.
/* flags */
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED AND s.id = t.id THEN UPDATE SET n = 1;
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN UPDATE SET n = 2
WHEN MATCHED THEN UPDATE SET n = 3;
MERGE INTO t USING s ON t.id = s.id
WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, 4)
WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, 5);
SELECT * FROM t;
-- #flags F312, F313
-- msg: MERGE 2
-- #flags F312, F313
-- msg: MERGE 2
-- #flags F312, F313
-- msg: MERGE 2
-- #flags
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 2
-- ID: 3 NAME: c N: 2
-- ID: 4 NAME: NULL N: 4
-- ID: 5 NAME: NULL N: 4

-- # A condition that is unknown is not true, for both kinds of clause. The row
-- # count does not use the conditions (23.1, General Rules, 2.f.ii), so it can
-- # be more than the number of rows that changed.
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED AND s.n > 1 THEN UPDATE SET n = 0
WHEN NOT MATCHED AND s.n > 1 THEN INSERT VALUES (s.id, s.name, s.n);
SELECT * FROM t;
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED AND FALSE THEN UPDATE SET n = 0;
MERGE INTO t USING s ON t.id = s.id + 100 WHEN NOT MATCHED AND FALSE THEN INSERT (id) VALUES (0);
-- msg: MERGE 4
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 0
-- ID: 3 NAME: c N: 30
-- ID: 4 NAME: d N: 40
-- msg: MERGE 3
-- msg: MERGE 4

-- # The condition of WHEN NOT MATCHED is also used when the target is empty.
CREATE TABLE no_rows (id INT);
MERGE INTO no_rows USING s ON no_rows.id = s.id
WHEN NOT MATCHED AND s.n > 5 THEN INSERT VALUES (s.id);
SELECT * FROM no_rows;
-- msg: CREATE TABLE 1
-- msg: MERGE 4
-- ID: 4

-- # More than one row of the source can match a row of the target, if only one of
-- # them makes the condition of the clause true (General Rules, 6.a.i.1.B). A
-- # later clause does not see the row of the target again.
MERGE INTO t USING (VALUES (1, 'x'), (1, 'y')) AS v (id, k) ON t.id = v.id
WHEN MATCHED AND v.k = 'y' THEN UPDATE SET name = v.k
WHEN MATCHED THEN UPDATE SET n = 0;
SELECT * FROM t WHERE id = 1;
MERGE INTO t USING (VALUES (1, 'x'), (1, 'y')) AS v (id, k) ON t.id = v.id
WHEN MATCHED AND v.k = 'z' THEN UPDATE SET name = v.k
WHEN MATCHED THEN UPDATE SET n = 0;
SELECT * FROM t WHERE id = 1;
-- msg: MERGE 2
-- ID: 1 NAME: y N: 10
-- error 21000: cardinality violation: more than one row of the source matches the same row of ":memory:".PUBLIC.T
-- ID: 1 NAME: y N: 10

-- # The condition of WHEN MATCHED can use the source and the target. There is no
-- # row of the target for WHEN NOT MATCHED, so a name is a column of the source.
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED AND t.name = 'b' AND s.name = 'B' THEN UPDATE SET n = 1;
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED AND name = 'b' THEN UPDATE SET n = 1;
MERGE INTO t USING s ON t.id = s.id WHEN NOT MATCHED AND name = 'd' THEN INSERT (id) VALUES (id);
MERGE INTO t USING s ON t.id = s.id WHEN NOT MATCHED AND t.n = 1 THEN INSERT (id) VALUES (s.id);
SELECT * FROM t;
-- msg: MERGE 2
-- error 42702: ambiguous column: NAME
-- msg: MERGE 2
-- error 42703: no such column: ":memory:".PUBLIC.T.N
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 1
-- ID: 3 NAME: c N: 30
-- ID: 4 NAME: NULL N: NULL

-- # A condition must be a BOOLEAN, and cannot have an aggregate function or NEXT
-- # VALUE FOR. It can have a subquery, which sees the table before the MERGE.
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED AND s.n THEN UPDATE SET n = 1;
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED AND MAX(s.n) > 1 THEN UPDATE SET n = 1;
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED AND nope THEN UPDATE SET n = 1;
CREATE SEQUENCE seq;
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED AND NEXT VALUE FOR seq = 1 THEN UPDATE SET n = 1;
-- error 42804: data type mismatch in expression: expected BOOLEAN but got INTEGER
-- error 42601: syntax error: an aggregate function cannot be used in WHEN
-- error 42703: no such column: ":memory:".PUBLIC.NOPE
-- msg: CREATE SEQUENCE 1
-- error 42601: syntax error: NEXT VALUE FOR cannot be used in WHEN

/* flags */
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED AND t.n < (SELECT MAX(n) FROM t) THEN UPDATE SET n = (SELECT MAX(x.n) + t.n FROM t AS x)
WHEN NOT MATCHED AND s.id NOT IN (SELECT id + 2 FROM t) THEN INSERT (id) VALUES (s.id);
SELECT * FROM t;
-- #flags F312, F313, F781
-- msg: MERGE 4
-- #flags
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 50
-- ID: 3 NAME: c N: 30

-- # A dynamic parameter in a condition has the type of its comparand, and each
-- # execution uses its value.
/* params '5' */
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED AND s.n = ? THEN UPDATE SET n = 1;
SELECT * FROM t WHERE n = 1;
-- #params MERGE INTO t USING s ON t.id = s.id WHEN MATCHED AND s.n = '5' THEN UPDATE SET n = 1
-- msg: MERGE 2
-- ID: 2 NAME: b N: 1

-- # An INSERT is only for WHEN NOT MATCHED, and an UPDATE for WHEN MATCHED.
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED THEN INSERT (id) VALUES (1);
MERGE INTO t USING s ON t.id = s.id WHEN NOT MATCHED THEN UPDATE SET n = 1;
MERGE INTO t USING s ON t.id = s.id;
-- error 42601: syntax error: unexpected INSERT at line 1, column 55 near "WHEN MATCHED THEN INSERT (", expecting DELETE or UPDATE
-- error 42601: syntax error: unexpected UPDATE at line 1, column 59 near "NOT MATCHED THEN UPDATE SET", expecting INSERT
-- error 42601: syntax error: unexpected end of statement at line 1, column 36 near "= s.id"
