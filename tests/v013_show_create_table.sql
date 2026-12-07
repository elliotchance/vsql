-- # SHOW CREATE TABLE (V013-01) returns the SQL that creates the table again,
-- # in one row. vsql makes the SQL from the table, thus it can have a different
-- # layout than the statement that created the table. It also has the indexes of
-- # the table, but not the index of a constraint.
/* extensions V002-01 V013-01 */
/* flags */
CREATE TABLE artists (id INT PRIMARY KEY, name VARCHAR(100) NOT NULL UNIQUE);
CREATE TABLE albums (id INT PRIMARY KEY, artist_id INT REFERENCES artists (id), title VARCHAR(100) DEFAULT 'untitled', CHECK (id > 0));
CREATE INDEX albums_title ON albums (title);
SHOW CREATE TABLE albums;
show create table artists;
-- #flags
-- msg: CREATE TABLE 1
-- #flags
-- msg: CREATE TABLE 1
-- #flags V002-01
-- msg: CREATE INDEX 1
-- #flags V013-01
-- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
--   "ID" INTEGER NOT NULL,
--   "ARTIST_ID" INTEGER,
--   "TITLE" CHARACTER VARYING(100) DEFAULT 'untitled',
--   PRIMARY KEY ("ID"),
--   FOREIGN KEY ("ARTIST_ID") REFERENCES "PUBLIC"."ARTISTS" ("ID"),
--   CHECK (ID > 0)
-- );
-- CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");
-- #flags V013-01
-- DEFINITION: CREATE TABLE "PUBLIC"."ARTISTS" (
--   "ID" INTEGER NOT NULL,
--   "NAME" CHARACTER VARYING(100) NOT NULL,
--   PRIMARY KEY ("ID"),
--   UNIQUE ("NAME")
-- );

-- # A name can have a schema, and is in the current schema if it does not.
/* extensions V013-01 */
CREATE SCHEMA s1;
CREATE TABLE s1.t1 (x INT);
SET SCHEMA 's1';
SHOW CREATE TABLE t1;
SHOW CREATE TABLE s1.t1;
-- msg: CREATE SCHEMA 1
-- msg: CREATE TABLE 1
-- msg: SET SCHEMA 1
-- DEFINITION: CREATE TABLE "S1"."T1" (
--   "X" INTEGER
-- );
-- DEFINITION: CREATE TABLE "S1"."T1" (
--   "X" INTEGER
-- );

-- # The table must exist, and must not be a view.
/* extensions V013-01 */
CREATE TABLE t1 (x INT);
CREATE VIEW v1 AS SELECT * FROM t1;
SHOW CREATE TABLE nope;
SHOW CREATE TABLE v1;
SHOW CREATE TABLE nope.t1;
SHOW CREATE TABLE information_schema.tables;
EXPLAIN SHOW CREATE TABLE t1;
SHOW CREATE INDEX x;
SHOW CREATE;
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- error 42P01: no such table: ":memory:".PUBLIC.NOPE
-- error 42601: syntax error: ":memory:".PUBLIC.V1 is a view, not a table
-- error 3F000: invalid schema name: NOPE
-- error 42P01: no such table: ":memory:".INFORMATION_SCHEMA.TABLES
-- error 42601: syntax error: Cannot EXPLAIN SHOW CREATE
-- error 42601: syntax error: unexpected INDEX at line 1, column 13 near "SHOW CREATE INDEX x"
-- error 42601: syntax error: unexpected end of statement at line 1, column 12 near "SHOW CREATE"

