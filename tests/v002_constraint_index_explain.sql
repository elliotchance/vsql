-- # A UNIQUE constraint has its own UNIQUE index, with the same name as the
-- # constraint. It can be used to find rows, like any other index.
/* extensions V001-01 */
CREATE TABLE t (id INT PRIMARY KEY, u INT UNIQUE);
INSERT INTO t (id, u) VALUES (1, 10), (2, 20);
EXPLAIN SELECT * FROM t WHERE u = 20;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- STEP: 1 DESCRIPTION: Read T by index T_UNIQUE_1 where U = 20
-- STEP: 2 DESCRIPTION: Calculate ID, U from step 1
