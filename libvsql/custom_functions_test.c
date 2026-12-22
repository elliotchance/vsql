#include <ctype.h>

#include "test.h"

/* Custom functions (VSQLCreateFunction), which are not part of the SQL/CLI. */

static VSQL_FUNCTION(add_one) {
  SQLINTEGER x, ind;

  if (VSQLGetArgument(Call, 1, SQL_INTEGER, &x, 0, &ind) != SQL_SUCCESS) {
    return SQL_ERROR;
  }
  if (ind == SQL_NULL_DATA) {
    return SQL_SUCCESS; /* the result is NULL */
  }
  x++;

  return VSQLSetResult(Call, SQL_INTEGER, &x, 0);
}

UTEST_F(db, custom_function) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION add_one(x INTEGER) RETURNS "
                                 "INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 add_one),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES add_one(41)"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "42");
}

/* vsql calls it for each row, and with a NULL (which it gets as
 * SQL_NULL_DATA). */
UTEST_F(db, custom_function_rows) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION add_one(INTEGER) RETURNS "
                                 "INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 add_one),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "CREATE TABLE t (x INTEGER)"),
            SQL_SUCCESS);
  ASSERT_EQ(
      run_sql(utest_fixture->stmt, "INSERT INTO t VALUES (1), (NULL), (3)"),
      SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT add_one(x) FROM t"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "2,NULL,4");

  ASSERT_EQ(
      run_sql(utest_fixture->stmt, "SELECT x FROM t WHERE add_one(x) = 4"),
      SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "3");
}

static VSQL_FUNCTION(shout) {
  char s[100];
  SQLINTEGER len;
  SQLINTEGER i;

  if (VSQLGetArgument(Call, 1, SQL_CHAR, s, sizeof(s), &len) != SQL_SUCCESS) {
    return SQL_ERROR;
  }
  for (i = 0; i < len; i++) {
    s[i] = (char)toupper((unsigned char)s[i]);
  }

  return VSQLSetResult(Call, SQL_CHAR, s, len);
}

UTEST_F(db, custom_function_string) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION shout(s VARCHAR(50)) RETURNS "
                                 "VARCHAR(50) LANGUAGE C NO SQL EXTERNAL",
                                 shout),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES shout('hello')"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "HELLO");
}

/* A string that does not fit is truncated with SQL_SUCCESS_WITH_INFO, and the
 * length is its whole length. */
static SQLRETURN truncated_rc;
static SQLINTEGER truncated_len;
static char truncated[4];

static VSQL_FUNCTION(truncate_arg) {
  truncated_rc = VSQLGetArgument(Call, 1, SQL_CHAR, truncated,
                                 sizeof(truncated), &truncated_len);

  return SQL_SUCCESS;
}

UTEST_F(db, custom_function_string_truncated) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION truncate_arg(VARCHAR(50)) "
                                 "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 truncate_arg),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES truncate_arg('hello')"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "NULL");
  EXPECT_EQ(truncated_rc, SQL_SUCCESS_WITH_INFO);
  EXPECT_EQ(truncated_len, 5);
  EXPECT_STREQ(truncated, "hel");
}

/* The argument is converted to the target type, and the result is cast to the
 * return type. SQL_DEFAULT is the type of the argument. */
static VSQL_FUNCTION(to_numeric) {
  char s[20];
  SQLBIGINT n;
  SQLINTEGER ind;

  if (VSQLGetArgument(Call, 1, SQL_CHAR, s, sizeof(s), &ind) != SQL_SUCCESS ||
      VSQLGetArgument(Call, 1, SQL_DEFAULT, &n, 0, &ind) != SQL_SUCCESS ||
      n != 123) {
    return SQL_ERROR;
  }

  return VSQLSetResult(Call, SQL_CHAR, s, SQL_NTS);
}

UTEST_F(db, custom_function_convert) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION to_numeric(BIGINT) RETURNS "
                                 "NUMERIC(5,1) LANGUAGE C NO SQL EXTERNAL",
                                 to_numeric),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES to_numeric(123)"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "123.0");
}

