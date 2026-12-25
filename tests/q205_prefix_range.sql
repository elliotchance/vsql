-- # Q205: Prefix of a string (see docs/query-optimizations.rst). Each test runs a
-- # query with the optimization, and some run it again after SET OPTIMIZATIONS
-- # DISABLE. LIKE is Q205-01 and STARTS_WITH is Q205-02. The results are always the same.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, s VARCHAR(10));
INSERT INTO t (id, s) VALUES (1, 'ab'), (2, 'abc'), (3, 'ab d'), (4, 'aB'), (5, 'b'), (6, NULL), (7, 'a%c'), (8, 'ab  '), (9, 'éa'), (10, 'éb'), (11, 'a');

-- # LIKE reads only the entries of the index that start with 'ab'. Without
-- # Q205-01, each row of T is read.
/* extensions V002-01 V017-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE s LIKE 'ab%' ORDER BY id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain FETCH FIRST 2 ROWS ONLY;
SET OPTIMIZATIONS DISABLE 'Q205-01';
SELECT id FROM t WHERE s LIKE 'ab%' ORDER BY id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain FETCH FIRST 2 ROWS ONLY;
-- msg: CREATE INDEX 1
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 8
-- STEP: 1 DESCRIPTION: Read T by index T_S where S LIKE 'ab%' OPTIMIZATIONS: Q202-01, Q205-01 ACTUAL_ROWS: 4
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE 'ab%' OPTIMIZATIONS: NULL ACTUAL_ROWS: 4
-- msg: SET OPTIMIZATIONS 1
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 8
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q401-01 ACTUAL_ROWS: 11
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE 'ab%' OPTIMIZATIONS: NULL ACTUAL_ROWS: 4

-- # STARTS_WITH, also with its schema name.
/* extensions V001-01 V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE STARTS_WITH(s, 'ab') ORDER BY id;
SELECT id FROM t WHERE vsql.STARTS_WITH(s, 'éa') ORDER BY id;
EXPLAIN SELECT id FROM t WHERE STARTS_WITH(s, 'ab');
EXPLAIN SELECT id FROM t WHERE STARTS_WITH(s, '');
EXPLAIN SELECT id FROM t WHERE STARTS_WITH(s, s);
EXPLAIN SELECT id FROM t WHERE STARTS_WITH('ab', s);
EXPLAIN SELECT id FROM t WHERE ENDS_WITH(s, 'ab');
EXPLAIN SELECT id FROM t WHERE STARTS_WITH(TRUE, 'ab');
EXPLAIN SELECT id FROM t WHERE STARTS_WITH(id = 1 AND id = 2, 'ab');
EXPLAIN SELECT id FROM t WHERE STARTS_WITH(s, 'a' || 'b');
-- msg: CREATE INDEX 1
-- ID: 1
-- ID: 2
-- ID: 3
-- ID: 8
-- ID: 9
-- STEP: 1 DESCRIPTION: Read T by index T_S where STARTS_WITH(S, 'ab')
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where STARTS_WITH(S, 'ab')
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where STARTS_WITH(S, '')
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where STARTS_WITH(S, S)
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where STARTS_WITH('ab', S)
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where ENDS_WITH(S, 'ab')
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- error 42883: function does not exist: STARTS_WITH(BOOLEAN, CHARACTER(2))
-- error 42883: function does not exist: STARTS_WITH(BOOLEAN, CHARACTER(2))
-- STEP: 1 DESCRIPTION: Read T by index T_S where STARTS_WITH(S, 'ab')
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where STARTS_WITH(S, 'ab')
-- STEP: 3 DESCRIPTION: Calculate ID from step 2

-- # An SQL function with the same name is not the STARTS_WITH of vsql.
/* extensions V001-01 V002-01 */
CREATE INDEX t_s ON t (s);
CREATE FUNCTION starts_with(x VARCHAR(10), y VARCHAR(10)) RETURNS BOOLEAN CONTAINS SQL RETURN x = 'b';
SELECT id FROM t WHERE starts_with(s, 'ab');
EXPLAIN SELECT id FROM t WHERE starts_with(s, 'ab');
-- msg: CREATE INDEX 1
-- msg: CREATE FUNCTION 1
-- ID: 5
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where STARTS_WITH(S, 'ab')
-- STEP: 3 DESCRIPTION: Calculate ID from step 2

