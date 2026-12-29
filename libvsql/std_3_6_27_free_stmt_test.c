#include "test.h"

/* 6.27 FreeStmt */

UTEST_F(db, 6_27_free_stmt_close_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_CLOSE_CURSOR));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 2");
}

/* Unlike CloseCursor, an open cursor is not necessary. */
UTEST_F(db, 6_27_free_stmt_close_no_cursor) {
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_CLOSE));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_CLOSE));
}

UTEST_F(db, 6_27_free_stmt_free_handle) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_FREE_HANDLE));
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeStmt(utest_fixture->stmt, SQL_CLOSE));
}

UTEST_F(db, 6_27_free_stmt_unbind) {
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_UNBIND_COLUMNS));
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_UNBIND_PARAMETERS));
}

/* REALLOCATE forgets the executed statement. */
UTEST_F(db, 6_27_free_stmt_reallocate) {
  SQLINTEGER rows;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_REALLOCATE));
  VSQL_ASSERT_ERROR(SQLRowCount(utest_fixture->stmt, &rows));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 2");
}

UTEST_F(db, 6_27_free_stmt_invalid_option) {
  VSQL_ASSERT_ERROR(SQLFreeStmt(utest_fixture->stmt, 5));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY092");
}

UTEST_F(db, 6_27_free_stmt_invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeStmt(utest_fixture->dbc, SQL_CLOSE));
}

UTEST_F(db, 6_27_free_stmt_unbind_columns) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLINTEGER i;
  SQLPOINTER p = &i;

  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 2, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_INTEGER), 0));
  VSQL_ASSERT_SUCCESS(SQLSetDescField(ard, 2, SQL_DESC_DATA_POINTER, &i, 0));
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_UNBIND));
  VSQL_ASSERT_SUCCESS(
      SQLGetDescField(ard, 2, SQL_DESC_DATA_POINTER, &p, 0, NULL));
  EXPECT_TRUE(p == NULL);
  EXPECT_EQ(desc_short(ard, 2, SQL_DESC_TYPE), SQL_INTEGER);
}

/* REALLOCATE puts back the statement's own descriptors, with their default
 * values. */
UTEST_F(db, 6_27_free_stmt_reallocate_descriptors) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDESC desc;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 2, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_INTEGER), 0));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC,
                                     HANDLE_VALUE(desc), 0));
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_REALLOCATE));
  EXPECT_EQ(stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC), ard);
  EXPECT_EQ(desc_short(ard, 0, SQL_DESC_COUNT), 0);
}
