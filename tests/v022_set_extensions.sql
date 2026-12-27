-- # SET EXTENSIONS is a vsql extension (V022-01). It enables an extension on the
-- # connection, so the connection has its functions and virtual tables.
/* extensions V022-01 */
/* extension greeting disabled 1.2.3 Says hello */
/* flags */
SET EXTENSIONS ENABLE 'greeting';
-- #flags V022-01
-- msg: SET EXTENSIONS 1

/* extensions V021-01 V022-01 */
/* extension greeting disabled 1.2.3 Says hello */
VALUES greeting();
SELECT x FROM greeting_table;
SET EXTENSIONS ENABLE 'greeting';
VALUES greeting();
SELECT x FROM greeting_table;
SHOW EXTENSIONS;
-- error 42883: function does not exist: GREETING()
-- error 42P01: no such table: ":memory:".PUBLIC.GREETING_TABLE
-- msg: SET EXTENSIONS 1
-- COL1: greeting
-- X: 42
-- NAME: greeting VERSION: 1.2.3 DESCRIPTION: Says hello IS_ENABLED: YES IS_ENABLED_ON_CONNECTION: NO LINKAGE: STATIC

-- # An extension that is enabled already does not run again. An extension can
-- # have nothing to run.
/* extensions V022-01 */
/* extension greeting disabled */
/* extension basic disabled */
set extensions enable 'greeting';
SET EXTENSIONS ENABLE 'greeting';
SET EXTENSIONS ENABLE 'basic';
SELECT name, is_enabled FROM vsql.extensions;
-- msg: SET EXTENSIONS 1
-- msg: SET EXTENSIONS 1
-- msg: SET EXTENSIONS 1
-- NAME: greeting IS_ENABLED: YES
-- NAME: basic IS_ENABLED: YES

-- # If the extension fails, it is not enabled, and the connection does not have
-- # the objects that it registered. It fails the same the next time.
/* extensions V022-01 */
/* extension failing disabled */
SET EXTENSIONS ENABLE 'failing';
VALUES failing();
SELECT x FROM failing_table;
SELECT is_enabled FROM vsql.extensions;
SET EXTENSIONS ENABLE 'failing';
-- error 22023: invalid parameter value: extension failing failed
-- error 42883: function does not exist: FAILING()
-- error 42P01: no such table: ":memory:".PUBLIC.FAILING_TABLE
-- IS_ENABLED: NO
-- error 22023: invalid parameter value: extension failing failed

-- # An extension can run statements, also SET EXTENSIONS.
/* extensions V022-01 */
/* extension nested disabled */
/* extension greeting disabled */
SET EXTENSIONS ENABLE 'nested';
SELECT x FROM nested_rows;
VALUES greeting();
-- msg: SET EXTENSIONS 1
-- X: nested
-- COL1: greeting

-- # In a transaction. ROLLBACK does not disable the extension.
/* extensions V022-01 */
/* extension greeting disabled */
START TRANSACTION;
SET EXTENSIONS ENABLE 'greeting';
ROLLBACK;
VALUES greeting();
-- msg: START TRANSACTION
-- msg: SET EXTENSIONS 1
-- msg: ROLLBACK
-- COL1: greeting

-- # The name is a character string that is an extension of the connection.
/* extensions V022-01 */
/* extension greeting disabled */
SET EXTENSIONS ENABLE 'other';
SET EXTENSIONS ENABLE 1;
SET EXTENSIONS ENABLE NULL;
SET EXTENSIONS ENABLE greeting;
-- error 22023: invalid parameter value: unknown extension: other
-- error 42804: data type mismatch for SET EXTENSIONS: expected character string but got INTEGER
-- error 42601: syntax error: unexpected NULL at line 1, column 23 near "SET EXTENSIONS ENABLE NULL"
-- error 42601: syntax error: unexpected identifier at line 1, column 23 near "SET EXTENSIONS ENABLE greeting"

/* params 'greeting' */
/* extensions V022-01 */
/* extension greeting disabled */
SET EXTENSIONS ENABLE ?;
-- #params SET EXTENSIONS ENABLE 'greeting'
-- msg: SET EXTENSIONS 1

-- # There is no DISABLE. A new connection does not have the extension enabled.
/* extensions V022-01 */
/* extension greeting enabled */
SET EXTENSIONS DISABLE 'greeting';
SET EXTENSIONS 'greeting';
SET EXTENSIONS;
EXPLAIN SET EXTENSIONS ENABLE 'greeting';
-- error 0A000: SET EXTENSIONS DISABLE (open a new connection)
-- error 42601: syntax error: SET EXTENSIONS must be followed by ENABLE
-- error 42601: syntax error: SET EXTENSIONS must be followed by ENABLE
-- error 42601: syntax error: Cannot EXPLAIN SET EXTENSIONS
