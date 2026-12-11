-- # A join with ORDER BY and FETCH FIRST can read the rows in the order of the
-- # sort keys (Q306-01, see JoinDrive). The rows are the same as without it.
-- # DRIVE is 1 when the join used it.

/* setup */
CREATE TABLE m (path VARCHAR(10) NOT NULL PRIMARY KEY, grp VARCHAR(10), d INT, other VARCHAR(10));
CREATE TABLE x (mix_path VARCHAR(10) NOT NULL, n INT NOT NULL, track_id INT NOT NULL, extra VARCHAR(10), PRIMARY KEY (mix_path, n));
CREATE TABLE t (id INT NOT NULL PRIMARY KEY, title VARCHAR(10));
CREATE TABLE nokey (mix_path VARCHAR(10), n INT);
INSERT INTO m (path, grp, d, other) VALUES ('a', 'g2', 1, 'b'), ('b', 'g1', 2, 'a'), ('c', NULL, 3, 'c'), ('d', 'g1', 1, 'd');
INSERT INTO x (mix_path, n, track_id, extra) VALUES ('a', 1, 1, 'b'), ('a', 2, 2, 'a'), ('b', 1, 3, 'c'), ('b', 2, 1, 'd'), ('c', 1, 2, 'a'), ('d', 1, 3, 'b'), ('z', 1, 1, 'z');
INSERT INTO t (id, title) VALUES (1, 'one'), (2, 'two'), (3, 'three');
INSERT INTO nokey (mix_path, n) VALUES ('a', 1), ('b', 1);
CREATE VIEW tracklists AS SELECT x.mix_path, x.n AS track_number, t.title, COALESCE(m.grp, '') AS mix_grp, COALESCE(m.d, 0) AS mix_d FROM x JOIN t ON t.id = x.track_id LEFT JOIN m ON m.path = x.mix_path;
CREATE VIEW tracklists_n AS SELECT x.mix_path, x.n + 0 AS track_number, m.grp FROM x JOIN m ON m.path = x.mix_path;
/* generate gm 200: id serial primary key, g range 1 5 */
/* generate gx 200: id serial primary key */

-- # A LEFT join. The rows of X without a row of M (Z) are last for these sort
-- # keys, so the join stops before them.
SELECT x.mix_path, x.n FROM x LEFT JOIN m ON m.path = x.mix_path ORDER BY m.d NULLS LAST, x.mix_path, x.n FETCH FIRST 3 ROWS ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path, x.n FROM x LEFT JOIN m ON m.path = x.mix_path ORDER BY m.d NULLS LAST, x.mix_path, x.n OFFSET 3 ROWS FETCH FIRST 2 ROWS ONLY;
-- MIX_PATH: a N: 1
-- MIX_PATH: a N: 2
-- MIX_PATH: d N: 1
-- DRIVE: 1
-- MIX_PATH: b N: 1
-- MIX_PATH: b N: 2

-- # The rows of X without a row of M can be before the next row of M (C has a
-- # NULL GRP), or after all of them. Then the join runs in the usual way.
SELECT x.mix_path, x.n FROM x LEFT JOIN m ON m.path = x.mix_path ORDER BY m.grp NULLS LAST, x.mix_path, x.n FETCH FIRST 6 ROWS ONLY;
SELECT x.mix_path, x.n FROM x LEFT JOIN m ON m.path = x.mix_path ORDER BY m.grp, x.mix_path, x.n FETCH FIRST 2 ROWS ONLY;
SELECT x.mix_path, x.n FROM x LEFT JOIN m ON m.path = x.mix_path ORDER BY m.d NULLS LAST, x.mix_path, x.n FETCH FIRST 10 ROWS ONLY;
-- MIX_PATH: b N: 1
-- MIX_PATH: b N: 2
-- MIX_PATH: d N: 1
-- MIX_PATH: a N: 1
-- MIX_PATH: a N: 2
-- MIX_PATH: c N: 1
-- MIX_PATH: c N: 1
-- MIX_PATH: z N: 1
-- MIX_PATH: a N: 1
-- MIX_PATH: a N: 2
-- MIX_PATH: d N: 1
-- MIX_PATH: b N: 1
-- MIX_PATH: b N: 2
-- MIX_PATH: c N: 1
-- MIX_PATH: z N: 1

-- # An INNER join has no such rows. It can have fewer rows than FETCH FIRST.
SELECT x.mix_path, x.n FROM x JOIN m ON m.path = x.mix_path ORDER BY m.grp, x.mix_path FETCH FIRST 3 ROWS ONLY;
SELECT x.mix_path, x.n FROM x JOIN m ON m.path = x.mix_path ORDER BY m.grp DESC, m.d FETCH FIRST 10 ROWS ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
-- MIX_PATH: c N: 1
-- MIX_PATH: b N: 1
-- MIX_PATH: b N: 2
-- MIX_PATH: a N: 1
-- MIX_PATH: a N: 2
-- MIX_PATH: d N: 1
-- MIX_PATH: b N: 1
-- MIX_PATH: b N: 2
-- MIX_PATH: c N: 1
-- DRIVE: 1