-- # TABLE with ONLY (V013-02) has only some kinds of parts of the table. With
-- # COLUMNS, it's a CREATE TABLE with the constraints of the other kinds.
-- # Without COLUMNS, each constraint is an ALTER TABLE, with its name. INDEXES
-- # are the CREATE INDEX at the end.
/* extensions V002-01 V013-01 V013-02 */
/* flags */
CREATE TABLE artists (id INT PRIMARY KEY, name VARCHAR(100) NOT NULL UNIQUE);
CREATE TABLE albums (id INT PRIMARY KEY, artist_id INT CONSTRAINT by_artist REFERENCES artists (id) DEFERRABLE, title VARCHAR(100) DEFAULT 'untitled', released INT, UNIQUE (artist_id, title), CHECK (id > 0), CONSTRAINT recent CHECK (released > 1900));
CREATE INDEX albums_title ON albums (title);
SHOW CREATE TABLE albums ONLY COLUMNS;
SHOW CREATE TABLE albums ONLY CONSTRAINTS, INDEXES;
SHOW CREATE TABLE albums ONLY columns, primary key;
SHOW CREATE TABLE albums ONLY foreign keys, checks, unique, indexes;
SHOW CREATE TABLE albums ONLY INDEXES;
SHOW CREATE TABLE artists ONLY PRIMARY KEY, CHECKS, FOREIGN KEYS;
-- #flags
-- msg: CREATE TABLE 1
-- #flags F491, F721, T591
-- msg: CREATE TABLE 1
-- #flags V002-01
-- msg: CREATE INDEX 1
-- #flags V013-01, V013-02
-- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
--   "ID" INTEGER NOT NULL,
--   "ARTIST_ID" INTEGER,
--   "TITLE" CHARACTER VARYING(100) DEFAULT 'untitled',
--   "RELEASED" INTEGER
-- );
-- #flags V013-01, V013-02
-- DEFINITION: ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_PRIMARY_KEY" PRIMARY KEY ("ID");
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_UNIQUE_1" UNIQUE ("ARTIST_ID", "TITLE");
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_CHECK_1" CHECK (ID > 0);
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "RECENT" CHECK (RELEASED > 1900);
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "BY_ARTIST" FOREIGN KEY ("ARTIST_ID") REFERENCES "PUBLIC"."ARTISTS" ("ID") DEFERRABLE;
-- CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");
-- #flags V013-01, V013-02
-- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
--   "ID" INTEGER NOT NULL,
--   "ARTIST_ID" INTEGER,
--   "TITLE" CHARACTER VARYING(100) DEFAULT 'untitled',
--   "RELEASED" INTEGER,
--   PRIMARY KEY ("ID")
-- );
-- #flags V013-01, V013-02
-- DEFINITION: ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_UNIQUE_1" UNIQUE ("ARTIST_ID", "TITLE");
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_CHECK_1" CHECK (ID > 0);
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "RECENT" CHECK (RELEASED > 1900);
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "BY_ARTIST" FOREIGN KEY ("ARTIST_ID") REFERENCES "PUBLIC"."ARTISTS" ("ID") DEFERRABLE;
-- CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");
-- #flags V013-01, V013-02
-- DEFINITION: CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");
-- #flags V013-01, V013-02
-- DEFINITION: ALTER TABLE "PUBLIC"."ARTISTS" ADD CONSTRAINT "ARTISTS_PRIMARY_KEY" PRIMARY KEY ("ID");

-- # WITHOUT (V013-03) has all of the kinds that are not in the list. ONLY with
-- # one kind, such as PRIMARY KEY, is only the ALTER TABLE of that constraint.
/* extensions V002-01 V013-01 V013-02 V013-03 */
CREATE TABLE artists (id INT PRIMARY KEY);
CREATE TABLE albums (id INT PRIMARY KEY, artist_id INT REFERENCES artists (id), title VARCHAR(100), UNIQUE (title), CHECK (id > 0));
CREATE INDEX albums_title ON albums (title);
SHOW CREATE TABLE albums WITHOUT INDEXES;
SHOW CREATE TABLE albums without columns, indexes;
SHOW CREATE TABLE albums WITHOUT CONSTRAINTS;
SHOW CREATE TABLE albums ONLY PRIMARY KEY;
SHOW CREATE TABLE albums WITHOUT COLUMNS, CONSTRAINTS, INDEXES;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
--   "ID" INTEGER NOT NULL,
--   "ARTIST_ID" INTEGER,
--   "TITLE" CHARACTER VARYING(100),
--   PRIMARY KEY ("ID"),
--   UNIQUE ("TITLE"),
--   FOREIGN KEY ("ARTIST_ID") REFERENCES "PUBLIC"."ARTISTS" ("ID"),
--   CHECK (ID > 0)
-- );
-- DEFINITION: ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_PRIMARY_KEY" PRIMARY KEY ("ID");
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_UNIQUE_1" UNIQUE ("TITLE");
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_CHECK_1" CHECK (ID > 0);
-- ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_FOREIGN_KEY_1" FOREIGN KEY ("ARTIST_ID") REFERENCES "PUBLIC"."ARTISTS" ("ID");
-- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
--   "ID" INTEGER NOT NULL,
--   "ARTIST_ID" INTEGER,
--   "TITLE" CHARACTER VARYING(100)
-- );
-- CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");
-- DEFINITION: ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_PRIMARY_KEY" PRIMARY KEY ("ID");
-- DEFINITION: 

