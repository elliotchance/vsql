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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION add_one(x INTEGER) RETURNS "
                           "INTEGER LANGUAGE C NO SQL EXTERNAL",
                           add_one));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES add_one(41)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 42");
}

/* vsql calls it for each row, and with a NULL (which it gets as
 * SQL_NULL_DATA). */
UTEST_F(db, custom_function_rows) {
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION add_one(INTEGER) RETURNS "
                           "INTEGER LANGUAGE C NO SQL EXTERNAL",
                           add_one));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t VALUES (1), (NULL), (3)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT add_one(x) FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 2", "COL1: NULL", "COL1: 4");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT x FROM t WHERE add_one(x) = 4");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "X: 3");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION shout(s VARCHAR(50)) RETURNS "
                           "VARCHAR(50) LANGUAGE C NO SQL EXTERNAL",
                           shout));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES shout('hello')");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: HELLO");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION truncate_arg(VARCHAR(50)) "
                           "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                           truncate_arg));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES truncate_arg('hello')");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: NULL");
  VSQL_ASSERT_SUCCESS_WITH_INFO(truncated_rc);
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION to_numeric(BIGINT) RETURNS "
                           "NUMERIC(5,1) LANGUAGE C NO SQL EXTERNAL",
                           to_numeric));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES to_numeric(123)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 123.0");
}

/* UserData is given to each call. */
static VSQL_FUNCTION(count_calls) {
  SQLINTEGER *count = (SQLINTEGER *)UserData;

  (*count)++;

  return VSQLSetResult(Call, SQL_INTEGER, count, 0);
}

UTEST_F(db, custom_function_user_data) {
  SQLINTEGER count = 0;

  VSQL_ASSERT_SUCCESS(
      VSQLCreateFunction(utest_fixture->dbc,
                         (SQLCHAR *)"CREATE FUNCTION count_calls() RETURNS "
                                    "INTEGER LANGUAGE C NO SQL EXTERNAL",
                         SQL_NTS, count_calls, &count));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT count_calls() FROM (VALUES 1, 2, 3) t (x)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 1", "COL1: 2", "COL1: 3");
  EXPECT_EQ(count, 3);
}

static VSQL_FUNCTION(set_error) {
  VSQLSetError(Call, (SQLCHAR *)"22003", (SQLCHAR *)"too big", SQL_NTS);

  return SQL_ERROR;
}

UTEST_F(db, custom_function_set_error) {
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION set_error() RETURNS INTEGER "
                           "LANGUAGE C NO SQL EXTERNAL",
                           set_error));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22003", "VALUES set_error()");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MESSAGE_TEXT),
      "too big");
}

/* SQL_ERROR without VSQLSetError is an external routine exception. */
static VSQL_FUNCTION(just_fail) { return SQL_ERROR; }

UTEST_F(db, custom_function_error) {
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION just_fail() RETURNS INTEGER "
                           "LANGUAGE C NO SQL EXTERNAL",
                           just_fail));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "38000", "VALUES just_fail()");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION bad_argument(INTEGER) "
                           "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                           bad_argument));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07009", "VALUES bad_argument(1)");
  VSQL_ASSERT_ERROR(bad_argument_rc);
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");
}

/* A NULL argument needs an indicator. */
static VSQL_FUNCTION(no_indicator) {
  SQLINTEGER x;

  return VSQLGetArgument(Call, 1, SQL_INTEGER, &x, 0, NULL);
}

UTEST_F(db, custom_function_null_no_indicator) {
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION no_indicator(INTEGER) "
                           "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                           no_indicator));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22002",
                   "VALUES no_indicator(CAST(NULL AS INTEGER))");
}

/* A result that cannot be cast to the return type is an error. */
static VSQL_FUNCTION(not_a_number) {
  return VSQLSetResult(Call, SQL_CHAR, (SQLCHAR *)"abc", SQL_NTS);
}

UTEST_F(db, custom_function_bad_result) {
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION not_a_number() RETURNS "
                           "INTEGER LANGUAGE C NO SQL EXTERNAL",
                           not_a_number));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22018", "VALUES not_a_number()");
}

