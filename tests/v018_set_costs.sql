-- # SET COSTS is a vsql extension (V018-01). It changes the weights of the
-- # costs of the current catalog (VSQL.COSTS, V604-01), which ACTUAL_COST of
-- # VSQL.LAST_EXPLAIN uses.
/* setup */
CREATE TABLE t (id INT PRIMARY KEY, x INT);
INSERT INTO t (id, x) VALUES (1, 10), (2, 20), (3, 30);

-- # A new catalog has the default weights.
/* flags */
SELECT name, weight = default_weight AS is_default, source, changed_at IS NOT NULL AS changed FROM vsql.costs;
-- #flags T031, V604-01
-- NAME: ROW IS_DEFAULT: TRUE SOURCE: DEFAULT CHANGED: TRUE
-- NAME: LOOP IS_DEFAULT: TRUE SOURCE: DEFAULT CHANGED: TRUE
-- NAME: ROW_READ IS_DEFAULT: TRUE SOURCE: DEFAULT CHANGED: TRUE
-- NAME: PAGE_READ IS_DEFAULT: TRUE SOURCE: DEFAULT CHANGED: TRUE
-- NAME: EVALUATION IS_DEFAULT: TRUE SOURCE: DEFAULT CHANGED: TRUE
-- NAME: HASH_PROBE IS_DEFAULT: TRUE SOURCE: DEFAULT CHANGED: TRUE
-- NAME: SORT_COMPARISON IS_DEFAULT: TRUE SOURCE: DEFAULT CHANGED: TRUE

/* extensions V018-01 */
/* flags */
SET COSTS PAGE_READ TO 25;
-- #flags V018-01
-- msg: SET COSTS 1

-- # One <ref> can have more than one name, and the statement can have more
-- # than one <ref>. The names are in any case.
/* extensions V018-01 */
SET COSTS hash_probe, Evaluation TO 2.5, row TO 3, SORT_COMPARISON TO 0;
SELECT name, weight, source FROM vsql.costs WHERE source = 'SET';
-- msg: SET COSTS 4
-- NAME: ROW WEIGHT: 3e0 SOURCE: SET
-- NAME: EVALUATION WEIGHT: 2.5e0 SOURCE: SET
-- NAME: HASH_PROBE WEIGHT: 2.5e0 SOURCE: SET
-- NAME: SORT_COMPARISON WEIGHT: 0e0 SOURCE: SET

-- # The <ref>s are in order, so a later one changes a weight again.
/* extensions V018-01 */
SET COSTS ALL TO DEFAULT, LOOP TO 7, LOOP TO 8, PAGE_READ TO 1e2;
SELECT name, weight, source FROM vsql.costs WHERE source <> 'DEFAULT';
-- msg: SET COSTS 7
-- NAME: LOOP WEIGHT: 8e0 SOURCE: SET
-- NAME: PAGE_READ WEIGHT: 100e0 SOURCE: SET

-- # DEFAULT puts back the weight that vsql has.
/* extensions V018-01 */
SET COSTS LOOP, PAGE_READ TO 9;
SET COSTS PAGE_READ TO DEFAULT;
SELECT name, weight = default_weight AS is_default, source FROM vsql.costs WHERE name IN ('LOOP', 'PAGE_READ');
-- msg: SET COSTS 2
-- msg: SET COSTS 1
-- NAME: LOOP IS_DEFAULT: FALSE SOURCE: SET
-- NAME: PAGE_READ IS_DEFAULT: TRUE SOURCE: DEFAULT

-- # The value can be a parameter, of any numeric type.
/* extensions V018-01 */
/* params 4.5 */
SET COSTS PAGE_READ TO ?;
SELECT weight FROM vsql.costs WHERE name = 'PAGE_READ';
-- #params SET COSTS PAGE_READ TO 4.5e0
-- msg: SET COSTS 1
-- WEIGHT: 4.5e0

/* extensions V018-01 */
/* params NULL REAL */
SET COSTS PAGE_READ TO ?;
-- #params SET COSTS PAGE_READ TO CAST(NULL AS REAL)
-- error 22004: null value not allowed: a weight of SET COSTS cannot be NULL

-- # A weight cannot be negative, and ROW_READ is always 1, because the other
-- # weights are relative to it. So ALL can only be DEFAULT or CALIBRATED. An
-- # error changes nothing.
/* extensions V018-01 */
SET COSTS PAGE_READ TO 5, LOOP TO -1;
SET COSTS ROW_READ TO 2;
SET COSTS PAGE_READ, ROW_READ TO 2;
SET COSTS ALL TO 2;
SET COSTS ROW_READ TO DEFAULT;
SELECT name, weight, source FROM vsql.costs WHERE source <> 'DEFAULT' OR name = 'ROW_READ';
-- error 22023: invalid parameter value: a weight of SET COSTS cannot be negative: -1.0
-- error 22023: invalid parameter value: ROW_READ can only be set to DEFAULT or CALIBRATED
-- error 22023: invalid parameter value: ROW_READ can only be set to DEFAULT or CALIBRATED
-- error 22023: invalid parameter value: ALL can only be set to DEFAULT or CALIBRATED
-- msg: SET COSTS 1
-- NAME: ROW_READ WEIGHT: 1e0 SOURCE: DEFAULT

