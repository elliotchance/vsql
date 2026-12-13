-- # A WHERE on a view or derived table that compares a column of it with a
-- # value is also applied in its query, when that column is a column of its
-- # table. Then the query can use a key, and it calculates only the rows that
-- # are kept.

/* setup */
CREATE TABLE items (id INTEGER NOT NULL, name VARCHAR(20), PRIMARY KEY (id));
CREATE TABLE notes (item_id INTEGER NOT NULL, body VARCHAR(20));
CREATE VIEW item_view AS SELECT i.id AS item_id, i.name AS item_name, (SELECT COUNT(*) FROM notes n WHERE n.item_id = i.id) AS item_note_count FROM items i;
CREATE VIEW item_star AS SELECT * FROM items;
CREATE VIEW item_upper AS SELECT i.id AS id, UPPER(i.name) AS upper_name FROM items AS i;
CREATE VIEW item_renamed (a, b) AS SELECT id, name FROM items;
CREATE VIEW item_view2 AS SELECT item_id, item_name FROM item_view;
CREATE VIEW item_where AS SELECT id, name FROM items WHERE name <> 'x';
CREATE VIEW item_or AS SELECT id, name FROM items WHERE name = 'x' OR name = 'y';
CREATE VIEW item_distinct AS SELECT DISTINCT id, name FROM items;
CREATE VIEW item_count AS SELECT COUNT(*) AS c, MIN(id) AS id FROM items;
CREATE VIEW item_grouped AS SELECT id, COUNT(*) AS c FROM items GROUP BY id;
CREATE VIEW item_fetch AS SELECT id FROM items FETCH FIRST 2 ROWS ONLY;
CREATE VIEW item_union AS SELECT id FROM items UNION SELECT item_id FROM notes;

/* extensions V001-01 */
EXPLAIN SELECT * FROM items WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where ID = 3
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where I.ID = 3
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID = 3
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE 3 = item_id AND item_note_count > 0;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where I.ID = 3
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where 3 = ITEM_ID AND ITEM_NOTE_COUNT > 0
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id BETWEEN 2 AND 4;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where I.ID >= 2 AND I.ID <= 4
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID BETWEEN 2 AND 4
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view v WHERE v.item_id = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where I.ID = 3
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as V
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where V.ITEM_ID = 3
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

-- # A column that isn't in a key still reads fewer rows before the select list
-- # is calculated.
/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name = 'a';
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.NAME = 'a'
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where ITEM_NAME = 'a'
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* params 3 */
/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id = ?;
-- #params EXPLAIN SELECT * FROM item_view WHERE item_id = 3.0e0
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where I.ID = 3
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID = 3
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_star WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where ID = 3
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as ITEM_STAR
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where ID = 3
-- STEP: 5 DESCRIPTION: Calculate ID, NAME from step 4

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_renamed WHERE a = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where ID = 3
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as ITEM_RENAMED
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where A = 3
-- STEP: 5 DESCRIPTION: Calculate A, B from step 4

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_renamed AS r (c, d) WHERE c = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where ID = 3
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as R
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where C = 3
-- STEP: 5 DESCRIPTION: Calculate C, D from step 4

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view2 WHERE item_id = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where I.ID = 3
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID = 3
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME from step 5
-- STEP: 7 DESCRIPTION: Use the rows of step 6 as ITEM_VIEW2
-- STEP: 8 DESCRIPTION: Keep the rows of step 7 where ITEM_ID = 3
-- STEP: 9 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME from step 8

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_where WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where ID = 3
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NAME <> 'x'
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_WHERE
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID = 3
-- STEP: 6 DESCRIPTION: Calculate ID, NAME from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM (SELECT id, name FROM items) AS d WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where ID = 3
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as D
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where ID = 3
-- STEP: 5 DESCRIPTION: Calculate ID, NAME from step 4