static SQLRETURN bad_sqlstate_rc;

static VSQL_FUNCTION(bad_sqlstate) {
  bad_sqlstate_rc =
      VSQLSetError(Call, (SQLCHAR *)"01004", (SQLCHAR *)"warning", SQL_NTS);

  return SQL_ERROR;
}

UTEST_F(db, custom_function_bad_sqlstate) {
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION bad_sqlstate() RETURNS "
                           "INTEGER LANGUAGE C NO SQL EXTERNAL",
                           bad_sqlstate));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "HY024", "VALUES bad_sqlstate()");
  VSQL_ASSERT_ERROR(bad_sqlstate_rc);
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY024");
}

/* The VSQLHFUNC is only valid while the function runs. */
static VSQLHFUNC saved_call;

static VSQL_FUNCTION(save_call) {
  saved_call = Call;

  return SQL_SUCCESS;
}

UTEST_F(db, custom_function_call_ended) {
  SQLINTEGER x = 1;

  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION save_call() RETURNS INTEGER "
                           "LANGUAGE C NO SQL EXTERNAL",
                           save_call));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES save_call()");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: NULL");
  VSQL_ASSERT_INVALID_HANDLE(VSQLSetResult(saved_call, SQL_INTEGER, &x, 0));
  VSQL_ASSERT_INVALID_HANDLE(
      VSQLGetArgument(saved_call, 1, SQL_INTEGER, &x, 0, NULL));
  VSQL_ASSERT_INVALID_HANDLE(
      VSQLSetError(saved_call, (SQLCHAR *)"22003", NULL, 0));
}

UTEST_F(db, custom_function_already_exists) {
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION add_one(INTEGER) RETURNS "
                           "INTEGER LANGUAGE C NO SQL EXTERNAL",
                           add_one));

  VSQL_ASSERT_ERROR(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION add_one(INTEGER) RETURNS "
                           "BIGINT LANGUAGE C NO SQL EXTERNAL",
                           add_one));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42723");
}

UTEST_F(db, custom_function_bad_statement) {
  VSQL_ASSERT_ERROR(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION add_one(INTEGER) LANGUAGE C NO SQL EXTERNAL", add_one));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42601");
}

UTEST_F(db, custom_function_null_pointer) {
  VSQL_ASSERT_ERROR(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION f() RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL", NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY009");
}

UTEST_F(env, custom_function_not_connected) {
  VSQL_ASSERT_ERROR(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION add_one(INTEGER) RETURNS "
                           "INTEGER LANGUAGE C NO SQL EXTERNAL",
                           add_one));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08003");
}

UTEST_F(db, custom_function_invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(
      VSQL_CREATE_FUNCTION(utest_fixture->stmt,
                           "CREATE FUNCTION add_one(INTEGER) RETURNS "
                           "INTEGER LANGUAGE C NO SQL EXTERNAL",
                           add_one));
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_numbers(SMALLINT, INTEGER, "
                           "BIGINT, REAL, DOUBLE PRECISION) RETURNS DOUBLE "
                           "PRECISION LANGUAGE C NO SQL EXTERNAL",
                           macro_numbers));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES macro_numbers(CAST(1 AS SMALLINT), 20, 300, "
                   "CAST(0.5 AS REAL), 0.25e0)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 3.2175E2");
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
  VSQL_ASSERT_SUCCESS(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION macro_exact(DECIMAL(5,2), NUMERIC(5,0), "
      "DECFLOAT) RETURNS VARCHAR(100) LANGUAGE C NO SQL EXTERNAL",
      macro_exact));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES macro_exact(CAST(-123.45 AS DECIMAL(5,2)), "
                   "CAST(99999 AS NUMERIC(5,0)), CAST(1.5 AS DECFLOAT))");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: -123.45|99999|1.5");
}

static VSQL_FUNCTION(half) {
  VSQL_ARG_NUMERIC(1, n, 10);

  (void)n;
  VSQL_RETURN_NUMERIC("0.50");
}

