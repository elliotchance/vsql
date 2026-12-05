-- # The file functions are vsql extensions (V416) that read and change files.
-- # They can only use the files and directories that the connection allows
-- # (-fs-read-only, -fs-write-only and -fs-read-write of the vsql command).
-- # Each one has a name, which is an absolute path in SQL. The fs
-- # directive adds a path in the directory of
-- # the test (a path that ends with / is a directory that the test creates).

-- # Without any allowed files, no file exists, and / is an empty directory.
VALUES READ_FILE('/a.txt');
VALUES FILE_EXISTS('/a.txt');
VALUES DIR_EXISTS('/');
SELECT * FROM READ_DIR('/');
-- error 58P01: file does not exist: /a.txt
-- COL1: FALSE
-- COL1: TRUE

-- # Every path is absolute, so a.txt is /a.txt. Only the name can be used,
-- # not the path on the file system.
/* fs read_only directory/:/my/dir */
/* fs read_write somepath.txt:secretfile.txt */
VALUES WRITE_FILE('secretfile.txt', 'secret');
VALUES READ_FILE('secretfile.txt');
VALUES READ_FILE('/secretfile.txt');
VALUES READ_FILE('foo.txt');
VALUES READ_FILE('directory');
VALUES READ_FILE('somepath.txt');
VALUES READ_FILE('my/dir');
VALUES READ_FILE('/my');
VALUES READ_FILE('/');
-- COL1: 6
-- COL1: secret
-- COL1: secret
-- error 58P01: file does not exist: /foo.txt
-- error 58P01: file does not exist: /directory
-- error 58P01: file does not exist: /somepath.txt
-- error 22023: invalid parameter value: /my/dir is a directory
-- error 22023: invalid parameter value: /my is a directory
-- error 22023: invalid parameter value: / is a directory

-- # Without a name, the name is the last part of the path. Empty parts and .
-- # are ignored, but .. is an error, so a path can't leave a directory.
/* fs read_write data/ */
VALUES WRITE_FILE('/data/a.txt', 'hello');
VALUES READ_FILE('//data/./a.txt/');
VALUES READ_FILE('data/a.txt');
VALUES READ_FILE('/data/b/../a.txt');
VALUES READ_FILE('/data/a.txt/x');
-- COL1: 5
-- COL1: hello
-- COL1: hello
-- error 22023: invalid parameter value: a file path cannot contain "..": /data/b/../a.txt
-- error 58P01: file does not exist: /data/a.txt/x

-- # WRITE_FILE replaces a file, and APPEND_FILE adds to the end of it. Both
-- # create the file, and return the number of octets that they wrote (the
-- # text is UTF-8).
/* fs read_write data/ */
/* types */
VALUES WRITE_FILE('/data/a.txt', 'abc');
VALUES WRITE_FILE('/data/a.txt', 'x');
VALUES APPEND_FILE('/data/a.txt', 'yé');
VALUES APPEND_FILE('/data/b.txt', '');
VALUES ROW(READ_FILE('/data/a.txt'), FILE_SIZE('/data/a.txt'), READ_FILE('/data/b.txt'), FILE_SIZE('/data/b.txt'));
-- COL1: 3 (BIGINT)
-- COL1: 1 (BIGINT)
-- COL1: 3 (BIGINT)
-- COL1: 0 (BIGINT)
-- COL1: xyé (CHARACTER VARYING) COL2: 4 (BIGINT) COL3:  (CHARACTER VARYING) COL4: 0 (BIGINT)

-- # The directory of a new file must exist, and a directory can't be
-- # written.
/* fs read_write data/ */
VALUES WRITE_FILE('/data/x/a.txt', 'a');
VALUES APPEND_FILE('/data/x/a.txt', 'a');
VALUES WRITE_FILE('/data', 'a');
VALUES APPEND_FILE('/data', 'a');
-- error 58P01: file does not exist: /data/x/a.txt
-- error 58P01: file does not exist: /data/x/a.txt
-- error 22023: invalid parameter value: /data is a directory
-- error 22023: invalid parameter value: /data is a directory

