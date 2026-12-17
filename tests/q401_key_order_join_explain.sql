-- # Q401-02 through a join: the outer side is read by an index range. This
-- # file ends with _explain.sql, so it runs only in memory (see
-- # docs/testing.rst).
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

/* extensions V002-01 V002-02 V017-01 */
CREATE UNIQUE INDEX t_y ON t (y);
SELECT t.id, u.id FROM t JOIN u ON u.id = t.id WHERE t.y = 'b' ORDER BY t.y;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-02';
SELECT t.id, u.id FROM t JOIN u ON u.id = t.id WHERE t.y = 'b' ORDER BY t.y;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 2 ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_Y where T.Y = 'b' OPTIMIZATIONS: Q202-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where T.Y = 'b' OPTIMIZATIONS: Q303-01
-- STEP: 3 DESCRIPTION: Read U by its primary key where U.ID = T.ID OPTIMIZATIONS: Q201-01
-- STEP: 4 DESCRIPTION: INNER join each row of step 2 to the rows of U found by its primary key where U.ID = T.ID OPTIMIZATIONS: Q302-01, Q401-02
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.Y = 'b' OPTIMIZATIONS: NULL
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 2 ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_Y where T.Y = 'b' OPTIMIZATIONS: Q202-01
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where T.Y = 'b' OPTIMIZATIONS: Q303-01
-- STEP: 3 DESCRIPTION: Read U by its primary key where U.ID = T.ID OPTIMIZATIONS: Q201-01
-- STEP: 4 DESCRIPTION: INNER join each row of step 2 to the rows of U found by its primary key where U.ID = T.ID OPTIMIZATIONS: Q302-01
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where T.Y = 'b' OPTIMIZATIONS: NULL
-- STEP: 6 DESCRIPTION: Sort the rows of step 5 by T.Y ASC OPTIMIZATIONS: NULL
-- STEP: 7 DESCRIPTION: Calculate ID, ID from step 6 OPTIMIZATIONS: NULL
