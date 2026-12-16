-- # An ORDER BY in the reverse order of the PRIMARY KEY or an index reads the
-- # key in reverse order, without a sort. The results must be the same as with
-- # a sort. With a small page size, the B-tree has many levels, so the reverse
-- # read crosses leaves and their parents.

/* setup */
/* generate rk 600: id serial primary key, a range 1 5 index, n range 1 20 nulls 30 index */

/* page_size 256 */
SELECT id FROM rk ORDER BY id DESC FETCH FIRST 3 ROWS ONLY;
SELECT id FROM rk ORDER BY id DESC OFFSET 297 ROWS FETCH FIRST 3 ROWS ONLY;
SELECT id FROM rk ORDER BY id DESC OFFSET 597 ROWS;
SELECT COUNT(*) FROM (SELECT id FROM rk ORDER BY id DESC) AS s;
-- ID: 600
-- ID: 599
-- ID: 598
-- ID: 303
-- ID: 302
-- ID: 301
-- ID: 3
-- ID: 2
-- ID: 1
-- COL1: 600

-- # A range of the PRIMARY KEY. The key after the last key of the range (11) is
-- # not included.
/* page_size 256 */
SELECT id FROM rk WHERE id <= 10 ORDER BY id DESC;
SELECT id FROM rk WHERE id > 595 ORDER BY id DESC;
SELECT id FROM rk WHERE id IN (400, 3, 250) ORDER BY id DESC;
-- ID: 10
-- ID: 9
-- ID: 8
-- ID: 7
-- ID: 6
-- ID: 5
-- ID: 4
-- ID: 3
-- ID: 2
-- ID: 1
-- ID: 600
-- ID: 599
-- ID: 598
-- ID: 597
-- ID: 596
-- ID: 400
-- ID: 250
-- ID: 3

-- # An index with duplicate values and NULLs. DESC has NULLS LAST by default,
-- # which is the reverse order of an ASC index (NULLs are first in it).
/* page_size 256 */
/* extensions V017-01 */
SELECT n, COUNT(*) FROM rk GROUP BY n ORDER BY n DESC NULLS LAST;
SELECT n FROM rk ORDER BY n DESC FETCH FIRST 3 ROWS ONLY;
SELECT n FROM rk ORDER BY n DESC OFFSET 407 ROWS FETCH FIRST 5 ROWS ONLY;
SELECT n FROM rk ORDER BY n DESC OFFSET 597 ROWS;
SET OPTIMIZATIONS DISABLE 'Q401-02';
SELECT n FROM rk ORDER BY n DESC OFFSET 407 ROWS FETCH FIRST 5 ROWS ONLY;
SELECT n FROM rk ORDER BY n DESC OFFSET 597 ROWS;
-- N: 20 COL2: 15
-- N: 19 COL2: 21
-- N: 18 COL2: 26
-- N: 17 COL2: 19
-- N: 16 COL2: 17
-- N: 15 COL2: 22
-- N: 14 COL2: 16
-- N: 13 COL2: 19
-- N: 12 COL2: 15
-- N: 11 COL2: 21
-- N: 10 COL2: 19
-- N: 9 COL2: 23
-- N: 8 COL2: 24
-- N: 7 COL2: 9
-- N: 6 COL2: 26
-- N: 5 COL2: 19
-- N: 4 COL2: 20
-- N: 3 COL2: 28
-- N: 2 COL2: 28
-- N: 1 COL2: 23
-- N: NULL COL2: 190
-- N: 20
-- N: 20
-- N: 20
-- N: 1
-- N: 1
-- N: 1
-- N: NULL
-- N: NULL
-- N: NULL
-- N: NULL
-- N: NULL
-- msg: SET OPTIMIZATIONS 1
-- N: 1
-- N: 1
-- N: 1
-- N: NULL
-- N: NULL
-- N: NULL
-- N: NULL
-- N: NULL

-- # In the reverse order of an index, the rows with the same value are in the
-- # reverse order of the PRIMARY KEY. A column that the WHERE clause compares
-- # with = has the same value in each row, so the index is read in its order.
/* page_size 256 */
SELECT a, id FROM rk WHERE a = 5 ORDER BY a DESC FETCH FIRST 3 ROWS ONLY;
SELECT a, id FROM rk ORDER BY a DESC FETCH FIRST 3 ROWS ONLY;
SELECT a, id FROM rk ORDER BY a DESC OFFSET 597 ROWS;
-- A: 5 ID: 4
-- A: 5 ID: 8
-- A: 5 ID: 14
-- A: 5 ID: 600
-- A: 5 ID: 597
-- A: 5 ID: 596
-- A: 1 ID: 10
-- A: 1 ID: 2
-- A: 1 ID: 1

