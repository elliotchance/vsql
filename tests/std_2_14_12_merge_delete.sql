/* setup */
CREATE TABLE t (id INT PRIMARY KEY, n INT);
CREATE TABLE s (id INT, n INT);
INSERT INTO t VALUES (1, 10), (2, 20), (3, 30);
INSERT INTO s VALUES (2, 0), (3, 1), (4, 0), (5, 1);

-- # WHEN MATCHED can delete the row of the target (F314).
/* flags */
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED THEN DELETE;
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED THEN DELETE
WHEN NOT MATCHED AND n = 1 THEN INSERT VALUES (s.id, s.n);
SELECT * FROM t;
-- #flags F312, F314
-- msg: MERGE 2
-- #flags F312, F313, F314
-- msg: MERGE 4
-- #flags
-- ID: 1 N: 10
-- ID: 3 N: 1
-- ID: 5 N: 1

-- # One statement can delete, update and insert. An inserted or updated row can
-- # have the key of a deleted row.
MERGE INTO t USING s ON t.id = s.id
WHEN MATCHED AND s.n = 0 THEN DELETE
WHEN MATCHED THEN UPDATE SET id = 2, n = t.n + s.n
WHEN NOT MATCHED AND s.n = 0 THEN INSERT VALUES (3, 0);
SELECT * FROM t;
-- msg: MERGE 4
-- ID: 1 N: 10
-- ID: 2 N: 31
-- ID: 3 N: 0

-- # Only one row of the source can match a deleted row, as for an update.
MERGE INTO t USING (VALUES 1, 1) AS v (id) ON t.id = v.id WHEN MATCHED THEN DELETE;
SELECT * FROM t;
MERGE INTO t USING s ON t.id = s.id WHEN NOT MATCHED THEN DELETE;
-- error 21000: cardinality violation: more than one row of the source matches the same row of ":memory:".PUBLIC.T
-- ID: 1 N: 10
-- ID: 2 N: 20
-- ID: 3 N: 30
-- error 42601: syntax error: unexpected DELETE at line 1, column 59 near "NOT MATCHED THEN DELETE", expecting INSERT

-- # A delete has the same referential actions as a DELETE.
CREATE TABLE c (id INT, t INT REFERENCES t (id) ON DELETE CASCADE);
CREATE TABLE d (id INT, t INT REFERENCES t (id));
INSERT INTO c VALUES (1, 1), (2, 2), (3, 3);
INSERT INTO d VALUES (1, 1);
MERGE INTO t USING s ON t.id = s.id WHEN MATCHED THEN DELETE;
SELECT * FROM c;
MERGE INTO t USING (VALUES 1) AS v (id) ON t.id = v.id WHEN MATCHED THEN DELETE;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: INSERT 1
-- msg: MERGE 2
-- ID: 1 T: 1
-- error 23503: violates foreign key constraint: FOREIGN KEY (T) REFERENCES ":memory:".PUBLIC.T (ID) on ":memory:".PUBLIC.D
-- ID: 1 N: 10

-- # A referential action does not delete a row that the MERGE inserts, so an
-- # inserted row cannot reference a deleted row.
CREATE TABLE p (id INT PRIMARY KEY, up INT REFERENCES p (id) ON DELETE CASCADE);
INSERT INTO p VALUES (1, NULL), (2, 1);
MERGE INTO p USING (VALUES 1, 9) AS v (id) ON p.id = v.id
WHEN MATCHED THEN DELETE
WHEN NOT MATCHED THEN INSERT VALUES (9, 1);
SELECT * FROM p;
MERGE INTO p USING (VALUES 1, 9) AS v (id) ON p.id = v.id
WHEN MATCHED THEN DELETE
WHEN NOT MATCHED THEN INSERT VALUES (1, 1);
SELECT * FROM p;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- error 23503: violates foreign key constraint: FOREIGN KEY (UP) REFERENCES ":memory:".PUBLIC.P (ID) on ":memory:".PUBLIC.P
-- ID: 1 UP: NULL
-- ID: 2 UP: 1
-- msg: MERGE 2
-- ID: 1 UP: 1
