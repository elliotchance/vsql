#include <stdio.h>
#include <string.h>

#include "test.h"

/* Virtual tables (VSQLCreateVirtualTable), which are not in the SQL/CLI. */

/* column is the values of a column of the result of sql, or "" if it fails. */
static const char *column(SQLHSTMT stmt, const char *sql, SQLSMALLINT n) {
  if (run_sql(stmt, sql) != SQL_SUCCESS) {
    return "";
  }

  return fetch_strings(stmt, n);
}

static VSQL_TABLE(numbers) {
  SQLINTEGER i;

  for (i = 1; i <= 3; i++) {
    VSQL_COLUMN_INTEGER(1, i);
    VSQL_COLUMN_VARCHAR(2, i == 2 ? "two" : "other");
    VSQL_ADD_ROW();
  }

  VSQL_END_TABLE();
}

UTEST_F(db, virtual_table) {
  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(
                utest_fixture->dbc,
                "CREATE VIRTUAL TABLE numbers (n INTEGER, word VARCHAR(10))", numbers),
            SQL_SUCCESS);

  EXPECT_STREQ(column(utest_fixture->stmt, "SELECT n, word FROM numbers", 1),
               "1,2,3");
  EXPECT_STREQ(column(utest_fixture->stmt, "SELECT n, word FROM numbers", 2),
               "other,two,other");

  /* vsql reads the table again for each statement, and for each reference. */
  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "SELECT COUNT(*) FROM numbers a, numbers b"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "9");
}

/* The routines without the macros, with UserData. */
static SQLRETURN countdown(VSQLHTABLE table, SQLINTEGER batch,
                           SQLPOINTER user_data) {
  SQLINTEGER n = *(SQLINTEGER *)user_data;
  char word[] = "abc";

  (void)batch;
  if (VSQLSetColumn(table, 2, SQL_CHAR, word, 2) != SQL_SUCCESS) {
    return SQL_ERROR;
  }
  if (VSQLSetColumn(table, 1, SQL_INTEGER, &n, 0) != SQL_SUCCESS) {
    return SQL_ERROR;
  }
  if (VSQLAddRow(table) != SQL_SUCCESS) {
    return SQL_ERROR;
  }

  return VSQLEndTable(table);
}

UTEST_F(db, virtual_table_routines) {
  SQLINTEGER start = 7;

  ASSERT_EQ(VSQLCreateVirtualTable(
                utest_fixture->dbc,
                (SQLCHAR *)"CREATE VIRTUAL TABLE countdown (n BIGINT, word CHAR(3))",
                SQL_NTS, countdown, &start),
            SQL_SUCCESS);

  /* The values are cast to the types of the columns. */
  EXPECT_STREQ(column(utest_fixture->stmt, "SELECT n FROM countdown", 1), "7");
  EXPECT_STREQ(
      column(utest_fixture->stmt, "SELECT word || '|' FROM countdown", 1),
      "ab |");
}

/* vsql calls the C function until it ends the table, with a batch number that
 * starts from 0 for each read. */
static SQLINTEGER batch_calls;

static VSQL_TABLE(batches) {
  batch_calls++;
  if (Batch == 3) {
    VSQL_END_TABLE();
  }

  /* A batch without rows. */
  if (Batch == 1) {
    return SQL_SUCCESS;
  }

  VSQL_COLUMN_INTEGER(1, Batch);
  VSQL_ADD_ROW();

  return SQL_SUCCESS;
}

UTEST_F(db, virtual_table_batches) {
  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(utest_fixture->dbc,
                                      "CREATE VIRTUAL TABLE batches (b INTEGER)",
                                      batches),
            SQL_SUCCESS);

  batch_calls = 0;
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT b FROM batches"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "0,2");
  EXPECT_EQ(batch_calls, 4);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT b FROM batches"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "0,2");
  EXPECT_EQ(batch_calls, 8);
}

/* A column that is not set is NULL, also after VSQL_ADD_ROW adds a row. */
static VSQL_TABLE(nulls) {
  VSQL_COLUMN_INTEGER(1, 1);
  VSQL_COLUMN_VARCHAR(2, "a");
  VSQL_ADD_ROW();

  VSQL_COLUMN_INTEGER(1, 2);
  VSQL_ADD_ROW();

  VSQL_COLUMN_VARCHAR(2, "c");
  VSQL_COLUMN_NULL(2);
  VSQL_ADD_ROW();

  VSQL_END_TABLE();
}

