#include "test.h"

/* 6.4 AllocStmt */

UTEST_F(db, 6_4_alloc_stmt) {
  SQLHSTMT stmt;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt));
  EXPECT_NE(stmt, utest_fixture->stmt);
  VSQL_ASSERT_EXEC(stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(stmt, SQL_DROP));
}

UTEST_F(env, 6_4_alloc_stmt_not_connected) {
  SQLHSTMT stmt = 123;

  VSQL_ASSERT_ERROR(SQLAllocStmt(utest_fixture->dbc, &stmt));
  EXPECT_EQ(stmt, 0);
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08003");
}
