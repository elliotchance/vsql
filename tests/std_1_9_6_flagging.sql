-- # SQL Flagger (Part 1, 9.6): each statement is flagged with the features
-- # outside of Core SQL that it uses (PreparedStmt.features()), see the "flags"
-- # directive.
/* setup */
CREATE TABLE t (x INT NOT NULL, y VARCHAR(10), b BOOLEAN, d DATE);
INSERT INTO t (x, y, b, d) VALUES (1, 'a', TRUE, DATE '2026-10-28');

/* define seq */
CREATE SEQUENCE seq;

-- # Queries that only use Core SQL aren't flagged, however many Core features
-- # they combine. A set function of a column is Core, with or without ALL or
-- # DISTINCT, except for COUNT without DISTINCT (see below).
/* flags */
SELECT x FROM t;
-- flags:
-- X: 1

/* flags */
SELECT x FROM t WHERE x = 1;
-- flags:
-- X: 1

/* flags */
SELECT x, y FROM t WHERE y LIKE 'a%' ESCAPE '\';
-- flags:
-- X: 1 Y: a

/* flags */
SELECT COUNT(*), COUNT(DISTINCT x), SUM(x), AVG(ALL x) FROM t;
-- flags:
-- COL1: 1 COL2: 1 COL3: 1 COL4: 1.0000000000000000

/* flags */
SELECT x FROM t WHERE x IN (1, 2) AND x BETWEEN 1 AND 2 AND y IS NOT NULL;
-- flags:
-- X: 1

/* flags */
SELECT x FROM t WHERE EXISTS (SELECT * FROM t) AND x = ANY (SELECT x FROM t);
-- flags:
-- X: 1

/* flags */
SELECT t.* FROM t AS u (a, b2, c, e) JOIN t ON u.a = t.x ORDER BY x DESC;
-- flags:
-- X: 1 Y: a B: TRUE D: 2026-10-28

/* flags */
SELECT x FROM t GROUP BY x HAVING COUNT(*) > 0 UNION ALL SELECT x FROM t;
-- flags:
-- X: 1
-- X: 1

/* flags */
SELECT x FROM t EXCEPT SELECT x FROM t;
-- flags:

/* flags */
SELECT CASE WHEN x = 1 THEN 'a' ELSE NULLIF(y, 'b') END FROM t;
-- flags:
-- COL1: a

/* flags */
SELECT UPPER(y) || TRIM(y), CHAR_LENGTH(y), POSITION('a' IN y), SUBSTRING(y FROM 1 FOR 2) FROM t;
-- flags:
-- COL1: Aa COL2: 1 COL3: 1 COL4: a

/* flags */
SELECT CAST(x AS SMALLINT), CURRENT_DATE, LOCALTIME, LOCALTIMESTAMP FROM t;
-- flags:
-- COL1: 1 COL2: 2022-07-04 COL3: 14:05:03 COL4: 2022-07-04T14:05:03.120056

-- # The Core data change and transaction statements aren't flagged either.
-- # Flagging only looks at the syntax, so the flags are the same when nothing
-- # is found or the statement fails. Each test starts again from the setup, so
-- # the row where x = 2 isn't there, and COMMIT and ROLLBACK aren't in a
-- # transaction.
/* flags */
INSERT INTO t (x, y) VALUES (2, 'b');
-- flags:
-- msg: INSERT 1

/* flags */
UPDATE t SET y = 'c' WHERE x = 2;
-- flags:
-- warning 02000: no data
-- msg: UPDATE 0

/* flags */
DELETE FROM t WHERE x = 2;
-- flags:
-- warning 02000: no data
-- msg: DELETE 0

/* flags */
COMMIT;
-- flags:
-- msg: COMMIT

/* flags */
ROLLBACK WORK;
-- flags:
-- msg: ROLLBACK

-- # EXPLAIN is a vsql extension (V001), flagged by the kind of statement that's
-- # explained, along with the features of that statement (VALUES needs F641 and
-- # F661). EXPLAIN COMMIT is a syntax error, so it has no flags.
/* extensions V001-01 */
/* flags */
EXPLAIN VALUES 1;
-- flags: F641, F661, V001-01
-- EXPLAIN: VALUES (COL1 INTEGER) = ROW(1)

