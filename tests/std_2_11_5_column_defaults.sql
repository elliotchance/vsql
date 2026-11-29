-- # A column that isn't given a value gets its default (General Rules, 3.b), or
-- # NULL when it has none (General Rules, 3.e).
CREATE TABLE t (a INT DEFAULT 3, b VARCHAR(10) DEFAULT 'it''s', c INT);
INSERT INTO t (c) VALUES (1), (2);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- A: 3 B: it's C: 1
-- A: 3 B: it's C: 2

-- # DEFAULT in VALUES sets a column to its default.
CREATE TABLE t (a INT DEFAULT 3, b VARCHAR(10) DEFAULT 'foo', c INT);
INSERT INTO t (a, b, c) VALUES (DEFAULT, 'bar', DEFAULT), (1, DEFAULT, 2);
INSERT INTO t (a) VALUES DEFAULT;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: INSERT 1
-- A: 3 B: bar C: NULL
-- A: 1 B: foo C: 2
-- A: 3 B: foo C: NULL

-- # UPDATE can set a column to its default too.
CREATE TABLE t (a INT DEFAULT 3, b VARCHAR(10) DEFAULT 'foo');
INSERT INTO t (a, b) VALUES (1, 'bar'), (2, 'baz');
UPDATE t SET a = DEFAULT WHERE b = 'bar';
SELECT * FROM t;
UPDATE t SET a = DEFAULT, b = DEFAULT;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 2
-- msg: UPDATE 1
-- A: 3 B: bar
-- A: 2 B: baz
-- msg: UPDATE 2
-- A: 3 B: foo
-- A: 3 B: foo

-- # A default is converted to the type of the column when it's used.
/* types */
CREATE TABLE t (a CHAR(5) DEFAULT 'ab', b BIGINT DEFAULT 1, c DOUBLE PRECISION DEFAULT 5, d NUMERIC(5, 2) DEFAULT 1.5);
INSERT INTO t (a) VALUES (DEFAULT);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: ab    (CHARACTER(5)) B: 1 (BIGINT) C: 5e0 (DOUBLE PRECISION) D: 1.50 (NUMERIC(5, 2))

/* types */
CREATE TABLE t (a SMALLINT DEFAULT -32768, b DECIMAL(5, 1) DEFAULT 1.50, c REAL DEFAULT -1.5e2, cc DOUBLE PRECISION DEFAULT +1.5e2, d BOOLEAN DEFAULT TRUE, e BOOLEAN DEFAULT UNKNOWN, f VARCHAR(10) DEFAULT NULL, x INT);
INSERT INTO t (x) VALUES (1);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: -32768 (SMALLINT) B: 1.5 (DECIMAL(5, 1)) C: -150e0 (REAL) CC: 150e0 (DOUBLE PRECISION) D: TRUE (BOOLEAN) E: UNKNOWN (BOOLEAN) F: NULL (CHARACTER VARYING(10)) X: 1 (INTEGER)

/* types */
CREATE TABLE t (a DATE DEFAULT DATE '2020-01-02', b TIME(2) DEFAULT TIME '12:34:56.78', c TIMESTAMP WITH TIME ZONE DEFAULT TIMESTAMP '2020-01-02 03:04:05+05:00', d TIMESTAMP DEFAULT TIMESTAMP '2020-01-02 03:04:05', x INT);
INSERT INTO t (x) VALUES (1);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: 2020-01-02 (DATE) B: 12:34:56.78 (TIME(2) WITHOUT TIME ZONE) C: 2020-01-02T03:04:05.000000+0500 (TIMESTAMP(6) WITH TIME ZONE) D: 2020-01-02T03:04:05.000000 (TIMESTAMP(6) WITHOUT TIME ZONE) X: 1 (INTEGER)

-- # A datetime value function is evaluated when the default is used.
/* types */
CREATE TABLE t (a DATE DEFAULT CURRENT_DATE, b TIME WITH TIME ZONE DEFAULT CURRENT_TIME, c TIME(3) DEFAULT LOCALTIME(3), d TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP(0), e TIMESTAMP DEFAULT LOCALTIMESTAMP, x INT);
INSERT INTO t (x) VALUES (1);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: 2022-07-04 (DATE) B: 14:05:03+0500 (TIME(0) WITH TIME ZONE) C: 14:05:03.120 (TIME(3) WITHOUT TIME ZONE) D: 2022-07-04T14:05:03.000000+0500 (TIMESTAMP(6) WITH TIME ZONE) E: 2022-07-04T14:05:03.120056 (TIMESTAMP(6) WITHOUT TIME ZONE) X: 1 (INTEGER)