-- # An index with a DESC column is read in reverse order for an ORDER BY that
-- # is the exact reverse of the index.
/* page_size 256 */
/* extensions V002-01 V017-01 */
CREATE INDEX rk_a_n ON rk (a DESC, n);
SELECT a, COUNT(*) FROM rk GROUP BY a ORDER BY a;
SELECT a, n FROM rk ORDER BY a, n DESC FETCH FIRST 3 ROWS ONLY;
SELECT a, n FROM rk ORDER BY a, n DESC OFFSET 122 ROWS FETCH FIRST 6 ROWS ONLY;
SELECT a, n FROM rk ORDER BY a, n DESC OFFSET 597 ROWS;
SET OPTIMIZATIONS DISABLE 'Q401-02';
SELECT a, n FROM rk ORDER BY a, n DESC OFFSET 122 ROWS FETCH FIRST 6 ROWS ONLY;
SELECT a, n FROM rk ORDER BY a, n DESC OFFSET 597 ROWS;
-- msg: CREATE INDEX 1
-- A: 1 COL2: 125
-- A: 2 COL2: 118
-- A: 3 COL2: 121
-- A: 4 COL2: 114
-- A: 5 COL2: 122
-- A: 1 N: 20
-- A: 1 N: 19
-- A: 1 N: 19
-- A: 1 N: NULL
-- A: 1 N: NULL
-- A: 1 N: NULL
-- A: 2 N: 20
-- A: 2 N: 20
-- A: 2 N: 20
-- A: 5 N: NULL
-- A: 5 N: NULL
-- A: 5 N: NULL
-- msg: SET OPTIMIZATIONS 1
-- A: 1 N: NULL
-- A: 1 N: NULL
-- A: 1 N: NULL
-- A: 2 N: 20
-- A: 2 N: 20
-- A: 2 N: 20
-- A: 5 N: NULL
-- A: 5 N: NULL
-- A: 5 N: NULL

-- # Rows that the transaction added, changed and deleted, but did not commit.
-- # Another connection does not see them.
/* page_size 256 */
/* connection 1 */
/* generate tx 300: id serial primary key, n range 1 20 nulls 30 index */
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
INSERT INTO tx (id, n) VALUES (301, NULL), (302, 25);
DELETE FROM tx WHERE id = 300;
UPDATE tx SET n = 30 WHERE id = 299;
SELECT id, n FROM tx ORDER BY id DESC FETCH FIRST 4 ROWS ONLY;
SELECT id, n FROM tx ORDER BY n DESC FETCH FIRST 3 ROWS ONLY;
/* connection 2 */
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT id, n FROM tx ORDER BY id DESC FETCH FIRST 4 ROWS ONLY;
SELECT id, n FROM tx ORDER BY n DESC FETCH FIRST 3 ROWS ONLY;
/* connection 1 */
ROLLBACK;
SELECT id FROM tx ORDER BY id DESC FETCH FIRST 3 ROWS ONLY;
-- 1: msg: START TRANSACTION
-- 1: msg: INSERT 2
-- 1: msg: DELETE 1
-- 1: msg: UPDATE 1
-- 1: ID: 302 N: 25
-- 1: ID: 301 N: NULL
-- 1: ID: 299 N: 30
-- 1: ID: 298 N: 17
-- 1: ID: 299 N: 30
-- 1: ID: 302 N: 25
-- 1: ID: 293 N: 20
-- 2: msg: START TRANSACTION
-- 2: ID: 300 N: 17
-- 2: ID: 299 N: 3
-- 2: ID: 298 N: 17
-- 2: ID: 297 N: 19
-- 2: ID: 293 N: 20
-- 2: ID: 278 N: 20
-- 2: ID: 258 N: 20
-- 1: msg: ROLLBACK
-- 1: ID: 300
-- 1: ID: 299
-- 1: ID: 298

-- # The reverse read stops at the first object of the B-tree, when that is a
-- # row of the table.
/* create_catalog FOO */
CREATE TABLE foo.public.e (x INT PRIMARY KEY);
INSERT INTO foo.public.e (x) VALUES (1), (2), (3);
SELECT x FROM foo.public.e ORDER BY x DESC;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- X: 3
-- X: 2
-- X: 1