/* extensions V001-02 */
/* flags */
EXPLAIN DELETE FROM t WHERE x = 1;
-- flags: V001-02
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (X INTEGER NOT NULL, Y CHARACTER VARYING(10), B BOOLEAN, D DATE)
-- EXPLAIN: WHERE X = 1

/* extensions V001-03 */
/* flags */
EXPLAIN UPDATE t SET x = 2;
-- flags: V001-03
-- EXPLAIN: TABLE ":memory:".PUBLIC.T (X INTEGER NOT NULL, Y CHARACTER VARYING(10), B BOOLEAN, D DATE)

/* extensions V001-04 */
/* flags */
EXPLAIN MERGE INTO t USING t AS u ON t.x = u.x WHEN MATCHED THEN UPDATE SET x = 2;
-- flags: F312, V001-04
-- EXPLAIN: $1:
-- EXPLAIN:   U:
-- EXPLAIN:     TABLE ":memory:".PUBLIC.T (X INTEGER NOT NULL, Y CHARACTER VARYING(10), B BOOLEAN, D DATE)
-- EXPLAIN:   TABLE U (X INTEGER NOT NULL, Y CHARACTER VARYING(10), B BOOLEAN, D DATE)
-- EXPLAIN: $2:
-- EXPLAIN:   TABLE ":memory:".PUBLIC.T (X INTEGER NOT NULL, Y CHARACTER VARYING(10), B BOOLEAN, D DATE)
-- EXPLAIN: LEFT JOIN ON T.X = U.X (U.X INTEGER NOT NULL, U.Y CHARACTER VARYING(10), U.B BOOLEAN, U.D DATE, ":memory:".PUBLIC.T.X INTEGER, ":memory:".PUBLIC.T.Y CHARACTER VARYING(10), ":memory:".PUBLIC.T.B BOOLEAN, ":memory:".PUBLIC.T.D DATE)

/* flags */
EXPLAIN COMMIT;
-- flags:
-- error 42601: syntax error: Cannot EXPLAIN COMMIT

-- # Predicates outside of Core SQL: boolean literals (T031), IS TRUE (F571),
-- # SYMMETRIC (T461), SIMILAR TO (T141), an IN list item that isn't a literal
-- # (F561), a LIKE operand that isn't a column or a pattern or escape that
-- # isn't a literal (F281), and EXISTS of more than one column (T501).
/* flags */
SELECT TRUE, FALSE, UNKNOWN, x = 1 FROM t;
-- flags: T031
-- COL1: TRUE COL2: FALSE COL3: UNKNOWN COL4: TRUE

/* flags */
SELECT x FROM t WHERE (x = 1) IS TRUE;
-- flags: F571
-- X: 1

/* flags */
SELECT x FROM t WHERE x BETWEEN SYMMETRIC 2 AND 1;
-- flags: T461
-- X: 1

/* flags */
SELECT x FROM t WHERE y SIMILAR TO 'a';
-- flags: T141
-- X: 1

/* flags */
SELECT SUBSTRING(y SIMILAR '#"a#"' ESCAPE '#') FROM t;
-- flags: T581
-- COL1: a

/* flags */
SELECT x FROM t WHERE x IN (1, x + 1);
-- flags: F561
-- X: 1

/* flags */
SELECT x FROM t WHERE y || 'b' LIKE 'ab';
-- flags: F281
-- X: 1

/* flags */
SELECT x FROM t WHERE y LIKE y;
-- flags: F281
-- X: 1

/* flags */
SELECT x FROM t WHERE y LIKE 'a' ESCAPE y;
-- flags: F281
-- error 22025: invalid escape sequence

/* flags */
SELECT x FROM t WHERE EXISTS (SELECT x, y FROM t);
-- flags: T501
-- X: 1

-- # COUNT of a value needs F441 unless it's DISTINCT, even though SUM and AVG
-- # don't (Part 2, 10.9, Conformance Rules, 4). DISTINCT of anything but a
-- # column needs F561 (Part 2, 10.9, Conformance Rules, 3), and FILTER needs
-- # T612.
/* flags */
SELECT COUNT(x), COUNT(ALL x), COUNT(DISTINCT x + 1) FROM t;
-- flags: F441, F561
-- COL1: 1 COL2: 1 COL3: 1

