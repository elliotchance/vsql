#include "test.h"

/* 6.59 SetStmtAttr */

/* The ARD and APD can be descriptors allocated by the application. */
UTEST_F(db, 6_59_set_stmt_attr_descriptors) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDESC desc;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC,
                                     HANDLE_VALUE(desc), 0));
  EXPECT_EQ(stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC), desc);
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC,
                                     HANDLE_VALUE(ard), 0));
  EXPECT_EQ(stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC), ard);
}

/* You can use a descriptor that is allocated on a different connection (the
 * standard does not restrict it). When you disconnect that connection, the
 * statement goes back to its own descriptor. */
UTEST_F(db, 6_59_set_stmt_attr_descriptor_of_another_connection) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDBC dbc2;
  SQLHDESC desc;

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_DESC, dbc2, &desc));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC,
                                     HANDLE_VALUE(desc), 0));
  EXPECT_EQ(stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC), desc);

  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  EXPECT_EQ(stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC), ard);
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
}

/* You cannot use the descriptor of a different statement. */
UTEST_F(db, 6_59_set_stmt_attr_automatic_descriptor) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_ERROR(
      SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC,
                     HANDLE_VALUE(stmt_desc(stmt2, SQL_ATTR_APP_ROW_DESC)), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY017");
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_APP_PARAM_DESC,
                                   HANDLE_VALUE(stmt2), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY024");
  VSQL_ASSERT_ERROR(
      SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC,
                     HANDLE_VALUE(stmt_desc(stmt2, SQL_ATTR_IMP_ROW_DESC)), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY092");
}

UTEST_F(db, 6_59_set_stmt_attr_cursor_scrollable) {
  SQLINTEGER v;

  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_CURSOR_SCROLLABLE,
                                     INTEGER_VALUE(SQL_SCROLLABLE), 0));
  VSQL_ASSERT_SUCCESS(SQLGetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_CURSOR_SCROLLABLE, &v, 0, NULL));
  EXPECT_EQ(v, SQL_SCROLLABLE);
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_CURSOR_SCROLLABLE, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY024");
}

/* You cannot change the cursor attributes while a cursor is open. */
UTEST_F(db, 6_59_set_stmt_attr_open_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(utest_fixture->stmt,
                                   SQL_ATTR_CURSOR_HOLDABLE,
                                   INTEGER_VALUE(SQL_NONHOLDABLE), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY011");
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(utest_fixture->stmt,
                                   SQL_ATTR_CURSOR_SENSITIVITY,
                                   INTEGER_VALUE(SQL_INSENSITIVE), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY011");
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(utest_fixture->stmt,
                                   SQL_ATTR_CURSOR_SCROLLABLE,
                                   INTEGER_VALUE(SQL_SCROLLABLE), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY011");
}

/* A cursor is a copy of the result, so it cannot be sensitive. */
UTEST_F(db, 6_59_set_stmt_attr_cursor_sensitivity) {
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_CURSOR_SENSITIVITY,
                                     INTEGER_VALUE(SQL_SENSITIVE), 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "36001", "VALUES 1");

  /* A statement that is not a query does not open a cursor. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");

  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_CURSOR_SENSITIVITY,
                                     INTEGER_VALUE(SQL_INSENSITIVE), 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
}

UTEST_F(db, 6_59_set_stmt_attr_metadata_id) {
  SQLINTEGER v;

  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID,
                                     INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_SUCCESS(
      SQLGetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID, &v, 0, NULL));
  EXPECT_EQ(v, SQL_TRUE);
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID,
                                   INTEGER_VALUE(5), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY024");
}

/* You cannot change NEST DESCRIPTOR after the statement executes. */
UTEST_F(db, 6_59_set_stmt_attr_nest_descriptor) {
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_NEST_DESCRIPTOR,
                                     INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(utest_fixture->stmt,
                                   SQL_ATTR_NEST_DESCRIPTOR,
                                   INTEGER_VALUE(SQL_FALSE), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_59_set_stmt_attr_current_of_position) {
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_CURRENT_OF_POSITION, INTEGER_VALUE(1), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_CURRENT_OF_POSITION, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY107");
  VSQL_ASSERT_ERROR(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_CURRENT_OF_POSITION, INTEGER_VALUE(1), 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY109");
}

UTEST_F(db, 6_59_set_stmt_attr_invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(SQLSetStmtAttr(
      utest_fixture->dbc, SQL_ATTR_METADATA_ID, INTEGER_VALUE(SQL_TRUE), 0));
}

UTEST_F(db, 6_59_set_stmt_attr_null_value) {
  VSQL_ASSERT_ERROR(
      SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_CURSOR_SCROLLABLE, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}
