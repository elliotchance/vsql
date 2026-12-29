#include "test.h"

/* 6.14 DataSources */

UTEST_F(env, 6_14_data_sources) {
  SQLCHAR name[50], description[100];
  SQLSMALLINT name_length, description_length;

  VSQL_ASSERT_SUCCESS(SQLDataSources(utest_fixture->env, SQL_FETCH_FIRST, name,
                                     sizeof(name), &name_length, description,
                                     sizeof(description), &description_length));
  EXPECT_STREQ((char *)name, "DEFAULT");
  EXPECT_EQ(name_length, 7);
  VSQL_ASSERT_SUCCESS(SQLDataSources(utest_fixture->env, SQL_FETCH_NEXT, name,
                                     sizeof(name), &name_length, description,
                                     sizeof(description), &description_length));
  EXPECT_STREQ((char *)name, ":memory:");
  EXPECT_STREQ((char *)description, "A new in-memory database");
  EXPECT_EQ(description_length, 24);
  VSQL_ASSERT_NO_DATA(SQLDataSources(utest_fixture->env, SQL_FETCH_NEXT, name,
                                     sizeof(name), NULL, description,
                                     sizeof(description), NULL));

  /* After the last one, NEXT starts again. */
  VSQL_ASSERT_SUCCESS(SQLDataSources(utest_fixture->env, SQL_FETCH_NEXT, name,
                                     sizeof(name), NULL, description,
                                     sizeof(description), NULL));
  EXPECT_STREQ((char *)name, "DEFAULT");
}

UTEST_F(env, 6_14_data_sources_truncated) {
  SQLCHAR name[4], description[100];
  SQLSMALLINT name_length;

  VSQL_ASSERT_SUCCESS_WITH_INFO(
      SQLDataSources(utest_fixture->env, SQL_FETCH_FIRST, name, sizeof(name),
                     &name_length, description, sizeof(description), NULL));
  EXPECT_STREQ((char *)name, "DEF");
  EXPECT_EQ(name_length, 7);
  VSQL_ASSERT_STATE(utest_fixture->env, "01004");
}

UTEST_F(env, 6_14_data_sources_invalid_direction) {
  SQLCHAR name[50], description[100];

  VSQL_ASSERT_ERROR(SQLDataSources(utest_fixture->env, SQL_FETCH_LAST, name,
                                   sizeof(name), NULL, description,
                                   sizeof(description), NULL));
  VSQL_ASSERT_STATE(utest_fixture->env, "HY103");
}

UTEST_F(env, 6_14_data_sources_connect) {
  SQLHDBC dbc2;
  SQLHSTMT stmt;

  /* You can use the two data sources as a ServerName. DEFAULT is the default
   * connection (the same as an empty ServerName), not a file. */
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc, (SQLCHAR *)"DEFAULT",
                                 SQL_NTS, NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_ERROR(connect_default(dbc2));
  VSQL_ASSERT_STATE(dbc2, "08002");
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(stmt, SQL_DROP));
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
}