/* UserData is given to each call. */
static VSQL_FUNCTION(count_calls) {
  SQLINTEGER *count = (SQLINTEGER *)UserData;

  (*count)++;

  return VSQLSetResult(Call, SQL_INTEGER, count, 0);
}

UTEST_F(db, custom_function_user_data) {
  SQLINTEGER count = 0;

  ASSERT_EQ(
      VSQLCreateFunction(utest_fixture->dbc,
                         (SQLCHAR *)"CREATE FUNCTION count_calls() RETURNS "
                                    "INTEGER LANGUAGE C NO SQL EXTERNAL",
                         SQL_NTS, count_calls, &count),
      SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "SELECT count_calls() FROM (VALUES 1, 2, 3) t (x)"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "1,2,3");
  EXPECT_EQ(count, 3);
}

static VSQL_FUNCTION(set_error) {
  VSQLSetError(Call, (SQLCHAR *)"22003", (SQLCHAR *)"too big", SQL_NTS);

  return SQL_ERROR;
}

UTEST_F(db, custom_function_set_error) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION set_error() RETURNS INTEGER "
                                 "LANGUAGE C NO SQL EXTERNAL",
                                 set_error),
            SQL_SUCCESS);

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES set_error()"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22003");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MESSAGE_TEXT),
      "too big");
}

/* SQL_ERROR without VSQLSetError is an external routine exception. */
static VSQL_FUNCTION(just_fail) { return SQL_ERROR; }

UTEST_F(db, custom_function_error) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION just_fail() RETURNS INTEGER "
                                 "LANGUAGE C NO SQL EXTERNAL",
                                 just_fail),
            SQL_SUCCESS);

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES just_fail()"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "38000");
}

/* A VSQL routine that fails raises its exception condition, if the function
 * returns SQL_ERROR. */
static SQLRETURN bad_argument_rc;

static VSQL_FUNCTION(bad_argument) {
  SQLINTEGER x;

  bad_argument_rc = VSQLGetArgument(Call, 2, SQL_INTEGER, &x, 0, NULL);

  return SQL_ERROR;
}

UTEST_F(db, custom_function_routine_error) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION bad_argument(INTEGER) "
                                 "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 bad_argument),
            SQL_SUCCESS);

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES bad_argument(1)"), SQL_ERROR);
  EXPECT_EQ(bad_argument_rc, SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "07009");
}

/* A NULL argument needs an indicator. */
static VSQL_FUNCTION(no_indicator) {
  SQLINTEGER x;

  return VSQLGetArgument(Call, 1, SQL_INTEGER, &x, 0, NULL);
}

UTEST_F(db, custom_function_null_no_indicator) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION no_indicator(INTEGER) "
                                 "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 no_indicator),
            SQL_SUCCESS);

  EXPECT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES no_indicator(CAST(NULL AS INTEGER))"),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22002");
}

/* A result that cannot be cast to the return type is an error. */
static VSQL_FUNCTION(not_a_number) {
  return VSQLSetResult(Call, SQL_CHAR, (SQLCHAR *)"abc", SQL_NTS);
}

UTEST_F(db, custom_function_bad_result) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION not_a_number() RETURNS "
                                 "INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 not_a_number),
            SQL_SUCCESS);

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES not_a_number()"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22018");
}

static SQLRETURN bad_sqlstate_rc;

static VSQL_FUNCTION(bad_sqlstate) {
  bad_sqlstate_rc =
      VSQLSetError(Call, (SQLCHAR *)"01004", (SQLCHAR *)"warning", SQL_NTS);

  return SQL_ERROR;
}

UTEST_F(db, custom_function_bad_sqlstate) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION bad_sqlstate() RETURNS "
                                 "INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 bad_sqlstate),
            SQL_SUCCESS);

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES bad_sqlstate()"), SQL_ERROR);
  EXPECT_EQ(bad_sqlstate_rc, SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY024");
}

/* The VSQLHFUNC is only valid while the function runs. */
static VSQLHFUNC saved_call;

static VSQL_FUNCTION(save_call) {
  saved_call = Call;

  return SQL_SUCCESS;
}

