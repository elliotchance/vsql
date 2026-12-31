-- # A temporary sequence is in a schema, and the schema cannot have a different
-- # sequence with the same name.
/* extensions V106-01 V106-02 V107-01 V201-01 */
CREATE SEQUENCE p START WITH 100;
CREATE TEMPORARY SEQUENCE p;
CREATE TEMPORARY SEQUENCE s START WITH 5 INCREMENT BY 2;
CREATE SEQUENCE s;
CREATE SEQUENCE IF NOT EXISTS s;
SELECT NEXT VALUE FOR s;
SELECT NEXT VALUE FOR public.s;
SELECT NEXT VALUE FOR p;
VALUES CURRVAL('s');
VALUES CURRVAL('public.s');
ALTER SEQUENCE s RESTART WITH 50;
SELECT NEXT VALUE FOR s;
CREATE SCHEMA x;
CREATE TEMPORARY SEQUENCE x."a.b" START WITH 7;
SELECT NEXT VALUE FOR x."a.b";
SELECT NEXT VALUE FOR "a.b";
SET SCHEMA 'X';
SELECT NEXT VALUE FOR "a.b";
DROP SCHEMA x RESTRICT;
DROP SCHEMA x CASCADE;
SET SCHEMA 'PUBLIC';
CREATE TEMPORARY SEQUENCE nope.s;
DROP SEQUENCE s;
SELECT NEXT VALUE FOR s;
DROP SEQUENCE s;
-- msg: CREATE SEQUENCE 1
-- error 42P07: duplicate sequence: ":memory:".PUBLIC.P
-- msg: CREATE SEQUENCE 1
-- error 42P07: duplicate sequence: ":memory:".PUBLIC.S
-- msg: CREATE SEQUENCE 0
-- COL1: 5
-- COL1: 7
-- COL1: 100
-- COL1: 7
-- COL1: 7
-- msg: ALTER SEQUENCE 1
-- COL1: 50
-- msg: CREATE SCHEMA 1
-- msg: CREATE SEQUENCE 1
-- COL1: 7
-- error 42P01: no such sequence: ":memory:".PUBLIC."a.b"
-- msg: SET SCHEMA 1
-- COL1: 8
-- error 2BP01: dependent objects still exist on X
-- msg: DROP SCHEMA 1
-- msg: SET SCHEMA 1
-- error 3F000: invalid schema name: NOPE
-- msg: DROP SEQUENCE 1
-- error 42P01: no such sequence: ":memory:".PUBLIC.S
-- error 42P01: no such sequence: ":memory:".PUBLIC.S

-- # Use a temporary sequence in an INSERT, and in the definition of a temporary
-- # view. The definition of a permanent view does not find it.
/* extensions V106-02 V123-01 */
CREATE TABLE t (x INTEGER);
CREATE TEMPORARY SEQUENCE s;
INSERT INTO t VALUES (NEXT VALUE FOR s);
INSERT INTO t VALUES (NEXT VALUE FOR s);
SELECT * FROM t;
CREATE TEMPORARY VIEW a (x) AS VALUES CURRVAL('s');
CREATE VIEW b (x) AS VALUES CURRVAL('s');
SELECT * FROM a;
SELECT * FROM b;
-- msg: CREATE TABLE 1
-- msg: CREATE SEQUENCE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- X: 1
-- X: 2
-- msg: CREATE VIEW 1
-- msg: CREATE VIEW 1
-- X: 2
-- error 42P01: no such sequence: ":memory:".PUBLIC.S

-- # IF NOT EXISTS, a ROLLBACK, COMMENT and SHOW CREATE SEQUENCE.
/* extensions V012-01 V020-06 V106-01 V106-02 V201-01 */
START TRANSACTION;
CREATE TEMPORARY SEQUENCE s;
ROLLBACK;
SELECT NEXT VALUE FOR s;
CREATE TEMPORARY SEQUENCE IF NOT EXISTS s AS SMALLINT;
CREATE TEMPORARY SEQUENCE IF NOT EXISTS s;
COMMENT ON SEQUENCE s IS 'c';
SHOW CREATE SEQUENCE s;
SELECT sequence_name FROM information_schema.sequences;
SELECT object_type, object_name, character_value FROM vsql.object_properties;
/* out */
-- msg: START TRANSACTION
-- msg: CREATE SEQUENCE 1
-- msg: ROLLBACK
-- error 42P01: no such sequence: ":memory:".PUBLIC.S
-- msg: CREATE SEQUENCE 1
-- msg: CREATE SEQUENCE 0
-- msg: COMMENT
-- DEFINITION: CREATE TEMPORARY SEQUENCE "PUBLIC"."S" AS SMALLINT START WITH 1;
-- SEQUENCE_NAME: S
-- OBJECT_TYPE: SEQUENCE OBJECT_NAME: "PUBLIC"."S" CHARACTER_VALUE: c

