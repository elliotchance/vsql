-- # VSQL.EXTENSIONS (V605-01) has the extensions of the connection.
-- # SHOW EXTENSIONS is a query of it.
/* flags */
SELECT * FROM vsql.extensions;
-- #flags V605-01

/* extension greeting enabled_on_connection 1.2.3 Says hello to each connection */
/* extension basic disabled */
SELECT name, version, is_enabled FROM vsql.extensions WHERE version <> '0.0.0';
-- NAME: greeting VERSION: 1.2.3 IS_ENABLED: YES

-- # The view is the same in each catalog, because the extensions are of the
-- # connection.
/* create_catalog FOO */
/* extension greeting enabled_on_connection 1.2.3 Says hello */
SELECT name FROM foo.vsql.extensions;
-- NAME: greeting
