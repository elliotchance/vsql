-- # CURRVAL and LASTVAL are vsql extensions (V413-01 and V413-02) that return
-- # the value NEXT VALUE FOR last returned in this session, like PostgreSQL.

-- # CURRVAL is the last value of one sequence, which is mostly used to get a
-- # generated key back after an INSERT. It's a BIGINT whatever the type of the
-- # sequence.
/* types */
CREATE SEQUENCE seq1 AS INTEGER START WITH 10;
CREATE TABLE t (id INT, x VARCHAR(10));
INSERT INTO t (id, x) VALUES (NEXT VALUE FOR seq1, 'a');
INSERT INTO t (id, x) VALUES (NEXT VALUE FOR seq1, 'b');
VALUES CURRVAL('seq1');
VALUES LASTVAL();
-- msg: CREATE SEQUENCE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- COL1: 11 (BIGINT)
-- COL1: 11 (BIGINT)

-- # Before the session has taken a value, they fail.
CREATE SEQUENCE seq1;
VALUES CURRVAL('seq1');
VALUES LASTVAL();
-- msg: CREATE SEQUENCE 1
-- error 55000: currval of sequence ":memory:".PUBLIC.SEQ1 is not yet defined in this session
-- error 55000: lastval is not yet defined in this session

-- # LASTVAL is the last value of any sequence, and CURRVAL is still the last
-- # value of each one.
CREATE SEQUENCE seq1;
CREATE SEQUENCE seq2 START WITH 100;
SELECT NEXT VALUE FOR seq1 FROM (VALUES 1, 2) AS t;
SELECT NEXT VALUE FOR seq2 FROM (VALUES 1) AS t;
VALUES ROW(CURRVAL('seq1'), CURRVAL('seq2'), LASTVAL());
SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
VALUES ROW(CURRVAL('seq1'), CURRVAL('seq2'), LASTVAL());
-- msg: CREATE SEQUENCE 1
-- msg: CREATE SEQUENCE 1
-- COL1: 1
-- COL1: 2
-- COL1: 100
-- COL1: 2 COL2: 100 COL3: 100
-- COL1: 3
-- COL1: 3 COL2: 100 COL3: 3

-- # Both see a value that was taken earlier in the same row.
CREATE SEQUENCE seq1;
SELECT NEXT VALUE FOR seq1, CURRVAL('seq1'), LASTVAL() FROM (VALUES 1, 2) AS t;
-- msg: CREATE SEQUENCE 1
-- COL1: 1 COL2: 1 COL3: 1
-- COL1: 2 COL2: 2 COL3: 2

-- # LASTVAL includes a value from an identity column, whether the column is
-- # left out or DEFAULT. CURRVAL is still the last value of the sequence.
CREATE SEQUENCE seq1 START WITH 5;
CREATE TABLE t (id INT GENERATED ALWAYS AS IDENTITY (START WITH 20), x INT);
SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
INSERT INTO t (x) VALUES (1);
VALUES ROW(CURRVAL('seq1'), LASTVAL());
INSERT INTO t (id, x) VALUES (DEFAULT, 2);
VALUES ROW(CURRVAL('seq1'), LASTVAL());
-- msg: CREATE SEQUENCE 1
-- msg: CREATE TABLE 1
-- COL1: 5
-- msg: INSERT 1
-- COL1: 5 COL2: 20
-- msg: INSERT 1
-- COL1: 5 COL2: 21

-- # The name is read like an identifier, so it's in upper case unless it's
-- # quoted, and it can have a schema. Without one it's in the current schema.
CREATE SEQUENCE "seqlow";
CREATE SCHEMA s;
CREATE SEQUENCE s.seq1 START WITH 7;
SELECT NEXT VALUE FOR "seqlow" FROM (VALUES 1) AS t;
SELECT NEXT VALUE FOR s.seq1 FROM (VALUES 1) AS t;
VALUES CURRVAL('"seqlow"');
VALUES CURRVAL('seqlow');
VALUES CURRVAL('S.SEQ1');
SET SCHEMA 's';
VALUES CURRVAL('seq1');
-- msg: CREATE SEQUENCE 1
-- msg: CREATE SCHEMA 1
-- msg: CREATE SEQUENCE 1
-- COL1: 1
-- COL1: 7
-- COL1: 1
-- error 42P01: no such sequence: ":memory:".PUBLIC.SEQLOW
-- COL1: 7
-- msg: SET SCHEMA 1
-- COL1: 7

-- # A name that isn't a sequence, or can't be a name.
VALUES CURRVAL('nope');
VALUES CURRVAL('');
VALUES CURRVAL('nope.a.b.c');
-- error 42P01: no such sequence: ":memory:".PUBLIC.NOPE
-- error 42602: cannot use empty string for identifier
-- error 42602: invalid identifier: nope.a.b.c

-- # A NULL name is NULL.
/* types */
VALUES CURRVAL(CAST(NULL AS VARCHAR(10)));
-- COL1: NULL (BIGINT)

-- # The values belong to the session, so another connection doesn't see them,
-- # and doesn't change them.
/* connection 1 */
CREATE SEQUENCE seq1;
SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
/* connection 2 */
VALUES LASTVAL();
SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
VALUES CURRVAL('seq1');
/* connection 1 */
VALUES ROW(CURRVAL('seq1'), LASTVAL());
-- 1: msg: CREATE SEQUENCE 1
-- 1: COL1: 1
-- 2: error 55000: lastval is not yet defined in this session
-- 2: COL1: 2
-- 2: COL1: 2
-- 1: COL1: 1 COL2: 1

-- # They aren't rolled back, the same as the sequence.
CREATE SEQUENCE seq1;
START TRANSACTION;
SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
ROLLBACK;
VALUES ROW(CURRVAL('seq1'), LASTVAL());
-- msg: CREATE SEQUENCE 1
-- msg: START TRANSACTION
-- COL1: 1
-- msg: ROLLBACK
-- COL1: 1 COL2: 1

-- # They depend on the session, so they can't be in a CHECK constraint.
CREATE TABLE c (a BIGINT, CHECK (a <> CURRVAL('seq1')));
CREATE TABLE c (a BIGINT, CHECK (a <> LASTVAL()));
-- error 42601: syntax error: non-deterministic function CURRVAL cannot be used in a CHECK constraint
-- error 42601: syntax error: non-deterministic function LASTVAL cannot be used in a CHECK constraint

-- # The flagger.
/* flags */
CREATE SEQUENCE seq1;
SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
VALUES ROW(CURRVAL('seq1'), LASTVAL());
-- flags: T176
-- msg: CREATE SEQUENCE 1
-- flags: F591, F641, F661, T176
-- COL1: 1
-- flags: F641, F661, T051, V413-01, V413-02
-- COL1: 1 COL2: 1
