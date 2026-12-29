#include "test.h"

/* 6.42 GetSessionInfo, General Rules, 3 */

#define ACTIVE(dbc) diag_int(SQL_HANDLE_DBC, dbc, SQL_DIAG_TRANSACTION_ACTIVE)

/* SQLGetSessionInfo applies the rules of implicit set connection after it
 * makes sure that the connection is established. It applies them before it
 * examines the InfoType and selects the value. */
UTEST_F(db, 6_42_get_session_info_implicit_set_connection) {
  SQLHDBC dbc2, dbc3;
  SQLCHAR value[32];

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc3));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");

  /* The first connection has an active transaction, but the second one can
   * still become current (T262), and then the InfoType is checked. */
  VSQL_ASSERT_ERROR(SQLGetSessionInfo(dbc2, 123, value, sizeof(value), NULL));
  EXPECT_STRNE(sqlstate(SQL_HANDLE_DBC, dbc2), "0A001");
  VSQL_ASSERT_ERROR(
      SQLGetSessionInfo(dbc3, SQL_CURRENT_USER, value, sizeof(value), NULL));
  VSQL_ASSERT_STATE(dbc3, "08003");
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_ERROR(
      SQLGetSessionInfo(dbc2, SQL_CURRENT_USER, value, sizeof(value), NULL));
  VSQL_ASSERT_STATE(dbc2, "42601");
  EXPECT_EQ(ACTIVE(dbc2), 0);

  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc3));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
}
