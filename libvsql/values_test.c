#include <stdio.h>

#include "test.h"

/* SQL values (VSQLValue), which are not part of the SQL/CLI. The result of each
 * function is the VSQLValue that UserData has. */

static VSQL_FUNCTION(give) {
  return VSQLSetResult(Call, *(VSQLValue *)UserData);
}

/* query registers function as a new function "NAME(PARAMETER) RETURNS RETURNS",
 * and is a query that calls it with ARGUMENT. It cannot drop a function, so each
 * one has a different name. */
static const char *query(SQLHDBC dbc, const char *parameter,
                         const char *returns, const char *argument,
                         const char *format, VSQLFUNCTION function,
                         SQLPOINTER user_data) {
  static int count = 0;
  static char sql[300];
  char call[200];

  count++;
  snprintf(sql, sizeof(sql),
           "CREATE FUNCTION f%d(%s) RETURNS %s LANGUAGE C NO SQL EXTERNAL",
           count, parameter, returns);
  if (VSQLCreateFunction(dbc, sql, function, user_data) != SQL_SUCCESS) {
    return "VSQLCreateFunction failed";
  }
  snprintf(call, sizeof(call), "f%d(%s)", count, argument);
  snprintf(sql, sizeof(sql), format, call);

  return sql;
}

/* EXPECT_VALUE checks the value as the result of a function that returns Type. */
#define EXPECT_VALUE_(Type, Value, Format, Expected)                           \
  do {                                                                         \
    VSQLValue value_ = (Value);                                                \
    VSQL_ASSERT_EXEC(                                                          \
        utest_fixture->stmt, "00000",                                          \
        query(utest_fixture->dbc, "", Type, "", Format, give, &value_));       \
    VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: " Expected);                  \
  } while (0)

#define EXPECT_VALUE(Type, Value, Expected)                                    \
  EXPECT_VALUE_(Type, Value, "VALUES %s", Expected)

/* The octets are the hexadecimal digits of the result. */
#define EXPECT_OCTETS(Type, Value)                                             \
  EXPECT_VALUE_(Type, Value, "VALUES BINARY_TO_HEX(%s)", "010002")

#define EXPECT_VALUE_ERROR(Type, Value, Sqlstate)                              \
  do {                                                                         \
    VSQLValue value_ = (Value);                                                \
    VSQL_ASSERT_EXEC(                                                          \
        utest_fixture->stmt, Sqlstate,                                         \
        query(utest_fixture->dbc, "", Type, "", "VALUES %s", give, &value_));  \
  } while (0)

UTEST_F(db, values_numbers) {
  EXPECT_VALUE("BOOLEAN", VSQLBoolean(7), "TRUE");
  EXPECT_VALUE("BOOLEAN", VSQLBoolean(0), "FALSE");
  EXPECT_VALUE("VARCHAR(10)", VSQLBoolean(1), "TRUE");
  EXPECT_VALUE("SMALLINT", VSQLSmallint(-32768), "-32768");
  EXPECT_VALUE("INTEGER", VSQLInteger(-2147483647), "-2147483647");
  EXPECT_VALUE("BIGINT", VSQLBigint(9223372036854775807),
               "9223372036854775807");
  EXPECT_VALUE("REAL", VSQLReal(1.5f), "1.5E0");
  EXPECT_VALUE("DOUBLE PRECISION", VSQLDoublePrecision(0.25), "2.5E-1");
  EXPECT_VALUE("DECIMAL(5, 2)", VSQLDecimal("-1.5"), "-1.50");
  EXPECT_VALUE("NUMERIC(40, 0)",
               VSQLNumeric("1234567890123456789012345678901234567890"),
               "1234567890123456789012345678901234567890");
  EXPECT_VALUE("DECFLOAT", VSQLDecfloat("1.5"), "1.5");
}

UTEST_F(db, values_strings) {
  EXPECT_VALUE("CHARACTER(3)", VSQLCharacter("ab"), "ab ");
  EXPECT_VALUE("VARCHAR(10)", VSQLVarchar(""), "");
  EXPECT_VALUE("CLOB", VSQLClob("hello"), "hello");
  EXPECT_VALUE("CHARACTER(2)", VSQLCharacterN("abc", 2), "ab");
  EXPECT_VALUE("VARCHAR(10)", VSQLVarcharN("abc", 2), "ab");
  EXPECT_VALUE("CLOB", VSQLClobN("abc", 2), "ab");
  EXPECT_VALUE("INTEGER", VSQLVarchar("12"), "12");
  EXPECT_VALUE("BOOLEAN", VSQLVarchar("true"), "TRUE");
  EXPECT_VALUE("DATE", VSQLVarchar("2026-11-28"), "DATE '2026-11-28'");
  EXPECT_VALUE("VARCHAR(10)", VSQLNull(), "NULL");
  EXPECT_VALUE("BLOB", VSQLNull(), "NULL");
}

UTEST_F(db, values_binary_strings) {
  EXPECT_OCTETS("BINARY(3)", VSQLBinary("\x01\x00\x02", 3));
  EXPECT_OCTETS("VARBINARY(5)", VSQLVarbinary("\x01\x00\x02", 3));
  EXPECT_OCTETS("BLOB", VSQLBlob("\x01\x00\x02", 3));
}

UTEST_F(db, values_datetimes) {
  EXPECT_VALUE("DATE", VSQLDate("2026-11-28"), "DATE '2026-11-28'");
  EXPECT_VALUE("TIME(1)", VSQLTime("10:20:30.5"), "TIME '10:20:30.5'");
  EXPECT_VALUE("TIME(0) WITH TIME ZONE", VSQLTimeWithTimeZone("10:20:30+05:30"),
               "TIME '10:20:30+05:30'");
  EXPECT_VALUE("TIMESTAMP(0)", VSQLTimestamp("2026-11-28 10:20:30"),
               "TIMESTAMP '2026-11-28 10:20:30'");
  EXPECT_VALUE("DATE", VSQLTimestamp("2026-11-28 10:20:30"),
               "DATE '2026-11-28'");
  EXPECT_VALUE("TIMESTAMP(0) WITH TIME ZONE",
               VSQLTimestampWithTimeZone("2026-11-28 10:20:30-08:00"),
               "TIMESTAMP '2026-11-28 10:20:30-08:00'");
}

/* The string of an interval is its literal. It can also be only the fields if the
 * type that it is cast to is an interval, which has the interval qualifier. */
UTEST_F(db, values_intervals_and_json) {
  EXPECT_VALUE("INTERVAL YEAR TO MONTH",
               VSQLInterval("INTERVAL '1-2' YEAR TO MONTH"),
               "INTERVAL '1-02' YEAR(2) TO MONTH");
  EXPECT_VALUE("INTERVAL YEAR TO MONTH", VSQLInterval("1-2"),
               "INTERVAL '1-02' YEAR(2) TO MONTH");
  EXPECT_VALUE("VARCHAR(50)", VSQLInterval("INTERVAL '3' DAY"),
               "INTERVAL '3' DAY(2)");
  EXPECT_VALUE("JSON", VSQLJson("[1, 2]"), "[1,2]");
}

/* The routine that gets the value returns the error. */
UTEST_F(db, values_errors) {
  VSQLValue unknown_type = VSQLVarchar("x");
  VSQLValue code = VSQLVarchar("1-2");

  unknown_type.Type = 1234;
  code.Type = SQL_INTERVAL_YEAR_TO_MONTH;
  EXPECT_VALUE("INTERVAL YEAR TO MONTH", code,
               "INTERVAL '1-02' YEAR(2) TO MONTH");

  EXPECT_VALUE_ERROR("VARCHAR(10)", unknown_type, "HY003");
  EXPECT_VALUE_ERROR("VARCHAR(10)", VSQLVarchar(NULL), "HY009");
  EXPECT_VALUE_ERROR("VARCHAR(10)", VSQLVarcharN("abc", -5), "HY090");
  EXPECT_VALUE_ERROR("BLOB", VSQLBlob(NULL, 3), "HY009");
  EXPECT_VALUE_ERROR("VARCHAR(10)", VSQLVarchar("\xFF"), "22021");
  EXPECT_VALUE_ERROR("NUMERIC(5, 2)", VSQLNumeric("abc"), "22018");
  EXPECT_VALUE_ERROR("DECFLOAT", VSQLDecfloat("1.5x"), "22018");
  EXPECT_VALUE_ERROR("DOUBLE PRECISION", VSQLDoublePrecision(1e308 * 10),
                     "22003");
  EXPECT_VALUE_ERROR("DATE", VSQLDate("tomorrow"), "22007");
  EXPECT_VALUE_ERROR("TIME", VSQLTime("10:20:30+05:30"), "22007");
  EXPECT_VALUE_ERROR("TIMESTAMP WITH TIME ZONE",
                     VSQLTimestampWithTimeZone("2026-11-28 10:20:30"), "22007");
  EXPECT_VALUE_ERROR("VARCHAR(10)", VSQLInterval("1-2"), "22006");
  EXPECT_VALUE_ERROR("JSON", VSQLJson("{"), "22032");
  EXPECT_VALUE_ERROR("DATE", VSQLInteger(1), "07006");
  EXPECT_VALUE_ERROR("BLOB", VSQLVarchar("a"), "07006");
}

/* An argument has the type of its parameter, and is the same as from the
 * constructor. Thus, the function can return it. */
static VSQL_FUNCTION(same) {
  VSQLValue value = VSQLGetArgument(Call, 1);

  *(SQLSMALLINT *)UserData = value.Type;

  return VSQLSetResult(Call, value);
}

#define EXPECT_SAME(Type, Literal, Expected, Code)                             \
  do {                                                                         \
    SQLSMALLINT code_ = 0;                                                     \
    VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",                             \
                     query(utest_fixture->dbc, "x " Type, Type,                \
                           "CAST(" Literal " AS " Type ")", "VALUES %s", same, \
                           &code_));                                           \
    VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: " Expected);                  \
    EXPECT_EQ(code_, Code);                                                    \
  } while (0)