/* extensions V001-01 */
EXPLAIN SELECT * FROM (SELECT * FROM (SELECT id, id FROM items) AS d2) AS d1 (a, b) WHERE a = 3;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Calculate ID, ID from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as D2
-- STEP: 4 DESCRIPTION: Calculate ID, ID from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as D1
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where A = 3
-- STEP: 7 DESCRIPTION: Calculate A, B from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_upper WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where I.ID = 3
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ID, UPPER_NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_UPPER
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID = 3
-- STEP: 6 DESCRIPTION: Calculate ID, UPPER_NAME from step 5

-- # LIKE, SIMILAR TO, IN and IS NULL of a column with a value are also applied
-- # in the query of the view, so the select list is calculated only for the
-- # rows that are kept.
/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name LIKE '%a%';
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.NAME LIKE '%a%'
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where ITEM_NAME LIKE '%a%'
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 V302-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name NOT ILIKE 'a!%' ESCAPE '!';
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.NAME NOT ILIKE 'a!%' ESCAPE '!'
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where ITEM_NAME NOT ILIKE 'a!%' ESCAPE '!'
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name SIMILAR TO '(a|b)';
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.NAME SIMILAR TO '(a|b)'
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where ITEM_NAME SIMILAR TO '(a|b)'
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id IN (2, 3);
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where I.ID IN (2, 3)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.ID IN (2, 3)
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where ITEM_ID IN (2, 3)
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name IS NULL;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.NAME IS NULL
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where ITEM_NAME IS NULL
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name IS NOT NULL AND item_name NOT LIKE 'b%';
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.NAME IS NOT NULL AND I.NAME NOT LIKE 'b%'
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where ITEM_NAME IS NOT NULL AND ITEM_NAME NOT LIKE 'b%'
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

-- # These parts of a WHERE are not applied in the query of the view.
/* extensions V001-01 */
EXPLAIN SELECT * FROM item_upper WHERE upper_name = 'A';
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ID, UPPER_NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_UPPER
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where UPPER_NAME = 'A'
-- STEP: 6 DESCRIPTION: Calculate ID, UPPER_NAME from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id = 3 OR item_id = 4;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID = 3 OR ITEM_ID = 4
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_note_count = 3;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_NOTE_COUNT = 3
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE NOT item_id = 3;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where NOT ITEM_ID = 3
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE (item_id = 3) IS TRUE;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where (ITEM_ID = 3) IS TRUE
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id = item_note_count;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID = ITEM_NOTE_COUNT
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id BETWEEN 1 AND item_note_count;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID BETWEEN 1 AND ITEM_NOTE_COUNT
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name LIKE 'a%' AND TRUE;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.NAME LIKE 'a%'
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where ITEM_NAME LIKE 'a%' AND TRUE
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id = ABS(item_id);
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID = ABS(ITEM_ID)
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_upper WHERE upper_name LIKE 'A%';
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ID, UPPER_NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_UPPER
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where UPPER_NAME LIKE 'A%'
-- STEP: 6 DESCRIPTION: Calculate ID, UPPER_NAME from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name LIKE CAST(item_note_count AS VARCHAR(10));
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_NAME LIKE CAST(ITEM_NOTE_COUNT AS CHARACTER VARYING(10))
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name LIKE 'a%' ESCAPE SUBSTRING(item_name FROM 1 FOR 1);
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_NAME LIKE 'a%' ESCAPE SUBSTRING(ITEM_NAME FROM 1 FOR 1)
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_upper WHERE upper_name SIMILAR TO 'A';
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ID, UPPER_NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_UPPER
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where UPPER_NAME SIMILAR TO 'A'
-- STEP: 6 DESCRIPTION: Calculate ID, UPPER_NAME from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_name SIMILAR TO item_name;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_NAME SIMILAR TO ITEM_NAME
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id IN (SELECT item_id FROM notes);
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where I.ID IN (SELECT ITEM_ID FROM NOTES)
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where I.ID IN (SELECT ITEM_ID FROM NOTES)
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 3
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as ITEM_VIEW
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where ITEM_ID IN (SELECT ITEM_ID FROM NOTES)
-- STEP: 7 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 6

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_upper WHERE upper_name IN ('A', 'B');
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ID, UPPER_NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_UPPER
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where UPPER_NAME IN ('A', 'B')
-- STEP: 6 DESCRIPTION: Calculate ID, UPPER_NAME from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id IN (1, item_note_count);
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID IN (1, ITEM_NOTE_COUNT)
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_upper WHERE upper_name IS NULL;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ID, UPPER_NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_UPPER
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where UPPER_NAME IS NULL
-- STEP: 6 DESCRIPTION: Calculate ID, UPPER_NAME from step 5

