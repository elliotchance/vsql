-- # The ORDER BY, OFFSET and FETCH FIRST of a query of a view or derived table
-- # are also applied in its query, before it calculates its select list. Then
-- # a subquery in the select list is calculated only for the rows that are
-- # kept. The query keeps the rows that the OFFSET skips, and the OFFSET is
-- # applied to the rows of the view.

/* setup */
CREATE TABLE items (id INTEGER NOT NULL, name VARCHAR(20), PRIMARY KEY (id));
CREATE TABLE notes (item_id INTEGER NOT NULL, body VARCHAR(20));
CREATE VIEW item_view AS SELECT i.id AS item_id, i.name AS item_name, (SELECT COUNT(*) FROM notes n WHERE n.item_id = i.id) AS item_note_count FROM items i;
CREATE VIEW item_join AS SELECT i.id AS item_id, n.body AS body FROM items i JOIN notes n ON n.item_id = i.id;
CREATE VIEW item_upper AS SELECT i.id AS id, UPPER(i.name) AS upper_name FROM items AS i;
CREATE VIEW item_coalesce AS SELECT i.id AS item_id, COALESCE(i.name, '') AS item_name, (SELECT COUNT(*) FROM notes n WHERE n.item_id = i.id) AS item_note_count FROM items i;
CREATE VIEW item_random AS SELECT i.id AS id, RANDOM() AS r FROM items AS i;
CREATE VIEW item_distinct AS SELECT DISTINCT id, name FROM items;
CREATE VIEW item_union AS SELECT id FROM items UNION SELECT item_id FROM notes;

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view ORDER BY item_name FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by ITEM_NAME ASC
-- STEP: 4 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 3
-- STEP: 5 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 4
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as ITEM_VIEW
-- STEP: 7 DESCRIPTION: Sort the rows of step 6 by ITEM_NAME ASC
-- STEP: 8 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 7
-- STEP: 9 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 8

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view ORDER BY item_name = 'a', item_id DESC OFFSET 1 ROWS FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by ITEM_NAME = 'a' ASC, ITEM_ID DESC
-- STEP: 4 DESCRIPTION: Keep OFFSET 1 ROWS FETCH FIRST 2 ROWS ONLY of step 3, and the rows that OFFSET skips
-- STEP: 5 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 4
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as ITEM_VIEW
-- STEP: 7 DESCRIPTION: Sort the rows of step 6 by ITEM_NAME = 'a' ASC, ITEM_ID DESC
-- STEP: 8 DESCRIPTION: Keep OFFSET 1 ROWS FETCH FIRST 2 ROWS ONLY of step 7
-- STEP: 9 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 8

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 5
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view ORDER BY item_name FETCH FIRST 1 ROW WITH TIES;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by ITEM_NAME ASC
-- STEP: 4 DESCRIPTION: Keep FETCH FIRST 1 ROWS WITH TIES of step 3
-- STEP: 5 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 4
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as ITEM_VIEW
-- STEP: 7 DESCRIPTION: Sort the rows of step 6 by ITEM_NAME ASC
-- STEP: 8 DESCRIPTION: Keep FETCH FIRST 1 ROWS WITH TIES of step 7
-- STEP: 9 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 8

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name LIKE 'a%' ORDER BY item_id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.NAME LIKE 'a%'
-- STEP: 4 DESCRIPTION: Sort the rows of step 3 by ITEM_ID ASC
-- STEP: 5 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 4
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5
-- STEP: 7 DESCRIPTION: Use the rows of step 6 as ITEM_VIEW
-- STEP: 8 DESCRIPTION: Keep the rows of step 7 where ITEM_NAME LIKE 'a%'
-- STEP: 9 DESCRIPTION: Sort the rows of step 8 by ITEM_ID ASC
-- STEP: 10 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 9
-- STEP: 11 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 10

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_join ORDER BY body FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Read all of NOTES
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as N
-- STEP: 5 DESCRIPTION: Build a hash table of step 4 by N.ITEM_ID
-- STEP: 6 DESCRIPTION: INNER join step 2 to the hash table of step 5: N.ITEM_ID = I.ID
-- STEP: 7 DESCRIPTION: Sort the rows of step 6 by BODY ASC
-- STEP: 8 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 7
-- STEP: 9 DESCRIPTION: Calculate ITEM_ID, BODY from step 8
-- STEP: 10 DESCRIPTION: Use the rows of step 9 as ITEM_JOIN
-- STEP: 11 DESCRIPTION: Sort the rows of step 10 by BODY ASC
-- STEP: 12 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 11
-- STEP: 13 DESCRIPTION: Calculate ITEM_ID, BODY from step 12

/* extensions V001-01 */
EXPLAIN SELECT * FROM (SELECT id, (SELECT COUNT(*) FROM notes) AS c FROM items) AS d ORDER BY id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID ASC
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate ID, C from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as D
-- STEP: 6 DESCRIPTION: Sort the rows of step 5 by ID ASC
-- STEP: 7 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 6
-- STEP: 8 DESCRIPTION: Calculate ID, C from step 7