CREATE TABLE t (a VARCHAR(128) DEFAULT CURRENT_CATALOG, b VARCHAR(128) DEFAULT CURRENT_SCHEMA, x INT);
INSERT INTO t (x) VALUES (1);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- A: :memory: B: PUBLIC X: 1

-- # CURRENT_CATALOG and CURRENT_SCHEMA need a column of at least 128
-- # characters.
CREATE TABLE t (a VARCHAR(127) DEFAULT CURRENT_SCHEMA);
CREATE TABLE t (a CHAR(127) DEFAULT CURRENT_CATALOG);
CREATE TABLE t (a CHAR(128) DEFAULT CURRENT_CATALOG);
-- error 42601: syntax error: DEFAULT CURRENT_SCHEMA is not valid for column A CHARACTER VARYING(127)
-- error 42601: syntax error: DEFAULT CURRENT_CATALOG is not valid for column A CHARACTER(127)
-- msg: CREATE TABLE 1

-- # A datetime value function must have the same datetime type as the column,
-- # including the time zone (Syntax Rules, 4.d). Only the fractional seconds
-- # precision can be different.
CREATE TABLE t (x TIMESTAMP DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE t (x TIMESTAMP WITH TIME ZONE DEFAULT LOCALTIMESTAMP);
CREATE TABLE t (x TIME DEFAULT CURRENT_TIME);
CREATE TABLE t (x TIME WITH TIME ZONE DEFAULT LOCALTIME);
-- error 42601: syntax error: DEFAULT CURRENT_TIMESTAMP(6) is not valid for column X TIMESTAMP(6) WITHOUT TIME ZONE
-- error 42601: syntax error: DEFAULT LOCALTIMESTAMP(6) is not valid for column X TIMESTAMP(6) WITH TIME ZONE
-- error 42601: syntax error: DEFAULT CURRENT_TIME(0) is not valid for column X TIME(0) WITHOUT TIME ZONE
-- error 42601: syntax error: DEFAULT LOCALTIME(0) is not valid for column X TIME(0) WITH TIME ZONE

-- # A datetime literal must have the same time zone fields as the column, and
-- # can't have more fractional seconds.
CREATE TABLE t (x TIMESTAMP DEFAULT TIMESTAMP '2020-01-01 00:00:00+05:00');
CREATE TABLE t (x TIME DEFAULT TIME '10:00:00+05:00');
CREATE TABLE t (x TIMESTAMP(0) DEFAULT TIMESTAMP '2020-01-01 00:00:00.123');
CREATE TABLE t (x TIME(1) DEFAULT TIME '10:00:00.12');
CREATE TABLE t (x TIME(2) DEFAULT TIME '10:00:00.12');
-- error 42601: syntax error: DEFAULT TIMESTAMP '2020-01-01 00:00:00+05:00' is not valid for column X TIMESTAMP(6) WITHOUT TIME ZONE
-- error 42601: syntax error: DEFAULT TIME '10:00:00+05:00' is not valid for column X TIME(0) WITHOUT TIME ZONE
-- error 42601: syntax error: DEFAULT TIMESTAMP '2020-01-01 00:00:00.123' is not valid for column X TIMESTAMP(0) WITHOUT TIME ZONE
-- error 42601: syntax error: DEFAULT TIME '10:00:00.12' is not valid for column X TIME(1) WITHOUT TIME ZONE
-- msg: CREATE TABLE 1

-- # A default can satisfy a NOT NULL, but a NULL default fails when it's used,
-- # not when the table is created.
CREATE TABLE t (a INT DEFAULT 3 NOT NULL, x INT);
INSERT INTO t (x) VALUES (1);
INSERT INTO t (a, x) VALUES (DEFAULT, 2);
UPDATE t SET a = DEFAULT WHERE x = 3;
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- warning 02000: no data
-- msg: UPDATE 0
-- A: 3 X: 1
-- A: 3 X: 2

CREATE TABLE t (a INT DEFAULT NULL NOT NULL, x INT);
INSERT INTO t (x) VALUES (1);
-- msg: CREATE TABLE 1
-- error 23502: violates non-null constraint: column A

-- # There's no row to update, so NOT NULL isn't checked (#1101).
CREATE TABLE t (a INT DEFAULT NULL NOT NULL, x INT);
UPDATE t SET a = DEFAULT;
-- msg: CREATE TABLE 1
-- warning 02000: no data
-- msg: UPDATE 0

-- # A PRIMARY KEY column can have a default, but only one row can use it.
CREATE TABLE t (id INT DEFAULT 1 PRIMARY KEY, x INT);
INSERT INTO t (x) VALUES (1);
INSERT INTO t (x) VALUES (2);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T
-- ID: 1 X: 1

-- # The DEFAULT must be before any constraints.
CREATE TABLE t (a INT NOT NULL DEFAULT 3);
-- error 42601: syntax error: unexpected DEFAULT at line 1, column 32 near "INT NOT NULL DEFAULT 3", expecting ")" or ","; hint: the DEFAULT of a column must be before its constraints, such as x INTEGER DEFAULT 0 NOT NULL (see https://vsql.readthedocs.io/en/latest/create-table.html#defaults)

-- # A default can only be a literal, NULL, a datetime value function,
-- # CURRENT_CATALOG or CURRENT_SCHEMA, not an expression or a parameter.
CREATE TABLE t (a INT DEFAULT 1 + 2);
CREATE TABLE t (a INT DEFAULT (1));
CREATE TABLE t (a INT DEFAULT ?);
-- error 42601: syntax error: unexpected "+" at line 1, column 33 near "INT DEFAULT 1 + 2", expecting ")" or ","
-- error 42601: syntax error: unexpected "(" at line 1, column 31 near "a INT DEFAULT (1"
-- error 42601: syntax error: unexpected "?" at line 1, column 31 near "a INT DEFAULT ?)"

-- # A literal must suit the type of the column (Syntax Rules, 4.a). A string
-- # must fit in a character string column, even with trailing spaces (Syntax
-- # Rules, 4.a.i). An exact numeric needs an exact numeric literal that doesn't
-- # lose any digits, so 1.0 is allowed for an INTEGER, but 1.5 and 1e2 aren't
-- # (Syntax Rules, 4.a.iii).
CREATE TABLE t (a INT DEFAULT 'foo');
CREATE TABLE t (a VARCHAR(10) DEFAULT 1);
CREATE TABLE t (a VARCHAR(2) DEFAULT 'abc');
CREATE TABLE t (a CHAR(2) DEFAULT 'ab ');
CREATE TABLE t (a INT DEFAULT 1.5);
-- error 42601: syntax error: DEFAULT 'foo' is not valid for column A INTEGER
-- error 42601: syntax error: DEFAULT 1 is not valid for column A CHARACTER VARYING(10)
-- error 42601: syntax error: DEFAULT 'abc' is not valid for column A CHARACTER VARYING(2)
-- error 42601: syntax error: DEFAULT 'ab ' is not valid for column A CHARACTER(2)
-- error 42601: syntax error: DEFAULT 1.5 is not valid for column A INTEGER

CREATE TABLE t (a INT DEFAULT 1.0);
-- msg: CREATE TABLE 1

CREATE TABLE t (a SMALLINT DEFAULT 32768);
CREATE TABLE t (a NUMERIC(5, 1) DEFAULT 1.55);
CREATE TABLE t (a INT DEFAULT 1e2);
-- error 42601: syntax error: DEFAULT 32768 is not valid for column A SMALLINT
-- error 42601: syntax error: DEFAULT 1.55 is not valid for column A NUMERIC(5, 1)
-- error 42601: syntax error: DEFAULT 100.0e0 is not valid for column A INTEGER

-- # A boolean literal is only valid for a BOOLEAN (Syntax Rules, 4.a.vii), and
-- # a BOOLEAN can't have a number. UNKNOWN is shown as NULL in the error.
CREATE TABLE t (a DOUBLE PRECISION DEFAULT TRUE);
CREATE TABLE t (a BOOLEAN DEFAULT 1);
CREATE TABLE t (a INT DEFAULT UNKNOWN);
-- error 42601: syntax error: DEFAULT TRUE is not valid for column A DOUBLE PRECISION
-- error 42601: syntax error: DEFAULT 1 is not valid for column A BOOLEAN
-- error 42601: syntax error: DEFAULT NULL is not valid for column A INTEGER

-- # A datetime column needs a datetime literal with the same fields and time
-- # zone, not a string (Syntax Rules, 4.a.v).
CREATE TABLE t (a DATE DEFAULT '2020-01-02');
CREATE TABLE t (a DATE DEFAULT TIMESTAMP '2020-01-02 03:04:05');
CREATE TABLE t (a TIMESTAMP WITH TIME ZONE DEFAULT TIMESTAMP '2020-01-02 03:04:05');
-- error 42601: syntax error: DEFAULT '2020-01-02' is not valid for column A DATE
-- error 42601: syntax error: DEFAULT TIMESTAMP '2020-01-02 03:04:05' is not valid for column A DATE
-- error 42601: syntax error: DEFAULT TIMESTAMP '2020-01-02 03:04:05' is not valid for column A TIMESTAMP(6) WITH TIME ZONE

CREATE TABLE t (a TIME WITH TIME ZONE DEFAULT TIME '03:04:05+05:00');
-- msg: CREATE TABLE 1

-- # A datetime value function needs a column of the same datetime type (Syntax
-- # Rules, 4.d), and CURRENT_CATALOG and CURRENT_SCHEMA need a character string
-- # (Syntax Rules, 4.b). A precision over 6 is too large for vsql.
CREATE TABLE t (a DATE DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE t (a INT DEFAULT CURRENT_DATE);
CREATE TABLE t (a TIME DEFAULT CURRENT_TIME(7));
CREATE TABLE t (a INT DEFAULT CURRENT_CATALOG);
CREATE TABLE t (a BOOLEAN DEFAULT CURRENT_SCHEMA);
-- error 42601: syntax error: DEFAULT CURRENT_TIMESTAMP(6) is not valid for column A DATE
-- error 42601: syntax error: DEFAULT CURRENT_DATE is not valid for column A INTEGER
-- error 42601: syntax error: CURRENT_TIME(7): cannot have precision greater than 6
-- error 42601: syntax error: DEFAULT CURRENT_CATALOG is not valid for column A INTEGER
-- error 42601: syntax error: DEFAULT CURRENT_SCHEMA is not valid for column A BOOLEAN

-- # The default is part of the table definition in the file.
/* connection 1 */
CREATE TABLE t (a INT DEFAULT -3 NOT NULL, b VARCHAR(10) DEFAULT 'it''s', c DOUBLE PRECISION DEFAULT 1.5e0, d TIMESTAMP(0) DEFAULT LOCALTIMESTAMP(0), e TIMESTAMP DEFAULT TIMESTAMP '2020-01-02 03:04:05', f INT DEFAULT NULL, g VARCHAR(128) DEFAULT CURRENT_SCHEMA, x INT);
/* connection 2 */
INSERT INTO t (x) VALUES (1);
SELECT * FROM t;
-- 1: msg: CREATE TABLE 1
-- 2: msg: INSERT 1
-- 2: A: -3 B: it's C: 1.5e0 D: 2022-07-04T14:05:03 E: 2020-01-02T03:04:05.000000 F: NULL G: PUBLIC X: 1

-- # The defaults are part of the dumped CREATE TABLE, and work after it's
-- # loaded again.
CREATE TABLE t (a INT DEFAULT -3 NOT NULL, b VARCHAR(10) DEFAULT 'it''s', c DOUBLE PRECISION DEFAULT 1.5e0, d TIMESTAMP(0) DEFAULT LOCALTIMESTAMP(0), e TIMESTAMP DEFAULT TIMESTAMP '2020-01-02 03:04:05', f INT DEFAULT NULL, g VARCHAR(128) DEFAULT CURRENT_SCHEMA);
/* out */
/* in */
INSERT INTO t (a) VALUES (1);
SELECT * FROM t;
-- msg: CREATE TABLE 1
-- out: CREATE TABLE "PUBLIC"."T" (
-- out:   "A" INTEGER DEFAULT -3 NOT NULL,
-- out:   "B" CHARACTER VARYING(10) DEFAULT 'it''s',
-- out:   "C" DOUBLE PRECISION DEFAULT 1.5e0,
-- out:   "D" TIMESTAMP(0) WITHOUT TIME ZONE DEFAULT LOCALTIMESTAMP(0),
-- out:   "E" TIMESTAMP(6) WITHOUT TIME ZONE DEFAULT TIMESTAMP '2020-01-02 03:04:05',
-- out:   "F" INTEGER DEFAULT NULL,
-- out:   "G" CHARACTER VARYING(128) DEFAULT CURRENT_SCHEMA
-- out: );
-- msg: INSERT 1
-- A: 1 B: it's C: 1.5e0 D: 2022-07-04T14:05:03 E: 2020-01-02T03:04:05.000000 F: NULL G: PUBLIC

-- # Every kind of default is dumped as it was written, so that it's the same
-- # when it's loaded. (These are two tables because of #574.)
CREATE TABLE t (a VARCHAR(128) DEFAULT CURRENT_CATALOG, b DATE DEFAULT CURRENT_DATE, c TIME(2) WITH TIME ZONE DEFAULT CURRENT_TIME(2), d TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP, e TIME DEFAULT LOCALTIME, x INT);
CREATE TABLE u (f BOOLEAN DEFAULT TRUE, g BOOLEAN DEFAULT UNKNOWN, h NUMERIC(5, 2) DEFAULT 1.50, i REAL DEFAULT 2.5e0, j DATE DEFAULT DATE '2020-01-02', k TIME WITH TIME ZONE DEFAULT TIME '01:02:03+05:00', l CHAR(3) DEFAULT 'a', m BIGINT DEFAULT -9223372036854775808, x INT);
/* out */
/* in */
/* out */
INSERT INTO t (x) VALUES (1);
INSERT INTO u (x) VALUES (1);
SELECT * FROM t;
SELECT * FROM u;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- out: CREATE TABLE "PUBLIC"."T" (
-- out:   "A" CHARACTER VARYING(128) DEFAULT CURRENT_CATALOG,
-- out:   "B" DATE DEFAULT CURRENT_DATE,
-- out:   "C" TIME(2) WITH TIME ZONE DEFAULT CURRENT_TIME(2),
-- out:   "D" TIMESTAMP(6) WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
-- out:   "E" TIME(0) WITHOUT TIME ZONE DEFAULT LOCALTIME,
-- out:   "X" INTEGER
-- out: );
-- out: CREATE TABLE "PUBLIC"."U" (
-- out:   "F" BOOLEAN DEFAULT TRUE,
-- out:   "G" BOOLEAN DEFAULT UNKNOWN,
-- out:   "H" NUMERIC(5, 2) DEFAULT 1.50,
-- out:   "I" REAL DEFAULT 2.5e0,
-- out:   "J" DATE DEFAULT DATE '2020-01-02',
-- out:   "K" TIME(0) WITH TIME ZONE DEFAULT TIME '01:02:03+05:00',
-- out:   "L" CHARACTER(3) DEFAULT 'a',
-- out:   "M" BIGINT DEFAULT -9223372036854775808,
-- out:   "X" INTEGER
-- out: );
-- out: CREATE TABLE "PUBLIC"."T" (
-- out:   "A" CHARACTER VARYING(128) DEFAULT CURRENT_CATALOG,
-- out:   "B" DATE DEFAULT CURRENT_DATE,
-- out:   "C" TIME(2) WITH TIME ZONE DEFAULT CURRENT_TIME(2),
-- out:   "D" TIMESTAMP(6) WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
-- out:   "E" TIME(0) WITHOUT TIME ZONE DEFAULT LOCALTIME,
-- out:   "X" INTEGER
-- out: );
-- out: CREATE TABLE "PUBLIC"."U" (
-- out:   "F" BOOLEAN DEFAULT TRUE,
-- out:   "G" BOOLEAN DEFAULT UNKNOWN,
-- out:   "H" NUMERIC(5, 2) DEFAULT 1.50,
-- out:   "I" REAL DEFAULT 2.5e0,
-- out:   "J" DATE DEFAULT DATE '2020-01-02',
-- out:   "K" TIME(0) WITH TIME ZONE DEFAULT TIME '01:02:03+05:00',
-- out:   "L" CHARACTER(3) DEFAULT 'a',
-- out:   "M" BIGINT DEFAULT -9223372036854775808,
-- out:   "X" INTEGER
-- out: );
-- msg: INSERT 1
-- msg: INSERT 1
-- A: :memory: B: 2022-07-04 C: 14:05:03.12+0500 D: 2022-07-04T14:05:03.120056+0500 E: 14:05:03 X: 1
-- F: TRUE G: UNKNOWN H: 1.50 I: 2.5e0 J: 2020-01-02 K: 01:02:03+0500 L: a   M: -9223372036854775808 X: 1