-- # The two parts of a table can make the table again, with rows that are
-- # loaded between them.
/* extensions V002-01 V013-01 V104-01 */
CREATE TABLE artists (id INT PRIMARY KEY);
CREATE TABLE albums (id INT PRIMARY KEY, artist_id INT REFERENCES artists (id), title VARCHAR(100), UNIQUE (artist_id, title), CONSTRAINT recent CHECK (id > 0));
CREATE INDEX albums_title ON albums (title);
SHOW CREATE TABLE albums;
DROP TABLE albums;
CREATE TABLE "PUBLIC"."ALBUMS" ("ID" INTEGER NOT NULL, "ARTIST_ID" INTEGER, "TITLE" CHARACTER VARYING(100));
INSERT INTO artists (id) VALUES (1);
INSERT INTO albums (id, artist_id, title) VALUES (1, 1, 'Jazz');
ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_PRIMARY_KEY" PRIMARY KEY ("ID");
ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_UNIQUE_1" UNIQUE ("ARTIST_ID", "TITLE");
ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "RECENT" CHECK (ID > 0);
ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_FOREIGN_KEY_1" FOREIGN KEY ("ARTIST_ID") REFERENCES "PUBLIC"."ARTISTS" ("ID");
CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");
SHOW CREATE TABLE albums;
SELECT * FROM albums;
-- msg: CREATE TABLE 1
-- msg: CREATE TABLE 1
-- msg: CREATE INDEX 1
-- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
--   "ID" INTEGER NOT NULL,
--   "ARTIST_ID" INTEGER,
--   "TITLE" CHARACTER VARYING(100),
--   PRIMARY KEY ("ID"),
--   UNIQUE ("ARTIST_ID", "TITLE"),
--   FOREIGN KEY ("ARTIST_ID") REFERENCES "PUBLIC"."ARTISTS" ("ID"),
--   CONSTRAINT "RECENT" CHECK (ID > 0)
-- );
-- CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");
-- msg: DROP TABLE 1
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- msg: INSERT 1
-- msg: ALTER TABLE 1
-- msg: ALTER TABLE 1
-- msg: ALTER TABLE 1
-- msg: ALTER TABLE 1
-- msg: CREATE INDEX 1
-- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
--   "ID" INTEGER NOT NULL,
--   "ARTIST_ID" INTEGER,
--   "TITLE" CHARACTER VARYING(100),
--   PRIMARY KEY ("ID"),
--   UNIQUE ("ARTIST_ID", "TITLE"),
--   FOREIGN KEY ("ARTIST_ID") REFERENCES "PUBLIC"."ARTISTS" ("ID"),
--   CONSTRAINT "RECENT" CHECK (ID > 0)
-- );
-- CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");
-- ID: 1 ARTIST_ID: 1 TITLE: Jazz