-- # A sort key can use a column of the view that is an expression, when the
-- # expression has the same value each time.
/* extensions V001-01 */
EXPLAIN SELECT * FROM item_upper ORDER BY upper_name FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by UPPER_NAME ASC
-- STEP: 4 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 3
-- STEP: 5 DESCRIPTION: Calculate ID, UPPER_NAME from step 4
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as ITEM_UPPER
-- STEP: 7 DESCRIPTION: Sort the rows of step 6 by UPPER_NAME ASC
-- STEP: 8 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 7
-- STEP: 9 DESCRIPTION: Calculate ID, UPPER_NAME from step 8

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_coalesce ORDER BY item_name = '', item_name, item_id FETCH FIRST 2 ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Sort the rows of step 2 by ITEM_NAME = '' ASC, ITEM_NAME ASC, ITEM_ID ASC
-- STEP: 4 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 3
-- STEP: 5 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 4
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as ITEM_COALESCE
-- STEP: 7 DESCRIPTION: Sort the rows of step 6 by ITEM_NAME = '' ASC, ITEM_NAME ASC, ITEM_ID ASC
-- STEP: 8 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 7
-- STEP: 9 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 8

-- # These are not applied in the query of the view.
/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view ORDER BY item_name;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by ITEM_NAME ASC
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view ORDER BY item_name FETCH FIRST 50 PERCENT ROWS ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by ITEM_NAME ASC
-- STEP: 6 DESCRIPTION: Keep FETCH FIRST 50 PERCENT ROWS ONLY of step 5
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT DISTINCT item_name FROM item_view ORDER BY item_name FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Remove the duplicate rows of step 4
-- STEP: 6 DESCRIPTION: Sort the rows of step 5 by ITEM_NAME ASC
-- STEP: 7 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 6
-- STEP: 8 DESCRIPTION: Calculate ITEM_NAME from step 7

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_note_count > 0 ORDER BY item_id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_NOTE_COUNT > 0
-- STEP: 6 DESCRIPTION: Sort the rows of step 5 by ITEM_ID ASC
-- STEP: 7 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 6
-- STEP: 8 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 7

/* extensions V001-01 */
EXPLAIN SELECT item_name, COUNT(*) AS c FROM item_view GROUP BY item_name ORDER BY item_name FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Group the rows of step 4 by ITEM_NAME with a hash table, then sort the groups: ITEM_NAME, COUNT(*)
-- STEP: 6 DESCRIPTION: Sort the rows of step 5 by ITEM_NAME ASC
-- STEP: 7 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 6
-- STEP: 8 DESCRIPTION: Calculate ITEM_NAME, C from step 7

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view ORDER BY item_note_count FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by ITEM_NOTE_COUNT ASC
-- STEP: 6 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 5
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view AS v ORDER BY v.item_id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as V
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by V.ITEM_ID ASC
-- STEP: 6 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 5
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 V202-01 */
EXPLAIN SELECT * FROM item_view ORDER BY RANDOM() FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by RANDOM() ASC
-- STEP: 6 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 5
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 V202-02 V202-03 */
EXPLAIN SELECT * FROM item_view ORDER BY (SELECT MAX(id) FROM items) FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by (SELECT MAX(ID) FROM ITEMS) ASC
-- STEP: 6 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 5
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_random ORDER BY r FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ID, R from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_RANDOM
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by R ASC
-- STEP: 6 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 5
-- STEP: 7 DESCRIPTION: Calculate ID, R from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_distinct ORDER BY id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Remove the duplicate rows of step 1
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_DISTINCT
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by ID ASC
-- STEP: 6 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 5
-- STEP: 7 DESCRIPTION: Calculate ID, NAME from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_union ORDER BY id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Calculate ID from step 1
-- STEP: 3 DESCRIPTION: Read all of NOTES
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID from step 3
-- STEP: 5 DESCRIPTION: UNION DISTINCT of step 2 and step 4
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as ITEM_UNION
-- STEP: 7 DESCRIPTION: Sort the rows of step 6 by ID ASC
-- STEP: 8 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 7
-- STEP: 9 DESCRIPTION: Calculate ID from step 8

/* extensions V001-01 */
EXPLAIN WITH w AS (SELECT id, name FROM items) SELECT * FROM w ORDER BY id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Sort the rows of step 1 by ID ASC
-- STEP: 3 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 2
-- STEP: 4 DESCRIPTION: Calculate ID, NAME from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as W
-- STEP: 6 DESCRIPTION: Sort the rows of step 5 by ID ASC
-- STEP: 7 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 6
-- STEP: 8 DESCRIPTION: Calculate ID, NAME from step 7

-- # A WITH query that is read more than once keeps all of its rows, because
-- # each read has the same result.
/* extensions V001-01 */
EXPLAIN WITH w AS (SELECT id, name FROM items) SELECT * FROM w WHERE id > (SELECT MIN(id) FROM w) ORDER BY id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as W
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where ID > (SELECT MIN(ID) FROM (SELECT ID, NAME FROM ITEMS) AS W)
-- STEP: 5 DESCRIPTION: Sort the rows of step 4 by ID ASC
-- STEP: 6 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 5
-- STEP: 7 DESCRIPTION: Calculate ID, NAME from step 6

/* extensions V001-01 */
EXPLAIN WITH w AS (SELECT id, name FROM items) SELECT id, (SELECT MAX(id) FROM w) AS m FROM w ORDER BY id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as W
-- STEP: 4 DESCRIPTION: Sort the rows of step 3 by ID ASC
-- STEP: 5 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 4
-- STEP: 6 DESCRIPTION: Calculate ID, M from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM (SELECT name, name FROM items) AS d FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 1
-- STEP: 3 DESCRIPTION: Calculate NAME, NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as D
-- STEP: 5 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 4
-- STEP: 6 DESCRIPTION: Calculate NAME, NAME from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM items ORDER BY id FETCH FIRST 1 ROW ONLY;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Keep FETCH FIRST 1 ROWS ONLY of step 1
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2