-- # fs read_only is read-only. So are / and the directories before a name.
/* fs read_write data/:/w */
/* fs read_only data/:/r/o */
VALUES WRITE_FILE('/w/a.txt', 'a');
VALUES READ_FILE('/r/o/a.txt');
VALUES WRITE_FILE('/r/o/a.txt', 'b');
VALUES APPEND_FILE('/r/o/a.txt', 'b');
VALUES DELETE_FILE('/r/o/a.txt');
VALUES MAKE_DIR('/r/o/d');
VALUES REMOVE_DIR('/r/o');
VALUES WRITE_FILE('/r', 'b');
VALUES MAKE_DIR('/r/x');
VALUES WRITE_FILE('/a.txt', 'b');
VALUES REMOVE_DIR('/');
-- COL1: 1
-- COL1: a
-- error 42501: insufficient privilege: /r/o/a.txt is read-only
-- error 42501: insufficient privilege: /r/o/a.txt is read-only
-- error 42501: insufficient privilege: /r/o/a.txt is read-only
-- error 42501: insufficient privilege: /r/o/d is read-only
-- error 42501: insufficient privilege: /r/o is read-only
-- error 42501: insufficient privilege: /r is read-only
-- error 58P01: file does not exist: /r/x
-- error 58P01: file does not exist: /a.txt
-- error 42501: insufficient privilege: / is read-only

-- # fs write_only can be changed, but not read. FILE_EXISTS and DIR_EXISTS
-- # still work. READ_DIR of / lists it, without its size or time.
/* fs write_only data/:/w */
/* fs read_write data/:/rw */
VALUES WRITE_FILE('/w/a.txt', 'a');
VALUES APPEND_FILE('/w/a.txt', 'b');
VALUES MAKE_DIR('/w/d/e');
VALUES ROW(FILE_EXISTS('/w/a.txt'), DIR_EXISTS('/w/d'));
VALUES READ_FILE('/w/a.txt');
VALUES READ_FILE('/w/a.txt', 0, 1);
VALUES FILE_SIZE('/w/a.txt');
SELECT * FROM READ_DIR('/w');
SELECT name, type, size, modified IS NULL AS m FROM READ_DIR('/');
VALUES READ_FILE('/rw/a.txt');
VALUES ROW(REMOVE_DIR('/w/d/e'), DELETE_FILE('/w/a.txt'));
-- COL1: 1
-- COL1: 1
-- COL1: TRUE
-- COL1: TRUE COL2: TRUE
-- error 42501: insufficient privilege: /w/a.txt is write-only
-- error 42501: insufficient privilege: /w/a.txt is write-only
-- error 42501: insufficient privilege: /w/a.txt is write-only
-- error 42501: insufficient privilege: /w is write-only
-- NAME: rw TYPE: DIRECTORY SIZE: NULL M: FALSE
-- NAME: w TYPE: DIRECTORY SIZE: NULL M: TRUE
-- COL1: ab
-- COL1: TRUE COL2: TRUE

-- # FILE_EXISTS is only TRUE for a file, and DIR_EXISTS is only TRUE for a
-- # directory (also / and the directories before a name). FILE_SIZE is only
-- # for a file.
/* fs read_write data/:/x/data */
/* types */
VALUES WRITE_FILE('/x/data/a.txt', '12345');
VALUES ROW(FILE_EXISTS('/x/data/a.txt'), FILE_EXISTS('/x/data'), FILE_EXISTS('/x'), FILE_EXISTS('/x/data/b.txt'), FILE_EXISTS('/y'));
VALUES ROW(DIR_EXISTS('/x/data/a.txt'), DIR_EXISTS('/x/data'), DIR_EXISTS('/x'), DIR_EXISTS('/x/data/b.txt'), DIR_EXISTS('/y'));
VALUES FILE_SIZE('/x/data/a.txt');
VALUES FILE_SIZE('/x/data');
VALUES FILE_SIZE('/x/data/b.txt');
-- COL1: 5 (BIGINT)
-- COL1: TRUE (BOOLEAN) COL2: FALSE (BOOLEAN) COL3: FALSE (BOOLEAN) COL4: FALSE (BOOLEAN) COL5: FALSE (BOOLEAN)
-- COL1: FALSE (BOOLEAN) COL2: TRUE (BOOLEAN) COL3: TRUE (BOOLEAN) COL4: FALSE (BOOLEAN) COL5: FALSE (BOOLEAN)
-- COL1: 5 (BIGINT)
-- error 22023: invalid parameter value: /x/data is a directory
-- error 58P01: file does not exist: /x/data/b.txt