-- # These views do not have the same rows.
/* extensions V001-01 */
EXPLAIN SELECT * FROM item_or WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where NAME = 'x' OR NAME = 'y'
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_OR
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID = 3
-- STEP: 6 DESCRIPTION: Calculate ID, NAME from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_distinct WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Remove the duplicate rows of step 1
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_DISTINCT
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID = 3
-- STEP: 6 DESCRIPTION: Calculate ID, NAME from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_count WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Calculate COUNT(*), MIN(ID) for all of the rows of step 1
-- STEP: 3 DESCRIPTION: Calculate C, ID from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_COUNT
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID = 3
-- STEP: 6 DESCRIPTION: Calculate C, ID from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_grouped WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Group the rows of step 1 by ID with a hash table, then sort the groups: ID, COUNT(*)
-- STEP: 3 DESCRIPTION: Calculate ID, C from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_GROUPED
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID = 3
-- STEP: 6 DESCRIPTION: Calculate ID, C from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_fetch WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Keep FETCH FIRST 2 ROWS ONLY of step 1
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_FETCH
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID = 3
-- STEP: 6 DESCRIPTION: Calculate ID from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM item_union WHERE id = 3;
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Calculate ID from step 1
-- STEP: 3 DESCRIPTION: Read all of NOTES
-- STEP: 4 DESCRIPTION: Calculate ITEM_ID from step 3
-- STEP: 5 DESCRIPTION: UNION DISTINCT of step 2 and step 4
-- STEP: 6 DESCRIPTION: Use the rows of step 5 as ITEM_UNION
-- STEP: 7 DESCRIPTION: Keep the rows of step 6 where ID = 3
-- STEP: 8 DESCRIPTION: Calculate ID from step 7

-- # An IN subquery without an outer reference is also applied in the query of
-- # a view or derived table. A subquery with an outer reference is not.
/* extensions V001-01 */
EXPLAIN SELECT * FROM item_view WHERE item_id IN (SELECT n.item_id FROM notes AS n WHERE n.body = item_name);
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as I
-- STEP: 3 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as ITEM_VIEW
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ITEM_ID IN (SELECT N.ITEM_ID FROM NOTES AS N WHERE N.BODY = ITEM_NAME)
-- STEP: 6 DESCRIPTION: Calculate ITEM_ID, ITEM_NAME, ITEM_NOTE_COUNT from step 5

/* extensions V001-01 */
EXPLAIN SELECT * FROM (SELECT id, name FROM items) AS d WHERE id IN (SELECT item_id FROM notes);
-- STEP: 1 DESCRIPTION: Read ITEMS by its primary key where ID IN (SELECT ITEM_ID FROM NOTES)
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ID IN (SELECT ITEM_ID FROM NOTES)
-- STEP: 3 DESCRIPTION: Calculate ID, NAME from step 2
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as D
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where ID IN (SELECT ITEM_ID FROM NOTES)
-- STEP: 6 DESCRIPTION: Calculate ID, NAME from step 5

-- # It is not applied in a query with a WITH clause, because a name in the
-- # subquery can then be a WITH query.
/* extensions V001-01 */
EXPLAIN SELECT * FROM (WITH notes AS (SELECT id AS item_id FROM items) SELECT id, name FROM items) AS d WHERE id IN (SELECT item_id FROM notes);
-- STEP: 1 DESCRIPTION: Read all of ITEMS
-- STEP: 2 DESCRIPTION: Calculate ID, NAME from step 1
-- STEP: 3 DESCRIPTION: Use the rows of step 2 as D
-- STEP: 4 DESCRIPTION: Keep the rows of step 3 where ID IN (SELECT ITEM_ID FROM NOTES)
-- STEP: 5 DESCRIPTION: Calculate ID, NAME from step 4
