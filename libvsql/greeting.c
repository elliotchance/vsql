/*
 * greeting.c is an extension that a program compiles into itself (see
 * language-c.rst in the docs). It adds a function and a virtual table to a
 * connection with the SQL/CLI routines of libvsql.h. It is not enabled when a
 * connection starts, so a connection uses SET EXTENSIONS ENABLE 'greeting'.
 */
#include "libvsql.h"

/* hello returns 'hello'. */
static VSQL_FUNCTION(hello) {
  return VSQLSetResult(Call, VSQLVarchar("hello"));
}

/* produce is a virtual table with one column, and it gives one row. */
static VSQL_TABLE(produce) {
  if (Batch > 0) {
    VSQL_END_TABLE();
  }

  return VSQLAddRow(Table, VSQL_ROW(VSQLInteger(42)));
}

/*
 * The options of the extension. This runs one time, when the program loads the
 * extension. VSQL_EXTENSION also registers the extension, so the program does
 * not call anything.
 */
VSQL_EXTENSION(greeting) {
  VSQL_EXTENSION_SET(VSQLExtensionVersion, "1.0.0");
  VSQL_EXTENSION_SET(VSQLExtensionDescription,
                     "Adds hello() and the table produce");
}

/* This registers the objects of the extension on each connection that enables
 * it. */
VSQL_EXTENSION_ENABLE(greeting) {
  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION hello() RETURNS varchar LANGUAGE C NO SQL EXTERNAL",
          hello, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateVirtualTable(ConnectionHandle,
                             "CREATE VIRTUAL TABLE produce (price INTEGER)",
                             produce, NULL) != SQL_SUCCESS) {
    return 1;
  }

  return 0;
}