UTEST_F(db, custom_function_call_ended) {
  SQLINTEGER x = 1;

  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION save_call() RETURNS INTEGER "
                                 "LANGUAGE C NO SQL EXTERNAL",
                                 save_call),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES save_call()"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "NULL");
  EXPECT_EQ(VSQLSetResult(saved_call, SQL_INTEGER, &x, 0), SQL_INVALID_HANDLE);
  EXPECT_EQ(VSQLGetArgument(saved_call, 1, SQL_INTEGER, &x, 0, NULL),
            SQL_INVALID_HANDLE);
  EXPECT_EQ(VSQLSetError(saved_call, (SQLCHAR *)"22003", NULL, 0),
            SQL_INVALID_HANDLE);
}

UTEST_F(db, custom_function_already_exists) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION add_one(INTEGER) RETURNS "
                                 "INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 add_one),
            SQL_SUCCESS);

  EXPECT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION add_one(INTEGER) RETURNS "
                                 "BIGINT LANGUAGE C NO SQL EXTERNAL",
                                 add_one),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "42723");
}

UTEST_F(db, custom_function_bad_statement) {
  EXPECT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION add_one(INTEGER) LANGUAGE C NO SQL EXTERNAL",
                add_one),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "42601");
}

UTEST_F(db, custom_function_null_pointer) {
  EXPECT_EQ(
      VSQL_CREATE_FUNCTION(
          utest_fixture->dbc,
          "CREATE FUNCTION f() RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
          NULL),
      SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY009");
}

UTEST_F(env, custom_function_not_connected) {
  EXPECT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION add_one(INTEGER) RETURNS "
                                 "INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 add_one),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "08003");
}

UTEST_F(db, custom_function_invalid_handle) {
  EXPECT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->stmt,
                                 "CREATE FUNCTION add_one(INTEGER) RETURNS "
                                 "INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 add_one),
            SQL_INVALID_HANDLE);
}

/* The macros (VSQL_ARG_*, VSQL_RETURN_*). */

static VSQL_FUNCTION(macro_numbers) {
  VSQL_ARG_SMALLINT(1, s);
  VSQL_ARG_INTEGER(2, i);
  VSQL_ARG_BIGINT(3, b);
  VSQL_ARG_REAL(4, r);
  VSQL_ARG_DOUBLE_PRECISION(5, d);

  VSQL_RETURN_DOUBLE_PRECISION(s + i + b + r + d);
}

UTEST_F(db, custom_function_macro_numbers) {
  ASSERT_EQ(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_numbers(SMALLINT, INTEGER, "
                           "BIGINT, REAL, DOUBLE PRECISION) RETURNS DOUBLE "
                           "PRECISION LANGUAGE C NO SQL EXTERNAL",
                           macro_numbers),
      SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES macro_numbers(CAST(1 AS SMALLINT), 20, 300, "
                    "CAST(0.5 AS REAL), 0.25e0)"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "3.2175E2");
}

/* Exact numbers are strings. */
static VSQL_FUNCTION(macro_exact) {
  VSQL_ARG_DECIMAL(1, d, 5);
  VSQL_ARG_NUMERIC(2, n, 5);
  VSQL_ARG_DECFLOAT(3, f);
  char result[100];

  snprintf(result, sizeof(result), "%s|%s|%s", d, n, f);
  VSQL_RETURN_VARCHAR(result);
}

UTEST_F(db, custom_function_macro_exact) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION macro_exact(DECIMAL(5,2), NUMERIC(5,0), "
                "DECFLOAT) RETURNS VARCHAR(100) LANGUAGE C NO SQL EXTERNAL",
                macro_exact),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES macro_exact(CAST(-123.45 AS DECIMAL(5,2)), "
                    "CAST(99999 AS NUMERIC(5,0)), CAST(1.5 AS DECFLOAT))"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "-123.45|99999|1.5");
}

static VSQL_FUNCTION(half) {
  VSQL_ARG_NUMERIC(1, n, 10);

  (void)n;
  VSQL_RETURN_NUMERIC("0.50");
}

UTEST_F(db, custom_function_macro_return_numeric) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION half(NUMERIC(10,2)) RETURNS "
                                 "NUMERIC(10,2) LANGUAGE C NO SQL EXTERNAL",
                                 half),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES half(1)"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "0.50");
}

