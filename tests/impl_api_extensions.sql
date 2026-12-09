-- # A program registers an extension, and VSQL.EXTENSIONS shows it with the
-- # version that is installed (NULL until it is installed).
/* register_extension demo 1.0.0 */
/* extensions V201-01 */
SELECT name, version, installed_version FROM vsql.extensions;
SELECT EXT_DEMO() AS x;
-- NAME: DEMO VERSION: 1.0.0 INSTALLED_VERSION: NULL
-- X: 7

-- # CREATE EXTENSION runs the install function of the extension (which
-- # registers the function EXT_DEMO in this test), and then VSQL.EXTENSIONS
-- # shows the version.
/* register_extension demo 1.0.0 */
/* extensions V020-01 V201-01 */
CREATE EXTENSION demo;
SELECT name, version, installed_version FROM vsql.extensions;
SELECT EXT_DEMO() AS x;
SELECT EXT_INSTALLED_DEMO() AS x;
-- msg: CREATE EXTENSION 1
-- NAME: DEMO VERSION: 1.0.0 INSTALLED_VERSION: 1.0.0
-- X: 7
-- X: 9

-- # The name is uppercase, like every name in the catalog.
/* register_extension Demo 1.0.0 */
/* extensions V020-01 */
CREATE EXTENSION demo;
SELECT name FROM vsql.extensions;
-- msg: CREATE EXTENSION 1
-- NAME: DEMO

-- # Without an extension, the view has no rows.
SELECT COUNT(*) FROM vsql.extensions;
-- COL1: 0

-- # A name can only be registered once.
/* register_extension demo 1.0.0 */
/* register_extension DEMO 2.0.0 */
-- error 42710: duplicate extension: DEMO

-- # The version cannot be empty.
/* register_extension demo */
-- error 22023: invalid parameter value: the version of an extension cannot be empty

-- # An extension that is not registered cannot be installed.
/* extensions V020-01 */
CREATE EXTENSION nope;
-- error 42704: no such extension: NOPE

-- # An extension can only be installed once, unless IF NOT EXISTS.
/* register_extension demo 1.0.0 */
/* extensions V020-01 V020-02 */
CREATE EXTENSION demo;
CREATE EXTENSION demo;
CREATE EXTENSION IF NOT EXISTS demo;
-- msg: CREATE EXTENSION 1
-- error 42710: duplicate extension: DEMO
-- msg: CREATE EXTENSION 0

-- # An extension requires others: they must be registered, and installed
-- # before it.
/* register_extension base 1.0.0 */
/* register_extension demo 1.0.0 requires base */
/* extensions V020-01 */
CREATE EXTENSION demo;
-- error 42704: no such extension: BASE

/* register_extension base 1.0.0 */
/* register_extension demo 1.0.0 requires base */
/* extensions V020-01 */
CREATE EXTENSION base;
CREATE EXTENSION demo;
SELECT name, '[' || requires || ']' AS r, installed_version
  FROM vsql.extensions ORDER BY name;
-- msg: CREATE EXTENSION 1
-- msg: CREATE EXTENSION 1
-- NAME: BASE R: [] INSTALLED_VERSION: 1.0.0
-- NAME: DEMO R: [BASE] INSTALLED_VERSION: 1.0.0

-- # A required extension must be registered first.
/* register_extension demo 1.0.0 requires nope */
-- error 42704: no such extension: NOPE

-- # The version must be the one that is registered.
/* register_extension demo 1.0.0 */
/* extensions V020-01 */
CREATE EXTENSION demo VERSION '9.9.9';
-- error 0A000: extension DEMO has no version 9.9.9, only 1.0.0

-- # The schema must exist, cannot be a system schema, and is kept in the
-- # extension's definition.
/* register_extension demo 1.0.0 */
/* register_extension other 1.0.0 */
/* extensions V020-01 */
CREATE SCHEMA s;
CREATE EXTENSION demo SCHEMA s;
SELECT name, schema FROM vsql.extensions;
CREATE EXTENSION other SCHEMA nope;
CREATE EXTENSION other SCHEMA vsql;
-- msg: CREATE SCHEMA 1
-- msg: CREATE EXTENSION 1
-- NAME: DEMO SCHEMA: S
-- NAME: OTHER SCHEMA: NULL
-- error 3F000: invalid schema name: NOPE
-- error 42501: insufficient privilege: VSQL is read-only

-- # DROP EXTENSION removes it, and its objects stay.
/* register_extension demo 1.0.0 */
/* extensions V020-01 V021-01 V021-03 V201-01 */
CREATE EXTENSION demo;
DROP EXTENSION demo;
SELECT name, installed_version FROM vsql.extensions;
SELECT EXT_DEMO() AS x;
-- msg: CREATE EXTENSION 1
-- msg: DROP EXTENSION 1
-- NAME: DEMO INSTALLED_VERSION: NULL
-- X: 7