-- # A kind can be in the list only one time, also in CONSTRAINTS. ONLY and
-- # WITHOUT are only for TABLE.
/* extensions V013-01 V013-02 V013-03 */
CREATE TABLE t1 (x INT);
CREATE VIEW v1 AS SELECT * FROM t1;
SHOW CREATE TABLE t1 ONLY COLUMNS;
SHOW CREATE TABLE t1 WITHOUT INDEXES;
SHOW CREATE TABLE t1 ONLY COLUMNS, COLUMNS;
SHOW CREATE TABLE t1 ONLY CONSTRAINTS, CHECKS;
SHOW CREATE TABLE t1 ONLY;
SHOW CREATE TABLE t1 ONLY PRIMARY;
SHOW CREATE TABLE t1 ONLY FOREIGN;
SHOW CREATE TABLE t1 ONLY ROWS;
SHOW CREATE TABLE t1 WITHOUT INDEXES, INDEXES;
SHOW CREATE TABLE t1 WITHOUT;
SHOW CREATE VIEW v1 ONLY COLUMNS;
SHOW CREATE VIEW v1 WITHOUT COLUMNS;
-- msg: CREATE TABLE 1
-- msg: CREATE VIEW 1
-- DEFINITION: CREATE TABLE "PUBLIC"."T1" (
--   "X" INTEGER
-- );
-- DEFINITION: CREATE TABLE "PUBLIC"."T1" (
--   "X" INTEGER
-- );
-- error 42601: syntax error: a kind of part is in the list more than one time
-- error 42601: syntax error: a kind of part is in the list more than one time
-- error 42601: syntax error: unexpected end of statement at line 1, column 26 near "CREATE TABLE t1 ONLY"
-- error 42601: syntax error: unexpected end of statement at line 1, column 34 near "TABLE t1 ONLY PRIMARY", expecting KEY
-- error 42601: syntax error: unexpected end of statement at line 1, column 34 near "TABLE t1 ONLY FOREIGN", expecting KEYS
-- error 42601: syntax error: unexpected ROWS at line 1, column 27 near "TABLE t1 ONLY ROWS"
-- error 42601: syntax error: a kind of part is in the list more than one time
-- error 42601: syntax error: unexpected end of statement at line 1, column 29 near "CREATE TABLE t1 WITHOUT"
-- error 42601: syntax error: unexpected ONLY at line 1, column 21 near "CREATE VIEW v1 ONLY COLUMNS"
-- error 42601: syntax error: unexpected WITHOUT at line 1, column 21 near "CREATE VIEW v1 WITHOUT COLUMNS"

-- # WITHOUT is flagged as V013-03.
/* extensions V013-01 V013-03 */
/* flags */
CREATE TABLE t1 (a INT);
SHOW CREATE TABLE t1 WITHOUT INDEXES;
-- #flags
-- msg: CREATE TABLE 1
-- #flags V013-01, V013-03
-- DEFINITION: CREATE TABLE "PUBLIC"."T1" (
--   "A" INTEGER
-- );

-- # A string with a control character (such as a newline) is a Unicode string
-- # in a DEFAULT, a CHECK and a generated column (see SHOW CREATE VIEW).
/* extensions V013-01 */
CREATE TABLE t1 (a VARCHAR(10) DEFAULT 'a<U+000A>b' CHECK (a <> 'c<U+000A>d'), b VARCHAR(20) GENERATED ALWAYS AS (a || 'e<U+000A>f'));
SHOW CREATE TABLE t1;
SELECT column_name, column_default, generation_expression FROM information_schema.columns WHERE table_name = 'T1';
-- msg: CREATE TABLE 1
-- DEFINITION: CREATE TABLE "PUBLIC"."T1" (
--   "A" CHARACTER VARYING(10) DEFAULT U&'a\000Ab',
--   "B" CHARACTER VARYING(20) GENERATED ALWAYS AS (a || U&'e\000Af'),
--   CHECK (A <> U&'c\000Ad')
-- );
-- COLUMN_NAME: A COLUMN_DEFAULT: U&'a\000Ab' GENERATION_EXPRESSION: NULL
-- COLUMN_NAME: B COLUMN_DEFAULT: NULL GENERATION_EXPRESSION: (a || U&'e\000Af')
