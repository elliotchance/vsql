#include "test.h"

/* 6.21 Fetch */

UTEST_F(db, 6_21_fetch) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1, 2");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_NO_DATA(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_NO_DATA(SQLFetch(utest_fixture->stmt));
}

UTEST_F(db, 6_21_fetch_no_statement) {
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_21_fetch_not_a_query) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

UTEST_F(db, 6_21_fetch_null) {
  SQLINTEGER x = 5, ind = 5;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES CAST(NULL AS INT)");
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 1, SQL_INTEGER, &x, sizeof(x), &ind));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  EXPECT_EQ(ind, SQL_NULL_DATA);
}

/* A NULL needs an indicator, so the row is an error. */
UTEST_F(db, 6_21_fetch_null_no_indicator) {
  SQLINTEGER x;
  SQLINTEGER row = -1;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES CAST(NULL AS INT)");
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 1, SQL_INTEGER, &x, sizeof(x), NULL));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "22002");
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_ROW_NUMBER, &row, 0, NULL));
  EXPECT_EQ(row, 1);
}

/* A string that is too long is truncated, with a warning. */
UTEST_F(db, 6_21_fetch_truncated) {
  char s[4];
  SQLINTEGER len;
  SQLINTEGER column = -1;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 'hello'");
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), &len));
  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "01004");
  EXPECT_STREQ(s, "hel");
  EXPECT_EQ(len, 5);
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_COLUMN_NUMBER, &column, 0,
                                      NULL));
  EXPECT_EQ(column, 1);
}

/* With an ARRAY_SIZE, each Fetch puts a rowset of rows into arrays. The
 * strings are a CHARACTER(3), so they have spaces at the end. */
UTEST_F(db, 6_21_fetch_rowset) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);
  SQLINTEGER x[3], ind[3], statuses[3], processed = -1;
  char s[3][5];

  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 0, SQL_DESC_ARRAY_SIZE, INTEGER_VALUE(3), 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ird, 0, SQL_DESC_ARRAY_STATUS_POINTER, statuses, 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ird, 0, SQL_DESC_ROWS_PROCESSED_POINTER, &processed, 0));
  VSQL_ASSERT_EXEC(
      utest_fixture->stmt, "00000",
      "VALUES ROW(1, 'a'), ROW(2, 'bb'), ROW(3, 'ccc'), ROW(4, 'd')");
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 1, SQL_INTEGER, x, sizeof(x[0]), ind));
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 2, SQL_CHAR, s, sizeof(s[0]), NULL));

  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  EXPECT_EQ(processed, 3);
  EXPECT_EQ(x[0], 1);
  EXPECT_EQ(x[1], 2);
  EXPECT_EQ(x[2], 3);
  EXPECT_STREQ(s[0], "a  ");
  EXPECT_STREQ(s[1], "bb ");
  EXPECT_STREQ(s[2], "ccc");
  EXPECT_EQ(statuses[0], SQL_ROW_SUCCESS);
  EXPECT_EQ(statuses[2], SQL_ROW_SUCCESS);

  /* The last rowset is partial. */
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  EXPECT_EQ(processed, 1);
  EXPECT_EQ(x[0], 4);
  EXPECT_STREQ(s[0], "d  ");
  EXPECT_EQ(statuses[0], SQL_ROW_SUCCESS);
  EXPECT_EQ(statuses[1], SQL_ROW_NO_ROW);
  EXPECT_EQ(statuses[2], SQL_ROW_NO_ROW);

  VSQL_ASSERT_NO_DATA(SQLFetch(utest_fixture->stmt));
}

/* A row that cannot go into the bound targets is a row error. The other rows
 * are still fetched. */
UTEST_F(db, 6_21_fetch_row_error) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);
  SQLSMALLINT x[2];
  SQLINTEGER statuses[2], processed = -1, row = -1;

  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 0, SQL_DESC_ARRAY_SIZE, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ird, 0, SQL_DESC_ARRAY_STATUS_POINTER, statuses, 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ird, 0, SQL_DESC_ROWS_PROCESSED_POINTER, &processed, 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1, 100000");
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 1, SQL_SMALLINT, x, sizeof(x[0]), NULL));

  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLFetch(utest_fixture->stmt));
  EXPECT_EQ(processed, 1);
  EXPECT_EQ(x[0], 1);
  EXPECT_EQ(statuses[0], SQL_ROW_SUCCESS);
  EXPECT_EQ(statuses[1], SQL_ROW_ERROR);
  VSQL_ASSERT_STATE(utest_fixture->stmt, "01000 22003");
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 2,
                                      SQL_DIAG_ROW_NUMBER, &row, 0, NULL));
  EXPECT_EQ(row, 2);
}