UTEST_F(db, custom_function_macro_return_numeric) {
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION half(NUMERIC(10,2)) RETURNS "
                           "NUMERIC(10,2) LANGUAGE C NO SQL EXTERNAL",
                           half));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES half(1)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 0.50");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_not(BOOLEAN) RETURNS "
                           "BOOLEAN LANGUAGE C NO SQL EXTERNAL",
                           macro_not));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES macro_not(TRUE), macro_not(FALSE), "
                   "macro_not(UNKNOWN)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: FALSE", "COL1: TRUE",
                   "COL1: NULL");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_nulls(INTEGER, VARCHAR(20)) "
                           "RETURNS VARCHAR(20) LANGUAGE C NO SQL EXTERNAL",
                           macro_nulls));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES macro_nulls(CAST(NULL AS INTEGER), "
                   "CAST(NULL AS VARCHAR(20))), "
                   "macro_nulls(CAST(NULL AS INTEGER), 'x'), "
                   "macro_nulls(0, '')");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: both NULL", "COL1: NULL",
                   "COL1: ");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_string(VARCHAR(20)) RETURNS "
                           "VARCHAR(20) LANGUAGE C NO SQL EXTERNAL",
                           macro_string));

  /* 2 characters of 4 octets each, and 11 octets do not fit in 12 with the
   * null terminator. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES macro_string('\xF0\x9F\x98\x80\xF0\x9F\x98\x80'), "
                   "macro_string('hello world')");
  VSQL_ASSERT_ROWS(utest_fixture->stmt,
                   "COL1: \xF0\x9F\x98\x80\xF0\x9F\x98\x80:8",
                   "COL1: hello world:11");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22001",
                   "VALUES macro_string('hello world!')");
}

static VSQL_FUNCTION(macro_char_clob) {
  VSQL_ARG_CHARACTER(1, c, 5);
  VSQL_ARG_CLOB(2, l, 20);
  char result[256];

  snprintf(result, sizeof(result), "[%s][%s]", c, l);
  VSQL_RETURN_CLOB(result);
}

UTEST_F(db, custom_function_macro_character_clob) {
  VSQL_ASSERT_SUCCESS(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION macro_char_clob(CHARACTER(5), CHARACTER LARGE "
      "OBJECT) RETURNS VARCHAR(100) LANGUAGE C NO SQL EXTERNAL",
      macro_char_clob));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES macro_char_clob(CAST('ab' AS CHARACTER(5)), "
                   "CAST('xyz' AS CHARACTER LARGE OBJECT))");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: [ab   ][xyz]");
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
  VSQL_ASSERT_SUCCESS(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION assigned_args(CHARACTER(3), VARCHAR(2), "
      "NUMERIC(5,2), DECFLOAT) RETURNS VARCHAR(100) LANGUAGE C NO "
      "SQL EXTERNAL",
      assigned_args));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES assigned_args('a', 'ab', 1.5, 1.5), "
                   "assigned_args('abc', 'x  ', 15, 15)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: [a  ][ab][1.50][1.5]",
                   "COL1: [abc][x ][15.00][15]");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22001",
                   "VALUES assigned_args('a', 'abcdef', 1, 1)");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_reverse(VARBINARY(10)) "
                           "RETURNS VARBINARY(10) LANGUAGE C NO SQL EXTERNAL",
                           macro_reverse));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES BINARY_TO_HEX(macro_reverse(X'010200'))");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 000201");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22001",
                   "VALUES macro_reverse(X'0102030405')");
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
  VSQL_ASSERT_SUCCESS(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION macro_binary_blob(BINARY(2), BINARY LARGE "
      "OBJECT) RETURNS BINARY(4) LANGUAGE C NO SQL EXTERNAL",
      macro_binary_blob));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES BINARY_TO_HEX(macro_binary_blob(X'0102', "
                   "CAST(X'0304' AS BINARY LARGE OBJECT)))");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 01020304");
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
  VSQL_ASSERT_SUCCESS(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION macro_datetimes(DATE, TIME(1), TIME(0) WITH "
      "TIME ZONE, TIMESTAMP(6), TIMESTAMP(0) WITH TIME ZONE) RETURNS "
      "VARCHAR(200) LANGUAGE C NO SQL EXTERNAL",
      macro_datetimes));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES macro_datetimes(DATE '2026-11-28', "
                   "TIME '10:20:30.5', TIME '10:20:30+05:30', "
                   "TIMESTAMP '2026-11-28 10:20:30.123456', "
                   "TIMESTAMP '2026-11-28 10:20:30-08:00')");
  VSQL_ASSERT_ROWS(utest_fixture->stmt,
                   "COL1: 2026-11-28|10:20:30.5|10:20:30+05:30|"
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION r_date(INTEGER) RETURNS DATE "
                           "LANGUAGE C NO SQL EXTERNAL",
                           macro_return_datetimes));
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION r_time(INTEGER) RETURNS TIME "
                           "LANGUAGE C NO SQL EXTERNAL",
                           macro_return_datetimes));
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION r_timetz(INTEGER) RETURNS TIME "
                           "WITH TIME ZONE LANGUAGE C NO SQL EXTERNAL",
                           macro_return_datetimes));
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION r_ts(INTEGER) RETURNS "
                           "TIMESTAMP(0) LANGUAGE C NO SQL EXTERNAL",
                           macro_return_datetimes));
  VSQL_ASSERT_SUCCESS(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION r_tstz(INTEGER) RETURNS TIMESTAMP(0) WITH "
      "TIME ZONE LANGUAGE C NO SQL EXTERNAL",
      macro_return_datetimes));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES CAST(r_date(1) AS VARCHAR(50)) || ' ' || "
                   "CAST(r_time(2) AS VARCHAR(50)) || ' ' || "
                   "CAST(r_timetz(3) AS VARCHAR(50)) || ' ' || "
                   "CAST(r_ts(4) AS VARCHAR(50)) || ' ' || "
                   "CAST(r_tstz(5) AS VARCHAR(50))");
  VSQL_ASSERT_ROWS(
      utest_fixture->stmt,
      "COL1: DATE '2026-11-28' TIME '10:20:30' TIME '10:20:30+05:30' "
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
  VSQL_ASSERT_SUCCESS(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION macro_intervals(INTERVAL YEAR TO MONTH, "
      "INTERVAL DAY(2) TO SECOND(3), INTERVAL HOUR) RETURNS "
      "VARCHAR(200) LANGUAGE C NO SQL EXTERNAL",
      macro_intervals));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES macro_intervals(INTERVAL '1-2' YEAR TO MONTH, "
                   "INTERVAL '-3 04:05:06.5' DAY TO SECOND(3), "
                   "CAST(NULL AS INTERVAL HOUR))");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 1-02|-3 04:05:06.500|:4:1");
}

static VSQL_FUNCTION(macro_return_intervals) {
  VSQL_ARG_INTEGER(1, which);

  if (which == 1) {
    VSQL_RETURN_INTERVAL("1-2");
  }
  VSQL_RETURN_INTERVAL("INTERVAL '3 04:05:06.5' DAY TO SECOND");
}

UTEST_F(db, custom_function_macro_return_intervals) {
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION r_ym(INTEGER) RETURNS "
                           "INTERVAL YEAR TO MONTH LANGUAGE C NO SQL "
                           "EXTERNAL",
                           macro_return_intervals));
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION r_ds(INTEGER) RETURNS "
                           "INTERVAL DAY TO SECOND(1) LANGUAGE C NO SQL "
                           "EXTERNAL",
                           macro_return_intervals));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES CAST(r_ym(1) AS VARCHAR(50)) || ' ' || "
                   "CAST(r_ds(2) AS VARCHAR(50))");
  VSQL_ASSERT_ROWS(utest_fixture->stmt,
                   "COL1: INTERVAL '1-02' YEAR(2) TO MONTH "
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_results(INTEGER) RETURNS "
                           "DOUBLE PRECISION LANGUAGE C NO SQL EXTERNAL",
                           macro_results));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT macro_results(x) FROM (VALUES 1, 2, 3, 4, 5, 6, "
                   "7) t (x)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 1.0E0", "COL1: 2.0E0",
                   "COL1: 3.0E0", "COL1: 4.5E0", "COL1: 5.5E0", "COL1: 6.0E0",
                   "COL1: NULL");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22023", "VALUES macro_results(8)");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION macro_bad_argument(INTEGER) "
                           "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                           macro_bad_argument));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07009",
                   "VALUES macro_bad_argument(1)");
}

/* With RETURNS NULL ON NULL INPUT, the C function is not called when an
 * argument is NULL. */
