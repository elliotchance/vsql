/*
 * greeting.c is an extension that a program compiles into itself, or links as
 * a shared library (see language-c.rst in the docs). It adds a function and a
 * virtual table to each connection with the SQL/CLI routines of libvsql.h.
 */
#include "libvsql.h"

/* hello returns 'hello'. */
static VSQL_FUNCTION(hello) {
  static const SQLCHAR text[] = "hello";

  return VSQLSetResult(Call, SQL_CHAR, (SQLPOINTER)text, 5);
}

/* produce is a virtual table with one column, and it gives one row. */
static VSQL_TABLE(produce) {
  SQLINTEGER price = 42;

  if (Batch > 0) {
    return VSQLEndTable(Table);
  }
  VSQLSetColumn(Table, 1, SQL_INTEGER, &price, 0);

  return VSQLAddRow(Table);
}

/*
 * The entry point of the extension registers its objects on each connection
 * that vsql opens. VSQL_EXTENSION also registers the entry point, so the
 * program does not call it.
 */
VSQL_EXTENSION(greeting) {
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
