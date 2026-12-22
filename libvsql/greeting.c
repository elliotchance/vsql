/*
 * greeting.c is an extension that a program compiles into itself (see
 * language-c.rst in the docs). It adds a function and a virtual table to each
 * connection with the SQL/CLI routines of libvsql.h.
 */
#include "libvsql.h"

/* hello returns 'hello'. */
static VSQL_FUNCTION(hello) { VSQL_RETURN_VARCHAR("hello"); }

/* produce is a virtual table with one column, and it gives one row. */
static VSQL_TABLE(produce) {
  if (Batch > 0) {
    VSQL_END_TABLE();
  }
  VSQL_COLUMN_INTEGER(1, 42);
  VSQL_ADD_ROW();

  return SQL_SUCCESS;
}

/*
 * The entry point of the extension registers its objects on each connection
 * that vsql opens. VSQL_EXTENSION also registers the entry point, so the
 * program does not call it.
 */
VSQL_EXTENSION_WITH_INFO(greeting, "1.0.0",
                         "Adds hello() and the table produce") {
  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION hello() RETURNS varchar LANGUAGE C NO SQL EXTERNAL",
          hello) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_VIRTUAL_TABLE(ConnectionHandle,
                                "CREATE VIRTUAL TABLE produce (price INTEGER)",
                                produce) != SQL_SUCCESS) {
    return 1;
  }

  return 0;
}
