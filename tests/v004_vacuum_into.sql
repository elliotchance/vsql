-- # INTO (V004-02) writes a new file. No page is removed from the source.
/* extensions V004-01 V004-02 */
/* fs write_only backups/ */
/* flags */
VACUUM INTO '/backups/a.vsql';
-- #flags V004-01, V004-02
-- msg: VACUUM 4 0

-- # INTO takes one catalog. A timeout leaves no file, so a later statement
-- # can use the name.
/* extensions V004-01 V004-02 */
/* fs read_write backups/ */
/* create_catalog OTHER */
VACUUM ON CATALOG other INTO '/backups/other.vsql' TIMEOUT 0;
VALUES FILE_EXISTS('/backups/other.vsql');
SELECT object_catalog, pages_read, pages_freed, is_finished FROM vsql.last_vacuum;
VACUUM ON CATALOG other FULL INTO '/backups/other.vsql';
VALUES FILE_EXISTS('/backups/other.vsql');
SELECT object_catalog, pages_freed, is_finished FROM vsql.last_vacuum;
VACUUM INTO '/backups/other.vsql';
SELECT COUNT(*) FROM vsql.last_vacuum;
-- msg: VACUUM 0 0
-- COL1: FALSE
-- OBJECT_CATALOG: OTHER PAGES_READ: 0 PAGES_FREED: 0 IS_FINISHED: NO
-- msg: VACUUM 4 0
-- COL1: TRUE
-- OBJECT_CATALOG: OTHER PAGES_FREED: 0 IS_FINISHED: YES
-- error 22023: invalid parameter value: /backups/other.vsql already exists
-- COL1: 0

-- # The file has to be in the files of the connection and writable.
/* extensions V004-01 V004-02 */
/* fs read_only ro/ */
/* fs read_write rw/ */
VACUUM INTO '/outside';
VACUUM INTO '/ro/a';
VACUUM INTO '/rw';
VACUUM INTO '/rw/missing/a';
VACUUM ON CATALOG missing INTO '/rw/new';
-- error 58P01: file does not exist: /outside
-- error 42501: insufficient privilege: /ro/a is read-only
-- error 22023: invalid parameter value: /rw already exists
-- error 58P01: file does not exist: /rw/missing/a
-- error 3D000: invalid catalog name: MISSING

-- # INTO always packs the whole catalog.
VACUUM ON ALL INTO 'a';
VACUUM ON CATALOG c CATALOG d INTO 'a';
VACUUM ON SCHEMA s INTO 'a';
VACUUM ON TABLE t INTO 'a';
VACUUM ON INDEX i INTO 'a';
VACUUM INTO 'a' COMPACT;
VACUUM FREE PAGES INTO 'a';
VACUUM ANALYZE INTO 'a';
VACUUM INTO 'a' INTO 'b';
-- error 42601: syntax error: VACUUM INTO can only copy one catalog
-- error 42601: syntax error: VACUUM INTO can only copy one catalog
-- error 42601: syntax error: VACUUM INTO can only copy one catalog
-- error 42601: syntax error: VACUUM INTO can only copy one catalog
-- error 42601: syntax error: VACUUM INTO can only copy one catalog
-- error 42601: syntax error: VACUUM INTO cannot have COMPACT or FREE PAGES
-- error 42601: syntax error: VACUUM INTO cannot have COMPACT or FREE PAGES
-- error 42601: syntax error: VACUUM ANALYZE can't have INTO
-- error 42601: syntax error: VACUUM INTO is given more than once

-- # A failure or timeout after the last page leaves no file. A log of
-- # another database must never be applied to a new copy.
/* extensions V004-01 V004-02 */
/* fs read_write out/ */
/* fault create_file */
VACUUM INTO '/out/new';
/* fault write_version */
VACUUM INTO '/out/new';
/* fault vacuum_short_write */
VACUUM INTO '/out/new';
/* fault vacuum_timeout */
VACUUM INTO '/out/new' TIMEOUT 600;
SELECT pages_freed, is_finished FROM vsql.last_vacuum;
VALUES FILE_EXISTS('/out/new');
VALUES WRITE_FILE('/out/new.wal', 'keep');
VACUUM INTO '/out/new';
VALUES FILE_EXISTS('/out/new');
VALUES READ_FILE('/out/new.wal');
-- error 58030: create_file failed (fault injected by test)
-- error 25006: read-only sql transaction: database needs file format 1 to be changed, but this version of vsql only supports up to 17
-- error 58030: incomplete write to the copy
-- msg: VACUUM 4 0
-- PAGES_FREED: 0 IS_FINISHED: NO
-- COL1: FALSE
-- COL1: 4
-- error 22023: invalid parameter value: /out/new already has a log
-- COL1: FALSE
-- COL1: keep

-- # A rollback cannot remove a copy.
/* extensions V004-01 V004-02 */
/* fs read_write backups/ */
START TRANSACTION;
VACUUM INTO '/backups/copy.vsql';
ROLLBACK;
VALUES FILE_EXISTS('/backups/copy.vsql');
-- msg: START TRANSACTION
-- error 25001: invalid transaction state: active sql transaction
-- msg: ROLLBACK
-- COL1: FALSE
