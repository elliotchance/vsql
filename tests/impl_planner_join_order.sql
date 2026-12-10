/* setup */
CREATE TABLE mixes (path VARCHAR(10) PRIMARY KEY, grp VARCHAR(10), size INT, UNIQUE (grp, path));
CREATE TABLE tracks (mix_path VARCHAR(10), n INT, track VARCHAR(10), PRIMARY KEY (mix_path, n));
INSERT INTO mixes (path, grp, size) VALUES ('m1', 'a', 1), ('m2', 'b', 2), ('m3', 'a', 3);
INSERT INTO tracks (mix_path, n, track) VALUES ('m1', 1, 't1'), ('m1', 2, 't2'), ('m2', 1, 't1'), ('m3', 1, 't3'), ('m4', 1, 't4');

-- # vsql reads MIXES first (see impl_planner_join_order_explain.sql). The
-- # result is the same as for the other order.
SELECT t.mix_path, t.n, t.track, m.size FROM tracks t JOIN mixes m ON m.path = t.mix_path WHERE m.grp = 'a' ORDER BY t.mix_path, t.n;
SELECT t.mix_path, t.n, t.track, m.size FROM mixes m JOIN tracks t ON m.path = t.mix_path WHERE m.grp = 'a' ORDER BY t.mix_path, t.n;
SELECT COUNT(DISTINCT t.track) AS c FROM tracks t JOIN mixes m ON m.path = t.mix_path WHERE m.grp = 'a';
SELECT * FROM tracks t JOIN mixes m ON m.path = t.mix_path WHERE m.grp = 'b';
-- MIX_PATH: m1 N: 1 TRACK: t1 SIZE: 1
-- MIX_PATH: m1 N: 2 TRACK: t2 SIZE: 1
-- MIX_PATH: m3 N: 1 TRACK: t3 SIZE: 3
-- MIX_PATH: m1 N: 1 TRACK: t1 SIZE: 1
-- MIX_PATH: m1 N: 2 TRACK: t2 SIZE: 1
-- MIX_PATH: m3 N: 1 TRACK: t3 SIZE: 3
-- C: 3
-- MIX_PATH: m2 N: 1 TRACK: t1 PATH: m2 GRP: b SIZE: 2

-- # A correlated subquery, such as in the select list of a view.
SELECT m.path, (SELECT COUNT(*) FROM tracks t JOIN mixes m2 ON m2.path = t.mix_path WHERE m2.grp = m.grp) AS c FROM mixes m ORDER BY m.path;
-- PATH: m1 C: 3
-- PATH: m2 C: 1
-- PATH: m3 C: 3
