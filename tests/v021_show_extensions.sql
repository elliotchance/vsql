-- # SHOW EXTENSIONS is a vsql extension (V021-01). It shows the extensions
-- # of the connection, sorted by name. A connection has none unless the program
-- # adds one.
/* extensions V021-01 */
/* flags */
SHOW EXTENSIONS;
-- #flags V021-01

-- # An extension has a name. Its version is 0.0.0 and its description is
-- # empty, unless it gives them.
/* extensions V021-01 */
/* extension greeting 1.2.3 Says hello to each connection */
/* extension basic */
/* extension later 0.1.0 */
show extensions;
-- NAME: basic VERSION: 0.0.0 DESCRIPTION:
-- NAME: greeting VERSION: 1.2.3 DESCRIPTION: Says hello to each connection
-- NAME: later VERSION: 0.1.0 DESCRIPTION:

-- # It has no options.
SHOW EXTENSIONS LIKE 'g%';
-- error 42601: syntax error: unexpected LIKE at line 1, column 17 near "SHOW EXTENSIONS LIKE 'g%'"