-- # The driven table with a correlation name.
SELECT xx.mix_path, xx.n FROM x AS xx LEFT JOIN m ON m.path = xx.mix_path ORDER BY m.d NULLS LAST, xx.mix_path, xx.n FETCH FIRST 2 ROWS ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
-- MIX_PATH: a N: 1
-- MIX_PATH: a N: 2
-- DRIVE: 1

-- # A view, with correlation names, and sort keys that are expressions of the
-- # columns of M.
SELECT mix_path, track_number, title FROM tracklists ORDER BY mix_grp = '', mix_grp, mix_path, track_number FETCH FIRST 4 ROWS ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT mix_path, track_number, title FROM tracklists ORDER BY mix_grp = '', mix_grp, mix_path, track_number OFFSET 5 ROWS FETCH FIRST 3 ROWS ONLY;
-- MIX_PATH: b TRACK_NUMBER: 1 TITLE: three
-- MIX_PATH: b TRACK_NUMBER: 2 TITLE: one
-- MIX_PATH: d TRACK_NUMBER: 1 TITLE: three
-- MIX_PATH: a TRACK_NUMBER: 1 TITLE: one
-- DRIVE: 1
-- MIX_PATH: c TRACK_NUMBER: 1 TITLE: two
-- MIX_PATH: z TRACK_NUMBER: 1 TITLE: one

-- # After the first 64 rows of GM, the join finds that it needs more than
-- # half of them, so it runs in the usual way.
SELECT COUNT(*) AS c, MAX(gx.id) AS m FROM (SELECT gx.id FROM gx JOIN gm ON gm.id = gx.id ORDER BY gm.g, gx.id FETCH FIRST 150 ROWS ONLY) AS gx;
SELECT gx.id FROM gx JOIN gm ON gm.id = gx.id ORDER BY gm.g, gx.id FETCH FIRST 3 ROWS ONLY;
SELECT x.mix_path FROM x JOIN m ON m.path = x.mix_path ORDER BY m.grp, x.mix_path, x.n FETCH FIRST 9223372036854775807 ROWS ONLY;
-- C: 150 M: 199
-- ID: 1
-- ID: 2
-- ID: 10
-- MIX_PATH: c
-- MIX_PATH: b
-- MIX_PATH: b
-- MIX_PATH: d
-- MIX_PATH: a
-- MIX_PATH: a

-- # These joins don't use it.
SELECT x.mix_path FROM x JOIN m ON m.path = x.mix_path ORDER BY m.grp, x.mix_path FETCH FIRST 1 ROW WITH TIES;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path, x.n FROM x JOIN m ON m.path = x.mix_path ORDER BY m.grp, x.mix_path DESC FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path, x.n FROM x JOIN m ON m.path = x.mix_path ORDER BY m.grp, x.n FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path, x.n FROM x JOIN m ON m.path = x.mix_path ORDER BY x.mix_path, m.grp FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path, x.n FROM x JOIN m ON m.path = x.mix_path ORDER BY m.grp, x.mix_path, x.n + 0 FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT mix_path, track_number FROM tracklists_n ORDER BY grp, mix_path, track_number FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path, x.n FROM x JOIN m ON m.path = x.mix_path JOIN t ON t.id = x.track_id ORDER BY m.grp, t.title FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path, x.n FROM x JOIN t ON t.title = x.extra LEFT JOIN m ON m.path = x.mix_path ORDER BY m.grp, x.mix_path FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT d.mix_path FROM (SELECT mix_path FROM x) AS d LEFT JOIN m ON m.path = d.mix_path ORDER BY m.grp, d.mix_path FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT k.mix_path FROM nokey k JOIN m ON m.path = k.mix_path ORDER BY m.grp, k.mix_path FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path FROM x JOIN m ON m.path = UPPER(x.mix_path) ORDER BY m.grp, x.mix_path FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path, x.n FROM x JOIN m ON m.path = x.extra AND x.mix_path = LOWER(m.other) ORDER BY m.grp, x.mix_path, x.n FETCH FIRST 2 ROWS ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
SELECT x.mix_path, x.n FROM x RIGHT JOIN m ON m.path = x.mix_path ORDER BY m.grp, x.mix_path FETCH FIRST 1 ROW ONLY;
SELECT COUNT(*) AS drive FROM vsql.last_explain WHERE optimizations LIKE '%Q306-01%';
-- MIX_PATH: c
-- DRIVE: 0
-- MIX_PATH: c N: 1
-- DRIVE: 0
-- MIX_PATH: c N: 1
-- DRIVE: 0
-- MIX_PATH: a N: 1
-- DRIVE: 0
-- MIX_PATH: c N: 1
-- DRIVE: 0
-- MIX_PATH: c TRACK_NUMBER: 1
-- DRIVE: 0
-- MIX_PATH: c N: 1
-- DRIVE: 0
-- DRIVE: 0
-- MIX_PATH: c
-- DRIVE: 0
-- MIX_PATH: b
-- DRIVE: 0
-- DRIVE: 0
-- MIX_PATH: a N: 1
-- DRIVE: 0
-- MIX_PATH: c N: 1
-- DRIVE: 0