/* flags */
SELECT COUNT(*) FILTER (WHERE x > 0), SUM(x) FILTER (WHERE x > 0) FROM t;
-- flags: T612
-- COL1: 1 COL2: 1

-- # Numeric functions outside of Core SQL. Each one is flagged with its own
-- # feature, so a statement can have several.
/* flags */
SELECT WIDTH_BUCKET(x, 0, 10, 5) FROM t;
-- flags: T612
-- COL1: 1

/* flags */
SELECT LISTAGG(y, ',') WITHIN GROUP (ORDER BY 1) FROM t;
-- flags: T625
-- COL1: a

/* flags */
SELECT LISTAGG(DISTINCT y, ',' ON OVERFLOW TRUNCATE WITH COUNT) WITHIN GROUP (ORDER BY y) FILTER (WHERE x > 0) FROM t;
-- flags: T612, T625
-- COL1: a

/* flags */
SELECT RANK(1) WITHIN GROUP (ORDER BY x), PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY x) FROM t;
-- flags: T612
-- COL1: 1 COL2: 1e0

/* flags */
SELECT ABS(x), MOD(x, 2), SIN(x), LOG10(x), LN(x), EXP(x), POWER(x, 2), SQRT(x), FLOOR(x), CEILING(x) FROM t;
-- flags: T441, T621, T622, T624
-- COL1: 1 COL2: 1 COL3: 0.841470984808e0 COL4: 0e0 COL5: 0e0 COL6: 2.718281828459e0 COL7: 1e0 COL8: 1e0 COL9: 1 COL10: 1

-- # A time zone needs F411 and a fraction of a second in a TIME needs F555
-- # (Part 2, 5.3, Conformance Rules, 3 and 7), but a TIMESTAMP can have up to 6
-- # digits of fraction in Core SQL. CURRENT_CATALOG, CURRENT_SCHEMA, USING
-- # CHARACTERS and sequences have their own features.
/* flags */
SELECT LOG(2, x) FROM t;
-- flags: T623
-- COL1: 0e0

/* flags */
SELECT SUBSTRING(y FROM 1 USING CHARACTERS), CURRENT_TIME, CURRENT_TIMESTAMP(3), LOCALTIME(2), LOCALTIMESTAMP(3) FROM t;
-- flags: F411, F555, T061
-- COL1: a COL2: 14:05:03+0500 COL3: 2022-07-04T14:05:03.120+0500 COL4: 14:05:03.12 COL5: 2022-07-04T14:05:03.120

/* include seq */
/* flags */
SELECT CURRENT_CATALOG, CURRENT_SCHEMA, NEXT VALUE FOR seq FROM t;
-- flags: F762, F763, T176
-- COL1: :memory: COL2: PUBLIC COL3: 1

/* flags */
SELECT TIME '12:00:00.5', TIME '12:00:00+05:00', TIMESTAMP '2026-10-28 12:00:00.123' FROM t;
-- flags: F411, F555
-- COL1: 12:00:00.5 COL2: 12:00:00+0500 COL3: 2026-10-28T12:00:00.123

-- # EXTRACT needs F052, and a time zone field needs F411 as well (Part 2,
-- # 6.31, Conformance Rules, 3 and 4).
/* flags */
SELECT EXTRACT(YEAR FROM d) FROM t;
-- flags: F052
-- COL1: 2026

/* flags */
SELECT EXTRACT(TIMEZONE_HOUR FROM TIMESTAMP '2026-10-28 12:00:00+05:00') FROM t;
-- flags: F052, F411
-- COL1: 5

-- # The flags come from the syntax, so a CAST to BIGINT (T071) or BOOLEAN
-- # (T031) is flagged even though an INTEGER can't be cast to a BOOLEAN.
/* flags */
SELECT CAST(x AS BIGINT), CAST(x AS BOOLEAN), CAST(d AS TIMESTAMP(3) WITH TIME ZONE), CAST(d AS TIME(1)) FROM t;
-- flags: F411, F555, T031, T071
-- error 42846: cannot coerce INTEGER to BOOLEAN