/* A BOOLEAN is 1 or 0, and UNKNOWN is NULL. */
static VSQL_FUNCTION(macro_not) {
  VSQL_ARG_BOOLEAN(1, b);

  if (b_is_null) {
    VSQL_RETURN_NULL();
  }
  VSQL_RETURN_BOOLEAN(!b);
}

UTEST_F(db, custom_function_macro_boolean) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION macro_not(BOOLEAN) RETURNS "
                                 "BOOLEAN LANGUAGE C NO SQL EXTERNAL",
                                 macro_not),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES macro_not(TRUE), macro_not(FALSE), "
                    "macro_not(UNKNOWN)"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "FALSE,TRUE,NULL");
}

/* A NULL argument is 0 (or an empty string), and X_is_null is 1. */
static VSQL_FUNCTION(macro_nulls) {
  VSQL_ARG_INTEGER(1, i);
  VSQL_ARG_VARCHAR(2, s, 10);

  if (i_is_null && s_is_null && i == 0 && s_len == 0 && s[0] == 0) {
    VSQL_RETURN_VARCHAR("both NULL");
  }
  if (i_is_null || s_is_null) {
    VSQL_RETURN_NULL();
  }
  VSQL_RETURN_VARCHAR(s);
}

UTEST_F(db, custom_function_macro_nulls) {
  ASSERT_EQ(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_nulls(INTEGER, VARCHAR(20)) "
                           "RETURNS VARCHAR(20) LANGUAGE C NO SQL EXTERNAL",
                           macro_nulls),
      SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES macro_nulls(CAST(NULL AS INTEGER), "
                    "CAST(NULL AS VARCHAR(20))), "
                    "macro_nulls(CAST(NULL AS INTEGER), 'x'), "
                    "macro_nulls(0, '')"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "both NULL,NULL,");
}

/* A character string has room for Length characters of 4 octets, and X_len is
 * its length in octets. One that does not fit is 22001. */
static VSQL_FUNCTION(macro_string) {
  VSQL_ARG_VARCHAR(1, s, 2);
  char result[40];

  snprintf(result, sizeof(result), "%s:%d", s, (int)s_len);
  VSQL_RETURN_VARCHAR(result);
}

UTEST_F(db, custom_function_macro_string) {
  ASSERT_EQ(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_string(VARCHAR(20)) RETURNS "
                           "VARCHAR(20) LANGUAGE C NO SQL EXTERNAL",
                           macro_string),
      SQL_SUCCESS);

  /* 2 characters of 4 octets each, and 11 octets do not fit in 12 with the
   * null terminator. */
  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES macro_string('\xF0\x9F\x98\x80\xF0\x9F\x98\x80'), "
                    "macro_string('hello world')"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "\xF0\x9F\x98\x80\xF0\x9F\x98\x80:8,hello world:11");

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES macro_string('hello world!')"),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22001");
}

static VSQL_FUNCTION(macro_char_clob) {
  VSQL_ARG_CHARACTER(1, c, 5);
  VSQL_ARG_CLOB(2, l, 20);
  char result[256];

  snprintf(result, sizeof(result), "[%s][%s]", c, l);
  VSQL_RETURN_CLOB(result);
}

UTEST_F(db, custom_function_macro_character_clob) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION macro_char_clob(CHARACTER(5), CHARACTER LARGE "
                "OBJECT) RETURNS VARCHAR(100) LANGUAGE C NO SQL EXTERNAL",
                macro_char_clob),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES macro_char_clob(CAST('ab' AS CHARACTER(5)), "
                    "CAST('xyz' AS CHARACTER LARGE OBJECT))"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "[ab   ][xyz]");
}

/* Each argument is assigned to the type of its parameter. Thus, a CHARACTER
 * has the spaces of its length. A number has the scale (or the precision of a
 * DECFLOAT) of its parameter. A string that is too long is 22001, and the C
 * function is not called. */
static VSQL_FUNCTION(assigned_args) {
  VSQL_ARG_CHARACTER(1, c, 3);
  VSQL_ARG_VARCHAR(2, s, 2);
  VSQL_ARG_NUMERIC(3, n, 5);
  VSQL_ARG_DECFLOAT(4, f);
  char result[256];

  snprintf(result, sizeof(result), "[%s][%s][%s][%s]", c, s, n, f);
  VSQL_RETURN_VARCHAR(result);
}

