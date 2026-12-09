-- # A WHERE on a view or derived table is also applied in its query (see
-- # impl_planner_view_where_key_explain.sql). The rows are the same.

/* setup */
CREATE TABLE items (id INTEGER NOT NULL, name VARCHAR(20), PRIMARY KEY (id));
CREATE TABLE notes (item_id INTEGER NOT NULL, body VARCHAR(20));
INSERT INTO items (id, name) VALUES (1, 'a'), (2, 'b'), (3, NULL), (4, 'a');
INSERT INTO notes (item_id, body) VALUES (1, 'x'), (3, 'y'), (3, 'z');
CREATE VIEW item_view AS SELECT i.id AS item_id, i.name AS item_name, (SELECT COUNT(*) FROM notes n WHERE n.item_id = i.id) AS item_note_count FROM items i;
CREATE VIEW item_star AS SELECT * FROM items;
CREATE VIEW item_view2 AS SELECT item_id, item_name FROM item_view WHERE item_id > 1;
CREATE VIEW item_count AS SELECT COUNT(*) AS c, MIN(id) AS id FROM items;
CREATE VIEW item_checked AS SELECT id, name FROM items WHERE id < 10 WITH CHECK OPTION;

SELECT * FROM item_view WHERE item_id = 3;
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2

SELECT * FROM item_view WHERE item_id = 5;

SELECT * FROM item_view WHERE item_id BETWEEN 2 AND 3 AND item_note_count = 0;
-- ITEM_ID: 2 ITEM_NAME: b ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_name = 'a';
-- ITEM_ID: 1 ITEM_NAME: a ITEM_NOTE_COUNT: 1
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_name <> 'a';
-- ITEM_ID: 2 ITEM_NAME: b ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_id >= 2 AND item_id < 4;
-- ITEM_ID: 2 ITEM_NAME: b ITEM_NOTE_COUNT: 0
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2

/* params 4 */
SELECT * FROM item_view WHERE item_id = ?;
-- #params SELECT * FROM item_view WHERE item_id = 4.0e0
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_name LIKE 'a%';
-- ITEM_ID: 1 ITEM_NAME: a ITEM_NOTE_COUNT: 1
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_name NOT LIKE 'a%' AND item_note_count = 0;
-- ITEM_ID: 2 ITEM_NAME: b ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_name SIMILAR TO 'b';
-- ITEM_ID: 2 ITEM_NAME: b ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_id IN (3, 4, 5);
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_id NOT IN (1, 2);
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_name IS NULL;
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2

SELECT * FROM item_view WHERE item_name IS NOT NULL AND item_note_count = 1;
-- ITEM_ID: 1 ITEM_NAME: a ITEM_NOTE_COUNT: 1

/* params 'b%' */
SELECT * FROM item_view WHERE item_name LIKE ?;
-- #params SELECT * FROM item_view WHERE item_name LIKE 'b%'
-- ITEM_ID: 2 ITEM_NAME: b ITEM_NOTE_COUNT: 0

SELECT * FROM item_star WHERE id = 2;
-- ID: 2 NAME: b

SELECT * FROM item_view2 WHERE item_id = 1;

SELECT * FROM item_view2 WHERE item_id = 2;
-- ITEM_ID: 2 ITEM_NAME: b

SELECT * FROM item_count WHERE id = 1;
-- C: 4 ID: 1

SELECT * FROM item_count WHERE id = 2;

SELECT * FROM (SELECT id, name FROM items) AS d WHERE id = 4;
-- ID: 4 NAME: a

SELECT * FROM (SELECT DISTINCT name FROM items) AS d WHERE name = 'a';
-- NAME: a

SELECT name, (SELECT COUNT(*) FROM (SELECT items.name AS n, body FROM notes) AS d WHERE n = 'a') AS c FROM items;
-- NAME: a C: 3
-- NAME: b C: 0
-- NAME: NULL C: 0
-- NAME: a C: 3

INSERT INTO item_checked (id, name) VALUES (5, 'c');
SELECT * FROM item_checked WHERE id = 5;
-- msg: INSERT 1
-- ID: 5 NAME: c

INSERT INTO item_checked (id, name) VALUES (11, 'c');
-- error 44000: with check option violation: ":memory:".PUBLIC.ITEM_CHECKED

-- # Two columns of a derived table with the same name can't be used.
SELECT * FROM (SELECT name, name FROM items) AS d WHERE name = 'a';
-- error 42702: ambiguous column: NAME

-- # An IN subquery is also applied in the query of the view. Its names are the
-- # same tables in the view, unless the view is in a different schema, or has
-- # a WITH clause.
CREATE SCHEMA other;
CREATE TABLE other.notes (item_id INTEGER NOT NULL);
INSERT INTO other.notes (item_id) VALUES (2);
CREATE VIEW other.item_view AS SELECT id AS item_id, name AS item_name FROM public.items;
CREATE VIEW item_with AS WITH notes AS (SELECT 4 AS item_id FROM items) SELECT id AS item_id, name AS item_name FROM items;
SELECT * FROM item_view WHERE item_id IN (SELECT item_id FROM notes);
SELECT * FROM item_view WHERE item_id NOT IN (SELECT item_id FROM notes WHERE item_id > 1);
SELECT * FROM item_view WHERE item_id IN (SELECT n.item_id FROM notes AS n WHERE n.body = 'y' OR item_name = 'a');
SELECT * FROM other.item_view WHERE item_id IN (SELECT item_id FROM notes);
SELECT * FROM item_with WHERE item_id IN (SELECT item_id FROM notes);
SELECT * FROM (SELECT id, name FROM items) AS d WHERE id IN (SELECT item_id FROM notes);
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: CREATE VIEW 1
-- msg: CREATE VIEW 1
-- ITEM_ID: 1 ITEM_NAME: a ITEM_NOTE_COUNT: 1
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2
-- ITEM_ID: 1 ITEM_NAME: a ITEM_NOTE_COUNT: 1
-- ITEM_ID: 2 ITEM_NAME: b ITEM_NOTE_COUNT: 0
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0
-- ITEM_ID: 1 ITEM_NAME: a ITEM_NOTE_COUNT: 1
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2
-- ITEM_ID: 1 ITEM_NAME: a
-- ITEM_ID: 3 ITEM_NAME: NULL
-- ITEM_ID: 1 ITEM_NAME: a
-- ITEM_ID: 3 ITEM_NAME: NULL
-- ID: 1 NAME: a
-- ID: 3 NAME: NULL
