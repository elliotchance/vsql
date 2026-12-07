/* setup */
CREATE TABLE t (id INT PRIMARY KEY, name VARCHAR(10));
INSERT INTO t (id, name) VALUES (1, 'one');
INSERT INTO t (id, name) VALUES (2, 'two');
INSERT INTO t (id, name) VALUES (3, 'three');

SELECT * FROM t WHERE public.t.id = 2;
-- ID: 2 NAME: two

SELECT * FROM t WHERE 3 = id;
-- ID: 3 NAME: three

SELECT * FROM t AS x WHERE x.id = 1;
SELECT name FROM t x WHERE id = 3;
-- ID: 1 NAME: one
-- NAME: three

SELECT * FROM t AS x WHERE x.id = 4;

-- # A renamed primary key column. The key is found by its position, so with
-- # (name, id) the key is NAME and a condition on ID reads the whole table.
SELECT * FROM t AS x (a, b) WHERE a = 2;
-- A: 2 B: two

SELECT * FROM t AS x (name, id) WHERE name = 1;
-- NAME: 1 ID: one

-- # The table name is not known with a correlation name.
SELECT * FROM t AS x WHERE t.id = 1;
-- error 42703: no such column: ":memory:".PUBLIC.T.ID