-- # A WITH needs T121 (Part 2, 7.17, Conformance Rules, 1), and its queries are
-- # subqueries. Reading one isn't a derived table.
/* flags */
WITH a AS (SELECT x FROM t ORDER BY x) SELECT * FROM a;
-- flags: F850, F851, T121
-- X: 1

-- # A WITH in a query that's contained in another query also needs T122 (Part
-- # 2, 7.17, Conformance Rules, 2), such as in a subquery, in parentheses or in
-- # a WITH query. A WITH at the start of an INSERT's query doesn't (but reading
-- # the table that's inserted into needs F781).
/* flags */
SELECT * FROM (WITH a AS (SELECT x FROM t) SELECT * FROM a) AS d;
-- flags: F591, T121, T122
-- X: 1

/* flags */
(WITH a AS (SELECT x FROM t) SELECT * FROM a);
-- flags: T121, T122
-- X: 1

/* flags */
WITH a AS (WITH b AS (SELECT x FROM t) SELECT * FROM b) SELECT * FROM a;
-- flags: T121, T122
-- X: 1

/* flags */
WITH RECURSIVE n (y) AS (VALUES 1 UNION ALL SELECT y + 1 FROM n WHERE y < 2) SELECT * FROM n;
-- flags: F641, F661, T121, T131
-- Y: 1
-- Y: 2

-- # WITH RECURSIVE needs T131 (Part 2, 7.17, Conformance Rules, 3), and also
-- # T132 in a query that's contained in another query (Conformance Rules, 4).
/* flags */
SELECT * FROM (WITH RECURSIVE n (y) AS (VALUES 1 UNION ALL SELECT y + 1 FROM n WHERE y < 2) SELECT * FROM n) AS d;
-- flags: F591, F641, F661, T121, T122, T131, T132
-- Y: 1
-- Y: 2

-- # A RECURSIVE view needs T131 (Part 2, 11.32, Conformance Rules, 1).
/* flags */
CREATE RECURSIVE VIEW fv (y) AS VALUES 1 UNION ALL SELECT y + 1 FROM fv WHERE y < 2;
-- flags: F641, F661, T131
-- msg: CREATE VIEW 1

/* flags */
INSERT INTO t (x) WITH a AS (SELECT x FROM t) SELECT x + 1 FROM a;
-- flags: F781, T121
-- msg: INSERT 1

-- # A derived table needs F591. ORDER BY, OFFSET and FETCH FIRST need features
-- # that depend on where the query is: at the top (F861, F857), in a subquery
-- # (F850, F851, F862, F858 as well) or in parentheses as a query primary
-- # (F855, F863, F856) (Part 2, 7.17, Conformance Rules, 11 to 21). A row count
-- # that isn't an unsigned integer needs F860 or F865.
/* flags */
SELECT * FROM (SELECT x FROM t) AS u;
-- flags: F591
-- X: 1

/* flags */
SELECT x FROM t ORDER BY x OFFSET 1 ROW FETCH FIRST 1 ROW ONLY;
-- flags: F857, F861

/* flags */
SELECT x FROM t OFFSET 1.5 ROWS FETCH FIRST 2.5 ROWS ONLY;
-- flags: F857, F860, F861, F865
-- error 42601: syntax error: OFFSET row count must be an exact numeric with scale 0, got NUMERIC(2, 1)

/* flags */
SELECT (SELECT x FROM t ORDER BY x OFFSET 0 ROWS FETCH FIRST 1 ROW ONLY) FROM t;
-- flags: F850, F851, F857, F858, F861, F862
-- COL1: 1

/* flags */
SELECT ((SELECT x FROM t ORDER BY x OFFSET 0 ROWS FETCH FIRST 1 ROW ONLY)) FROM t;
-- flags: F855, F856, F863
-- COL1: 1

/* flags */
(SELECT x FROM t ORDER BY x OFFSET 0 ROWS FETCH FIRST 1 ROW ONLY) UNION SELECT x FROM t;
-- flags: F855, F856, F863
-- X: 1

-- # UNION DISTINCT and EXCEPT DISTINCT need T551, since DISTINCT is the
-- # default, and EXCEPT ALL needs F304.
/* flags */
SELECT x FROM t UNION DISTINCT SELECT x FROM t EXCEPT ALL SELECT x FROM t EXCEPT DISTINCT SELECT x FROM t;
-- flags: F304, T551