/* The status records are in the order of ROW_NUMBER. For each row, an
 * exception comes before a warning, also when the warning is for an earlier
 * column. */
UTEST_F(db, 6_21_fetch_status_record_order) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  char s[2][4];
  SQLSMALLINT x[2];
  SQLINTEGER len[2];
  SQLCHAR state[6];
  struct {
    const char *sqlstate;
    SQLINTEGER row;
    SQLINTEGER column;
  } expected[] = {
      {"01000", 0, 0}, {"01004", 1, 1}, {"22003", 2, 2}, {"01004", 2, 1}};

  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 0, SQL_DESC_ARRAY_SIZE, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES ROW('hello', 1), ROW('world', 100000)");
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s[0]), len));
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 2, SQL_SMALLINT, x, sizeof(x[0]), NULL));

  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLFetch(utest_fixture->stmt));
  for (SQLSMALLINT i = 0; i < 4; i++) {
    SQLINTEGER row = -1, column = -1;

    VSQL_ASSERT_SUCCESS(SQLGetDiagRec(SQL_HANDLE_STMT, utest_fixture->stmt,
                                      i + 1, state, NULL, NULL, 0, NULL));
    EXPECT_STREQ((char *)state, expected[i].sqlstate);
    VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt,
                                        i + 1, SQL_DIAG_ROW_NUMBER, &row, 0,
                                        NULL));
    EXPECT_EQ(row, expected[i].row);
    VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt,
                                        i + 1, SQL_DIAG_COLUMN_NUMBER, &column,
                                        0, NULL));
    EXPECT_EQ(column, expected[i].column);
  }
  VSQL_ASSERT_NO_DATA(SQLGetDiagRec(SQL_HANDLE_STMT, utest_fixture->stmt, 5,
                                    state, NULL, NULL, 0, NULL));
}

/* A rowset of more than one row needs a scrollable cursor for GetData. */
UTEST_F(db, 6_21_fetch_rowset_get_data) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLINTEGER x;

  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 0, SQL_DESC_ARRAY_SIZE, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1, 2, 3");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, 1, SQL_INTEGER, &x, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY109");

  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_CURSOR_SCROLLABLE,
                                     INTEGER_VALUE(SQL_SCROLLABLE), 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1, 2, 3");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_INTEGER, &x, 0, NULL));
  EXPECT_EQ(x, 1);

  /* The CURRENT OF POSITION selects the row of the rowset. */
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_CURRENT_OF_POSITION, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_INTEGER, &x, 0, NULL));
  EXPECT_EQ(x, 2);

  /* The last rowset only has one row. */
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_CURRENT_OF_POSITION, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, 1, SQL_INTEGER, &x, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY109");
}

/* The cursor moves to the next rowset before the check of the bound targets.
   Thus, if a bound target is not valid, the cursor stays on that rowset. */
UTEST_F(db, 6_21_fetch_invalid_target_moves_cursor) {
  SQLINTEGER value = 0;
  SQLINTEGER length = 0;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1, 2, 3");

  /* Column 2 does not exist. */
  VSQL_ASSERT_SUCCESS(SQLBindCol(utest_fixture->stmt, 2, SQL_INTEGER, &value,
                                 sizeof(value), &length));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");

  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_UNBIND));
  VSQL_ASSERT_SUCCESS(SQLBindCol(utest_fixture->stmt, 1, SQL_INTEGER, &value,
                                 sizeof(value), &length));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  EXPECT_EQ(value, 2);
}

/* There is no rowset after the last row. Thus, there are no values for the
   bound targets, and Fetch does not check them. */
UTEST_F(db, 6_21_fetch_invalid_target_no_data) {
  SQLINTEGER value = 0;
  SQLINTEGER length = 0;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLBindCol(utest_fixture->stmt, 2, SQL_INTEGER, &value,
                                 sizeof(value), &length));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_NO_DATA(SQLFetch(utest_fixture->stmt));
}
