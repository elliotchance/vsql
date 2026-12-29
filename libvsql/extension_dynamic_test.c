#include "test.h"

/* Dynamic extensions: VSQLLoadExtension loads a shared library on a
 * connection. The Makefile builds greeting.c and failing_extension.c as shared
 * libraries in EXTENSION_DIR, which is also the folder of the libvsql of the
 * tests. */

#if defined(_WIN32)
#define EXTENSION_SUFFIX ".dll"
#elif defined(__APPLE__)
#define EXTENSION_SUFFIX ".dylib"
#else
#define EXTENSION_SUFFIX ".so"
#endif

#define GREETING_EXTENSION EXTENSION_DIR "/greeting" EXTENSION_SUFFIX
#define FAILING_EXTENSION EXTENSION_DIR "/failing_extension" EXTENSION_SUFFIX
#define NO_EXTENSION EXTENSION_DIR "/libvsql" EXTENSION_SUFFIX

#define DYNAMIC_EXTENSIONS                                                     \
  "SELECT name || ' ' || version || ' ' || linkage FROM vsql.extensions "      \
  "WHERE linkage = 'DYNAMIC'"

UTEST_F(db, extension_load) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;

  /* A connection does not have the extension until it loads it. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42883", "VALUES hello()");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", DYNAMIC_EXTENSIONS);
  VSQL_ASSERT_NO_ROWS(utest_fixture->stmt);

  VSQL_ASSERT_SUCCESS(VSQLLoadExtension(
      utest_fixture->dbc, (SQLCHAR *)GREETING_EXTENSION, SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES hello()");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: hello");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT price FROM produce");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "PRICE: 42");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", DYNAMIC_EXTENSIONS);
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: greeting 1.0.0 DYNAMIC");

  /* A different connection does not have it. The library is loaded only one
   * time, so the second connection gets the same extension. */
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(
      SQLConnect(dbc2, (SQLCHAR *)":memory:", SQL_NTS, NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_STMT, dbc2, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "42883", "VALUES hello()");
  VSQL_ASSERT_SUCCESS(
      VSQLLoadExtension(dbc2, (SQLCHAR *)GREETING_EXTENSION,
                        (SQLSMALLINT)strlen(GREETING_EXTENSION)));
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES hello()");
  VSQL_ASSERT_ROWS(stmt2, "COL1: hello");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt2));
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_ROLLBACK));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DBC, dbc2));

  /* The connection already has the objects of the extension, so its entry
   * point fails. The first diagnostic is the error of the routine that the
   * entry point called (the function already exists). The second is the failure
   * of the entry point. */
  VSQL_ASSERT_ERROR(VSQLLoadExtension(utest_fixture->dbc,
                                      (SQLCHAR *)GREETING_EXTENSION, SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42723 HY000");
}

UTEST_F(db, extension_load_errors) {
  /* An entry point that does not return 0. The connection stays
   * established, and does not have the extension. */
  VSQL_ASSERT_ERROR(VSQLLoadExtension(utest_fixture->dbc,
                                      (SQLCHAR *)FAILING_EXTENSION, SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY000");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", DYNAMIC_EXTENSIONS);
  VSQL_ASSERT_NO_ROWS(utest_fixture->stmt);

  /* A library with no extension, which is libvsql. */
  VSQL_ASSERT_ERROR(
      VSQLLoadExtension(utest_fixture->dbc, (SQLCHAR *)NO_EXTENSION, SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY000");

  /* A file that does not exist. */
  VSQL_ASSERT_ERROR(VSQLLoadExtension(
      utest_fixture->dbc, (SQLCHAR *)EXTENSION_DIR "/missing.so", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY000");

  VSQL_ASSERT_ERROR(VSQLLoadExtension(utest_fixture->dbc, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY009");

  VSQL_ASSERT_INVALID_HANDLE(
      VSQLLoadExtension(99999, (SQLCHAR *)GREETING_EXTENSION, SQL_NTS));
}

UTEST_F(env, extension_load_not_connected) {
  VSQL_ASSERT_ERROR(VSQLLoadExtension(utest_fixture->dbc,
                                      (SQLCHAR *)GREETING_EXTENSION, SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08003");
}