UTEST_F(db, custom_function_assigned_arguments) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION assigned_args(CHARACTER(3), VARCHAR(2), "
                "NUMERIC(5,2), DECFLOAT) RETURNS VARCHAR(100) LANGUAGE C NO "
                "SQL EXTERNAL",
                assigned_args),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES assigned_args('a', 'ab', 1.5, 1.5), "
                    "assigned_args('abc', 'x  ', 15, 15)"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "[a  ][ab][1.50][1.5],[abc][x ][15.00][15]");

  EXPECT_EQ(
      run_sql(utest_fixture->stmt, "VALUES assigned_args('a', 'abcdef', 1, 1)"),
      SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22001");
}

/* A binary string is octets and a length. */
static VSQL_FUNCTION(macro_reverse) {
  VSQL_ARG_VARBINARY(1, b, 4);
  unsigned char result[4];
  SQLINTEGER i;

  if (b_is_null) {
    VSQL_RETURN_NULL();
  }
  for (i = 0; i < b_len; i++) {
    result[i] = b[b_len - 1 - i];
  }
  VSQL_RETURN_VARBINARY(result, b_len);
}

UTEST_F(db, custom_function_macro_binary) {
  ASSERT_EQ(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_reverse(VARBINARY(10)) "
                           "RETURNS VARBINARY(10) LANGUAGE C NO SQL EXTERNAL",
                           macro_reverse),
      SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES BINARY_TO_HEX(macro_reverse(X'010200'))"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "000201");

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES macro_reverse(X'0102030405')"),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22001");
}

static VSQL_FUNCTION(macro_binary_blob) {
  VSQL_ARG_BINARY(1, a, 2);
  VSQL_ARG_BLOB(2, b, 2);
  unsigned char result[4];

  result[0] = a[0];
  result[1] = a[1];
  result[2] = b[0];
  result[3] = b[1];
  if (a_len != 2 || b_len != 2) {
    VSQL_RETURN_NULL();
  }
  VSQL_RETURN_BLOB(result, 4);
}

UTEST_F(db, custom_function_macro_binary_blob) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION macro_binary_blob(BINARY(2), BINARY LARGE "
                "OBJECT) RETURNS BINARY(4) LANGUAGE C NO SQL EXTERNAL",
                macro_binary_blob),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES BINARY_TO_HEX(macro_binary_blob(X'0102', "
                    "CAST(X'0304' AS BINARY LARGE OBJECT)))"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "01020304");
}

/* Datetimes are strings without their literals. */
static VSQL_FUNCTION(macro_datetimes) {
  VSQL_ARG_DATE(1, d);
  VSQL_ARG_TIME(2, t);
  VSQL_ARG_TIME_WITH_TIME_ZONE(3, tz);
  VSQL_ARG_TIMESTAMP(4, ts);
  VSQL_ARG_TIMESTAMP_WITH_TIME_ZONE(5, tstz);
  char result[512];

  snprintf(result, sizeof(result), "%s|%s|%s|%s|%s:%d", d, t, tz, ts, tstz,
           (int)d_len);
  VSQL_RETURN_VARCHAR(result);
}

UTEST_F(db, custom_function_macro_datetimes) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION macro_datetimes(DATE, TIME(1), TIME(0) WITH "
                "TIME ZONE, TIMESTAMP(6), TIMESTAMP(0) WITH TIME ZONE) RETURNS "
                "VARCHAR(200) LANGUAGE C NO SQL EXTERNAL",
                macro_datetimes),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES macro_datetimes(DATE '2026-11-28', "
                    "TIME '10:20:30.5', TIME '10:20:30+05:30', "
                    "TIMESTAMP '2026-11-28 10:20:30.123456', "
                    "TIMESTAMP '2026-11-28 10:20:30-08:00')"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "2026-11-28|10:20:30.5|10:20:30+05:30|"
               "2026-11-28 10:20:30.123456|2026-11-28 10:20:30-08:00:10");
}