-- # VALUES as a query is a table value constructor (F641) that's a simple table
-- # (F661), even with one row (Part 2, 7.3, Conformance Rules, 2 and 7.17,
-- # Conformance Rules, 5). ROW needs T051, and a row of more than one value
-- # outside of VALUES needs F641 (Part 2, 7.1, Conformance Rules, 1 and 3).
/* flags */
VALUES 1, 2;
-- flags: F641, F661
-- COL1: 1
-- COL1: 2

/* flags */
VALUES (1, 2);
-- flags: F641, F661
-- COL1: 1 COL2: 2

/* flags */
VALUES ROW(1, 2);
-- flags: F641, F661, T051
-- COL1: 1 COL2: 2

/* flags */
SELECT x FROM t WHERE ROW(x, y) IS NOT NULL AND (x, y) IS NOT NULL;
-- flags: F641, T051
-- X: 1

-- # An identifier of more than 18 characters needs F391, whether it's quoted or
-- # not (Part 2, 5.2, Conformance Rules, 1 and 2), and a name with a catalog
-- # needs F651. A regular identifier of 18 characters is an <identifier start>
-- # and 17 <identifier part>s, so it's Core SQL.
/* flags */
SELECT abcdefghijklmnopqr FROM t AS u (abcdefghijklmnopqr, a, b, c);
-- flags:
-- ABCDEFGHIJKLMNOPQR: 1

/* flags */
SELECT averylongidentifier1 FROM t AS averylongidentifier1 (averylongidentifier1, a, b, c);
-- flags: F391
-- AVERYLONGIDENTIFIER1: 1

/* flags */
SELECT "a very long delimited" FROM t AS u ("a very long delimited", a, b, c);
-- flags: F391
-- a very long delimited: 1

/* flags */
SELECT x FROM ":memory:".PUBLIC.t;
-- flags: F651
-- X: 1

-- # VALUES in an INSERT is only Core SQL for a single row in parentheses (Part
-- # 2, 7.3, Conformance Rules, 1), so more rows or no parentheses need F641.
-- # OVERRIDING needs S043 (Part 2, 14.11, Conformance Rules, 4), even though
-- # vsql rejects it here because there's no identity column.
/* flags */
INSERT INTO t (x, y) VALUES (2, 'b'), (3, 'c');
-- flags: F641
-- msg: INSERT 2

/* flags */
INSERT INTO t (x) VALUES 4;
-- flags: F641
-- msg: INSERT 1

/* flags */
INSERT INTO t (x, y) VALUES (5, DEFAULT);
-- flags:
-- msg: INSERT 1

/* flags */
INSERT INTO t (x) OVERRIDING USER VALUE VALUES (6);
-- flags: S043
-- error 42601: syntax error: OVERRIDING USER VALUE cannot be used without an identity column

-- # START TRANSACTION needs T241, SET CONSTRAINTS needs F721, and the SET
-- # statements need F761 (and F651 for a catalog). Each test starts from the
-- # setup, so ROLLBACK isn't in a transaction.
/* flags */
START TRANSACTION;
-- flags: T241
-- msg: START TRANSACTION

/* flags */
SET CONSTRAINTS ALL DEFERRED;
-- flags: F721
-- msg: SET CONSTRAINTS

/* flags */
ROLLBACK;
-- flags:
-- msg: ROLLBACK

/* flags */
SET SCHEMA 'PUBLIC';
-- flags: F761
-- msg: SET SCHEMA 1

/* flags */
SET CATALOG ':memory:';
-- flags: F651, F761
-- msg: SET CATALOG 1

-- # A string literal in more than one part needs F271, and a Unicode one needs
-- # F393 (Part 2, 5.3, Conformance Rules, 6 and 11).
/* flags */
SELECT 'a'
  'b', U&'\0041' FROM t;
-- flags: F271, F393
-- COL1: ab COL2: A

-- # ASYMMETRIC needs T461, even though it's the default (Part 2, 8.3,
-- # Conformance Rules, 1).
/* flags */
SELECT x FROM t WHERE x BETWEEN ASYMMETRIC 1 AND 2;
-- flags: T461
-- X: 1

