-- # SHOW EXTENSIONS is a vsql extension (V021-01). It shows the extensions
-- # of the connection, sorted by name. A connection has none unless the program
-- # adds one.
/* extensions V021-01 */
/* flags */
SHOW EXTENSIONS;
-- #flags V021-01

-- # An extension has a name. Its version is 0.0.0 and its description is
-- # empty, unless it gives them. IS_ENABLED is if the connection has the
-- # functions and tables of the extension now. IS_ENABLED_ON_CONNECTION is if
-- # each connection enables it when it starts. Its linkage is DYNAMIC if the
-- # program loaded it while it ran.
/* extensions V021-01 */
/* extension greeting enabled_on_connection 1.2.3 Says hello to each connection */
/* extension basic disabled */
/* dynamic_extension geo enabled 2.0.0 Adds distances */
/* extension later enabled 0.1.0 */
show extensions;
-- NAME: basic VERSION: 0.0.0 DESCRIPTION:  IS_ENABLED: NO IS_ENABLED_ON_CONNECTION: NO LINKAGE: STATIC
-- NAME: geo VERSION: 2.0.0 DESCRIPTION: Adds distances IS_ENABLED: YES IS_ENABLED_ON_CONNECTION: NO LINKAGE: DYNAMIC
-- NAME: greeting VERSION: 1.2.3 DESCRIPTION: Says hello to each connection IS_ENABLED: YES IS_ENABLED_ON_CONNECTION: YES LINKAGE: STATIC
-- NAME: later VERSION: 0.1.0 DESCRIPTION:  IS_ENABLED: YES IS_ENABLED_ON_CONNECTION: NO LINKAGE: STATIC

-- # It has no options.
SHOW EXTENSIONS LIKE 'g%';
-- error 42601: syntax error: unexpected LIKE at line 1, column 17 near "SHOW EXTENSIONS LIKE 'g%'"