/* extensions V018-01 */
SET COSTS PAGES_READ TO 1;
SET COSTS "PAGE_READ" TO 1;
SET COSTS PAGE_READ TO 'a';
SET COSTS PAGE_READ TO NULL;
SET COSTS PAGE_READ 1;
SET COSTS PAGE_READ TO 1,;
SET COSTS;
-- error 22023: invalid parameter value: unknown cost: PAGES_READ
-- error 22023: invalid parameter value: unknown cost: "PAGE_READ"
-- error 42804: data type mismatch for SET COSTS: expected number but got CHARACTER(1)
-- error 42601: syntax error: unexpected NULL at line 1, column 24 near "COSTS PAGE_READ TO NULL"
-- error 42601: syntax error: unexpected number at line 1, column 21 near "SET COSTS PAGE_READ 1", expecting "," or TO
-- error 42601: syntax error: unexpected end of statement at line 1, column 26 near "PAGE_READ TO 1,"; hint: remove the "," at the end
-- error 42601: syntax error: unexpected end of statement at line 1, column 10 near "SET COSTS"

-- # It's part of the transaction, so ROLLBACK undoes it.
/* extensions V018-01 */
START TRANSACTION;
SET COSTS PAGE_READ TO 50;
SELECT weight FROM vsql.costs WHERE name = 'PAGE_READ';
ROLLBACK;
SELECT source FROM vsql.costs WHERE name = 'PAGE_READ';
-- msg: START TRANSACTION
-- msg: SET COSTS 1
-- WEIGHT: 50e0
-- msg: ROLLBACK
-- SOURCE: DEFAULT

-- # It changes the database, so it can't be in a READ ONLY transaction.
/* extensions V018-01 */
START TRANSACTION READ ONLY;
SET COSTS PAGE_READ TO 50;
ROLLBACK;
-- msg: START TRANSACTION
-- error 25006: read-only sql transaction: cannot execute SET COSTS
-- msg: ROLLBACK

/* extensions V018-01 */
EXPLAIN SET COSTS PAGE_READ TO 50;
-- error 42601: syntax error: Cannot EXPLAIN SET COSTS

-- # ACTUAL_COST uses the weights of the catalog.
/* extensions V018-01 */
SET COSTS ROW TO 0, LOOP TO 0, PAGE_READ TO 0, EVALUATION TO 0, HASH_PROBE TO 0, SORT_COMPARISON TO 0;
SELECT x FROM t;
SELECT step, actual_rows_read, actual_cost FROM vsql.last_explain;
SET COSTS ROW TO 10;
SELECT x FROM t;
SELECT step, actual_rows, actual_rows_read, actual_cost FROM vsql.last_explain;
-- msg: SET COSTS 6
-- X: 10
-- X: 20
-- X: 30
-- STEP: 1 ACTUAL_ROWS_READ: 3 ACTUAL_COST: 3e0
-- STEP: 2 ACTUAL_ROWS_READ: 0 ACTUAL_COST: 0e0
-- msg: SET COSTS 1
-- X: 10
-- X: 20
-- X: 30
-- STEP: 1 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 3 ACTUAL_COST: 33e0
-- STEP: 2 ACTUAL_ROWS: 3 ACTUAL_ROWS_READ: 0 ACTUAL_COST: 30e0

-- # Two connections cannot change a weight at the same time.
/* extensions V018-01 */
/* connection 1 */
START TRANSACTION ISOLATION LEVEL READ COMMITTED;
SET COSTS PAGE_READ TO 3;
/* connection 2 */
SET COSTS PAGE_READ TO 4;
/* connection 1 */
COMMIT;
SELECT weight FROM vsql.costs WHERE name = 'PAGE_READ';
-- 1: msg: START TRANSACTION
-- 1: msg: SET COSTS 1
-- 2: error 40001: serialization failure: avoiding concurrent write on cost PAGE_READ
-- 1: msg: COMMIT
-- 1: WEIGHT: 3e0

-- # CALIBRATED measures the weights on this computer (the calibration_size
-- # fault makes it fast enough for a test). ROW_READ is still 1.
-- # VSQL.LAST_CALIBRATION (V604-02) has the steps that it measured.
/* extensions V018-01 */
/* flags */
/* fault calibration_size */
SET COSTS ALL TO CALIBRATED;
SELECT name, weight >= 0 AS ok, source FROM vsql.costs;
SELECT COUNT(*) > 0 AS steps, MIN(actual_time) > 0 AS times, MIN(predicted_time) >= 0 AS predicted FROM vsql.last_calibration;
-- #flags V018-01
-- msg: SET COSTS 7
-- #flags T031, V604-01
-- NAME: ROW OK: TRUE SOURCE: CALIBRATED
-- NAME: LOOP OK: TRUE SOURCE: CALIBRATED
-- NAME: ROW_READ OK: TRUE SOURCE: CALIBRATED
-- NAME: PAGE_READ OK: TRUE SOURCE: CALIBRATED
-- NAME: EVALUATION OK: TRUE SOURCE: CALIBRATED
-- NAME: HASH_PROBE OK: TRUE SOURCE: CALIBRATED
-- NAME: SORT_COMPARISON OK: TRUE SOURCE: CALIBRATED
-- #flags T031, V604-02
-- STEPS: TRUE TIMES: TRUE PREDICTED: TRUE

/* extensions V018-01 */
/* fault calibration_size */
SET COSTS ALL TO DEFAULT, PAGE_READ TO CALIBRATED;
SELECT name, source FROM vsql.costs WHERE source <> 'DEFAULT';
SELECT weight FROM vsql.costs WHERE name = 'ROW_READ';
-- msg: SET COSTS 7
-- NAME: PAGE_READ SOURCE: CALIBRATED
-- WEIGHT: 1e0

-- # If no step took long enough to time, the weights cannot be found.
/* extensions V018-01 */
/* fault calibration_size */
/* fault calibration_time */
SET COSTS PAGE_READ TO CALIBRATED;
-- error XX000: cannot calibrate the costs, because the time of a row read is not known