-- # READ_FILE(path, offset, size) reads up to size characters, from the
-- # character at offset (0 is the first). A negative offset is from the end.
-- # The offset must be in the file, or at its end.
/* fs read_write data/ */
VALUES WRITE_FILE('/data/a.txt', 'héllo');
VALUES ROW(READ_FILE('/data/a.txt', 0, 2), READ_FILE('/data/a.txt', 1, 3), READ_FILE('/data/a.txt', 3, 100), CHAR_LENGTH(READ_FILE('/data/a.txt', 5, 1)), CHAR_LENGTH(READ_FILE('/data/a.txt', 2, 0)));
VALUES ROW(READ_FILE('/data/a.txt', -1, 1), READ_FILE('/data/a.txt', -4, 2), READ_FILE('/data/a.txt', -5, 10));
VALUES READ_FILE('/data/a.txt', 6, 1);
VALUES READ_FILE('/data/a.txt', -6, 1);
VALUES READ_FILE('/data/a.txt', 0, -1);
VALUES READ_FILE('/data/a.txt', 0, 10485761);
VALUES READ_FILE('/data/a.txt', 0, 10485760);
VALUES READ_FILE('/data', 0, 1);
VALUES ROW(READ_FILE('/data/a.txt', CAST(NULL AS INT), 1), READ_FILE('/data/a.txt', 0, CAST(NULL AS INT)));
-- COL1: 6
-- COL1: hé COL2: éll COL3: lo COL4: 0 COL5: 0
-- COL1: o COL2: él COL3: héllo
-- error 22011: substring error
-- error 22011: substring error
-- error 22023: invalid parameter value: READ_FILE size must be from 0 to 10485760
-- error 22023: invalid parameter value: READ_FILE size must be from 0 to 10485760
-- COL1: héllo
-- error 22023: invalid parameter value: /data is a directory
-- COL1: NULL COL2: NULL

-- # DELETE_FILE, MAKE_DIR and REMOVE_DIR are TRUE when they changed
-- # something, and FALSE when there was nothing to do. MAKE_DIR creates the
-- # directories before it, and REMOVE_DIR only removes an empty directory.
/* fs read_write data/ */
/* types */
VALUES MAKE_DIR('/data/d');
VALUES MAKE_DIR('/data/d');
VALUES MAKE_DIR('/data/x/y/z');
VALUES DIR_EXISTS('/data/x/y/z');
VALUES WRITE_FILE('/data/d/a.txt', 'a');
VALUES MAKE_DIR('/data/d/a.txt');
VALUES MAKE_DIR('/data/d/a.txt/e/f');
VALUES REMOVE_DIR('/data/d');
VALUES REMOVE_DIR('/data/d/a.txt');
VALUES DELETE_FILE('/data/d');
VALUES DELETE_FILE('/data/d/a.txt');
VALUES DELETE_FILE('/data/d/a.txt');
VALUES REMOVE_DIR('/data/d');
VALUES REMOVE_DIR('/data/d');
VALUES FILE_EXISTS('/data/d');
-- COL1: TRUE (BOOLEAN)
-- COL1: FALSE (BOOLEAN)
-- COL1: TRUE (BOOLEAN)
-- COL1: TRUE (BOOLEAN)
-- COL1: 1 (BIGINT)
-- error 22023: invalid parameter value: /data/d/a.txt is a file
-- error 58P01: file does not exist: /data/d/a.txt/e/f
-- error 22023: invalid parameter value: /data/d is not empty
-- error 22023: invalid parameter value: /data/d/a.txt is a file
-- error 22023: invalid parameter value: /data/d is a directory
-- COL1: TRUE (BOOLEAN)
-- COL1: FALSE (BOOLEAN)
-- COL1: TRUE (BOOLEAN)
-- COL1: FALSE (BOOLEAN)
-- COL1: FALSE (BOOLEAN)

-- # A file name can be the name of a file that doesn't exist yet. It can be
-- # created, deleted, and created again.
/* fs read_write new.txt:/n.txt */
VALUES FILE_EXISTS('/n.txt');
VALUES DELETE_FILE('/n.txt');
VALUES WRITE_FILE('/n.txt', 'n');
VALUES DELETE_FILE('/n.txt');
VALUES APPEND_FILE('/n.txt', 'm');
VALUES READ_FILE('/n.txt');
-- COL1: FALSE
-- COL1: FALSE
-- COL1: 1
-- COL1: TRUE
-- COL1: 1
-- COL1: m

