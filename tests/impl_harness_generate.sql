/* setup */
/* generate g 1000: id serial primary key, u unique, r range 5 9, s skew 90, t text 20, nn range 1 10 nulls 25 index */

-- # A generate directive makes a table with many rows. serial is the number of
-- # the row, unique is each number from 1 to the number of rows one time, and
-- # range is between its two numbers.
SELECT COUNT(*) AS c, MIN(id) AS min_id, MAX(id) AS max_id, COUNT(DISTINCT u) AS u, MIN(u) AS min_u, MAX(u) AS max_u FROM g;
SELECT MIN(r) AS min_r, MAX(r) AS max_r, COUNT(DISTINCT r) AS r FROM g;
-- C: 1000 MIN_ID: 1 MAX_ID: 1000 U: 1000 MIN_U: 1 MAX_U: 1000
-- MIN_R: 5 MAX_R: 9 R: 5

-- # The values of unique and range aren't in the order of the rows.
SELECT id, u, r FROM g WHERE id <= 5;
-- ID: 1 U: 920 R: 6
-- ID: 2 U: 839 R: 5
-- ID: 3 U: 758 R: 5
-- ID: 4 U: 677 R: 8
-- ID: 5 U: 596 R: 7

-- # skew is 1 in about that percent of the rows, and nulls makes about that
-- # percent of the values NULL. The values are the same each time.
SELECT COUNT(*) AS c FROM g WHERE s = 1;
SELECT COUNT(*) AS c FROM g WHERE nn IS NULL;
-- C: 898
-- C: 244

-- # text has the number of the row at the end.
SELECT t FROM g WHERE id IN (1, 1000);
-- T: xxxxxxxxxxxxxxxxxxx1
-- T: xxxxxxxxxxxxxxxx1000

-- # A generate directive can also be in a define or in a test, and a table can
-- # have no rows.
/* define empty */
/* generate e 0: id serial */

/* include empty */
/* generate h 3: x serial */
SELECT COUNT(*) AS c FROM e;
SELECT x FROM h;
-- C: 0
-- X: 1
-- X: 2
-- X: 3
