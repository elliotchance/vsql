#include "test.h"

/* 6.34 GetDiagRec */

/* There are no diagnostics after a success. */
UTEST_F(db, 6_34_get_diag_rec_no_diagnostics) {
  SQLCHAR state[6];

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_NO_DATA(SQLGetDiagRec(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                    state, NULL, NULL, 0, NULL));
}

UTEST_F(db, 6_34_get_diag_rec_invalid_handle) {
  SQLCHAR state[6];

  VSQL_ASSERT_INVALID_HANDLE(SQLGetDiagRec(SQL_HANDLE_STMT,
                                           utest_fixture->stmt + 1000, 1, state,
                                           NULL, NULL, 0, NULL));
  VSQL_ASSERT_INVALID_HANDLE(SQLGetDiagRec(SQL_HANDLE_DBC, utest_fixture->stmt,
                                           1, state, NULL, NULL, 0, NULL));
  VSQL_ASSERT_INVALID_HANDLE(
      SQLGetDiagRec(7, utest_fixture->stmt, 1, state, NULL, NULL, 0, NULL));
}

UTEST_F(db, 6_34_get_diag_rec) {
  SQLCHAR state[6], msg[8];
  SQLINTEGER native = 123;
  SQLSMALLINT msg_length;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "24000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLGetDiagRec(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                    state, &native, msg, sizeof(msg),
                                    &msg_length));
  EXPECT_STREQ((char *)state, "24000");
  EXPECT_EQ(native, 0);
  EXPECT_STREQ((char *)msg, "invalid");
  EXPECT_EQ(msg_length, 20);
}

/* GetDiagRec does not change the diagnostics, even when it fails. */
UTEST_F(db, 6_34_get_diag_rec_errors) {
  SQLCHAR state[6], msg[8];

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "24000", "VALUES 1");
  VSQL_ASSERT_NO_DATA(SQLGetDiagRec(SQL_HANDLE_STMT, utest_fixture->stmt, 2,
                                    state, NULL, NULL, 0, NULL));
  VSQL_ASSERT_ERROR(SQLGetDiagRec(SQL_HANDLE_STMT, utest_fixture->stmt, 0,
                                  state, NULL, NULL, 0, NULL));
  VSQL_ASSERT_ERROR(SQLGetDiagRec(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                  state, NULL, msg, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

UTEST_F(db, 6_34_get_diag_rec_null_pointers) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "24000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLGetDiagRec(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                    NULL, NULL, NULL, 0, NULL));
}
