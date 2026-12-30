#include "test.h"

/* 6.40 GetParamData */

/* GetParamData needs a CALL. Without one it returns a function sequence error,
 * before and after a statement executes. */
UTEST_F(db, 6_40_get_param_data) {
  SQLINTEGER value, indicator;

  VSQL_ASSERT_ERROR(SQLGetParamData(utest_fixture->stmt, 1, SQL_INTEGER, &value,
                                    0, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLGetParamData(utest_fixture->stmt, 1, SQL_INTEGER, &value,
                                    0, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_INVALID_HANDLE(
      SQLGetParamData(-1, 1, SQL_INTEGER, &value, 0, &indicator));
}

/* A parameter of a CALL is always an IN parameter, which GetParamData cannot
 * read. */
UTEST_F(db, 6_40_get_param_data_call) {
  SQLINTEGER value, indicator;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE PROCEDURE p(x INTEGER) MODIFIES SQL DATA "
                   "INSERT INTO t (x) VALUES (x)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CALL p(1)");
  VSQL_ASSERT_ERROR(SQLGetParamData(utest_fixture->stmt, 1, SQL_INTEGER, &value,
                                    0, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");
}

UTEST_F(db, 6_40_get_param_data_implicit_set_connection) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;
  SQLINTEGER value, indicator;

  stmt2 = inactive_stmt(utest_fixture->env, utest_fixture->stmt, &dbc2);
  ASSERT_NE(stmt2, SQL_NULL_HANDLE);
  VSQL_ASSERT_ERROR(
      SQLGetParamData(stmt2, 1, SQL_INTEGER, &value, 0, &indicator));
  EXPECT_STRNE(sqlstate(SQL_HANDLE_STMT, stmt2), "0A001");
  free_inactive_stmt(utest_fixture->dbc, dbc2, stmt2);
}
