-- # VACUUM ANALYZE (V004-01) with TABLESAMPLE SYSTEM always reads the first
-- # and the last page of each table, even for 0 percent. When the root is the
-- # only page of the file, it reads only that page.

/* page_size 4096 */
/* create_catalog FOO */
/* extensions V004-01 */
CREATE TABLE foo.public.small (id INT PRIMARY KEY);
INSERT INTO foo.public.small VALUES (1), (2), (3);
VACUUM ANALYZE ON CATALOG foo TABLESAMPLE SYSTEM (0);
SELECT estimated_rows AS r FROM EXPLAIN('SELECT * FROM foo.public.small') WHERE step = 1;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- msg: VACUUM ANALYZE 1
-- R: 3