UTEST_F(db, virtual_table_nulls) {
  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(
                utest_fixture->dbc, "CREATE VIRTUAL TABLE nulls (x INTEGER, y VARCHAR(5))",
                nulls),
            SQL_SUCCESS);

  EXPECT_STREQ(column(utest_fixture->stmt, "SELECT x, y FROM nulls", 1),
               "1,2,NULL");
  EXPECT_STREQ(column(utest_fixture->stmt, "SELECT x, y FROM nulls", 2),
               "a,NULL,NULL");
}

/* A column macro for each SQL type. */
static VSQL_TABLE(all_types) {
  static const unsigned char octets[] = {0xde, 0xad, 0x00, 0xef};

  VSQL_COLUMN_SMALLINT(1, 12);
  VSQL_COLUMN_INTEGER(2, -34);
  VSQL_COLUMN_BIGINT(3, 5000000000LL);
  VSQL_COLUMN_REAL(4, 1.5);
  VSQL_COLUMN_DOUBLE_PRECISION(5, 321.75);
  VSQL_COLUMN_DECIMAL(6, "-12.34");
  VSQL_COLUMN_NUMERIC(7, "56.7");
  VSQL_COLUMN_DECFLOAT(8, "8.9");
  VSQL_COLUMN_BOOLEAN(9, 1);
  VSQL_COLUMN_CHARACTER(10, "ab");
  VSQL_COLUMN_VARCHAR(11, "cd");
  VSQL_COLUMN_CLOB(12, "ef");
  VSQL_COLUMN_BINARY(13, octets, 2);
  VSQL_COLUMN_VARBINARY(14, octets, 4);
  VSQL_COLUMN_BLOB(15, octets + 3, 1);
  VSQL_COLUMN_DATE(16, "2026-11-28");
  VSQL_COLUMN_TIME(17, "10:20:30.5");
  VSQL_COLUMN_TIME_WITH_TIME_ZONE(18, "10:20:30+05:30");
  VSQL_COLUMN_TIMESTAMP(19, "2026-11-28 10:20:30.123456");
  VSQL_COLUMN_TIMESTAMP_WITH_TIME_ZONE(20, "2026-11-28 10:20:30-08:00");
  VSQL_COLUMN_INTERVAL(21, "1-2");
  VSQL_COLUMN_INTERVAL(22, "INTERVAL '3 04:05:06.5' DAY TO SECOND");
  VSQL_ADD_ROW();

  VSQL_COLUMN_BOOLEAN(9, 0);
  VSQL_ADD_ROW();

  VSQL_END_TABLE();
}

