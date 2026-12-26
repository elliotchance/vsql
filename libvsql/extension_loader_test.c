#include "test.h"

/* Extensions: VSQLRegisterExtension and the entry points that Connect calls.
 * A program normally registers an extension in a constructor (VSQL_EXTENSION),
 * but this test registers them when it runs. They stay registered for the
 * tests that run after it, so they do nothing unless this test asks them to. */

static int extension_calls = 0;
static int extension_fail = 0;

static int counting_extension_enable(const struct VSQLExtension *Extension,
                                     SQLINTEGER ConnectionHandle) {
  (void)Extension;
  (void)ConnectionHandle;
  extension_calls++;
  return 0;
}

static int failing_extension_enable(const struct VSQLExtension *Extension,
                                    SQLINTEGER ConnectionHandle) {
  (void)Extension;
  (void)ConnectionHandle;
  return extension_fail;
}

/* An extension that VSQL_EXTENSION does not declare can have no version and
 * no description. */
static struct VSQLExtension counting_extension = {
    "counting", "1.2.3", "Counts the connections", 1, counting_extension_enable,
    0};
static struct VSQLExtension failing_extension = {
    "failing", 0, 0, 1, failing_extension_enable, 0};

/* An extension that sets all of its options, and reads them. */
static SQLINTEGER options_enabled = -1;
static const char *options_version = 0;
static const char *options_description = 0;

VSQL_EXTENSION(options) {
  VSQL_EXTENSION_SET(VSQLExtensionVersion, "2.0.1");
  VSQL_EXTENSION_SET(VSQLExtensionDescription, "Sets its options");
  VSQL_EXTENSION_SET(VSQLExtensionEnabledOnConnection, 1);
  VSQL_EXTENSION_GET(VSQLExtensionEnabledOnConnection, options_enabled);
  VSQL_EXTENSION_GET(VSQLExtensionDescription, options_description);
}

VSQL_EXTENSION_ENABLE(options) {
  VSQL_EXTENSION_GET(VSQLExtensionVersion, options_version);
  return 0;
}

/* An extension that sets no options, so it is not enabled on a connection. It
 * uses the routines of libvsql when SET EXTENSIONS enables it, also to run a
 * statement. */
static int defaults_enabled = 0;
static int defaults_result = 0;

static VSQL_FUNCTION(defaults_function) { VSQL_RETURN_INTEGER(42); }

VSQL_EXTENSION(defaults) {}

VSQL_EXTENSION_ENABLE(defaults) {
  SQLHSTMT stmt;

  defaults_enabled++;
  if (VSQL_CREATE_FUNCTION(ConnectionHandle,
                           "CREATE FUNCTION defaults_function() RETURNS "
                           "INTEGER LANGUAGE C NO SQL EXTERNAL",
                           defaults_function) != SQL_SUCCESS) {
    return 1;
  }
  if (SQLAllocHandle(SQL_HANDLE_STMT, ConnectionHandle, &stmt) != SQL_SUCCESS ||
      run_sql(stmt, "CREATE TABLE defaults_rows (x INTEGER)") != SQL_SUCCESS ||
      run_sql(stmt, "INSERT INTO defaults_rows VALUES (defaults_function())") !=
          SQL_SUCCESS ||
      SQLFreeHandle(SQL_HANDLE_STMT, stmt) != SQL_SUCCESS) {
    return 2;
  }

  return defaults_result;
}

UTEST_F(env, extension_register_and_connect) {
  SQLHDBC dbc2;

  /* The first extension starts the list and the second goes after it. An
   * extension that is already in the list is not added again. */
  VSQLRegisterExtension(&counting_extension);
  VSQLRegisterExtension(&failing_extension);
  VSQLRegisterExtension(&counting_extension);
  VSQLRegisterExtension(&failing_extension);

  /* If an extension fails, the connection is not established. */
  extension_calls = 0;
  extension_fail = 7;
  EXPECT_EQ(SQLConnect(utest_fixture->dbc, (SQLCHAR *)":memory:", SQL_NTS, NULL,
                       0, NULL, 0),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "08004");
  EXPECT_EQ(extension_calls, 1);
  extension_fail = 0;

  /* The extensions run again for each connection that the handle makes:
   * after one that was not established, and after a disconnect. */
  ASSERT_EQ(SQLConnect(utest_fixture->dbc, (SQLCHAR *)":memory:", SQL_NTS, NULL,
                       0, NULL, 0),
            SQL_SUCCESS);
  EXPECT_EQ(extension_calls, 2);
  ASSERT_EQ(SQLDisconnect(utest_fixture->dbc), SQL_SUCCESS);
  ASSERT_EQ(SQLConnect(utest_fixture->dbc, (SQLCHAR *)":memory:", SQL_NTS, NULL,
                       0, NULL, 0),
            SQL_SUCCESS);
  EXPECT_EQ(extension_calls, 3);

  /* Each extension runs once for a connection. */
  ASSERT_EQ(SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &dbc2),
            SQL_SUCCESS);
  ASSERT_EQ(SQLConnect(dbc2, (SQLCHAR *)":memory:", SQL_NTS, NULL, 0, NULL, 0),
            SQL_SUCCESS);
  EXPECT_EQ(extension_calls, 4);
  EXPECT_EQ(SQLDisconnect(dbc2), SQL_SUCCESS);
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_DBC, dbc2), SQL_SUCCESS);
}

