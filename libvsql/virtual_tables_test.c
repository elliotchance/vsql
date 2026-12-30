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
    if (VSQLAddRow(Table, VSQL_ROW(VSQLInteger(i),
                                   VSQLVarchar(i == 2 ? "two" : "other"))) !=
        SQL_SUCCESS) {
      return SQL_ERROR;
    }
  }

  VSQL_END_TABLE();
}

UTEST_F(db, virtual_table) {
  VSQL_ASSERT_SUCCESS(VSQLCreateVirtualTable(
      utest_fixture->dbc,
      "CREATE VIRTUAL TABLE numbers (n INTEGER, word VARCHAR(10))", numbers,
      NULL));

  EXPECT_STREQ(column(utest_fixture->stmt, "SELECT n, word FROM numbers", 1),
               "1,2,3");
  EXPECT_STREQ(column(utest_fixture->stmt, "SELECT n, word FROM numbers", 2),
               "other,two,other");

  /* vsql reads the table again for each statement, and for each reference. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT COUNT(*) FROM numbers a, numbers b");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 9");
}

/* The routines without the macros, with UserData. The first row is not valid, so
 * VSQLAddRow does not add it. */
static SQLRETURN countdown(VSQLHTABLE table, SQLINTEGER batch,
                           SQLPOINTER user_data) {
  SQLINTEGER n = *(SQLINTEGER *)user_data;
  VSQLValue values[2];
  VSQLRow row;

  (void)batch;
  row.ValueCount = 2;
  row.Values = values;
  values[0] = VSQLInteger(n);
  values[1] = VSQLVarchar("\xff");
  if (VSQLAddRow(table, row) != SQL_ERROR) {
    return SQL_ERROR;
  }
  values[1] = VSQLVarcharN("abc", 2);
  if (VSQLAddRow(table, row) != SQL_SUCCESS) {
    return SQL_ERROR;
  }

  return VSQLEndTable(table);
}

UTEST_F(db, virtual_table_routines) {
  SQLINTEGER start = 7;

  VSQL_ASSERT_SUCCESS(VSQLCreateVirtualTable(
      utest_fixture->dbc,
      "CREATE VIRTUAL TABLE countdown (n BIGINT, word CHAR(3))", countdown,
      &start));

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

  return VSQLAddRow(Table, VSQL_ROW(VSQLInteger(Batch)));
}

UTEST_F(db, virtual_table_batches) {
  VSQL_ASSERT_SUCCESS(VSQLCreateVirtualTable(
      utest_fixture->dbc, "CREATE VIRTUAL TABLE batches (b INTEGER)", batches,
      NULL));

  batch_calls = 0;
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT b FROM batches");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "B: 0", "B: 2");
  EXPECT_EQ(batch_calls, 4);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT b FROM batches");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "B: 0", "B: 2");
  EXPECT_EQ(batch_calls, 8);
}

/* VSQLNull is a NULL of the type of the column. */
static VSQL_TABLE(nulls) {
  if (VSQLAddRow(Table, VSQL_ROW(VSQLInteger(1), VSQLVarchar("a"))) !=
          SQL_SUCCESS ||
      VSQLAddRow(Table, VSQL_ROW(VSQLInteger(2), VSQLNull())) != SQL_SUCCESS ||
      VSQLAddRow(Table, VSQL_ROW(VSQLNull(), VSQLNull())) != SQL_SUCCESS) {
    return SQL_ERROR;
  }

  VSQL_END_TABLE();
}

UTEST_F(db, virtual_table_nulls) {
  VSQL_ASSERT_SUCCESS(VSQLCreateVirtualTable(
      utest_fixture->dbc,
      "CREATE VIRTUAL TABLE nulls (x INTEGER, y VARCHAR(5))", nulls, NULL));

  EXPECT_STREQ(column(utest_fixture->stmt, "SELECT x, y FROM nulls", 1),
               "1,2,NULL");
  EXPECT_STREQ(column(utest_fixture->stmt, "SELECT x, y FROM nulls", 2),
               "a,NULL,NULL");
}

/* A value of each SQL type. */
static VSQL_TABLE(all_types) {
  static const unsigned char octets[] = {0xde, 0xad, 0x00, 0xef};

  if (VSQLAddRow(
          Table,
          VSQL_ROW(VSQLSmallint(12), VSQLInteger(-34), VSQLBigint(5000000000LL),
                   VSQLReal(1.5), VSQLDoublePrecision(321.75),
                   VSQLDecimal("-12.34"), VSQLNumeric("56.7"),
                   VSQLDecfloat("8.9"), VSQLBoolean(1), VSQLCharacter("ab"),
                   VSQLVarchar("cd"), VSQLClob("ef"), VSQLBinary(octets, 2),
                   VSQLVarbinary(octets, 4), VSQLBlob(octets + 3, 1),
                   VSQLDate("2026-11-28"), VSQLTime("10:20:30.5"),
                   VSQLTimeWithTimeZone("10:20:30+05:30"),
                   VSQLTimestamp("2026-11-28 10:20:30.123456"),
                   VSQLTimestampWithTimeZone("2026-11-28 10:20:30-08:00"),
                   VSQLInterval("1-2"),
                   VSQLInterval("INTERVAL '3 04:05:06.5' DAY TO SECOND"))) !=
          SQL_SUCCESS ||
      VSQLAddRow(Table, VSQL_ROW(VSQLNull(), VSQLNull(), VSQLNull(), VSQLNull(),
                                 VSQLNull(), VSQLNull(), VSQLNull(), VSQLNull(),
                                 VSQLBoolean(0), VSQLNull(), VSQLNull(),
                                 VSQLNull(), VSQLNull(), VSQLNull(), VSQLNull(),
                                 VSQLNull(), VSQLNull(), VSQLNull(), VSQLNull(),
                                 VSQLNull(), VSQLNull(), VSQLNull())) !=
          SQL_SUCCESS) {
    return SQL_ERROR;
  }

  VSQL_END_TABLE();
}

UTEST_F(db, virtual_table_types) {
  VSQL_ASSERT_SUCCESS(VSQLCreateVirtualTable(
      utest_fixture->dbc,
      "CREATE VIRTUAL TABLE all_types (a SMALLINT, b INTEGER, c BIGINT, d "
      "REAL, "
      "e DOUBLE PRECISION, f DECIMAL(5, 2), g NUMERIC(4, 1), h DECFLOAT, "
      "i BOOLEAN, j CHARACTER(3), k VARCHAR(5), l CLOB(10), m BINARY(2), "
      "n VARBINARY(4), o BLOB(4), p DATE, q TIME(1), "
      "r TIME(0) WITH TIME ZONE, s TIMESTAMP(6), "
      "t TIMESTAMP(0) WITH TIME ZONE, u INTERVAL YEAR TO MONTH, "
      "v INTERVAL DAY TO SECOND(1))",
      all_types, NULL));

  {
    static const char *expected[] = {
        "12,NULL",       "-34,NULL",      "5000000000,NULL", "1.5E0,NULL",
        "3.2175E2,NULL", "-12.34,NULL",   "56.7,NULL",       "8.9,NULL",
        "TRUE,FALSE",    "ab |,NULL",     "cd,NULL",         "ef,NULL",
        "DEAD,NULL",     "DEAD00EF,NULL", "EF,NULL"};
    static const char *sql = "SELECT a, b, c, d, e, f, g, h, i, j || '|', k, "
                             "l, BINARY_TO_HEX(m), BINARY_TO_HEX(n), "
                             "BINARY_TO_HEX(o) FROM all_types";
    SQLSMALLINT i;

    for (i = 0; i < 15; i++) {
      EXPECT_STREQ(column(utest_fixture->stmt, sql, i + 1), expected[i]);
    }
  }

  /* A datetime is a string without its literal. */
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
  if (VSQLAddRow(Table, VSQL_ROW(VSQLInteger(1))) != SQL_SUCCESS) {
    return SQL_ERROR;
  }
  return VSQLSetError(Table, "22003", "too many rows");
}

UTEST_F(db, virtual_table_error) {
  VSQL_ASSERT_SUCCESS(VSQLCreateVirtualTable(
      utest_fixture->dbc, "CREATE VIRTUAL TABLE failing (x INTEGER)", failing,
      NULL));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22003", "SELECT * FROM failing");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MESSAGE_TEXT),
      "too many rows");

  /* The next read starts from batch 0 again. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22003", "SELECT * FROM failing");
}

/* SQL_ERROR without VSQLSetError is an external routine exception. */
static VSQL_TABLE(failing_quietly) { return SQL_ERROR; }

UTEST_F(db, virtual_table_external_routine_exception) {
  VSQL_ASSERT_SUCCESS(VSQLCreateVirtualTable(
      utest_fixture->dbc, "CREATE VIRTUAL TABLE quiet (x INTEGER)",
      failing_quietly, NULL));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "38000", "SELECT * FROM quiet");
}