UTEST_F(db, virtual_table_types) {
  ASSERT_EQ(
      VSQL_CREATE_VIRTUAL_TABLE(
          utest_fixture->dbc,
          "CREATE VIRTUAL TABLE all_types (a SMALLINT, b INTEGER, c BIGINT, d REAL, "
          "e DOUBLE PRECISION, f DECIMAL(5, 2), g NUMERIC(4, 1), h DECFLOAT, "
          "i BOOLEAN, j CHARACTER(3), k VARCHAR(5), l CLOB(10), m BINARY(2), "
          "n VARBINARY(4), o BLOB(4), p DATE, q TIME(1), "
          "r TIME(0) WITH TIME ZONE, s TIMESTAMP(6), "
          "t TIMESTAMP(0) WITH TIME ZONE, u INTERVAL YEAR TO MONTH, "
          "v INTERVAL DAY TO SECOND(1))",
          all_types),
      SQL_SUCCESS);

  {
    static const char *expected[] = {
        "12,NULL",     "-34,NULL",   "5000000000,NULL", "1.5E0,NULL",
        "3.2175E2,NULL", "-12.34,NULL", "56.7,NULL",      "8.9,NULL",
        "TRUE,FALSE",  "ab |,NULL",   "cd,NULL",         "ef,NULL",
        "DEAD,NULL",   "DEAD00EF,NULL", "EF,NULL"};
    static const char *sql = "SELECT a, b, c, d, e, f, g, h, i, j || '|', k, "
                             "l, BINARY_TO_HEX(m), BINARY_TO_HEX(n), "
                             "BINARY_TO_HEX(o) FROM all_types";
    SQLSMALLINT i;

    for (i = 0; i < 15; i++) {
      EXPECT_STREQ(column(utest_fixture->stmt, sql, i + 1), expected[i]);
    }
  }

  /* A datetime is a string without its literal, like VSQL_ARG_DATE. */
  EXPECT_STREQ(column(utest_fixture->stmt,
                      "SELECT p, q, r, s, t FROM all_types WHERE i", 1),
               "DATE '2026-11-28'");
  EXPECT_STREQ(column(utest_fixture->stmt,
                      "SELECT p, q, r, s, t FROM all_types WHERE i", 2),
               "TIME '10:20:30.5'");
  EXPECT_STREQ(column(utest_fixture->stmt,
                      "SELECT p, q, r, s, t FROM all_types WHERE i", 3),
               "TIME '10:20:30+05:30'");
  EXPECT_STREQ(column(utest_fixture->stmt,
                      "SELECT p, q, r, s, t FROM all_types WHERE i", 4),
               "TIMESTAMP '2026-11-28 10:20:30.123456'");
  EXPECT_STREQ(column(utest_fixture->stmt,
                      "SELECT p, q, r, s, t FROM all_types WHERE i", 5),
               "TIMESTAMP '2026-11-28 10:20:30-08:00'");

  /* An interval is a string with or without its literal. */
  EXPECT_STREQ(column(utest_fixture->stmt,
                      "SELECT CAST(u AS VARCHAR(50)) || ' ' || "
                      "CAST(v AS VARCHAR(50)) FROM all_types WHERE i",
                      1),
               "INTERVAL '1-02' YEAR(2) TO MONTH "
               "INTERVAL '3 04:05:06.5' DAY(2) TO SECOND(1)");
}

/* An error from the C function fails the statement that reads the table. */
static VSQL_TABLE(failing) {
  VSQL_COLUMN_INTEGER(1, 1);
  VSQL_ADD_ROW();
  VSQL_TABLE_ERROR("22003", "too many rows");
}

UTEST_F(db, virtual_table_error) {
  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(utest_fixture->dbc,
                                      "CREATE VIRTUAL TABLE failing (x INTEGER)",
                                      failing),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT * FROM failing"), SQL_ERROR);
  EXPECT_STREQ(sqlstate(SQL_HANDLE_STMT, utest_fixture->stmt), "22003");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MESSAGE_TEXT),
               "too many rows");

  /* The next read starts from batch 0 again. */
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT * FROM failing"), SQL_ERROR);
  EXPECT_STREQ(sqlstate(SQL_HANDLE_STMT, utest_fixture->stmt), "22003");
}

/* SQL_ERROR without VSQLSetError is an external routine exception. */
static VSQL_TABLE(failing_quietly) { return SQL_ERROR; }

UTEST_F(db, virtual_table_external_routine_exception) {
  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(utest_fixture->dbc,
                                      "CREATE VIRTUAL TABLE quiet (x INTEGER)",
                                      failing_quietly),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT * FROM quiet"), SQL_ERROR);
  EXPECT_STREQ(sqlstate(SQL_HANDLE_STMT, utest_fixture->stmt), "38000");
}

/* A value that the C function cannot set fails the statement with its error,
 * which the macro returns. UserData selects the value that it sets. */
static VSQL_TABLE(bad_values) {
  switch (*(int *)UserData) {
  case 0:
    VSQL_COLUMN_INTEGER(2, 1); /* there is no column 2 */
    break;
  case 1:
    VSQL_COLUMN_VARCHAR(1, "abc"); /* not a number */
    break;
  case 2:
    VSQL_COLUMN_BIGINT(1, 5000000000LL); /* too big */
    break;
  case 3:
    VSQL_COLUMN_VARCHAR(1, "\xff"); /* not UTF-8 */
    break;
  case 4:
    VSQL_COLUMN_NUMBER_(SQLINTEGER, 999, 1, 1); /* not a C type */
    break;
  case 5:
    if (VSQLSetColumn(Table, 1, SQL_INTEGER, NULL, 0) != SQL_SUCCESS) {
      return SQL_ERROR;
    }
    break;
  case 6:
    if (VSQLSetColumn(Table, 1, SQL_CHAR, (SQLPOINTER) "1", -5) !=
        SQL_SUCCESS) {
      return SQL_ERROR;
    }
    break;
  case 7:
    VSQL_TABLE_ERROR("00000", "not an error"); /* HY024 */
  }

  VSQL_END_TABLE();
}

