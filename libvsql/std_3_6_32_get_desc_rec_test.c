#include "test.h"

/* 6.32 GetDescRec */

UTEST_F(row, 6_32_get_desc_rec) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);
  SQLCHAR name[32];
  SQLSMALLINT name_length, type, sub_type, precision, scale, nullable;
  SQLINTEGER length;

  VSQL_ASSERT_SUCCESS(SQLGetDescRec(ird, COL_VARCHAR, name, sizeof(name),
                                    &name_length, &type, &sub_type, &length,
                                    &precision, &scale, &nullable));
  EXPECT_STREQ((char *)name, "COL2");
  EXPECT_EQ(name_length, 4);
  EXPECT_EQ(type, SQL_VARCHAR);
  EXPECT_EQ(sub_type, 0);
  EXPECT_EQ(length, 80);
  EXPECT_EQ(nullable, SQL_NULLABLE);

  VSQL_ASSERT_SUCCESS(SQLGetDescRec(ird, COL_DATE, NULL, 0, NULL, &type,
                                    &sub_type, NULL, &precision, NULL, NULL));
  EXPECT_EQ(type, SQL_DATETIME);
  EXPECT_EQ(sub_type, SQL_CODE_DATE);

  VSQL_ASSERT_SUCCESS(SQLGetDescRec(ird, COL_NUMERIC, NULL, 0, NULL, NULL, NULL,
                                    NULL, &precision, &scale, NULL));
  EXPECT_EQ(precision, 5);
  EXPECT_EQ(scale, 2);
}

UTEST_F(row, 6_32_get_desc_rec_record_number) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);

  VSQL_ASSERT_ERROR(
      SQLGetDescRec(ird, 0, NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL));
  VSQL_ASSERT_STATE(ird, "07009");
  VSQL_ASSERT_NO_DATA(
      SQLGetDescRec(ird, 7, NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL));
}

UTEST_F(db, 6_32_get_desc_rec_not_executed) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_REALLOCATE));
  VSQL_ASSERT_NO_DATA(
      SQLGetDescRec(ird, 1, NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL));
}

/* Without null termination, a BufferLength of zero does not retrieve the
 * NAME, and also not its length. */
UTEST(libvsql, 6_32_get_desc_rec_no_null_termination) {
  SQLHENV env;
  SQLHDBC dbc;
  SQLHSTMT stmt;
  SQLHDESC ird;
  SQLCHAR name[8];
  SQLSMALLINT name_length = -1;

  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env));
  VSQL_ASSERT_SUCCESS(
      SQLSetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, INTEGER_VALUE(SQL_FALSE), 0));
  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc));
  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "VALUES 1");
  ird = stmt_desc(stmt, SQL_ATTR_IMP_ROW_DESC);

  memset(name, 'x', sizeof(name));
  VSQL_ASSERT_SUCCESS(SQLGetDescRec(ird, 1, name, 0, &name_length, NULL, NULL,
                                    NULL, NULL, NULL, NULL));
  EXPECT_EQ(name[0], 'x');
  EXPECT_EQ(name_length, -1);

  VSQL_ASSERT_SUCCESS(SQLGetDescRec(ird, 1, name, sizeof(name), &name_length,
                                    NULL, NULL, NULL, NULL, NULL, NULL));
  EXPECT_EQ(memcmp(name, "COL1xxxx", 8), 0);
  EXPECT_EQ(name_length, 4);

  free_handles(env, dbc, stmt);
}
