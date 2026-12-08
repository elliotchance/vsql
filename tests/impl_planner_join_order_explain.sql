/* setup */
CREATE TABLE mixes (path VARCHAR(10) PRIMARY KEY, grp VARCHAR(10), size INT, UNIQUE (grp, path));
CREATE TABLE tracks (mix_path VARCHAR(10), n INT, track VARCHAR(10), PRIMARY KEY (mix_path, n));
CREATE TABLE notes (mix_path VARCHAR(10), note VARCHAR(10));
INSERT INTO mixes (path, grp, size) VALUES ('m1', 'a', 1), ('m2', 'b', 2), ('m3', 'a', 3);
INSERT INTO tracks (mix_path, n, track) VALUES ('m1', 1, 't1'), ('m1', 2, 't2'), ('m2', 1, 't1'), ('m3', 1, 't3'), ('m4', 1, 't4');
INSERT INTO notes (mix_path, note) VALUES ('m1', 'n1'), ('m2', 'n2');

-- # Only the right side has a key that the WHERE clause can use, and the join
-- # condition can find the rows of the left side with its PRIMARY KEY. Thus,
-- # vsql reads the right side first.
/* extensions V001-01 */
EXPLAIN SELECT t.mix_path, t.track FROM tracks t JOIN mixes m ON m.path = t.mix_path WHERE m.grp = 'a';
-- STEP: 1 DESCRIPTION: Read TRACKS by its primary key where T.MIX_PATH = M.PATH
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T
-- STEP: 3 DESCRIPTION: Read MIXES by index MIXES_UNIQUE_1 where M.GRP = 'a'
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as M
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where M.GRP = 'a'
-- STEP: 6 DESCRIPTION: INNER join each row of step 5 to the rows of TRACKS found by its primary key where M.PATH = T.MIX_PATH
-- STEP: 7 DESCRIPTION: Keep the rows of step 6 where M.GRP = 'a'
-- STEP: 8 DESCRIPTION: Calculate MIX_PATH, TRACK from step 7

-- # The two sides have a key, so vsql reads the left side first.
/* extensions V001-01 */
EXPLAIN SELECT t.mix_path, t.track FROM tracks t JOIN mixes m ON m.path = t.mix_path WHERE m.grp = 'a' AND t.mix_path = 'm1';
-- STEP: 1 DESCRIPTION: Read TRACKS by its primary key where T.MIX_PATH = 'm1'
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T
-- STEP: 3 DESCRIPTION: Keep the rows of step 2 where T.MIX_PATH = 'm1'
-- STEP: 4 DESCRIPTION: Read MIXES by its primary key where M.PATH = T.MIX_PATH
-- STEP: 5 DESCRIPTION: Use the rows of step 4 as M
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where M.GRP = 'a'
-- STEP: 7 DESCRIPTION: INNER join each row of step 3 to the rows of MIXES found by its primary key where M.PATH = T.MIX_PATH
-- STEP: 8 DESCRIPTION: Keep the rows of step 7 where M.GRP = 'a' AND T.MIX_PATH = 'm1'
-- STEP: 9 DESCRIPTION: Calculate MIX_PATH, TRACK from step 8

-- # The left side has no key for the join condition, so vsql reads the left
-- # side first.
/* extensions V001-01 */
EXPLAIN SELECT n.note FROM notes n JOIN mixes m ON m.path = n.mix_path WHERE m.grp = 'a';
-- STEP: 1 DESCRIPTION: Read all of NOTES
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as N
-- STEP: 3 DESCRIPTION: Read MIXES by its primary key where M.PATH = N.MIX_PATH
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as M
-- STEP: 5 DESCRIPTION: Keep the rows of step 4 where M.GRP = 'a'
-- STEP: 6 DESCRIPTION: INNER join each row of step 2 to the rows of MIXES found by its primary key where M.PATH = N.MIX_PATH
-- STEP: 7 DESCRIPTION: Keep the rows of step 6 where M.GRP = 'a'
-- STEP: 8 DESCRIPTION: Calculate NOTE from step 7

-- # The rows of the left side of a LEFT join are always read first.
/* extensions V001-01 */
EXPLAIN SELECT t.mix_path, t.track FROM tracks t LEFT JOIN mixes m ON m.path = t.mix_path WHERE m.grp = 'a';
-- STEP: 1 DESCRIPTION: Read all of TRACKS
-- STEP: 2 DESCRIPTION: Use the rows of step 1 as T
-- STEP: 3 DESCRIPTION: Read MIXES by its primary key where M.PATH = T.MIX_PATH
-- STEP: 4 DESCRIPTION: Use the rows of step 3 as M
-- STEP: 5 DESCRIPTION: LEFT join each row of step 2 to the rows of MIXES found by its primary key where M.PATH = T.MIX_PATH
-- STEP: 6 DESCRIPTION: Keep the rows of step 5 where M.GRP = 'a'
-- STEP: 7 DESCRIPTION: Calculate MIX_PATH, TRACK from step 6
