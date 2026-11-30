SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
-- msg: SET TRANSACTION
-- msg: SET TRANSACTION
-- msg: SET TRANSACTION
-- msg: SET TRANSACTION

START TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
COMMIT;
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
COMMIT;
START TRANSACTION ISOLATION LEVEL REPEATABLE READ;
COMMIT;
START TRANSACTION ISOLATION LEVEL SERIALIZABLE;
COMMIT;
-- msg: START TRANSACTION
-- msg: COMMIT
-- msg: START TRANSACTION
-- msg: COMMIT
-- msg: START TRANSACTION
-- msg: COMMIT
-- msg: START TRANSACTION
-- msg: COMMIT

EXPLAIN SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
EXPLAIN START TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SET TRANSACTION ISOLATION LEVEL;
SET TRANSACTION ISOLATION LEVEL READ;
SET TRANSACTION ISOLATION SERIALIZABLE;
SET TRANSACTION SERIALIZABLE;
SET TRANSACTION ISOLATION LEVEL REPEATABLE;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE READ ONLY;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE,;
START TRANSACTION ISOLATION LEVEL SNAPSHOT;
-- error 42601: syntax error: Cannot EXPLAIN SET TRANSACTION
-- error 42601: syntax error: Cannot EXPLAIN START TRANSACTION
-- error 42601: syntax error: unexpected end of statement at line 1, column 32 near "SET TRANSACTION ISOLATION LEVEL", expecting SERIALIZABLE or REPEATABLE or READ
-- error 42601: syntax error: unexpected end of statement at line 1, column 37 near "TRANSACTION ISOLATION LEVEL READ", expecting UNCOMMITTED or COMMITTED
-- error 42601: syntax error: unexpected SERIALIZABLE at line 1, column 27 near "SET TRANSACTION ISOLATION SERIALIZABLE", expecting LEVEL
-- error 42601: syntax error: unexpected SERIALIZABLE at line 1, column 17 near "SET TRANSACTION SERIALIZABLE", expecting ISOLATION or DIAGNOSTICS or READ
-- error 42601: syntax error: unexpected end of statement at line 1, column 43 near "TRANSACTION ISOLATION LEVEL REPEATABLE", expecting READ
-- error 42601: syntax error: unexpected READ at line 1, column 46 near "ISOLATION LEVEL SERIALIZABLE READ ONLY"
-- error 42601: syntax error: unexpected end of statement at line 1, column 46 near "ISOLATION LEVEL SERIALIZABLE,", expecting ISOLATION or DIAGNOSTICS or READ; hint: remove the "," at the end
-- error 42601: syntax error: unexpected identifier at line 1, column 35 near "TRANSACTION ISOLATION LEVEL SNAPSHOT", expecting SERIALIZABLE or REPEATABLE or READ

-- # Several modes are separated by commas, in any order.
CREATE TABLE t (x INT);
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE, READ ONLY;
INSERT INTO t (x) VALUES (1);
SET TRANSACTION READ ONLY, ISOLATION LEVEL REPEATABLE READ;
INSERT INTO t (x) VALUES (2);
START TRANSACTION ISOLATION LEVEL READ COMMITTED, READ ONLY;
INSERT INTO t (x) VALUES (3);
COMMIT;
START TRANSACTION READ WRITE, ISOLATION LEVEL SERIALIZABLE;
INSERT INTO t (x) VALUES (4);
COMMIT;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: SET TRANSACTION
-- error 25006: read-only sql transaction: cannot execute INSERT
-- msg: SET TRANSACTION
-- error 25006: read-only sql transaction: cannot execute INSERT
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute INSERT
-- msg: COMMIT
-- msg: START TRANSACTION
-- msg: INSERT 1
-- msg: COMMIT
-- X: 4