/* A row that VSQLAddRow cannot add fails the statement with its error. UserData
 * selects the row. */
static VSQL_TABLE(bad_values) {
  VSQLValue value = VSQLInteger(1);
  VSQLRow row;

  switch (*(int *)UserData) {
  case 0: /* there is no column 2 */
    return VSQLAddRow(Table, VSQL_ROW(value, value));
  case 1: /* not a number */
    return VSQLAddRow(Table, VSQL_ROW(VSQLVarchar("abc")));
  case 2: /* too big */
    return VSQLAddRow(Table, VSQL_ROW(VSQLBigint(5000000000LL)));
  case 3: /* not UTF-8 */
    return VSQLAddRow(Table, VSQL_ROW(VSQLVarchar("\xff")));
  case 4: /* not a type */
    value.Type = 999;
    return VSQLAddRow(Table, VSQL_ROW(value));
  case 5:
    row.ValueCount = 1;
    row.Values = NULL;
    return VSQLAddRow(Table, row);
  case 6:
    return VSQLAddRow(Table, VSQL_ROW(VSQLVarcharN("1", -5)));
  default:
    return VSQLSetError(Table, "00000", "not an error"); /* HY024 */
  }
}

UTEST_F(db, virtual_table_bad_values) {
  static int cases[] = {0, 1, 2, 3, 4, 5, 6, 7};
  static const char *names[] = {"bad0", "bad1", "bad2", "bad3",
                                "bad4", "bad5", "bad6", "bad7"};
  static const char *expected[] = {"07008", "22018", "22003", "22021",
                                   "HY003", "HY009", "HY090", "HY024"};
  char sql[100];
  int i;

  for (i = 0; i < 8; i++) {
    snprintf(sql, sizeof(sql), "CREATE VIRTUAL TABLE %s (x INTEGER)", names[i]);
    VSQL_ASSERT_SUCCESS(
        VSQLCreateVirtualTable(utest_fixture->dbc, sql, bad_values, &cases[i]));

    snprintf(sql, sizeof(sql), "SELECT * FROM %s", names[i]);
    VSQL_ASSERT_EXEC(utest_fixture->stmt, expected[i], sql);
  }
}

