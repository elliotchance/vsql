#include "test.h"

/* Extensions: VSQLRegisterExtension and the entry points that Connect calls.
 * A program normally registers an extension in a constructor (VSQL_EXTENSION),
 * but this test registers them when it runs. They stay registered for the
 * tests that run after it, so they do nothing unless this test asks them to. */

static int extension_calls = 0;
static int extension_fail = 0;

static int counting_extension_init(SQLINTEGER ConnectionHandle) {
  (void)ConnectionHandle;
  extension_calls++;
  return 0;
}

static int failing_extension_init(SQLINTEGER ConnectionHandle) {
  (void)ConnectionHandle;
  return extension_fail;
}

static struct VSQLExtension counting_extension = {counting_extension_init, 0};
static struct VSQLExtension failing_extension = {failing_extension_init, 0};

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
