-- # VSQL.EXTENSIONS (V605-01) has the extensions that are active on the
-- # connection. SHOW EXTENSIONS is a query of it.
/* flags */
SELECT * FROM vsql.extensions;
-- #flags V605-01

/* extension greeting 1.2.3 Says hello to each connection */
/* extension basic */
/* dynamic_extension geo */
SELECT name, version, is_enabled, linkage FROM vsql.extensions WHERE version <> '0.0.0' OR linkage = 'DYNAMIC' ORDER BY name;
-- NAME: geo VERSION: 0.0.0 IS_ENABLED: YES LINKAGE: DYNAMIC
-- NAME: greeting VERSION: 1.2.3 IS_ENABLED: YES LINKAGE: STATIC

-- # The view is the same in each catalog, because the extensions are of the
-- # connection.
/* create_catalog FOO */
/* extension greeting 1.2.3 Says hello */
SELECT name FROM foo.vsql.extensions;
-- NAME: greeting