UTEST_F(db, values_arguments) {
  EXPECT_SAME("BOOLEAN", "TRUE", "TRUE", SQL_BOOLEAN);
  EXPECT_SAME("BOOLEAN", "UNKNOWN", "NULL", SQL_BOOLEAN);
  EXPECT_SAME("SMALLINT", "1", "1", SQL_SMALLINT);
  EXPECT_SAME("REAL", "1.5e0", "1.5E0", SQL_REAL);
  EXPECT_SAME("NUMERIC(5, 2)", "1.5", "1.50", SQL_NUMERIC);
  EXPECT_SAME("DECIMAL(5, 2)", "1.5", "1.50", SQL_DECIMAL);
  EXPECT_SAME("DECFLOAT", "1.5", "1.5", SQL_DECFLOAT);
  EXPECT_SAME("CHARACTER(3)", "'ab'", "ab ", SQL_CHAR);
  EXPECT_SAME("DATE", "DATE '2026-11-28'", "DATE '2026-11-28'", SQL_TYPE_DATE);
  EXPECT_SAME("TIME(0) WITH TIME ZONE", "TIME '10:20:30+05:30'",
              "TIME '10:20:30+05:30'", SQL_TYPE_TIME_WITH_TIMEZONE);
  EXPECT_SAME("TIMESTAMP(0)", "TIMESTAMP '2026-11-28 10:20:30'",
              "TIMESTAMP '2026-11-28 10:20:30'", SQL_TYPE_TIMESTAMP);
  EXPECT_SAME("INTERVAL YEAR TO MONTH", "INTERVAL '-1-2' YEAR TO MONTH",
              "INTERVAL '-1-02' YEAR(2) TO MONTH", SQL_INTERVAL_YEAR_TO_MONTH);
  EXPECT_SAME("JSON", "JSON('[1, 2]')", "[1,2]", SQL_JSON);
}

