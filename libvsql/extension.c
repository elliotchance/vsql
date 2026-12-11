/*
 * greeting.c is an extension that a program compiles into itself (see
 * language-c.rst in the docs). It adds a function and a virtual table to a
 * connection with the SQL/CLI routines of libvsql.h.
 */
#include "libvsql.h"

/* hello returns 'hello'. */
static VSQL_FUNCTION(hello) {
  static const SQLCHAR text[] = "hello";

  (void)ArgumentCount;
  (void)UserData;

  return VSQLSetResult(Call, SQL_CHAR, (SQLPOINTER)text, 5);
}

/* produce is a virtual table with one column, and it gives one row. */
static VSQL_TABLE(produce) {
  SQLINTEGER price = 42;

  (void)UserData;

  if (Batch > 0) {
    return VSQLEndTable(Table);
  }
  VSQLSetColumn(Table, 1, SQL_INTEGER, &price, 0);

  return VSQLAddRow(Table);
}

/*
 * greeting_register adds the objects of the extension to a connection. A
 * program calls it after SQLConnect, and before it uses the objects.
 */
SQLRETURN greeting_register(SQLHDBC ConnectionHandle) {
  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION hello() RETURNS varchar LANGUAGE C NO SQL EXTERNAL",
          hello) != SQL_SUCCESS) {
    return SQL_ERROR;
  }

  return VSQL_CREATE_VIRTUAL_TABLE(
      ConnectionHandle, "CREATE VIRTUAL TABLE produce (price INTEGER)",
      produce);
}

/*
 * vsql_extension_init is the entry point of the extension when it is a shared
 * library (see VSQLLoadExtension). vsql calls it with the handle of the
 * connection.
 */
int vsql_extension_init(SQLINTEGER ConnectionHandle) {
  return greeting_register(ConnectionHandle) == SQL_SUCCESS ? 0 : 1;
}