/* The routines with a handle that is not a read that runs now. */
UTEST(virtual_tables, invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(VSQLAddRow(12345, VSQL_ROW(VSQLInteger(1))));
  VSQL_ASSERT_INVALID_HANDLE(VSQLEndTable(12345));
}

/* The CREATE VIRTUAL TABLE has the same errors as in V. */
UTEST_F(db, virtual_table_create_errors) {
  VSQL_ASSERT_ERROR(
      VSQLCreateVirtualTable(utest_fixture->dbc, "SELECT 1", numbers, NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42601");

  /* A CREATE TABLE is not a CREATE VIRTUAL TABLE. */
  VSQL_ASSERT_ERROR(VSQLCreateVirtualTable(
      utest_fixture->dbc, "CREATE TABLE v (x INTEGER)", numbers, NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42601");

  /* It only has the name and type of each column. */
  VSQL_ASSERT_ERROR(VSQLCreateVirtualTable(
      utest_fixture->dbc, "CREATE VIRTUAL TABLE v (x INTEGER NOT NULL)",
      numbers, NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42601");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_ERROR(VSQLCreateVirtualTable(
      utest_fixture->dbc, "CREATE VIRTUAL TABLE t (x INTEGER)", numbers, NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42P07");

  VSQL_ASSERT_ERROR(VSQLCreateVirtualTable(
      utest_fixture->dbc,
      "CREATE VIRTUAL TABLE information_schema.t (x INTEGER)", numbers, NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42501");

  VSQL_ASSERT_ERROR(
      VSQLCreateVirtualTable(utest_fixture->dbc, NULL, numbers, NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY009");
}