static VSQL_FUNCTION(return_json) {
  return VSQLSetResult(Call, VSQLJson("{\"a\": 1}"));
}

UTEST_F(db, values_return_json) {
  VSQL_ASSERT_SUCCESS(VSQLCreateFunction(
      utest_fixture->dbc,
      "CREATE FUNCTION return_json() RETURNS JSON LANGUAGE C NO SQL EXTERNAL",
      return_json, NULL));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES return_json()");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: {\"a\":1}");
}

/* The functions that read a value convert between the types of numbers. */
UTEST(values, as_number) {
  EXPECT_EQ(VSQLAsInteger(VSQLSmallint(-12)), -12);
  EXPECT_EQ(VSQLAsInteger(VSQLBoolean(5)), 1);
  EXPECT_EQ(VSQLAsInteger(VSQLDoublePrecision(-1.9)), -1);
  EXPECT_EQ(VSQLAsInteger(VSQLNumeric("9007199254740993.7")), 9007199254740993);
  EXPECT_EQ(VSQLAsInteger(VSQLDecfloat("1.5E+3")), 1500);
  EXPECT_EQ(VSQLAsInteger(VSQLDoublePrecision(1e300)), INT64_MAX);
  EXPECT_EQ(VSQLAsInteger(VSQLDoublePrecision(-1e300)), INT64_MIN);

  EXPECT_EQ(VSQLAsDouble(VSQLInteger(7)), 7.0);
  EXPECT_EQ(VSQLAsDouble(VSQLReal(0.5f)), 0.5);
  EXPECT_EQ(VSQLAsDouble(VSQLDecimal("-123.25")), -123.25);

  /* A character string is not a number, and NULL is 0. */
  EXPECT_EQ(VSQLAsInteger(VSQLVarchar("12")), 0);
  EXPECT_EQ(VSQLAsDouble(VSQLVarchar("12")), 0.0);
  EXPECT_EQ(VSQLAsInteger(VSQLNull()), 0);
  EXPECT_EQ(VSQLAsDouble(VSQLNull()), 0.0);
}

UTEST(values, as_string) {
  EXPECT_FALSE(VSQLIsNull(VSQLVarchar("")));
  EXPECT_TRUE(VSQLIsNull(VSQLNull()));

  EXPECT_STREQ(VSQLAsString(VSQLDate("2026-11-28")), "2026-11-28");
  EXPECT_EQ(VSQLLength(VSQLDate("2026-11-28")), 10);
  EXPECT_EQ(VSQLLength(VSQLVarcharN("hello", 2)), 2);

  EXPECT_TRUE(VSQLAsString(VSQLInteger(1)) == NULL);
  EXPECT_EQ(VSQLLength(VSQLInteger(1)), 0);
  EXPECT_TRUE(VSQLAsString(VSQLNull()) == NULL);
  EXPECT_EQ(VSQLLength(VSQLNull()), 0);
  EXPECT_EQ(VSQLLength(VSQLVarchar(NULL)), 0);
}