static VSQL_FUNCTION(macro_return_datetimes) {
  VSQL_ARG_INTEGER(1, which);

  switch (which) {
  case 1:
    VSQL_RETURN_DATE("2026-11-28");
  case 2:
    VSQL_RETURN_TIME("10:20:30");
  case 3:
    VSQL_RETURN_TIME_WITH_TIME_ZONE("10:20:30+05:30");
  case 4:
    VSQL_RETURN_TIMESTAMP("2026-11-28 10:20:30");
  default:
    VSQL_RETURN_TIMESTAMP_WITH_TIME_ZONE("2026-11-28 10:20:30-08:00");
  }
}

UTEST_F(db, custom_function_macro_return_datetimes) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION r_date(INTEGER) RETURNS DATE "
                                 "LANGUAGE C NO SQL EXTERNAL",
                                 macro_return_datetimes),
            SQL_SUCCESS);
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION r_time(INTEGER) RETURNS TIME "
                                 "LANGUAGE C NO SQL EXTERNAL",
                                 macro_return_datetimes),
            SQL_SUCCESS);
  ASSERT_EQ(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION r_timetz(INTEGER) RETURNS TIME "
                           "WITH TIME ZONE LANGUAGE C NO SQL EXTERNAL",
                           macro_return_datetimes),
      SQL_SUCCESS);
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION r_ts(INTEGER) RETURNS "
                                 "TIMESTAMP(0) LANGUAGE C NO SQL EXTERNAL",
                                 macro_return_datetimes),
            SQL_SUCCESS);
  ASSERT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION r_tstz(INTEGER) RETURNS TIMESTAMP(0) WITH "
                "TIME ZONE LANGUAGE C NO SQL EXTERNAL",
                macro_return_datetimes),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES CAST(r_date(1) AS VARCHAR(50)) || ' ' || "
                    "CAST(r_time(2) AS VARCHAR(50)) || ' ' || "
                    "CAST(r_timetz(3) AS VARCHAR(50)) || ' ' || "
                    "CAST(r_ts(4) AS VARCHAR(50)) || ' ' || "
                    "CAST(r_tstz(5) AS VARCHAR(50))"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "DATE '2026-11-28' TIME '10:20:30' TIME '10:20:30+05:30' "
               "TIMESTAMP '2026-11-28 10:20:30' "
               "TIMESTAMP '2026-11-28 10:20:30-08:00'");
}

/* Intervals are strings without their literals. */
static VSQL_FUNCTION(macro_intervals) {
  VSQL_ARG_INTERVAL(1, ym);
  VSQL_ARG_INTERVAL(2, ds);
  VSQL_ARG_INTERVAL(3, h);
  char result[256];

  snprintf(result, sizeof(result), "%s|%s|%s:%d:%d", ym, ds, h, (int)ym_len,
           h_is_null);
  VSQL_RETURN_VARCHAR(result);
}

UTEST_F(db, custom_function_macro_intervals) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION macro_intervals(INTERVAL YEAR TO MONTH, "
                "INTERVAL DAY(2) TO SECOND(3), INTERVAL HOUR) RETURNS "
                "VARCHAR(200) LANGUAGE C NO SQL EXTERNAL",
                macro_intervals),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES macro_intervals(INTERVAL '1-2' YEAR TO MONTH, "
                    "INTERVAL '-3 04:05:06.5' DAY TO SECOND(3), "
                    "CAST(NULL AS INTERVAL HOUR))"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "1-02|-3 04:05:06.500|:4:1");
}

static VSQL_FUNCTION(macro_return_intervals) {
  VSQL_ARG_INTEGER(1, which);

  if (which == 1) {
    VSQL_RETURN_INTERVAL("1-2");
  }
  VSQL_RETURN_INTERVAL("INTERVAL '3 04:05:06.5' DAY TO SECOND");
}

UTEST_F(db, custom_function_macro_return_intervals) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION r_ym(INTEGER) RETURNS "
                                 "INTERVAL YEAR TO MONTH LANGUAGE C NO SQL "
                                 "EXTERNAL",
                                 macro_return_intervals),
            SQL_SUCCESS);
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION r_ds(INTEGER) RETURNS "
                                 "INTERVAL DAY TO SECOND(1) LANGUAGE C NO SQL "
                                 "EXTERNAL",
                                 macro_return_intervals),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES CAST(r_ym(1) AS VARCHAR(50)) || ' ' || "
                    "CAST(r_ds(2) AS VARCHAR(50))"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "INTERVAL '1-02' YEAR(2) TO MONTH "
               "INTERVAL '3 04:05:06.5' DAY(2) TO SECOND(1)");
}