-- # Each kind of mode can only be given once (17.3, Syntax Rule 2), even if
-- # it's the same.
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE, ISOLATION LEVEL READ COMMITTED;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE, ISOLATION LEVEL SERIALIZABLE;
SET TRANSACTION READ ONLY, ISOLATION LEVEL SERIALIZABLE, READ WRITE;
SET TRANSACTION READ ONLY, READ ONLY;
START TRANSACTION ISOLATION LEVEL READ COMMITTED, ISOLATION LEVEL REPEATABLE READ;
START TRANSACTION READ WRITE, READ ONLY;
COMMIT;
-- error 42601: syntax error: isolation level is specified more than once
-- error 42601: syntax error: isolation level is specified more than once
-- error 42601: syntax error: transaction access mode is specified more than once
-- error 42601: syntax error: transaction access mode is specified more than once
-- error 42601: syntax error: isolation level is specified more than once
-- error 42601: syntax error: transaction access mode is specified more than once
-- msg: COMMIT

-- # READ UNCOMMITTED is READ ONLY, unless it says otherwise (17.3, Syntax Rule
-- # 5a). READ WRITE isn't allowed with it (Syntax Rule 4).
CREATE TABLE t (x INT);
START TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT * FROM t;
INSERT INTO t (x) VALUES (1);
COMMIT;
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
INSERT INTO t (x) VALUES (2);
START TRANSACTION ISOLATION LEVEL READ UNCOMMITTED, READ ONLY;
INSERT INTO t (x) VALUES (3);
COMMIT;
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED, READ WRITE;
SET TRANSACTION READ WRITE, ISOLATION LEVEL READ UNCOMMITTED;
START TRANSACTION ISOLATION LEVEL READ UNCOMMITTED, READ WRITE;
INSERT INTO t (x) VALUES (4);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute INSERT
-- msg: COMMIT
-- msg: SET TRANSACTION
-- error 25006: read-only sql transaction: cannot execute INSERT
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute INSERT
-- msg: COMMIT
-- error 42601: syntax error: READ WRITE cannot be used with READ UNCOMMITTED
-- error 42601: syntax error: READ WRITE cannot be used with READ UNCOMMITTED
-- error 42601: syntax error: READ WRITE cannot be used with READ UNCOMMITTED
-- msg: INSERT 1
-- X: 4

-- # The other isolation levels are READ WRITE by default.
CREATE TABLE t (x INT);
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
INSERT INTO t (x) VALUES (1);
COMMIT;
START TRANSACTION ISOLATION LEVEL REPEATABLE READ;
INSERT INTO t (x) VALUES (2);
COMMIT;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
INSERT INTO t (x) VALUES (3);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: START TRANSACTION
-- msg: INSERT 1
-- msg: COMMIT
-- msg: START TRANSACTION
-- msg: INSERT 1
-- msg: COMMIT
-- msg: SET TRANSACTION
-- msg: INSERT 1
-- X: 1
-- X: 2
-- X: 3

-- # The modes are checked before whether a transaction is active.
START TRANSACTION;
SET TRANSACTION READ ONLY, READ WRITE;
START TRANSACTION ISOLATION LEVEL READ UNCOMMITTED, READ WRITE;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
START TRANSACTION ISOLATION LEVEL SERIALIZABLE;
COMMIT;
-- msg: START TRANSACTION
-- error 42601: syntax error: transaction access mode is specified more than once
-- error 42601: syntax error: READ WRITE cannot be used with READ UNCOMMITTED
-- error 25001: invalid transaction state: active sql transaction
-- error 25001: invalid transaction state: active sql transaction
-- msg: COMMIT

-- # A SET TRANSACTION that fails doesn't replace the previous one.
CREATE TABLE t (x INT);
SET TRANSACTION READ ONLY;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE, ISOLATION LEVEL READ COMMITTED;
INSERT INTO t (x) VALUES (1);
INSERT INTO t (x) VALUES (2);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: SET TRANSACTION
-- error 42601: syntax error: isolation level is specified more than once
-- error 25006: read-only sql transaction: cannot execute INSERT
-- msg: INSERT 1
-- X: 2

-- # START TRANSACTION with characteristics replaces all of the ones from SET
-- # TRANSACTION, and the ones it doesn't give have their defaults.
CREATE TABLE t (x INT);
SET TRANSACTION READ ONLY;
START TRANSACTION ISOLATION LEVEL SERIALIZABLE;
INSERT INTO t (x) VALUES (1);
COMMIT;
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
INSERT INTO t (x) VALUES (2);
COMMIT;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: SET TRANSACTION
-- msg: START TRANSACTION
-- msg: INSERT 1
-- msg: COMMIT
-- msg: SET TRANSACTION
-- msg: START TRANSACTION
-- msg: INSERT 1
-- msg: COMMIT
-- X: 1
-- X: 2

