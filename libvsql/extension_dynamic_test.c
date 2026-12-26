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
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES hello()"), SQL_ERROR);
  ASSERT_EQ(run_sql(utest_fixture->stmt, DYNAMIC_EXTENSIONS), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "");

  ASSERT_EQ(VSQLLoadExtension(utest_fixture->dbc, (SQLCHAR *)GREETING_EXTENSION,
                              SQL_NTS),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES hello()"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "hello");
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT price FROM produce"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "42");
  ASSERT_EQ(run_sql(utest_fixture->stmt, DYNAMIC_EXTENSIONS), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "greeting 1.0.0 DYNAMIC");

  /* A different connection does not have it. The library is loaded only one
   * time, so the second connection gets the same extension. */
  ASSERT_EQ(SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &dbc2),
            SQL_SUCCESS);
  ASSERT_EQ(SQLConnect(dbc2, (SQLCHAR *)":memory:", SQL_NTS, NULL, 0, NULL, 0),
            SQL_SUCCESS);
  ASSERT_EQ(SQLAllocHandle(SQL_HANDLE_STMT, dbc2, &stmt2), SQL_SUCCESS);
  EXPECT_EQ(run_sql(stmt2, "VALUES hello()"), SQL_ERROR);
  ASSERT_EQ(VSQLLoadExtension(dbc2, (SQLCHAR *)GREETING_EXTENSION,
                              (SQLSMALLINT)strlen(GREETING_EXTENSION)),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(stmt2, "VALUES hello()"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(stmt2, 1), "hello");
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt2), SQL_SUCCESS);
  EXPECT_EQ(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_ROLLBACK), SQL_SUCCESS);
  EXPECT_EQ(SQLDisconnect(dbc2), SQL_SUCCESS);
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_DBC, dbc2), SQL_SUCCESS);

  /* The connection already has the objects of the extension, so its entry
   * point fails. The first diagnostic is the error of the routine that the
   * entry point called (the function already exists). */
  EXPECT_EQ(VSQLLoadExtension(utest_fixture->dbc, (SQLCHAR *)GREETING_EXTENSION,
                              SQL_NTS),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "42723");
}

UTEST_F(db, extension_load_errors) {
  /* An entry point that does not return 0. The connection stays
   * established, and does not have the extension. */
  EXPECT_EQ(VSQLLoadExtension(utest_fixture->dbc, (SQLCHAR *)FAILING_EXTENSION,
                              SQL_NTS),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY000");
  ASSERT_EQ(run_sql(utest_fixture->stmt, DYNAMIC_EXTENSIONS), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "");

  /* A library with no extension, which is libvsql. */
  EXPECT_EQ(
      VSQLLoadExtension(utest_fixture->dbc, (SQLCHAR *)NO_EXTENSION, SQL_NTS),
      SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY000");

  /* A file that does not exist. */
  EXPECT_EQ(VSQLLoadExtension(utest_fixture->dbc,
                              (SQLCHAR *)EXTENSION_DIR "/missing.so", SQL_NTS),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY000");

  EXPECT_EQ(VSQLLoadExtension(utest_fixture->dbc, NULL, 0), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY009");

  EXPECT_EQ(VSQLLoadExtension(99999, (SQLCHAR *)GREETING_EXTENSION, SQL_NTS),
            SQL_INVALID_HANDLE);
}

UTEST_F(env, extension_load_not_connected) {
  EXPECT_EQ(VSQLLoadExtension(utest_fixture->dbc, (SQLCHAR *)GREETING_EXTENSION,
                              SQL_NTS),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "08003");
}