-- # The WHERE clause applies the remaining part of the pattern. Trailing spaces
-- # are important for LIKE, but not for the key.
/* extensions V001-01 V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE s LIKE 'ab_' ORDER BY id;
SELECT id FROM t WHERE s LIKE 'ab' ORDER BY id;
SELECT id FROM t WHERE s LIKE 'ab %' ORDER BY id;
SELECT id FROM t WHERE s LIKE 'ab  ' ORDER BY id;
SELECT id FROM t WHERE s LIKE 'é%' ORDER BY id;
SELECT id FROM t WHERE s LIKE 'abcdefghijklmnop%' ORDER BY id;
EXPLAIN SELECT id FROM t WHERE s LIKE 'abcdefghijklmnop%';
-- msg: CREATE INDEX 1
-- ID: 2
-- ID: 1
-- ID: 3
-- ID: 8
-- ID: 8
-- ID: 9
-- ID: 10
-- STEP: 1 DESCRIPTION: Read T by index T_S where S LIKE 'abcdefghijklmnop%'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE 'abcdefghijklmnop%'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2

-- # ESCAPE makes a wildcard a character of the prefix.
/* extensions V001-01 V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE s LIKE 'a!%%' ESCAPE '!';
EXPLAIN SELECT id FROM t WHERE s LIKE 'a!%%' ESCAPE '!';
SELECT id FROM t WHERE s LIKE 'a!b' ESCAPE '!';
SELECT id FROM t WHERE s LIKE 'ab%' ESCAPE '';
SELECT id FROM t WHERE s LIKE 'ab%' ESCAPE CAST(NULL AS VARCHAR(1));
SELECT id FROM t WHERE s LIKE 'ab%' ESCAPE s;
-- msg: CREATE INDEX 1
-- ID: 7
-- STEP: 1 DESCRIPTION: Read T by index T_S where S LIKE 'a!%%' ESCAPE '!'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE 'a!%%' ESCAPE '!'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- error 22025: invalid escape sequence
-- error 22019: invalid escape character
-- error 22019: invalid escape character

-- # These have no prefix.
/* extensions V001-01 V002-01 V302-01 */
CREATE INDEX t_s ON t (s);
EXPLAIN SELECT id FROM t WHERE s LIKE '%ab';
EXPLAIN SELECT id FROM t WHERE s LIKE ' %';
EXPLAIN SELECT id FROM t WHERE s NOT LIKE 'ab%';
EXPLAIN SELECT id FROM t WHERE s ILIKE 'ab%';
EXPLAIN SELECT id FROM t WHERE s LIKE s;
-- msg: CREATE INDEX 1
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE '%ab'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE ' %'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S NOT LIKE 'ab%'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S ILIKE 'ab%'
-- STEP: 3 DESCRIPTION: Calculate ID from step 2
-- STEP: 1 DESCRIPTION: Read all of T
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE S
-- STEP: 3 DESCRIPTION: Calculate ID from step 2

-- # No row is LIKE a NULL.
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE s LIKE CAST(NULL AS VARCHAR(5));
-- msg: CREATE INDEX 1

-- # The other conditions of the column can make the range smaller, or empty.
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE s LIKE 'ab%' AND s > 'ab';
SELECT id FROM t WHERE s LIKE 'ab%' AND s < 'abc' ORDER BY id;
SELECT id FROM t WHERE s LIKE 'ab%' AND s < 'a';
SELECT id FROM t WHERE s >= 'b' AND s LIKE 'ab%';
SELECT id FROM t WHERE s LIKE 'a%' AND s LIKE 'abc%';
SELECT id FROM t WHERE s LIKE 'abc%' AND s LIKE 'a%';
-- msg: CREATE INDEX 1
-- ID: 3
-- ID: 2
-- ID: 1
-- ID: 3
-- ID: 8
-- ID: 2
-- ID: 2

-- # Each side of an OR can have a prefix (Q202-03).
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE s LIKE 'abc%' OR s LIKE 'b%' ORDER BY id;
SELECT description, optimizations FROM EXPLAIN('SELECT id FROM t WHERE s LIKE ''abc%'' OR s LIKE ''b%''');
-- msg: CREATE INDEX 1
-- ID: 2
-- ID: 5
-- DESCRIPTION: Read T by index T_S where S LIKE 'abc%', then by index T_S where S LIKE 'b%', without a row that was already read OPTIMIZATIONS: Q202-01, Q202-03, Q205-01
-- DESCRIPTION: Keep the rows of step 1 where S LIKE 'abc%' OR S LIKE 'b%' OPTIMIZATIONS: NULL
-- DESCRIPTION: Calculate ID from step 2 OPTIMIZATIONS: NULL