-- # START TRANSACTION without characteristics doesn't use the ones from SET
-- # TRANSACTION (17.1, NOTE 710), so it isn't READ ONLY.
CREATE TABLE t (x INT);
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
START TRANSACTION;
INSERT INTO t (x) VALUES (1);
COMMIT;
-- msg: CREATE TABLE 1
-- msg: SET TRANSACTION
-- msg: START TRANSACTION
-- msg: INSERT 1
-- msg: COMMIT

-- # The keywords are not reserved, so they can still be used as names.
CREATE TABLE isolation (level INT, serializable INT, repeatable INT, committed INT, uncommitted INT);
INSERT INTO isolation (level, serializable, repeatable, committed, uncommitted) VALUES (1, 2, 3, 4, 5);
SELECT * FROM isolation;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- LEVEL: 1 SERIALIZABLE: 2 REPEATABLE: 3 COMMITTED: 4 UNCOMMITTED: 5

-- # A holdable cursor that's still open needs the same isolation level
-- # (17.2, General Rule 1.a.ii).
/* extensions V108-01 V109-01 V111-01 */
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
DECLARE c CURSOR WITH HOLD FOR VALUES 1;
OPEN c;
COMMIT;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
START TRANSACTION ISOLATION LEVEL SERIALIZABLE;
CLOSE c;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
-- msg: START TRANSACTION
-- msg: DECLARE CURSOR
-- msg: OPEN
-- msg: COMMIT
-- msg: SET TRANSACTION
-- error 25008: invalid transaction state: held cursor requires same isolation level
-- error 25008: invalid transaction state: held cursor requires same isolation level
-- msg: CLOSE
-- msg: SET TRANSACTION

-- # The isolation level is checked for a held cursor when it isn't given, which
-- # is the enduring one for START TRANSACTION without characteristics (17.1,
-- # General Rule 2.a) or SERIALIZABLE (17.3, Syntax Rule 3). It's compared with
-- # the isolation level of the transaction that opened the cursor, not the one
-- # in between.
/* extensions V108-01 V109-01 V110-01 */
CREATE TABLE hc (a INT);
INSERT INTO hc VALUES (1), (2);
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
DECLARE c CURSOR WITH HOLD FOR SELECT a FROM hc;
OPEN c;
COMMIT;
START TRANSACTION READ ONLY;
START TRANSACTION;
SET TRANSACTION DIAGNOSTICS SIZE 5;
FETCH c;
START TRANSACTION ISOLATION LEVEL SERIALIZABLE;
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
FETCH c;
COMMIT;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: START TRANSACTION
-- msg: DECLARE CURSOR
-- msg: OPEN
-- msg: COMMIT
-- error 25008: invalid transaction state: held cursor requires same isolation level
-- error 25008: invalid transaction state: held cursor requires same isolation level
-- error 25008: invalid transaction state: held cursor requires same isolation level
-- A: 1
-- error 25008: invalid transaction state: held cursor requires same isolation level
-- msg: START TRANSACTION
-- A: 2
-- msg: COMMIT

-- # The enduring isolation level is used when START TRANSACTION doesn't give one.
/* extensions V108-01 V109-01 */
START TRANSACTION;
DECLARE c CURSOR WITH HOLD FOR VALUES 1;
OPEN c;
COMMIT;
SET SESSION CHARACTERISTICS AS TRANSACTION ISOLATION LEVEL READ COMMITTED;
START TRANSACTION;
START TRANSACTION ISOLATION LEVEL SERIALIZABLE;
COMMIT;
-- msg: START TRANSACTION
-- msg: DECLARE CURSOR
-- msg: OPEN
-- msg: COMMIT
-- msg: SET SESSION CHARACTERISTICS
-- error 25008: invalid transaction state: held cursor requires same isolation level
-- msg: START TRANSACTION
-- msg: COMMIT