/* SHOW EXTENSIONS and VSQL.EXTENSIONS have the extensions of the connection,
 * with the information that each one gave. */
UTEST_F(db, extension_show) {
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SHOW EXTENSIONS"), SQL_SUCCESS);
  ASSERT_EQ(SQLCloseCursor(utest_fixture->stmt), SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "SELECT version || ' ' || description || ' ' || is_enabled "
                    "|| ' ' || is_enabled_on_connection "
                    "FROM vsql.extensions WHERE name = 'counting'"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "1.2.3 Counts the connections YES YES");

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "SELECT version || '[' || description || ']' "
                    "FROM vsql.extensions WHERE name = 'failing'"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "0.0.0[]");
}

UTEST_F(db, extension_options) {
  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "SELECT version || ' ' || description || ' ' || is_enabled "
                    "|| ' ' || is_enabled_on_connection "
                    "FROM vsql.extensions WHERE name = 'options'"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "2.0.1 Sets its options YES YES");
  EXPECT_EQ(options_enabled, 1);
  EXPECT_STREQ(options_description, "Sets its options");
  EXPECT_STREQ(options_version, "2.0.1");

  /* The connection has an extension that is not enabled, but the extension did
   * not run. */
  ASSERT_EQ(
      run_sql(utest_fixture->stmt,
              "SELECT version || '[' || description || '] ' || is_enabled "
              "|| ' ' || is_enabled_on_connection "
              "FROM vsql.extensions WHERE name = 'defaults'"),
      SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "0.0.0[] NO NO");
}

/* The defaults are also there for a struct VSQLExtension that has no version
 * and no description. */
UTEST(extension, get_and_set_option) {
  struct VSQLExtension extension = {"plain", 0, 0, 0, 0, 0};
  const char *text = 0;
  SQLINTEGER number = -1;

  EXPECT_EQ(VSQLGetExtensionOption(&extension, VSQLExtensionVersion, &text),
            SQL_SUCCESS);
  EXPECT_STREQ(text, "0.0.0");
  EXPECT_EQ(VSQLGetExtensionOption(&extension, VSQLExtensionDescription, &text),
            SQL_SUCCESS);
  EXPECT_STREQ(text, "");
  EXPECT_EQ(VSQLGetExtensionOption(&extension, VSQLExtensionEnabledOnConnection,
                                   &number),
            SQL_SUCCESS);
  EXPECT_EQ(number, 0);

  EXPECT_EQ(VSQLSetExtensionOption(&extension, VSQLExtensionDescription,
                                   (SQLPOINTER) "words"),
            SQL_SUCCESS);
  EXPECT_EQ(VSQLGetExtensionOption(&extension, VSQLExtensionDescription, &text),
            SQL_SUCCESS);
  EXPECT_STREQ(text, "words");

  /* An option that does not exist. */
  EXPECT_EQ(VSQLSetExtensionOption(&extension, 99, 0), SQL_ERROR);
  EXPECT_EQ(VSQLGetExtensionOption(&extension, 99, &number), SQL_ERROR);
  EXPECT_EQ(number, 0);
}

/* SET EXTENSIONS enables an extension on a connection that is open. The
 * functions stay after the statement ends. */
UTEST_F(db, extension_enable) {
  int i;

  defaults_enabled = 0;
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SET EXTENSIONS ENABLE 'defaults'"),
            SQL_SUCCESS);
  EXPECT_EQ(defaults_enabled, 1);
  for (i = 0; i < 100; i++) {
    ASSERT_EQ(run_sql(utest_fixture->stmt,
                      "SELECT x + defaults_function() FROM defaults_rows"),
              SQL_SUCCESS);
    ASSERT_STREQ(fetch_strings(utest_fixture->stmt, 1), "84");
  }

  /* It is enabled already. */
  EXPECT_EQ(run_sql(utest_fixture->stmt, "SET EXTENSIONS ENABLE 'defaults'"),
            SQL_SUCCESS);
  EXPECT_EQ(defaults_enabled, 1);
}

/* If the extension fails, the connection stays open, but it does not have the
 * function. */
UTEST_F(db, extension_enable_fails) {
  defaults_result = 3;
  EXPECT_EQ(run_sql(utest_fixture->stmt, "SET EXTENSIONS ENABLE 'defaults'"),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "38000");
  defaults_result = 0;
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES defaults_function()"),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "42883");
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_SUCCESS);
}
