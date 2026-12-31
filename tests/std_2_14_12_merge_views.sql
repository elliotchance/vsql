/* setup */
CREATE TABLE t (id INT PRIMARY KEY, name VARCHAR(10) DEFAULT 'none', n INT);
CREATE TABLE s (id INT, n INT);
INSERT INTO t VALUES (1, 'a', 10), (2, 'b', 20), (3, 'c', 30), (4, 'd', 400);
INSERT INTO s VALUES (2, 5), (3, 6), (4, 7), (5, 8);
CREATE VIEW v AS SELECT id AS k, n AS m FROM t WHERE n < 100;

-- # The target can be an updatable view. The MERGE sees only the rows of the
-- # view, but changes its base table (General Rules, 6.a.i.5.C.II and
-- # 6.a.ii.8.B). The other columns get their default.
MERGE INTO v USING (VALUES (2, 5), (3, 6), (5, 8)) AS s (id, n) ON v.k = s.id
WHEN MATCHED AND s.id = 3 THEN DELETE
WHEN MATCHED THEN UPDATE SET m = v.m + s.n
WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.n);
SELECT * FROM t;
-- msg: MERGE 3
-- ID: 1 NAME: a N: 10
-- ID: 2 NAME: b N: 25
-- ID: 4 NAME: d N: 400
-- ID: 5 NAME: none N: 8

-- # A row that the view hides does not match, but its key still exists.
MERGE INTO v AS x USING s ON x.k = s.id
WHEN NOT MATCHED THEN INSERT (k, m) VALUES (s.id, s.n);
MERGE INTO v AS x USING s ON x.k = s.id
WHEN MATCHED THEN UPDATE SET k = x.k * 10, m = DEFAULT;
SELECT * FROM t;
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- msg: MERGE 2
-- ID: 1 NAME: a N: 10
-- ID: 4 NAME: d N: 400
-- ID: 20 NAME: b N: NULL
-- ID: 30 NAME: c N: NULL

-- # The names are the columns of the view, not of the table.
MERGE INTO v USING s ON v.k = s.id WHEN MATCHED THEN UPDATE SET n = 1;
MERGE INTO v USING s ON v.k = s.id WHEN NOT MATCHED THEN INSERT (id) VALUES (1);
MERGE INTO v USING s ON t.id = s.id WHEN MATCHED THEN DELETE;
-- error 42703: no such column: N
-- error 42703: no such column: ID
-- error 42703: no such column: ":memory:".PUBLIC.T.ID

-- # A CHECK OPTION is for the inserted and the updated rows (General Rules, 7).
CREATE VIEW w AS SELECT id, n FROM t WHERE n < 100 WITH CHECK OPTION;
MERGE INTO w USING s ON w.id = s.id WHEN MATCHED THEN UPDATE SET n = 100;
MERGE INTO w USING s ON w.id = s.id + 90 WHEN NOT MATCHED THEN INSERT VALUES (s.id + 90, 100);
MERGE INTO w USING s ON w.id = s.id
WHEN MATCHED AND s.id = 2 THEN DELETE
WHEN MATCHED THEN UPDATE SET n = 99
WHEN NOT MATCHED AND s.id = 5 THEN INSERT VALUES (s.id, 99);
SELECT * FROM t;
-- msg: CREATE VIEW 1
-- error 44000: with check option violation: ":memory:".PUBLIC.W
-- error 44000: with check option violation: ":memory:".PUBLIC.W
-- msg: MERGE 4
-- ID: 1 NAME: a N: 10
-- ID: 3 NAME: c N: 99
-- ID: 4 NAME: d N: 400
-- ID: 5 NAME: none N: 99

-- # A view that is not updatable is an error (Syntax Rules, 2 to 4). The source
-- # can be any view.
CREATE VIEW total AS SELECT COUNT(*) AS c FROM t;
MERGE INTO total USING s ON total.c = s.id WHEN MATCHED THEN DELETE;
MERGE INTO t USING total ON t.id = total.c WHEN MATCHED THEN DELETE;
MERGE INTO t USING v ON t.id = v.k WHEN MATCHED THEN UPDATE SET n = v.m + t.n;
SELECT * FROM t;
-- msg: CREATE VIEW 1
-- error 42601: syntax error: view ":memory:".PUBLIC.TOTAL is not updatable
-- msg: MERGE 1
-- msg: MERGE 3
-- ID: 1 NAME: a N: 20
-- ID: 2 NAME: b N: 40
-- ID: 3 NAME: c N: 60
