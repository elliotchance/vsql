-- # A key column plus or minus an integer constant makes a key range, such as
-- # "5 + b = 1005" (the same as "b = 1000"), see shifted_key_condition. The
-- # column, the constant and the value must be integers. The WHERE clause still
-- # checks each row that the range reads.

/* setup */
CREATE TABLE t (id INT NOT NULL PRIMARY KEY, x INT, d DOUBLE PRECISION);
INSERT INTO t VALUES (1, 10, 1.5), (2, 20, 2.5), (3, 30, 3.5), (4, 40, 4.5), (5, 50, 5.5);
CREATE TABLE u (id INT NOT NULL PRIMARY KEY, b INT);
INSERT INTO u VALUES (1, 15), (2, 25), (3, 35), (4, 99);

-- # The constant can be on either side of the column, and the value on either
-- # side of the comparison.
SELECT id FROM t WHERE id + 1 = 3;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE 1 + id = 3;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE 3 = id + 1;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE id - 1 = 3;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID + 1 = 3 OPTIMIZATIONS: Q201-01 ACTUAL_ROWS: 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by its primary key where 1 + ID = 3 ACTUAL_ROWS: 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID + 1 = 3 ACTUAL_ROWS: 1
-- ID: 4
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID - 1 = 3 ACTUAL_ROWS: 1

-- # "k - column" reverses the comparison: "10 - id < 8" is "id > 2".
SELECT id FROM t WHERE 10 - id = 8;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE 10 - id < 8;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE id + 1 >= 5;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE id - 1 > 0 AND id + 2 <= 5;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by its primary key where 10 - ID = 8 ACTUAL_ROWS: 1
-- ID: 3
-- ID: 4
-- ID: 5
-- STEP: 1 DESCRIPTION: Read T by its primary key where 10 - ID < 8 ACTUAL_ROWS: 3
-- ID: 4
-- ID: 5
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID + 1 >= 5 ACTUAL_ROWS: 2
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID - 1 > 0 AND ID + 2 <= 5 ACTUAL_ROWS: 2

-- # An index.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT id FROM t WHERE 5 + x = 25;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain WHERE step = 1;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_X where 5 + X = 25 OPTIMIZATIONS: Q202-01 ACTUAL_ROWS: 1

-- # A correlated subquery, with an outer reference as the value.
/* extensions V002-01 */
CREATE INDEX t_x ON t (x);
SELECT u.id, (SELECT t.id FROM t WHERE 5 + t.x = u.b) AS tid FROM u;
-- msg: CREATE INDEX 1
-- ID: 1 TID: 1
-- ID: 2 TID: 2
-- ID: 3 TID: 3
-- ID: 4 TID: NULL

-- # A value that isn't an integer, a constant that isn't an integer, two
-- # columns, and other operators don't make a range. The rows are the same.
SELECT id FROM t WHERE id + 1 = 3.0;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE id + 0.5 = 2.5;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE id + x = 22;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE id * 2 = 4;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE id + 1 + 1 = 4;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T ACTUAL_ROWS: 5
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T ACTUAL_ROWS: 5
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T ACTUAL_ROWS: 5
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T ACTUAL_ROWS: 5
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T ACTUAL_ROWS: 5

-- # An index of an approximate column.
/* extensions V002-01 */
CREATE INDEX t_d ON t (d);
SELECT id FROM t WHERE d + 1 = 3.5e0;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE d - 1 = 1;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T ACTUAL_ROWS: 5
-- STEP: 1 DESCRIPTION: Read all of T ACTUAL_ROWS: 5

-- # A value that isn't a number is still an error.
SELECT id FROM t WHERE id + 1 = (1 = 1);
-- error 42883: cannot compare INTEGER and BOOLEAN

-- # NULL is never in a range.
SELECT id FROM t WHERE id + 1 = CAST(NULL AS INT);
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID + 1 = CAST(NULL AS INTEGER) ACTUAL_ROWS: 0

-- # A value that fails ("9223372036854775807 + 1") isn't used for the range.
-- # The WHERE clause still finds the rows.
SELECT id FROM t WHERE id - 1 = 9223372036854775807;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
SELECT id FROM t WHERE id - 1 = CAST(9223372036854775807 AS BIGINT) - 9223372036854775806;
SELECT step, description, actual_rows FROM vsql.last_explain WHERE step = 1;
-- STEP: 1 DESCRIPTION: Read all of T ACTUAL_ROWS: 5
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID - 1 = CAST(9223372036854775807 AS BIGINT) - 9223372036854775806 ACTUAL_ROWS: 1