-- # LIKE and STARTS_WITH have different codes. Without Q205-02, only LIKE uses the
-- # index. An OR needs a key for each of its sides.
/* extensions V002-01 V017-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE STARTS_WITH(s, 'abc');
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
SELECT id FROM t WHERE STARTS_WITH(s, 'abc') OR s LIKE 'b%' ORDER BY id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
SET OPTIMIZATIONS DISABLE 'Q205-02';
SELECT id FROM t WHERE STARTS_WITH(s, 'abc');
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
SELECT id FROM t WHERE s LIKE 'abc%';
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
SELECT id FROM t WHERE STARTS_WITH(s, 'abc') OR s LIKE 'b%' ORDER BY id;
SELECT step, description, optimizations, actual_rows FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_S where STARTS_WITH(S, 'abc') OPTIMIZATIONS: Q202-01, Q205-02 ACTUAL_ROWS: 1
-- ID: 2
-- ID: 5
-- STEP: 1 DESCRIPTION: Read T by index T_S where STARTS_WITH(S, 'abc'), then by index T_S where S LIKE 'b%', without a row that was already read OPTIMIZATIONS: Q202-01, Q202-03, Q205-01, Q205-02 ACTUAL_ROWS: 2
-- msg: SET OPTIMIZATIONS 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: NULL ACTUAL_ROWS: 11
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_S where S LIKE 'abc%' OPTIMIZATIONS: Q202-01, Q205-01 ACTUAL_ROWS: 1
-- ID: 2
-- ID: 5
-- STEP: 1 DESCRIPTION: Read all of T OPTIMIZATIONS: Q401-01 ACTUAL_ROWS: 11

-- # The PRIMARY KEY, and the second column of a key after an =.
CREATE TABLE p (a INT, b VARCHAR(10), PRIMARY KEY (a, b));
INSERT INTO p (a, b) VALUES (1, 'xa'), (1, 'xb'), (1, 'y'), (2, 'xa');
SELECT b FROM p WHERE a = 1 AND b LIKE 'x%';
SELECT step, description, optimizations, actual_rows, actual_rows_read FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
-- msg: CREATE TABLE 1
-- msg: INSERT 4
-- B: xa
-- B: xb
-- STEP: 1 DESCRIPTION: Read P by its primary key where A = 1 AND B LIKE 'x%' OPTIMIZATIONS: Q201-01, Q203-01, Q205-01 ACTUAL_ROWS: 2 ACTUAL_ROWS_READ: 2

-- # The order of a DESC index is reversed.
/* extensions V001-01 V002-01 */
CREATE TABLE d (s VARCHAR(10));
CREATE INDEX d_s ON d (s DESC);
INSERT INTO d (s) VALUES ('ab'), ('abc'), ('b'), ('aa'), (NULL);
SELECT s FROM d WHERE s LIKE 'ab%';
EXPLAIN SELECT s FROM d WHERE s LIKE 'ab%';
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: INSERT 5
-- S: abc
-- S: ab
-- STEP: 1 DESCRIPTION: Read D by index D_S where S LIKE 'ab%'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE 'ab%'
-- STEP: 3 DESCRIPTION: Calculate S from step 2

-- # With a case-insensitive collation, LIKE matches 'ß' with 'ss', which is not
-- # in the range of the key, so LIKE reads each row. STARTS_WITH compares the
-- # case, and its range has all of the cases.
/* extensions V001-01 V002-01 */
CREATE TABLE c (s VARCHAR(10) COLLATE ucs_basic_ci);
CREATE INDEX c_s ON c (s);
INSERT INTO c (s) VALUES ('ß'), ('SS'), ('ssx'), ('t');
SELECT s FROM c WHERE s LIKE 'ss%';
EXPLAIN SELECT s FROM c WHERE s LIKE 'ss%';
SELECT s FROM c WHERE STARTS_WITH(s, 'SS');
EXPLAIN SELECT s FROM c WHERE STARTS_WITH(s, 'SS');
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: INSERT 4
-- S: ß
-- S: SS
-- S: ssx
-- STEP: 1 DESCRIPTION: Read all of C
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE 'ss%'
-- STEP: 3 DESCRIPTION: Calculate S from step 2
-- S: SS
-- STEP: 1 DESCRIPTION: Read C by index C_S where STARTS_WITH(S, 'SS')
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where STARTS_WITH(S, 'SS')
-- STEP: 3 DESCRIPTION: Calculate S from step 2

-- # A pattern with a different collation can't use the key.
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE s LIKE 'ab' COLLATE ucs_basic_ci ORDER BY id;
-- msg: CREATE INDEX 1
-- ID: 1
-- ID: 4