-- # In a table definition, a constraint name needs F491, ON DELETE needs F191,
-- # ON UPDATE needs F701, DEFERRABLE needs F721, and UNIQUE on a column that
-- # isn't NOT NULL needs T591 (Part 2, 11.7, Conformance Rules, 2). An identity
-- # column needs T174 and a generated column needs T175.
/* flags */
CREATE TABLE u (a INT UNIQUE, b INT NOT NULL UNIQUE, c INT, CONSTRAINT k PRIMARY KEY (c), CONSTRAINT f FOREIGN KEY (a) REFERENCES t (x) ON DELETE CASCADE ON UPDATE SET NULL DEFERRABLE);
-- flags: F191, F491, F701, F721, T591
-- error 42830: invalid foreign key: there is no PRIMARY KEY or UNIQUE (X) on ":memory:".PUBLIC.T

/* flags */
CREATE TABLE v (a BIGINT GENERATED ALWAYS AS IDENTITY, b INT GENERATED ALWAYS AS (a + 1), c INT CHECK (c > 0));
-- flags: T071, T174, T175
-- msg: CREATE TABLE 1

-- # CREATE SCHEMA needs F171, and DROP SCHEMA needs F381 and F032 for CASCADE.
-- # Each test starts from the setup, so there's no schema S to drop.
/* flags */
CREATE SCHEMA s;
-- flags: F171
-- msg: CREATE SCHEMA 1

/* include seq */
/* flags */
DROP SCHEMA s CASCADE;
-- flags: F032, F381
-- error 3F000: invalid schema name: S

-- # A DROP without RESTRICT or CASCADE is a vsql extension (V104-01, V105-01,
-- # V105-02), since the standard requires one. CASCADE needs F032, DROP COLUMN
-- # needs F033, ALTER COLUMN needs F387 and ADD and DROP CONSTRAINT need F388.
-- # They're flagged whether or not the change can be made.
/* extensions V104-01 */
/* flags */
DROP TABLE t;
-- flags: V104-01
-- msg: DROP TABLE 1

/* flags */
DROP TABLE t CASCADE;
-- flags: F032
-- msg: DROP TABLE 1

/* flags */
ALTER TABLE t ADD COLUMN z INT;
-- flags:
-- msg: ALTER TABLE 1

/* flags */
ALTER TABLE t ALTER COLUMN y SET DEFAULT 'a';
-- flags: F387
-- msg: ALTER TABLE 1

/* flags */
ALTER TABLE t ALTER COLUMN y DROP DEFAULT;
-- flags: F387
-- error 42601: syntax error: column Y has no DEFAULT

/* extensions V105-01 */
/* flags */
ALTER TABLE t DROP COLUMN y;
-- flags: F033, V105-01
-- msg: ALTER TABLE 1

/* flags */
ALTER TABLE t DROP COLUMN y RESTRICT;
-- flags: F033
-- msg: ALTER TABLE 1

/* flags */
ALTER TABLE t ADD CONSTRAINT c CHECK (x > 0);
-- flags: F388, F491
-- msg: ALTER TABLE 1

/* extensions V105-02 */
/* flags */
ALTER TABLE t DROP CONSTRAINT c;
-- flags: F388, F491, V105-02
-- error 42704: no such constraint: C on ":memory:".PUBLIC.T

-- # A sequence needs T176, and RESTART without a value needs T177. DROP
-- # SEQUENCE without RESTRICT is a vsql extension (V107-01).
/* include seq */
/* flags */
ALTER SEQUENCE seq RESTART;
-- flags: T176, T177
-- msg: ALTER SEQUENCE 1

/* include seq */
/* flags */
ALTER SEQUENCE seq RESTART WITH 1;
-- flags: T176
-- msg: ALTER SEQUENCE 1

/* include seq */
/* extensions V107-01 */
/* flags */
DROP SEQUENCE seq;
-- flags: T176, V107-01
-- msg: DROP SEQUENCE 1

/* include seq */
/* flags */
DROP SEQUENCE seq RESTRICT;
-- flags: T176
-- msg: DROP SEQUENCE 1