static VSQL_FUNCTION(macro_results) {
  VSQL_ARG_INTEGER(1, which);

  switch (which) {
  case 1:
    VSQL_RETURN_SMALLINT(1);
  case 2:
    VSQL_RETURN_INTEGER(2);
  case 3:
    VSQL_RETURN_BIGINT(3);
  case 4:
    VSQL_RETURN_REAL(4.5);
  case 5:
    VSQL_RETURN_DOUBLE_PRECISION(5.5);
  case 6:
    VSQL_RETURN_VARCHAR("6");
  case 7:
    VSQL_RETURN_NULL();
  default:
    VSQL_RETURN_ERROR("22023", "no such result");
  }
}

UTEST_F(db, custom_function_macro_results) {
  ASSERT_EQ(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_results(INTEGER) RETURNS "
                           "DOUBLE PRECISION LANGUAGE C NO SQL EXTERNAL",
                           macro_results),
      SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "SELECT macro_results(x) FROM (VALUES 1, 2, 3, 4, 5, 6, "
                    "7) t (x)"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "1.0E0,2.0E0,3.0E0,4.5E0,5.5E0,6.0E0,NULL");

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES macro_results(8)"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22023");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MESSAGE_TEXT),
      "no such result");
}

/* If VSQLGetArgument cannot get an argument, the statement fails with its
 * error. */
static VSQL_FUNCTION(macro_bad_argument) {
  VSQL_ARG_INTEGER(2, x);

  VSQL_RETURN_INTEGER(x);
}

UTEST_F(db, custom_function_macro_bad_argument) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION macro_bad_argument(INTEGER) "
                                 "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 macro_bad_argument),
            SQL_SUCCESS);

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES macro_bad_argument(1)"),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "07009");
}

/* With RETURNS NULL ON NULL INPUT, the C function is not called when an
 * argument is NULL. */
UTEST_F(db, custom_function_returns_null_on_null_input) {
  SQLINTEGER count = 0;

  ASSERT_EQ(VSQLCreateFunction(
                utest_fixture->dbc,
                (SQLCHAR *)"CREATE FUNCTION count_calls(x INTEGER) RETURNS "
                           "INTEGER LANGUAGE C NO SQL RETURNS NULL ON NULL "
                           "INPUT EXTERNAL",
                SQL_NTS, count_calls, &count),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "CREATE TABLE t (x INTEGER)"),
            SQL_SUCCESS);
  ASSERT_EQ(
      run_sql(utest_fixture->stmt, "INSERT INTO t VALUES (1), (NULL), (3)"),
      SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT count_calls(x) FROM t"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "1,NULL,2");
  EXPECT_EQ(count, 2);
}

/* VSQLDescribeArgument describes the type of each parameter, like
 * SQLDescribeCol. The function returns "type,size,digits" for each one. */
static VSQL_FUNCTION(describe_args) {
  char result[200] = "";
  SQLSMALLINT i, type, digits;
  SQLINTEGER size;

  for (i = 1; i <= ArgumentCount; i++) {
    char part[40];
    if (VSQLDescribeArgument(Call, i, &type, &size, &digits) != SQL_SUCCESS) {
      return SQL_ERROR;
    }
    snprintf(part, sizeof(part), "%s%d,%d,%d", i > 1 ? ";" : "", (int)type,
             (int)size, (int)digits);
    strcat(result, part);
  }

  VSQL_RETURN_VARCHAR(result);
}

UTEST_F(db, custom_function_describe_argument) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION describe_args(a INTEGER, b VARCHAR(10), "
                "c NUMERIC(5, 2), d TIMESTAMP(3)) RETURNS VARCHAR(200) "
                "LANGUAGE C NO SQL EXTERNAL",
                describe_args),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES describe_args(1, 'x', 1.5, TIMESTAMP '2026-11-29 "
                    "10:20:30')"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "4,10,0;12,40,0;2,5,2;93,23,3");
}

