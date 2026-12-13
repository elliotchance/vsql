-- # Q401: Key order (see docs/query-optimizations.rst). Each test runs a query
-- # with the optimization, and again after SET OPTIMIZATIONS DISABLE, to show
-- # what it changes in the plan that runs. The results are the same, unless the
-- # rules of the code say otherwise.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10));
CREATE TABLE u (id INT PRIMARY KEY, t_id INT);
INSERT INTO t (id, x, y) VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
INSERT INTO u (id, t_id) VALUES (1, 1), (2, 1), (3, 3);

-- # Q401-01 reads the rows in the order of the PRIMARY KEY, without a sort.
-- # Without it, the rows are sorted.
/* extensions V017-01 */
SELECT id FROM t ORDER BY id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-01';
SELECT id FROM t ORDER BY id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q401-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # Q401-02 reads the rows in the order of an index, without a sort.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x);
SELECT x FROM t ORDER BY x;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-02';
SELECT x FROM t ORDER BY x;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- X: 10
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read T by index T_X OPTIMIZATIONS: Q401-02 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 6
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 10
-- X: 20
-- X: 30
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A range of the PRIMARY KEY is also in its order.
/* extensions V017-01 */
SELECT id FROM t WHERE id >= 2 ORDER BY id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-01';
SELECT id FROM t WHERE id >= 2 ORDER BY id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 OPTIMIZATIONS: Q201-01, Q203-01, Q401-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read T by its primary key where ID >= 2 OPTIMIZATIONS: Q201-01, Q203-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 0

-- # A DISTINCT can be between the read and the ORDER BY.
/* extensions V017-01 */
SELECT DISTINCT id FROM t ORDER BY id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-01';
SELECT DISTINCT id FROM t ORDER BY id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q401-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Remove the duplicate rows of step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Remove the duplicate rows of step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by ID ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # An index of two columns has the order of both.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x_y ON t (x, y);
SELECT x, y FROM t ORDER BY x, y;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-02';
SELECT x, y FROM t ORDER BY x, y;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- X: 10 Y: a
-- X: 20 Y: b
-- X: 30 Y: c
-- STEP: 1 DESCRIPTION: Read T by index T_X_Y OPTIMIZATIONS: Q401-02 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 6
-- STEP: 2 DESCRIPTION: Calculate X, Y from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 10 Y: a
-- X: 20 Y: b
-- X: 30 Y: c
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X ASC, Y ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X, Y from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A column of the key compared with = can be left out of the sort keys.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x_y ON t (x, y);
SELECT y FROM t WHERE x = 20 ORDER BY y;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-02';
SELECT y FROM t WHERE x = 20 ORDER BY y;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- Y: b
-- STEP: 1 DESCRIPTION: Read T by index T_X_Y where X = 20 OPTIMIZATIONS: Q202-01, Q203-01, Q401-02 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Calculate Y from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- Y: b
-- STEP: 1 DESCRIPTION: Read T by index T_X_Y where X = 20 OPTIMIZATIONS: Q202-01, Q203-01 ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 2
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by Y ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate Y from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 1 ACTUAL_ROWS_READ: 0