-- # A subquery in a CHECK needs F671, and CURRENT_DATE needs F672 (Part 2,
-- # 11.9, Conformance Rules, 1 and 2), even though vsql rejects the subquery.
/* flags */
CREATE TABLE w (a INT CHECK (a > (SELECT MIN(x) FROM t)), b DATE CHECK (b < CURRENT_DATE));
-- flags: F671, F672
-- error 42601: syntax error: a subquery cannot be used in a CHECK constraint

-- # More than one DISTINCT in a query needs F801 (Part 2, 7.16, Conformance
-- # Rules, 1), but a DISTINCT in a subquery isn't counted with the outer ones.
/* flags */
SELECT DISTINCT COUNT(DISTINCT x) FROM t;
-- flags: F801
-- COL1: 1

/* flags */
SELECT DISTINCT x FROM t WHERE x IN (SELECT DISTINCT x FROM t) ORDER BY x;
-- flags:
-- X: 1

-- # A dynamic parameter needs B031, and B033 as well when it's the argument of
-- # a function. Without a value for it, the statement fails.
/* flags */
SELECT x FROM t WHERE x = ?;
-- flags: B031
-- error 42P02: parameter does not exist: ?1

/* postgresql */
/* flags */
/* params 'server_version_num' */
VALUES current_setting(?);
-- sql: VALUES current_setting('server_version_num')
-- flags: B031, B033, F641, F661
-- COL1: 90310

-- # A value in parentheses on its own is Core SQL.
/* flags */
SELECT x FROM t WHERE x = (1);
-- flags:
-- X: 1

-- # GENERATED BY DEFAULT AS IDENTITY needs T174. Changing an identity column
-- # needs F387, and RESTART needs T178. Each test starts from the setup, so
-- # there's no table X to change.
/* flags */
CREATE TABLE x (a INT GENERATED BY DEFAULT AS IDENTITY);
-- flags: T174
-- msg: CREATE TABLE 1

/* flags */
ALTER TABLE x ALTER COLUMN a RESTART;
-- flags: F387, T174, T178
-- error 42P01: no such table: ":memory:".PUBLIC.X

/* flags */
ALTER TABLE x ALTER COLUMN a SET INCREMENT BY 2;
-- flags: F387, T174
-- error 42P01: no such table: ":memory:".PUBLIC.X

-- # In an INSERT, a single row in parentheses is Core SQL whatever its values,
-- # but VALUES without parentheses needs F641. A boolean literal or NOT, AND or
-- # OR needs T031, but vsql doesn't flag a comparison here. These fail on X,
-- # which is NOT NULL, after they're flagged.
/* flags */
INSERT INTO t (x) VALUES (4);
-- flags:
-- msg: INSERT 1

/* flags */
INSERT INTO t (x) VALUES (4 + 1);
-- flags:
-- msg: INSERT 1

/* flags */
INSERT INTO t (x) VALUES 4 + 1;
-- flags: F641
-- msg: INSERT 1

/* flags */
INSERT INTO t (d) VALUES CURRENT_DATE;
-- flags: F641
-- error 23502: violates non-null constraint: column X

/* flags */
INSERT INTO t (x, b) VALUES (7, TRUE);
-- flags: T031
-- msg: INSERT 1

/* flags */
INSERT INTO t (x, b) VALUES (8, (TRUE));
-- flags: T031
-- msg: INSERT 1

/* flags */
INSERT INTO t (b) VALUES TRUE OR FALSE;
-- flags: F641, T031
-- error 23502: violates non-null constraint: column X

/* flags */
INSERT INTO t (b) VALUES NOT TRUE;
-- flags: F641, T031
-- error 23502: violates non-null constraint: column X

/* flags */
INSERT INTO t (b) VALUES 1 = 1;
-- flags: F641, T031
-- error 23502: violates non-null constraint: column X

/* flags */
INSERT INTO t (b) VALUES (1 = 1);
-- flags: T031
-- error 23502: violates non-null constraint: column X

-- # A column used as a boolean (NOT b, b AND b) needs T031 (Part 2, 6.39,
-- # Conformance Rules, 1), and IS TRUE needs F571.
/* flags */
SELECT NOT b, b AND b, b OR b, b IS TRUE, (x = 1), ((x = 1)) FROM t;
-- flags: F571, T031
-- COL1: FALSE COL2: TRUE COL3: TRUE COL4: TRUE COL5: TRUE COL6: TRUE

