-- # SHOW EXTENSIONS is a vsql extension (V021-01). It shows the extensions
-- # that are active on the connection, sorted by name. A connection has none
-- # unless the program activates one.
/* extensions V021-01 */
/* flags */
SHOW EXTENSIONS;
-- #flags V021-01

-- # An extension has a name. Its version is 0.0.0 and its description is
-- # empty, unless it gives them. An extension is always enabled. Its linkage
-- # is DYNAMIC if the program loaded it while it ran.
/* extensions V021-01 */
/* extension greeting 1.2.3 Says hello to each connection */
/* extension basic */
/* dynamic_extension geo 2.0.0 Adds distances */
show extensions;
-- NAME: basic VERSION: 0.0.0 DESCRIPTION:  IS_ENABLED: YES LINKAGE: STATIC
-- NAME: geo VERSION: 2.0.0 DESCRIPTION: Adds distances IS_ENABLED: YES LINKAGE: DYNAMIC
-- NAME: greeting VERSION: 1.2.3 DESCRIPTION: Says hello to each connection IS_ENABLED: YES LINKAGE: STATIC

-- # It has no options.
SHOW EXTENSIONS LIKE 'g%';
-- error 42601: syntax error: unexpected LIKE at line 1, column 17 near "SHOW EXTENSIONS LIKE 'g%'"
