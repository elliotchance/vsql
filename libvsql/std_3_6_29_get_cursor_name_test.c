#include "test.h"

/* 6.29 GetCursorName */

/* A statement gets a unique name. */
UTEST_F(db, 6_29_get_cursor_name) {
  SQLHSTMT stmt2;
  SQLCHAR name1[32], name2[32];
  SQLSMALLINT len;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_SUCCESS(
      SQLGetCursorName(utest_fixture->stmt, name1, sizeof(name1), &len));
  EXPECT_EQ(strncmp((char *)name1, "SQL_CUR", 7), 0);
  EXPECT_EQ(len, (SQLSMALLINT)strlen((char *)name1));
  VSQL_ASSERT_SUCCESS(SQLGetCursorName(stmt2, name2, sizeof(name2), NULL));
  EXPECT_STRNE((char *)name1, (char *)name2);

  /* It stays the same. */
  VSQL_ASSERT_SUCCESS(
      SQLGetCursorName(utest_fixture->stmt, name2, sizeof(name2), NULL));
  EXPECT_STREQ((char *)name1, (char *)name2);
}

UTEST_F(db, 6_29_get_cursor_name_truncated) {
  SQLCHAR name[4];

  VSQL_ASSERT_SUCCESS_WITH_INFO(
      SQLGetCursorName(utest_fixture->stmt, name, sizeof(name), NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "01004");
  EXPECT_STREQ((char *)name, "SQL");
}

/* The BufferLength must not be negative. */
UTEST_F(db, 6_29_get_cursor_name_negative_buffer_length) {
  SQLCHAR name[32];
  SQLSMALLINT length;

  VSQL_ASSERT_ERROR(SQLGetCursorName(utest_fixture->stmt, name, -1, &length));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
}
