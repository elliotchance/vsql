-- # The ORDER BY, OFFSET and FETCH FIRST of a query of a view or derived table
-- # are also applied in its query (see impl_planner_view_order_explain.sql).
-- # The rows are the same.

/* setup */
CREATE TABLE items (id INTEGER NOT NULL, name VARCHAR(20), PRIMARY KEY (id));
CREATE TABLE notes (item_id INTEGER NOT NULL, body VARCHAR(20));
INSERT INTO items (id, name) VALUES (1, 'b'), (2, 'a'), (3, NULL), (4, 'a'), (5, 'c');
INSERT INTO notes (item_id, body) VALUES (1, 'x'), (3, 'y'), (3, 'z');
CREATE VIEW item_view AS SELECT i.id AS item_id, i.name AS item_name, (SELECT COUNT(*) FROM notes n WHERE n.item_id = i.id) AS item_note_count FROM items i;
CREATE VIEW item_coalesce AS SELECT i.id AS item_id, COALESCE(i.name, '') AS item_name, (SELECT COUNT(*) FROM notes n WHERE n.item_id = i.id) AS item_note_count FROM items i;

SELECT * FROM item_view ORDER BY item_name, item_id FETCH FIRST 3 ROWS ONLY;
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2
-- ITEM_ID: 2 ITEM_NAME: a ITEM_NOTE_COUNT: 0
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0

SELECT * FROM item_view ORDER BY item_name DESC NULLS FIRST, item_id OFFSET 1 ROWS FETCH FIRST 2 ROWS ONLY;
-- ITEM_ID: 5 ITEM_NAME: c ITEM_NOTE_COUNT: 0
-- ITEM_ID: 1 ITEM_NAME: b ITEM_NOTE_COUNT: 1

SELECT * FROM item_view ORDER BY item_id OFFSET 10 ROWS FETCH FIRST 2 ROWS ONLY;

SELECT * FROM item_view ORDER BY item_name = 'a', item_id DESC FETCH FIRST 2 ROWS ONLY;
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2
-- ITEM_ID: 5 ITEM_NAME: c ITEM_NOTE_COUNT: 0

SELECT * FROM item_view ORDER BY item_name NULLS LAST FETCH FIRST 1 ROW WITH TIES;
-- ITEM_ID: 2 ITEM_NAME: a ITEM_NOTE_COUNT: 0
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_name IS NOT NULL ORDER BY item_id DESC FETCH FIRST 2 ROWS ONLY;
-- ITEM_ID: 5 ITEM_NAME: c ITEM_NOTE_COUNT: 0
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0

SELECT * FROM item_view WHERE item_note_count > 0 ORDER BY item_id FETCH FIRST 1 ROW ONLY;
-- ITEM_ID: 1 ITEM_NAME: b ITEM_NOTE_COUNT: 1

SELECT * FROM item_view ORDER BY item_note_count DESC, item_id FETCH FIRST 2 ROWS ONLY;
-- ITEM_ID: 3 ITEM_NAME: NULL ITEM_NOTE_COUNT: 2
-- ITEM_ID: 1 ITEM_NAME: b ITEM_NOTE_COUNT: 1

SELECT item_note_count FROM (SELECT id, name, (SELECT COUNT(*) FROM notes n WHERE n.item_id = items.id) AS item_note_count FROM items) AS d ORDER BY id DESC OFFSET 2 ROWS FETCH FIRST 1 ROW ONLY;
-- ITEM_NOTE_COUNT: 2

SELECT * FROM item_coalesce ORDER BY item_name = '', item_name DESC, item_id FETCH FIRST 3 ROWS ONLY;
-- ITEM_ID: 5 ITEM_NAME: c ITEM_NOTE_COUNT: 0
-- ITEM_ID: 1 ITEM_NAME: b ITEM_NOTE_COUNT: 1
-- ITEM_ID: 2 ITEM_NAME: a ITEM_NOTE_COUNT: 0

SELECT * FROM item_coalesce ORDER BY item_name, item_id DESC OFFSET 1 ROWS FETCH FIRST 2 ROWS ONLY;
-- ITEM_ID: 4 ITEM_NAME: a ITEM_NOTE_COUNT: 0
-- ITEM_ID: 2 ITEM_NAME: a ITEM_NOTE_COUNT: 0