-- # READ_DIR(path) is a table in FROM, with a row for each file and directory
-- # in a directory, ordered by name. SIZE is NULL for a directory. A name that
-- # starts with . is listed, but . and .. are not.
/* fs read_write data/ */
/* types */
VALUES WRITE_FILE('/data/.hidden', '');
VALUES WRITE_FILE('/data/b.txt', 'bb');
VALUES MAKE_DIR('/data/a');
VALUES WRITE_FILE('/data/a/c.txt', 'c');
VALUES WRITE_FILE('/data/é.txt', '');
SELECT name, path, type, size, modified IS NOT NULL AS m FROM READ_DIR('/data');
SELECT name, path, type, size FROM READ_DIR('/data/a');
-- COL1: 0 (BIGINT)
-- COL1: 2 (BIGINT)
-- COL1: TRUE (BOOLEAN)
-- COL1: 1 (BIGINT)
-- COL1: 0 (BIGINT)
-- NAME: .hidden (CHARACTER VARYING(7)) PATH: /data/.hidden (CHARACTER VARYING(13)) TYPE: FILE (CHARACTER VARYING(4)) SIZE: 0 (BIGINT) M: TRUE (BOOLEAN)
-- NAME: a (CHARACTER VARYING(1)) PATH: /data/a (CHARACTER VARYING(7)) TYPE: DIRECTORY (CHARACTER VARYING(9)) SIZE: NULL (BIGINT) M: TRUE (BOOLEAN)
-- NAME: b.txt (CHARACTER VARYING(5)) PATH: /data/b.txt (CHARACTER VARYING(11)) TYPE: FILE (CHARACTER VARYING(4)) SIZE: 2 (BIGINT) M: TRUE (BOOLEAN)
-- NAME: é.txt (CHARACTER VARYING(5)) PATH: /data/é.txt (CHARACTER VARYING(11)) TYPE: FILE (CHARACTER VARYING(4)) SIZE: 0 (BIGINT) M: TRUE (BOOLEAN)
-- NAME: c.txt (CHARACTER VARYING(5)) PATH: /data/a/c.txt (CHARACTER VARYING(13)) TYPE: FILE (CHARACTER VARYING(4)) SIZE: 1 (BIGINT)

-- # / and the directories before a name list the names. They have no size
-- # or time. A name of a file that doesn't exist (yet) isn't listed.
/* fs read_write data/:/x/data */
/* fs read_only data/:/x/y/z */
/* fs read_write new.txt:/n.txt */
SELECT * FROM READ_DIR('/');
SELECT name, path, type, size, modified IS NULL AS m FROM READ_DIR('/x');
SELECT name, type FROM READ_DIR('/x/y');
-- NAME: x PATH: /x TYPE: DIRECTORY SIZE: NULL MODIFIED: NULL
-- NAME: data PATH: /x/data TYPE: DIRECTORY SIZE: NULL M: FALSE
-- NAME: y PATH: /x/y TYPE: DIRECTORY SIZE: NULL M: TRUE
-- NAME: z TYPE: DIRECTORY

-- # The columns can be renamed, and READ_DIR can be joined.
/* fs read_write data/ */
VALUES WRITE_FILE('/data/a.txt', 'aaa');
VALUES WRITE_FILE('/data/b.txt', 'b');
SELECT d.n, d.s FROM READ_DIR('/data') AS d (n, p, t, s, m) WHERE d.s > 1;
SELECT r.name, READ_FILE(r.path) FROM READ_DIR('data') AS r;
-- COL1: 3
-- COL1: 1
-- N: a.txt S: 3
-- NAME: a.txt COL2: aaa
-- NAME: b.txt COL2: b

-- # The argument must be text. NULL has no rows.
/* fs read_write data/ */
SELECT * FROM READ_DIR(CAST(NULL AS VARCHAR));
SELECT * FROM READ_DIR(1);
SELECT * FROM READ_DIR('/data', '/data');
SELECT * FROM READ_DIR('/nope');
SELECT * FROM READ_DIR('/data/a.txt');
VALUES WRITE_FILE('/data/a.txt', 'a');
SELECT * FROM READ_DIR('/data/a.txt');
SELECT * FROM READ_DIR(MAX('/data'));
-- error 42883: function does not exist: READ_DIR(INTEGER)
-- error 42883: function does not exist: READ_DIR(CHARACTER(5), CHARACTER(5))
-- error 58P01: file does not exist: /nope
-- error 58P01: file does not exist: /data/a.txt
-- COL1: 1
-- error 22023: invalid parameter value: /data/a.txt is a file
-- error 42601: syntax error: an aggregate function cannot be used in READ_DIR

