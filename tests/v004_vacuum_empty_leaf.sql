-- # A leaf page of the B-tree that has no objects is freed by VACUUM (V004-01),
-- # and VACUUM ANALYZE counts it as a page that COMPACT frees. vsql before
-- # v1.7.18 kept a leaf page when all of its rows were deleted, and the
-- # empty_leaf fault keeps one the same way.

/* setup */
CREATE TABLE t (n INT PRIMARY KEY, v VARCHAR(40));
INSERT INTO t SELECT * FROM (SELECT g, REPEAT('v', 40) FROM GENERATE_SERIES(1, 200) AS g(g)) AS q;

-- # Each DELETE keeps the first page that it leaves without rows. Some are the
-- # first page of their parent, and one is the only page left in its parent,
-- # which is freed as well. VACUUM ANALYZE finds what COMPACT leaves.
/* page_size 256 */
/* fault empty_leaf */
DELETE FROM t WHERE n BETWEEN 4 AND 15;
/* fault empty_leaf */
DELETE FROM t WHERE n BETWEEN 43 AND 55;
/* fault empty_leaf */
DELETE FROM t WHERE n BETWEEN 83 AND 95;
/* fault empty_leaf */
DELETE FROM t WHERE n BETWEEN 123 AND 135;
/* fault empty_leaf */
DELETE FROM t WHERE n BETWEEN 163 AND 175;
/* extensions V004-01 */
VACUUM ANALYZE;
SELECT object_name, object_type, pages, pages_after_compact FROM vsql.last_vacuum_analyze;
VACUUM;
SELECT object_name, object_type, pages_read, pages_freed FROM vsql.last_vacuum;
VACUUM ANALYZE;
SELECT object_name, object_type, pages, pages_after_compact FROM vsql.last_vacuum_analyze;
SELECT COUNT(*), MIN(n), MAX(n), SUM(n) FROM t;
-- msg: DELETE 12
-- msg: DELETE 13
-- msg: DELETE 13
-- msg: DELETE 13
-- msg: DELETE 13
-- msg: VACUUM ANALYZE 80
-- OBJECT_NAME: T OBJECT_TYPE: TABLE PAGES: 76 PAGES_AFTER_COMPACT: 70
-- OBJECT_NAME: NULL OBJECT_TYPE: FILE PAGES: 129 PAGES_AFTER_COMPACT: 97
-- msg: VACUUM 154 28
-- OBJECT_NAME: T OBJECT_TYPE: TABLE PAGES_READ: 97 PAGES_FREED: 5
-- OBJECT_NAME: NULL OBJECT_TYPE: FILE PAGES_READ: 49 PAGES_FREED: 28
-- msg: VACUUM ANALYZE 76
-- OBJECT_NAME: T OBJECT_TYPE: TABLE PAGES: 71 PAGES_AFTER_COMPACT: 71
-- OBJECT_NAME: NULL OBJECT_TYPE: FILE PAGES: 101 PAGES_AFTER_COMPACT: 101
-- COL1: 136 COL2: 1 COL3: 200 COL4: 14318

-- # VACUUM of another table moves the pages at the end of the file into the
-- # free pages, which can be a page without rows. It isn't found by its first
-- # key, since it has none. The next VACUUM frees it.
/* page_size 256 */
CREATE TABLE u (n INT PRIMARY KEY, v VARCHAR(40));
INSERT INTO u SELECT * FROM (SELECT g, REPEAT('u', 40) FROM GENERATE_SERIES(1, 100) AS g(g)) AS q;
INSERT INTO t SELECT * FROM (SELECT g, REPEAT('w', 40) FROM GENERATE_SERIES(201, 240) AS g(g)) AS q;
DELETE FROM u WHERE n > 10;
/* fault empty_leaf */
DELETE FROM t WHERE n BETWEEN 201 AND 230;
/* extensions V004-01 */
VACUUM ON TABLE u;
SELECT object_name, object_type, pages_read, pages_freed FROM vsql.last_vacuum;
VACUUM;
SELECT COUNT(*), MIN(n), MAX(n), SUM(n) FROM t;
SELECT COUNT(*) FROM u;
-- msg: CREATE TABLE 1
-- msg: INSERT 100
-- msg: INSERT 40
-- msg: DELETE 90
-- msg: DELETE 30
-- msg: VACUUM 25 71
-- OBJECT_NAME: U OBJECT_TYPE: TABLE PAGES_READ: 6 PAGES_FREED: 0
-- OBJECT_NAME: NULL OBJECT_TYPE: FILE PAGES_READ: 19 PAGES_FREED: 71
-- msg: VACUUM 161 2
-- COL1: 210 COL2: 1 COL3: 240 COL4: 22455
-- COL1: 10