static VSQL_FUNCTION(describe_bad) {
  SQLSMALLINT type, digits;
  SQLINTEGER size;

  if (VSQLDescribeArgument(Call, (SQLSMALLINT)(ArgumentCount + 1), &type, &size,
                           &digits) != SQL_ERROR) {
    VSQL_RETURN_ERROR("XX000", "expected 07009");
  }
  if (VSQLDescribeArgument(Call, 1, NULL, &size, &digits) != SQL_ERROR) {
    VSQL_RETURN_ERROR("XX000", "expected HY009");
  }
  if (VSQLDescribeArgument(12345, 1, &type, &size, &digits) !=
      SQL_INVALID_HANDLE) {
    VSQL_RETURN_ERROR("XX000", "expected SQL_INVALID_HANDLE");
  }

  VSQL_RETURN_INTEGER(1);
}

UTEST_F(db, custom_function_describe_argument_errors) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION describe_bad(INTEGER) "
                                 "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 describe_bad),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES describe_bad(1)"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "1");
}

/* A parameter that is AS LOCATOR is described as SQL_BLOB_LOCATOR or
 * SQL_CLOB_LOCATOR, and the C function gets it as an SQLINTEGER. */
UTEST_F(db, custom_function_describe_locator) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(
                utest_fixture->dbc,
                "CREATE FUNCTION describe_args(a CLOB AS LOCATOR, b BLOB AS "
                "LOCATOR, c CLOB) RETURNS VARCHAR(200) LANGUAGE C NO SQL "
                "EXTERNAL",
                describe_args),
            SQL_SUCCESS);

  ASSERT_EQ(
      run_sql(utest_fixture->stmt, "VALUES describe_args('a', X'01', 'c')"),
      SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "41,10,0;31,10,0;40,2147483647,0");
}

/* The function gets the locator of its argument with SQL_CLOB_LOCATOR (or
 * SQL_INTEGER), and returns it as the result. The result is the value that
 * the locator identifies. A NULL has no locator. */
static VSQL_FUNCTION(same_clob) {
  SQLINTEGER locator, other, ind;

  if (VSQLGetArgument(Call, 1, SQL_CLOB_LOCATOR, &locator, 0, &ind) !=
          SQL_SUCCESS ||
      ind == SQL_NULL_DATA) {
    return SQL_SUCCESS; /* the result is NULL */
  }
  if (VSQLGetArgument(Call, 1, SQL_INTEGER, &other, 0, NULL) != SQL_SUCCESS ||
      other != locator) {
    VSQL_RETURN_ERROR("XX000", "expected the same locator");
  }

  return VSQLSetResult(Call, SQL_CLOB_LOCATOR, &locator, 0);
}

/* A locator that is not valid is an error 0F001. */
static VSQL_FUNCTION(bad_locator) {
  SQLINTEGER locator = 12345;

  return VSQLSetResult(Call, SQL_BLOB_LOCATOR, &locator, 0);
}

UTEST_F(db, custom_function_locator) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION same_clob(x CLOB AS LOCATOR) "
                                 "RETURNS CLOB AS LOCATOR LANGUAGE C NO SQL "
                                 "EXTERNAL",
                                 same_clob),
            SQL_SUCCESS);
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION bad_locator() RETURNS BLOB "
                                 "AS LOCATOR LANGUAGE C NO SQL EXTERNAL",
                                 bad_locator),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "VALUES same_clob('hello'), same_clob(CAST(NULL AS CLOB))"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "hello,NULL");

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES bad_locator()"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "0F001");
}

/* The CREATE FUNCTION must be valid (42601), and supported (0A000). */
UTEST_F(db, custom_function_statement_errors) {
  EXPECT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION add_one(INTEGER) RETURNS "
                                 "INTEGER LANGUAGE C EXTERNAL",
                                 add_one),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "42601");

  EXPECT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION add_one(INTEGER) RETURNS "
                                 "INTEGER LANGUAGE COBOL NO SQL EXTERNAL",
                                 add_one),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "0A000");

  EXPECT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc, "VALUES 1", add_one),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "42601");
}