-- # DROP EXTENSION of an extension that is not installed is an error, unless
-- # IF EXISTS.
/* extensions V021-01 V021-02 V021-03 */
DROP EXTENSION nope;
DROP EXTENSION IF EXISTS nope;
-- error 42704: no such extension: NOPE
-- msg: DROP EXTENSION 0

-- # Without CASCADE, an extension that another one requires cannot be dropped.
/* register_extension base 1.0.0 */
/* register_extension demo 1.0.0 requires base */
/* extensions V020-01 V021-01 V021-03 */
CREATE EXTENSION base;
CREATE EXTENSION demo;
DROP EXTENSION base;
DROP EXTENSION base CASCADE;
SELECT name, installed_version FROM vsql.extensions ORDER BY name;
-- msg: CREATE EXTENSION 1
-- msg: CREATE EXTENSION 1
-- error 2BP01: dependent objects still exist on BASE
-- msg: DROP EXTENSION 2
-- NAME: BASE INSTALLED_VERSION: NULL
-- NAME: DEMO INSTALLED_VERSION: NULL

-- # ALTER EXTENSION ... UPDATE upgrades it, or does nothing if it is current.
/* register_extension demo 2.0.0 */
/* extensions V020-01 V022-01 */
CREATE EXTENSION demo;
ALTER EXTENSION demo UPDATE;
ALTER EXTENSION demo UPDATE TO '9.9.9';
-- msg: CREATE EXTENSION 1
-- msg: ALTER EXTENSION 0
-- error 0A000: extension DEMO has no upgrade path from 2.0.0 to 9.9.9

-- # ALTER EXTENSION ... UPDATE runs each upgrade to the target version.
/* register_extension demo 1.0.0 upgrade 2.0.0 */
/* extensions V020-01 V022-01 V201-01 */
CREATE EXTENSION demo;
ALTER EXTENSION demo UPDATE TO '2.0.0';
SELECT name, installed_version FROM vsql.extensions;
SELECT EXT_UPGRADED() AS x;
-- msg: CREATE EXTENSION 1
-- msg: ALTER EXTENSION 1
-- NAME: DEMO INSTALLED_VERSION: 2.0.0
-- X: 8

-- # An extension is in the file, so a different connection sees it (but it
-- # does not have the extension registered).
/* connection a */
/* register_extension demo 1.0.0 */
/* extensions V020-01 V201-01 */
CREATE EXTENSION demo;
/* connection b */
/* register_extension demo 1.0.0 */
SELECT name, version, installed_version FROM vsql.extensions;
SELECT EXT_DEMO() AS x;
-- a: msg: CREATE EXTENSION 1
-- b: NAME: DEMO VERSION: 1.0.0 INSTALLED_VERSION: 1.0.0
-- b: X: 7

-- # Reading the view is a vsql extension (V605-01).
/* register_extension demo 1.0.0 */
/* flags */
SELECT name FROM vsql.extensions;
-- #flags V605-01
-- NAME: DEMO

-- # The PostgreSQL catalogs have the extensions: pg_available_extensions has
-- # the version of each, and pg_extension has only the ones that are
-- # installed.
/* postgresql */
/* register_extension demo 1.0.0 */
SELECT name, default_version, installed_version FROM pg_available_extensions;
-- NAME: DEMO DEFAULT_VERSION: 1.0.0 INSTALLED_VERSION: NULL

/* postgresql */
/* register_extension demo 1.0.0 */
/* extensions V020-01 */
CREATE EXTENSION demo;
SELECT extname, extversion FROM pg_extension;
SELECT name, installed_version FROM pg_available_extensions;
SELECT e.extname, n.nspname FROM pg_extension AS e JOIN pg_namespace AS n ON n.oid = e.extnamespace;
-- msg: CREATE EXTENSION 1
-- EXTNAME: DEMO EXTVERSION: 1.0.0
-- NAME: DEMO INSTALLED_VERSION: 1.0.0
-- EXTNAME: DEMO NSPNAME: PUBLIC

-- # Each statement and option is flagged (V020, V021 and V022).
/* register_extension demo 1.0.0 */
/* extensions V020-01 V020-02 */
/* flags */
CREATE EXTENSION IF NOT EXISTS demo;
-- #flags V020-01, V020-02
-- msg: CREATE EXTENSION 1

/* extensions V021-01 V021-02 V021-03 */
/* flags */
DROP EXTENSION IF EXISTS demo;
-- #flags V021-01, V021-02, V021-03
-- msg: DROP EXTENSION 0

/* extensions V021-01 V021-02 */
/* flags */
DROP EXTENSION IF EXISTS demo CASCADE;
-- #flags F032, V021-01, V021-02
-- msg: DROP EXTENSION 0

/* register_extension demo 1.0.0 */
/* extensions V020-01 V022-01 */
/* flags */
CREATE EXTENSION demo;
ALTER EXTENSION demo UPDATE;
-- #flags V020-01
-- msg: CREATE EXTENSION 1
-- #flags V022-01
-- msg: ALTER EXTENSION 0