UTEST_F(db, custom_function_returns_null_on_null_input) {
  SQLINTEGER count = 0;

  VSQL_ASSERT_SUCCESS(VSQLCreateFunction(
      utest_fixture->dbc,
      (SQLCHAR *)"CREATE FUNCTION count_calls(x INTEGER) RETURNS "
                 "INTEGER LANGUAGE C NO SQL RETURNS NULL ON NULL "
                 "INPUT EXTERNAL",
      SQL_NTS, count_calls, &count));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t VALUES (1), (NULL), (3)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT count_calls(x) FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 1", "COL1: NULL", "COL1: 2");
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
  VSQL_ASSERT_SUCCESS(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION describe_args(a INTEGER, b VARCHAR(10), "
      "c NUMERIC(5, 2), d TIMESTAMP(3)) RETURNS VARCHAR(200) "
      "LANGUAGE C NO SQL EXTERNAL",
      describe_args));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES describe_args(1, 'x', 1.5, TIMESTAMP '2026-11-29 "
                   "10:20:30')");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 4,10,0;12,40,0;2,5,2;93,23,3");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION describe_bad(INTEGER) "
                           "RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL",
                           describe_bad));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES describe_bad(1)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 1");
}

/* A parameter that is AS LOCATOR is described as SQL_BLOB_LOCATOR or
 * SQL_CLOB_LOCATOR, and the C function gets it as an SQLINTEGER. */