UTEST_F(db, virtual_table_bad_values) {
  static int cases[] = {0, 1, 2, 3, 4, 5, 6, 7};
  static const char *names[] = {"bad0", "bad1", "bad2", "bad3",
                                "bad4", "bad5", "bad6", "bad7"};
  static const char *expected[] = {"07009", "22018", "22003", "22021",
                                   "HY003", "HY009", "HY090", "HY024"};
  char sql[100];
  int i;

  for (i = 0; i < 8; i++) {
    snprintf(sql, sizeof(sql), "CREATE VIRTUAL TABLE %s (x INTEGER)", names[i]);
    ASSERT_EQ(VSQLCreateVirtualTable(utest_fixture->dbc, (SQLCHAR *)sql,
                                     SQL_NTS, bad_values, &cases[i]),
              SQL_SUCCESS);

    snprintf(sql, sizeof(sql), "SELECT * FROM %s", names[i]);
    ASSERT_EQ(run_sql(utest_fixture->stmt, sql), SQL_ERROR);
    EXPECT_STREQ(sqlstate(SQL_HANDLE_STMT, utest_fixture->stmt), expected[i]);
  }
}

/* The routines with a handle that is not a read that runs now. */
UTEST(virtual_tables, invalid_handle) {
  SQLINTEGER n = 1;

  EXPECT_EQ(VSQLSetColumn(12345, 1, SQL_INTEGER, &n, 0), SQL_INVALID_HANDLE);
  EXPECT_EQ(VSQLAddRow(12345), SQL_INVALID_HANDLE);
  EXPECT_EQ(VSQLEndTable(12345), SQL_INVALID_HANDLE);
}

/* The CREATE VIRTUAL TABLE has the same errors as in V. */
UTEST_F(db, virtual_table_create_errors) {
  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(utest_fixture->dbc, "SELECT 1", numbers),
            SQL_ERROR);
  EXPECT_STREQ(sqlstate(SQL_HANDLE_DBC, utest_fixture->dbc), "42601");

  /* A CREATE TABLE is not a CREATE VIRTUAL TABLE. */
  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(utest_fixture->dbc,
                                      "CREATE TABLE v (x INTEGER)", numbers),
            SQL_ERROR);
  EXPECT_STREQ(sqlstate(SQL_HANDLE_DBC, utest_fixture->dbc), "42601");

  /* It only has the name and type of each column. */
  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(
                utest_fixture->dbc,
                "CREATE VIRTUAL TABLE v (x INTEGER NOT NULL)", numbers),
            SQL_ERROR);
  EXPECT_STREQ(sqlstate(SQL_HANDLE_DBC, utest_fixture->dbc), "42601");

  ASSERT_EQ(run_sql(utest_fixture->stmt, "CREATE TABLE t (x INTEGER)"),
            SQL_SUCCESS);
  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(
                utest_fixture->dbc, "CREATE VIRTUAL TABLE t (x INTEGER)",
                numbers),
            SQL_ERROR);
  EXPECT_STREQ(sqlstate(SQL_HANDLE_DBC, utest_fixture->dbc), "42P07");

  ASSERT_EQ(VSQL_CREATE_VIRTUAL_TABLE(
                utest_fixture->dbc,
                "CREATE VIRTUAL TABLE information_schema.t (x INTEGER)", numbers),
            SQL_ERROR);
  EXPECT_STREQ(sqlstate(SQL_HANDLE_DBC, utest_fixture->dbc), "42501");

  ASSERT_EQ(VSQLCreateVirtualTable(utest_fixture->dbc, NULL, SQL_NTS, numbers,
                                   NULL),
            SQL_ERROR);
  EXPECT_STREQ(sqlstate(SQL_HANDLE_DBC, utest_fixture->dbc), "HY009");
}
