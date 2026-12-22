/* extension_failure is a program, not one of the tests in libvsql/ that end
 * in _test.c. An extension whose entry point fails makes SQLConnect fail, and
 * the connection is not established (see std_3_6_12_connect.v). The entry
 * point stays registered until the process ends, so this is a separate
 * program. */

#include <stdio.h>
#include <string.h>

#include "libvsql.h"

/* failing_extension is the entry point of an extension that fails. */
static int failing_extension(SQLINTEGER connection) {
  (void)connection;
  return 1;
}

int main(void) {
  SQLHENV env;
  SQLHDBC dbc;
  SQLCHAR state[6];

  if (SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env) != SQL_SUCCESS ||
      SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc) != SQL_SUCCESS) {
    return 1;
  }

  VSQLRegisterExtension(failing_extension);

  if (SQLConnect(dbc, (SQLCHAR *)":memory:", SQL_NTS, NULL, 0, NULL, 0) !=
      SQL_ERROR) {
    return 1;
  }
  if (SQLGetDiagRec(SQL_HANDLE_DBC, dbc, 1, state, NULL, NULL, 0, NULL) !=
          SQL_SUCCESS ||
      strcmp((char *)state, "08004") != 0) {
    return 1;
  }

  return SQLFreeHandle(SQL_HANDLE_DBC, dbc) != SQL_SUCCESS ||
         SQLFreeHandle(SQL_HANDLE_ENV, env) != SQL_SUCCESS;
}