UTEST_F(db, custom_function_describe_locator) {
  VSQL_ASSERT_SUCCESS(VSQL_CREATE_FUNCTION(
      utest_fixture->dbc,
      "CREATE FUNCTION describe_args(a CLOB AS LOCATOR, b BLOB AS "
      "LOCATOR, c CLOB) RETURNS VARCHAR(200) LANGUAGE C NO SQL "
      "EXTERNAL",
      describe_args));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES describe_args('a', X'01', 'c')");
  VSQL_ASSERT_ROWS(utest_fixture->stmt,
                   "COL1: 41,10,0;31,10,0;40,2147483647,0");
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
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION same_clob(x CLOB AS LOCATOR) "
                           "RETURNS CLOB AS LOCATOR LANGUAGE C NO SQL "
                           "EXTERNAL",
                           same_clob));
  VSQL_ASSERT_SUCCESS(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION bad_locator() RETURNS BLOB "
                           "AS LOCATOR LANGUAGE C NO SQL EXTERNAL",
                           bad_locator));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES same_clob('hello'), same_clob(CAST(NULL AS CLOB))");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: hello", "COL1: NULL");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "0F001", "VALUES bad_locator()");
}

/* The CREATE FUNCTION must be valid (42601), and supported (0A000). */
UTEST_F(db, custom_function_statement_errors) {
  VSQL_ASSERT_ERROR(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION add_one(INTEGER) RETURNS "
                           "INTEGER LANGUAGE C EXTERNAL",
                           add_one));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42601");

  VSQL_ASSERT_ERROR(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                           "CREATE FUNCTION add_one(INTEGER) RETURNS "
                           "INTEGER LANGUAGE COBOL NO SQL EXTERNAL",
                           add_one));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "0A000");

  VSQL_ASSERT_ERROR(
      VSQL_CREATE_FUNCTION(utest_fixture->dbc, "VALUES 1", add_one));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42601");
}