-- # A DESC index has the order of a DESC sort key.
/* extensions V002-01 V017-01 */
CREATE INDEX t_x ON t (x DESC);
SELECT x FROM t ORDER BY x DESC;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-02';
SELECT x FROM t ORDER BY x DESC;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- X: 30
-- X: 20
-- X: 10
-- STEP: 1 DESCRIPTION: Read T by index T_X OPTIMIZATIONS: Q401-02 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 6
-- STEP: 2 DESCRIPTION: Calculate X from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- X: 30
-- X: 20
-- X: 10
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by X DESC OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate X from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A PRIMARY KEY is always ASC, so a DESC sort key reads it in reverse order.
SELECT id FROM t ORDER BY id DESC;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 3
-- ID: 2
-- ID: 1
-- STEP: 1 DESCRIPTION: Read all of T in reverse order OPTIMIZATIONS: Q401-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # DESC NULLS FIRST is not the reverse order of an ASC key, so it needs a
-- # sort.
SELECT id FROM t ORDER BY id DESC NULLS FIRST;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 3
-- ID: 2
-- ID: 1
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID DESC NULLS FIRST OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A sort key that isn't first in the key needs a sort.
/* extensions V002-01 */
CREATE INDEX t_x_y ON t (x, y);
SELECT y FROM t ORDER BY y;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- Y: a
-- Y: b
-- Y: c
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by Y ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate Y from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # NULLS LAST on an ASC key needs a sort.
SELECT id FROM t ORDER BY id NULLS LAST;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID ASC NULLS LAST OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A correlation name needs a sort.
SELECT a.id FROM t AS a ORDER BY a.id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as A OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by A.ID ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A GROUP BY needs a sort.
SELECT id FROM t GROUP BY id ORDER BY id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by ID with a hash table, then sort the groups: ID OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by ID ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 4 DESCRIPTION: Calculate ID from step 3 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A sort key that is an expression needs a sort.
SELECT id FROM t ORDER BY id + 0;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID + 0 ASC OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- STEP: 3 DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # Each kind of key has its own code. Without Q401-01, the PRIMARY KEY order
-- # isn't used, but an index that has the same order is (Q401-02).
/* extensions V002-01 V017-01 */
CREATE INDEX t_id ON t (id);
SELECT id FROM t ORDER BY id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-01';
SELECT id FROM t ORDER BY id;
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q401-01 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- STEP: 1 DESCRIPTION: Read T by index T_ID OPTIMIZATIONS: Q401-02 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 6
-- STEP: 2 DESCRIPTION: Calculate ID from step 1 OPTIMIZATIONS: NULL ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0

-- # A join keeps the order of its outer side, so Q401-01 is on the join step.
-- # Without it, the joined rows are sorted.
/* extensions V002-01 V017-01 */
CREATE INDEX u_t_id ON u (t_id);
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id ORDER BY t.id;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-01';
SELECT t.id, u.id FROM t JOIN u ON u.t_id = t.id ORDER BY t.id;
SELECT step, description, optimizations FROM vsql.last_explain;
-- msg: CREATE INDEX 1
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read U by index U_T_ID where U.T_ID = T.ID OPTIMIZATIONS: Q202-01
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of U found by index U_T_ID where U.T_ID = T.ID OPTIMIZATIONS: Q302-02, Q401-01
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read U by index U_T_ID where U.T_ID = T.ID OPTIMIZATIONS: Q202-01
-- STEP: 3 DESCRIPTION: INNER join each row of step 1 to the rows of U found by index U_T_ID where U.T_ID = T.ID OPTIMIZATIONS: Q302-02
-- STEP: 4 DESCRIPTION: Sort the rows of step 3 by T.ID ASC OPTIMIZATIONS: NULL
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL

-- # A LEFT join keeps the order of its left side, including the rows that have
-- # no match.
/* extensions V017-01 */
SELECT t.id, u.id FROM t LEFT JOIN u ON u.t_id = t.id ORDER BY t.id;
SELECT step, description, optimizations FROM vsql.last_explain;
SET OPTIMIZATIONS DISABLE 'Q401-01';
SELECT t.id, u.id FROM t LEFT JOIN u ON u.t_id = t.id ORDER BY t.id;
SELECT step, description, optimizations FROM vsql.last_explain;
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 2 ID: NULL
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01, Q401-01
-- STEP: 5 DESCRIPTION: Calculate ID, ID from step 4 OPTIMIZATIONS: NULL
-- msg: SET OPTIMIZATIONS 1
-- ID: 1 ID: 1
-- ID: 1 ID: 2
-- ID: 2 ID: NULL
-- ID: 3 ID: 3
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL
-- STEP: 2 DESCRIPTION: Read all of U OPTIMIZATIONS: NULL
-- STEP: 3 DESCRIPTION: Build a hash table of step 2 by U.T_ID OPTIMIZATIONS: Q301-01
-- STEP: 4 DESCRIPTION: LEFT join step 1 to the hash table of step 3: U.T_ID = T.ID OPTIMIZATIONS: Q301-01
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by T.ID ASC OPTIMIZATIONS: NULL
-- STEP: 6 DESCRIPTION: Calculate ID, ID from step 5 OPTIMIZATIONS: NULL
