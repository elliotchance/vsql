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

/* GetParamData cannot get an IN parameter, or a parameter that does not
 * exist. */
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

  value = 2;
  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &value, sizeof(value), NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CALL p(?)");
  VSQL_ASSERT_ERROR(SQLGetParamData(utest_fixture->stmt, 1, SQL_INTEGER, &value,
                                    0, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");
}

/* bind_out binds an output parameter that GetParamData gets. */
static SQLRETURN bind_out(SQLHSTMT stmt, SQLSMALLINT number, SQLSMALLINT type,
                          SQLINTEGER size) {
  return SQLBindParameter(stmt, number, SQL_PARAM_MODE_OUT,
                          type == SQL_VARCHAR ? SQL_CHAR : type, type, size, 0,
                          NULL, 4, NULL);
}

#define CREATE_RESULTS                                                         \
  "CREATE PROCEDURE results(OUT i INTEGER, IN x INTEGER, "                     \
  "OUT s VARCHAR(20), OUT n INTEGER) READS SQL DATA "                          \
  "SELECT x * 2, 'hello world', CAST(NULL AS INTEGER) INTO i, s, n "           \
  "FROM t1"

/* GetParamData gets the parameters in any order, in the pieces of a string, and
 * as a different type. */
UTEST_F(db, 6_40_get_param_data_values) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLINTEGER x = 21, i = 0, ind = 0;
  char s[7];

  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t1 (a INTEGER)");
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t1 (a) VALUES (1)");
  VSQL_ASSERT_EXEC(stmt, "00000", CREATE_RESULTS);
  VSQL_ASSERT_SUCCESS(bind_out(stmt, 1, SQL_INTEGER, 0));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 2, SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x), NULL));
  VSQL_ASSERT_SUCCESS(bind_out(stmt, 3, SQL_VARCHAR, 20));
  VSQL_ASSERT_SUCCESS(bind_out(stmt, 4, SQL_INTEGER, 0));
  VSQL_ASSERT_EXEC(stmt, "00000", "CALL results(?, ?, ?, ?)");

  EXPECT_EQ(SQLGetParamData(stmt, 3, SQL_CHAR, s, sizeof(s), &ind),
            SQL_SUCCESS_WITH_INFO);
  VSQL_ASSERT_STATE(stmt, "01004");
  EXPECT_STREQ(s, "hello ");
  VSQL_ASSERT_SUCCESS(SQLGetParamData(stmt, 3, SQL_CHAR, s, sizeof(s), &ind));
  EXPECT_STREQ(s, "world");
  EXPECT_EQ(ind, 5);

  VSQL_ASSERT_SUCCESS(SQLGetParamData(stmt, 1, SQL_INTEGER, &i, 0, &ind));
  EXPECT_EQ(i, 42);
  VSQL_ASSERT_SUCCESS(SQLGetParamData(stmt, 1, SQL_CHAR, s, sizeof(s), &ind));
  EXPECT_STREQ(s, "42");

  /* The type in the APD, and the type in the IPD. */
  VSQL_ASSERT_SUCCESS(
      SQLGetParamData(stmt, 1, SQL_APD_TYPE, s, sizeof(s), &ind));
  EXPECT_STREQ(s, "42");
  i = 0;
  VSQL_ASSERT_SUCCESS(SQLGetParamData(stmt, 1, SQL_DEFAULT, &i, 0, &ind));
  EXPECT_EQ(i, 42);

  VSQL_ASSERT_SUCCESS(SQLGetParamData(stmt, 4, SQL_INTEGER, &i, 0, &ind));
  EXPECT_EQ(ind, SQL_NULL_DATA);
  VSQL_ASSERT_ERROR(SQLGetParamData(stmt, 4, SQL_INTEGER, &i, 0, NULL));
  VSQL_ASSERT_STATE(stmt, "22002");

  /* Errors. */
  VSQL_ASSERT_ERROR(SQLGetParamData(stmt, 0, SQL_INTEGER, &i, 0, &ind));
  VSQL_ASSERT_STATE(stmt, "07009");
  VSQL_ASSERT_ERROR(SQLGetParamData(stmt, 5, SQL_INTEGER, &i, 0, &ind));
  VSQL_ASSERT_STATE(stmt, "07009");
  VSQL_ASSERT_ERROR(SQLGetParamData(stmt, 1, SQL_INTEGER, NULL, 0, &ind));
  VSQL_ASSERT_STATE(stmt, "HY009");
  VSQL_ASSERT_ERROR(SQLGetParamData(stmt, 1, SQL_NUMERIC, &i, 0, &ind));
  VSQL_ASSERT_STATE(stmt, "HY003");
}

/* The type of the IPD must have a C data type for SQL_DEFAULT. */
UTEST_F(db, 6_40_get_param_data_no_c_type) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLINTEGER ind;
  char s[10];

  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t1 (a DATE)");
  VSQL_ASSERT_EXEC(stmt, "00000",
                   "INSERT INTO t1 (a) VALUES (DATE '2026-12-30')");
  VSQL_ASSERT_EXEC(stmt, "00000",
                   "CREATE PROCEDURE first_day(OUT d DATE) READS SQL DATA "
                   "SELECT a INTO d FROM t1");
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 1, SQL_PARAM_MODE_OUT, SQL_CHAR,
                                       SQL_TYPE_DATE, 10, 0, NULL, sizeof(s),
                                       NULL));
  VSQL_ASSERT_EXEC(stmt, "00000", "CALL first_day(?)");
  VSQL_ASSERT_ERROR(SQLGetParamData(stmt, 1, SQL_DEFAULT, s, sizeof(s), &ind));
  VSQL_ASSERT_STATE(stmt, "07002");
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
