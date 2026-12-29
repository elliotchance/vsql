#include "test.h"

/* 6.11 Columns */

UTEST_F(db, 6_11_columns) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INT NOT NULL, b VARCHAR(10) DEFAULT "
                   "'x', c NUMERIC(5, 2), d TIMESTAMP(3))");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE u (x INT)");

#define COLUMNS(column)                                                        \
  (SQLColumns(utest_fixture->stmt, NULL, 0, NULL, 0, (SQLCHAR *)"T", SQL_NTS,  \
              NULL, 0) == SQL_SUCCESS                                          \
       ? fetch_strings(utest_fixture->stmt, column)                            \
       : "(error)")

  EXPECT_STREQ(COLUMNS(1), ":memory:,:memory:,:memory:,:memory:");
  EXPECT_STREQ(COLUMNS(2), "PUBLIC,PUBLIC,PUBLIC,PUBLIC");
  EXPECT_STREQ(COLUMNS(3), "T,T,T,T");
  EXPECT_STREQ(COLUMNS(4), "A,B,C,D");
  EXPECT_STREQ(COLUMNS(5), "4,12,2,93");
  EXPECT_STREQ(COLUMNS(6), "INTEGER,CHARACTER VARYING,NUMERIC,TIMESTAMP");
  EXPECT_STREQ(COLUMNS(7), "10,10,5,23");
  EXPECT_STREQ(COLUMNS(9), "0,NULL,2,3");
  EXPECT_STREQ(COLUMNS(10), "2,NULL,10,NULL");
  EXPECT_STREQ(COLUMNS(11), "0,1,1,1");
  EXPECT_STREQ(COLUMNS(13), "NULL,'x',NULL,NULL");
  EXPECT_STREQ(COLUMNS(14), "4,12,2,9");
  EXPECT_STREQ(COLUMNS(15), "NULL,NULL,NULL,3");
  EXPECT_STREQ(COLUMNS(16), "NULL,40,NULL,NULL");
  EXPECT_STREQ(COLUMNS(17), "1,2,3,4");
  EXPECT_STREQ(COLUMNS(18), "NO,YES,YES,YES");
  EXPECT_STREQ(COLUMNS(21), "NULL,UTF8,NULL,NULL");
#undef COLUMNS
}

/* The names are patterns. */
/* REMARKS is the comment of the column (see COMMENT), or NULL. */
UTEST_F(db, 6_11_columns_remarks) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (x INT, y INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "COMMENT ON COLUMN t.y IS 'Why'");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "COMMENT ON TABLE t IS 'Table'");
  VSQL_ASSERT_SUCCESS(SQLColumns(utest_fixture->stmt, NULL, 0, NULL, 0,
                                 (SQLCHAR *)"T", SQL_NTS, NULL, 0));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 12), "NULL,Why");
}

UTEST_F(db, 6_11_columns_pattern) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a_b INT, axb INT)");
  VSQL_ASSERT_SUCCESS(SQLColumns(utest_fixture->stmt, NULL, 0, NULL, 0,
                                 (SQLCHAR *)"%", SQL_NTS, (SQLCHAR *)"A\\_%",
                                 SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "A_B");
  VSQL_ASSERT_SUCCESS(SQLColumns(utest_fixture->stmt, NULL, 0, NULL, 0,
                                 (SQLCHAR *)"T", SQL_NTS, (SQLCHAR *)"A_B",
                                 SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "A_B,AXB");
}

/* With METADATA ID, the names are identifiers. */
UTEST_F(db, 6_11_columns_metadata_id) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INT, \"b\" INT)");
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID,
                                     INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_SUCCESS(SQLColumns(utest_fixture->stmt, (SQLCHAR *)"", SQL_NTS,
                                 (SQLCHAR *)"public", SQL_NTS, (SQLCHAR *)"t",
                                 SQL_NTS, (SQLCHAR *)"a", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "A");
  VSQL_ASSERT_SUCCESS(SQLColumns(utest_fixture->stmt, (SQLCHAR *)"", SQL_NTS,
                                 (SQLCHAR *)"public", SQL_NTS, (SQLCHAR *)"t",
                                 SQL_NTS, (SQLCHAR *)"\"b\"", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "b");
  VSQL_ASSERT_SUCCESS(SQLColumns(utest_fixture->stmt, (SQLCHAR *)"", SQL_NTS,
                                 (SQLCHAR *)"public", SQL_NTS, (SQLCHAR *)"t",
                                 SQL_NTS, (SQLCHAR *)"\"B\"", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "");

  VSQL_ASSERT_ERROR(SQLColumns(utest_fixture->stmt, NULL, 0,
                               (SQLCHAR *)"public", SQL_NTS, (SQLCHAR *)"t",
                               SQL_NTS, (SQLCHAR *)"a", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}

UTEST_F(db, 6_11_columns_invalid) {
  VSQL_ASSERT_ERROR(SQLColumns(utest_fixture->stmt, NULL, 0, NULL, 0,
                               (SQLCHAR *)"T", -5, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(
      SQLColumns(utest_fixture->stmt, NULL, 0, NULL, 0, NULL, 0, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

/* The null pointers are checked before any length is read. */
UTEST_F(db, 6_11_columns_null_pointer_before_length) {
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID,
                                     INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_ERROR(SQLColumns(utest_fixture->stmt, NULL, 0, (SQLCHAR *)"A", -5,
                               (SQLCHAR *)"T", SQL_NTS, (SQLCHAR *)"C",
                               SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}