-- # A different connection cannot create a permanent sequence with the name.
/* extensions V106-02 V107-01 V201-01 */
/* connection 1 */
CREATE TEMPORARY SEQUENCE s START WITH 5;
/* connection 2 */
CREATE SEQUENCE s;
CREATE TEMPORARY SEQUENCE s;
SELECT NEXT VALUE FOR s;
/* connection 1 */
SELECT NEXT VALUE FOR s;
DROP SEQUENCE s;
CREATE SEQUENCE s;
/* connection 2 */
DROP SEQUENCE s;
CREATE SEQUENCE s;
-- 1: msg: CREATE SEQUENCE 1
-- 2: error 42P07: duplicate sequence: "test".PUBLIC.S is a temporary object of another connection
-- 2: msg: CREATE SEQUENCE 1
-- 2: COL1: 1
-- 1: COL1: 5
-- 1: msg: DROP SEQUENCE 1
-- 1: error 42P07: duplicate sequence: "test".PUBLIC.S is a temporary object of another connection
-- 2: msg: DROP SEQUENCE 1
-- 2: msg: CREATE SEQUENCE 1

-- # A different connection can use the name after a ROLLBACK or a ROLLBACK TO
-- # SAVEPOINT removes the temporary sequence.
/* extensions V106-02 */
/* connection 1 */
START TRANSACTION;
CREATE TEMPORARY SEQUENCE s;
ROLLBACK;
/* connection 2 */
CREATE SEQUENCE s;
/* connection 1 */
START TRANSACTION;
SAVEPOINT a;
CREATE TEMPORARY SEQUENCE s2;
ROLLBACK TO SAVEPOINT a;
COMMIT;
/* connection 2 */
CREATE SEQUENCE s2;
-- 1: msg: START TRANSACTION
-- 1: msg: CREATE SEQUENCE 1
-- 1: msg: ROLLBACK
-- 2: msg: CREATE SEQUENCE 1
-- 1: msg: START TRANSACTION
-- 1: msg: SAVEPOINT
-- 1: msg: CREATE SEQUENCE 1
-- 1: msg: ROLLBACK
-- 1: msg: COMMIT
-- 2: msg: CREATE SEQUENCE 1

-- # A different connection cannot use the name after a ROLLBACK or a ROLLBACK TO
-- # SAVEPOINT restores the temporary sequence.
/* extensions V106-02 V107-01 V201-01 */
/* connection 1 */
CREATE TEMPORARY SEQUENCE s START WITH 5;
START TRANSACTION;
DROP SEQUENCE s;
ROLLBACK;
/* connection 2 */
CREATE SEQUENCE s;
/* connection 1 */
START TRANSACTION;
SAVEPOINT a;
DROP SEQUENCE s;
ROLLBACK TO SAVEPOINT a;
COMMIT;
/* connection 2 */
CREATE SEQUENCE s;
/* connection 1 */
SELECT NEXT VALUE FOR s;
-- 1: msg: CREATE SEQUENCE 1
-- 1: msg: START TRANSACTION
-- 1: msg: DROP SEQUENCE 1
-- 1: msg: ROLLBACK
-- 2: error 42P07: duplicate sequence: "test".PUBLIC.S is a temporary object of another connection
-- 1: msg: START TRANSACTION
-- 1: msg: SAVEPOINT
-- 1: msg: DROP SEQUENCE 1
-- 1: msg: ROLLBACK
-- 1: msg: COMMIT
-- 2: error 42P07: duplicate sequence: "test".PUBLIC.S is a temporary object of another connection
-- 1: COL1: 5

-- # A transaction cannot create a temporary sequence while a different transaction
-- # creates a permanent sequence with the name.
/* extensions V106-02 */
/* connection 1 */
START TRANSACTION;
CREATE SEQUENCE s;
/* connection 2 */
CREATE TEMPORARY SEQUENCE s;
/* connection 1 */
ROLLBACK;
/* connection 2 */
CREATE TEMPORARY SEQUENCE s;
-- 1: msg: START TRANSACTION
-- 1: msg: CREATE SEQUENCE 1
-- 2: error 40001: serialization failure: another connection has a transaction that must finish first
-- 1: msg: ROLLBACK
-- 2: msg: CREATE SEQUENCE 1

-- # At READ COMMITTED, only the name of the sequence that the different transaction
-- # creates is an error.
/* extensions V106-02 V201-01 */
/* connection 1 */
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
CREATE SEQUENCE s;
/* connection 2 */
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
CREATE TEMPORARY SEQUENCE s;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
CREATE TEMPORARY SEQUENCE s2;
/* connection 1 */
COMMIT;
/* connection 2 */
SELECT NEXT VALUE FOR s2;
CREATE TEMPORARY SEQUENCE s;
-- 1: msg: START TRANSACTION
-- 1: msg: CREATE SEQUENCE 1
-- 2: msg: SET TRANSACTION
-- 2: error 40001: serialization failure: avoiding concurrent write on "test".PUBLIC.S
-- 2: msg: SET TRANSACTION
-- 2: msg: CREATE SEQUENCE 1
-- 1: msg: COMMIT
-- 2: COL1: 1
-- 2: error 42P07: duplicate sequence: "test".PUBLIC.S

-- # The flagger.
/* extensions V106-02 */
/* flags */
CREATE TEMPORARY SEQUENCE s;
-- #flags T176, V106-02
-- msg: CREATE SEQUENCE 1