-- # Binary strings.
/* extensions V001-01 V002-01 */
CREATE TABLE b (s VARBINARY(10));
CREATE INDEX b_s ON b (s);
INSERT INTO b (s) VALUES (X'61'), (X'6100'), (X'610062'), (X'6162'), (X'62'), (X'6125');
SELECT s FROM b WHERE s LIKE X'610025';
EXPLAIN SELECT s FROM b WHERE s LIKE X'610025';
SELECT s FROM b WHERE s LIKE X'61212525' ESCAPE X'21';
SELECT s FROM b WHERE s LIKE X'6125' ESCAPE X'';
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: INSERT 6
-- S: 6100
-- S: 610062
-- STEP: 1 DESCRIPTION: Read B by index B_S where S LIKE X'610025'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE X'610025'
-- STEP: 3 DESCRIPTION: Calculate S from step 2
-- S: 6125
-- error 2200D: invalid escape octet

-- # A CHARACTER column has spaces after its value.
/* extensions V001-01 V002-01 */
CREATE TABLE f (s CHAR(4));
CREATE INDEX f_s ON f (s);
INSERT INTO f (s) VALUES ('ab'), ('abcd'), ('b');
SELECT s FROM f WHERE s LIKE 'ab%';
EXPLAIN SELECT s FROM f WHERE s LIKE 'ab%';
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- msg: INSERT 3
-- S: ab
-- S: abcd
-- STEP: 1 DESCRIPTION: Read F by index F_S where S LIKE 'ab%'
-- STEP: 2 DESCRIPTION: Keep the rows of step 1 where S LIKE 'ab%'
-- STEP: 3 DESCRIPTION: Calculate S from step 2

-- # LIKE needs character strings.
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE id LIKE '1%';
-- msg: CREATE INDEX 1
-- error 42883: operator does not exist: INTEGER LIKE CHARACTER

-- # A kept plan uses the prefix of the new value of the parameter. A value
-- # without a prefix reads all of the index, and NULL reads no rows.
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
/* params 'abc%' */
SELECT id FROM t WHERE s LIKE ?;
/* params 'b%' */
SELECT id FROM t WHERE s LIKE ?;
SELECT step, optimizations, actual_rows FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
/* params '%c' */
SELECT id FROM t WHERE s LIKE ?;
SELECT step, optimizations, actual_rows FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
/* params 'abc' */
SELECT id FROM t WHERE STARTS_WITH(s, ?);
-- msg: CREATE INDEX 1
-- #params SELECT id FROM t WHERE s LIKE 'abc%'
-- ID: 2
-- #params SELECT id FROM t WHERE s LIKE 'b%'
-- ID: 5
-- STEP: 1 OPTIMIZATIONS: Q202-01, Q205-01 ACTUAL_ROWS: 1
-- #params SELECT id FROM t WHERE s LIKE '%c'
-- ID: 7
-- ID: 2
-- STEP: 1 OPTIMIZATIONS: Q202-01, Q205-01, Q501-01 ACTUAL_ROWS: 11
-- #params SELECT id FROM t WHERE STARTS_WITH(s, 'abc')
-- ID: 2

-- # A table of a join also uses the prefix.
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
SELECT t.id FROM t JOIN t AS u ON u.id = t.id WHERE t.s LIKE 'abc%';
SELECT step, description, optimizations FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
-- msg: CREATE INDEX 1
-- ID: 2
-- STEP: 1 DESCRIPTION: Read T by index T_S where T.S LIKE 'abc%' OPTIMIZATIONS: Q202-01, Q205-01

-- # The other parts of the WHERE clause can be of any kind. STARTS_WITH needs
-- # strings.
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
SELECT id FROM t WHERE s LIKE 'abc%' AND TRUE;
SELECT id FROM t WHERE STARTS_WITH(id, 1);
-- msg: CREATE INDEX 1
-- ID: 2
-- error 42883: function does not exist: STARTS_WITH(INTEGER, INTEGER)

-- # A NULL pattern or escape character reads no rows.
/* extensions V002-01 */
CREATE INDEX t_s ON t (s);
/* params NULL VARCHAR(5) */
SELECT id FROM t WHERE s LIKE ?;
SELECT step, description, actual_rows FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
/* params NULL VARCHAR(5) */
SELECT id FROM t WHERE s LIKE 'ab%' ESCAPE ?;
SELECT step, description, actual_rows FROM vsql.last_explain FETCH FIRST 1 ROW ONLY;
-- msg: CREATE INDEX 1
-- #params SELECT id FROM t WHERE s LIKE CAST(NULL AS CHARACTER VARYING)
-- STEP: 1 DESCRIPTION: Read T by index T_S where S LIKE 'NULL' ACTUAL_ROWS: 0
-- #params SELECT id FROM t WHERE s LIKE 'ab%' ESCAPE CAST(NULL AS CHARACTER VARYING)
-- STEP: 1 DESCRIPTION: Read T by index T_S where S LIKE 'ab%' ESCAPE 'NULL' ACTUAL_ROWS: 0