-- # DISTINCT of anything but a column reference needs F561, even a column in
-- # parentheses (Part 2, 10.9, Conformance Rules, 3). More than one DISTINCT
-- # needs F801, and a comparison as a value needs T031 (Part 2, 6.28,
-- # Conformance Rules, 1).
/* flags */
SELECT COUNT(DISTINCT (x)), COUNT(DISTINCT -x), COUNT(DISTINCT x = 1), COUNT(DISTINCT (x = 1)) FROM t;
-- flags: F561, F801, T031
-- COL1: 1 COL2: 1 COL3: 1 COL4: 1

-- # An IN list item that isn't a literal needs F561, even a column (Part 2,
-- # 8.4, Conformance Rules, 1).
/* flags */
SELECT x FROM t WHERE x IN (1, -1, (1), x * 2) AND d IN (CURRENT_DATE, d);
-- flags: F561
-- X: 1

-- # A LIKE operand that isn't a column, or a pattern that isn't a literal,
-- # needs F281 (Part 2, 8.5, Conformance Rules, 2 and 3).
/* flags */
SELECT x FROM t WHERE y LIKE 'a' || 'b' OR y LIKE UPPER(y) OR (y) LIKE 'a';
-- flags: F281
-- X: 1

-- # The COLUMN keyword can be left out of DROP COLUMN, and it's still the
-- # extension V105-01 without RESTRICT or CASCADE.
/* extensions V105-01 */
/* flags */
ALTER TABLE t DROP y;
-- flags: F033, V105-01
-- msg: ALTER TABLE 1

-- # UNIQUE on a NOT NULL column doesn't need T591, so only the referential
-- # actions are flagged.
/* flags */
CREATE TABLE u (a INT NOT NULL UNIQUE, b INT REFERENCES u (a) ON UPDATE CASCADE ON DELETE CASCADE);
-- flags: F191, F701
-- msg: CREATE TABLE 1

-- # NOT LIKE with a literal ESCAPE is Core SQL, so only CURRENT_TIME(3) is
-- # flagged.
/* flags */
SELECT CURRENT_TIME(3) FROM t WHERE y NOT LIKE 'b' ESCAPE '\';
-- flags: F411, F555
-- COL1: 14:05:03.120+0500

-- # Cursors outside of an SQL-client module are vsql extensions (V108 to V113),
-- # flagged on each statement. WITHOUT HOLD needs T551, since it's the default,
-- # and FETCH NEXT FROM needs F432.
/* extensions V108-01 V109-01 V110-01 V111-01 V112-01 V113-01 */
/* flags */
START TRANSACTION;
DECLARE c CURSOR WITHOUT HOLD FOR SELECT * FROM t;
OPEN c;
FETCH c;
UPDATE t SET y = 'b' WHERE CURRENT OF c;
DELETE FROM t WHERE CURRENT OF c;
FETCH NEXT FROM c;
CLOSE c;
-- flags: T241
-- msg: START TRANSACTION
-- flags: T551, V108-01
-- msg: DECLARE CURSOR
-- flags: V109-01
-- msg: OPEN
-- flags: V110-01
-- X: 1 Y: a B: TRUE D: 2026-10-28
-- flags: V113-01
-- msg: UPDATE 1
-- flags: V112-01
-- msg: DELETE 1
-- flags: F432, V110-01
-- warning 02000: no data
-- flags: V111-01
-- msg: CLOSE

-- # FOR UPDATE of a query with an ORDER BY needs F833 (Part 2, 14.3,
-- # Conformance Rules, 1).
/* extensions V108-01 */
/* flags */
DECLARE c CURSOR FOR SELECT * FROM t ORDER BY x FOR UPDATE;
-- flags: F833, V108-01
-- msg: DECLARE CURSOR

/* flags */
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
-- flags:
-- msg: SET TRANSACTION

/* flags */
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
-- flags: F111, F112
-- msg: SET TRANSACTION

/* flags */
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
-- flags: F111, F113
-- msg: SET TRANSACTION

/* flags */
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- flags: F111, F114
-- msg: SET TRANSACTION