-- # A NULL argument is NULL, and doesn't change anything.
/* fs read_write data/ */
/* types */
VALUES ROW(READ_FILE(CAST(NULL AS VARCHAR)), WRITE_FILE(CAST(NULL AS VARCHAR), 'a'), WRITE_FILE('/data/a.txt', CAST(NULL AS VARCHAR)), APPEND_FILE('/data/a.txt', CAST(NULL AS VARCHAR)));
VALUES ROW(FILE_EXISTS(CAST(NULL AS VARCHAR)), FILE_SIZE(CAST(NULL AS VARCHAR)), DELETE_FILE(CAST(NULL AS VARCHAR)), MAKE_DIR(CAST(NULL AS VARCHAR)), REMOVE_DIR(CAST(NULL AS VARCHAR)), DIR_EXISTS(CAST(NULL AS VARCHAR)));
VALUES FILE_EXISTS('/data/a.txt');
-- COL1: NULL (CHARACTER VARYING) COL2: NULL (BIGINT) COL3: NULL (BIGINT) COL4: NULL (BIGINT)
-- COL1: UNKNOWN (BOOLEAN) COL2: NULL (BIGINT) COL3: UNKNOWN (BOOLEAN) COL4: UNKNOWN (BOOLEAN) COL5: UNKNOWN (BOOLEAN) COL6: UNKNOWN (BOOLEAN)
-- COL1: FALSE (BOOLEAN)

-- # The functions do more than return a value, so they can't be in a CHECK.
CREATE TABLE c (a VARCHAR(10), CHECK (FILE_EXISTS(a)));
-- error 42601: syntax error: non-deterministic function FILE_EXISTS cannot be used in a CHECK constraint

-- # A change to a file is not part of the transaction, so ROLLBACK doesn't
-- # undo it.
/* fs read_write data/ */
START TRANSACTION;
VALUES WRITE_FILE('/data/a.txt', 'a');
ROLLBACK;
VALUES READ_FILE('/data/a.txt');
-- msg: START TRANSACTION
-- COL1: 1
-- msg: ROLLBACK
-- COL1: a

-- # EXPLAIN shows READ_DIR.
/* extensions V001-01 */
EXPLAIN SELECT * FROM READ_DIR('/');
-- EXPLAIN: READ_DIR:
-- EXPLAIN:   READ DIR (NAME CHARACTER VARYING, PATH CHARACTER VARYING, TYPE CHARACTER VARYING, SIZE BIGINT, MODIFIED TIMESTAMP(0) WITH TIME ZONE) = '/'
-- EXPLAIN: TABLE READ_DIR (NAME CHARACTER VARYING, PATH CHARACTER VARYING, TYPE CHARACTER VARYING, SIZE BIGINT, MODIFIED TIMESTAMP(0) WITH TIME ZONE)
-- EXPLAIN: EXPR (READ_DIR.NAME CHARACTER VARYING, READ_DIR.PATH CHARACTER VARYING, READ_DIR.TYPE CHARACTER VARYING, READ_DIR.SIZE BIGINT, READ_DIR.MODIFIED TIMESTAMP(0) WITH TIME ZONE)

/* flags */
/* fs read_write data/ */
VALUES READ_FILE('/data/a.txt');
VALUES WRITE_FILE('/data/a.txt', 'a');
VALUES APPEND_FILE('/data/a.txt', 'a');
VALUES FILE_EXISTS('/data/a.txt');
VALUES FILE_SIZE('/data/a.txt');
VALUES DELETE_FILE('/data/a.txt');
VALUES MAKE_DIR('/data/d');
VALUES REMOVE_DIR('/data/d');
SELECT name FROM READ_DIR('/data');
VALUES DIR_EXISTS('/data');
-- #flags F641, F661, V416-01
-- error 58P01: file does not exist: /data/a.txt
-- #flags F641, F661, V416-02
-- COL1: 1
-- #flags F641, F661, V416-03
-- COL1: 1
-- #flags F641, F661, V416-04
-- COL1: TRUE
-- #flags F641, F661, V416-05
-- COL1: 2
-- #flags F641, F661, V416-06
-- COL1: TRUE
-- #flags F641, F661, V416-07
-- COL1: TRUE
-- #flags F641, F661, V416-08
-- COL1: TRUE
-- #flags V416-09
-- #flags F641, F661, V416-10
-- COL1: TRUE
