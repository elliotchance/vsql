#include "test.h"

/* 6.63 Tables */

UTEST_F(db, 6_63_tables) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t2 (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t1 (x INT)");
  VSQL_ASSERT_SUCCESS(SQLTables(utest_fixture->stmt, NULL, 0, NULL, 0, NULL, 0,
                                (SQLCHAR *)"TABLE", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 3), "T1,T2");

  VSQL_ASSERT_SUCCESS(
      SQLTables(utest_fixture->stmt, (SQLCHAR *)":memory:", SQL_NTS,
                (SQLCHAR *)"PUB%", SQL_NTS, (SQLCHAR *)"T1", SQL_NTS, NULL, 0));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "TABLE");
}

/* REMARKS is the comment of the table (see COMMENT), or NULL. */
UTEST_F(db, 6_63_tables_remarks) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t1 (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t2 (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "COMMENT ON TABLE t2 IS 'Second'");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "COMMENT ON COLUMN t1.x IS 'X'");
  VSQL_ASSERT_SUCCESS(SQLTables(utest_fixture->stmt, NULL, 0, NULL, 0, NULL, 0,
                                (SQLCHAR *)"TABLE", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 5), "NULL,Second");
}

/* The views of the INFORMATION_SCHEMA are SYSTEM TABLEs. */
UTEST_F(db, 6_63_tables_system) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(SQLTables(utest_fixture->stmt, NULL, 0, NULL, 0,
                                (SQLCHAR *)"TABLES", SQL_NTS,
                                (SQLCHAR *)"'SYSTEM TABLE', TABLE", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 2), "INFORMATION_SCHEMA");
}

/* The special values return the catalogs, schemas or table types. */
UTEST_F(db, 6_63_tables_special) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(SQLTables(utest_fixture->stmt,
                                (SQLCHAR *)SQL_ALL_CATALOGS, SQL_NTS,
                                (SQLCHAR *)"", 0, (SQLCHAR *)"", 0, NULL, 0));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), ":memory:");
  VSQL_ASSERT_SUCCESS(SQLTables(utest_fixture->stmt, (SQLCHAR *)"", 0,
                                (SQLCHAR *)SQL_ALL_SCHEMAS, SQL_NTS,
                                (SQLCHAR *)"", 0, NULL, 0));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 2),
               "INFORMATION_SCHEMA,PUBLIC");
  VSQL_ASSERT_SUCCESS(SQLTables(utest_fixture->stmt, (SQLCHAR *)"", 0,
                                (SQLCHAR *)"", 0, (SQLCHAR *)"", 0,
                                (SQLCHAR *)SQL_ALL_TABLE_TYPES, SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "SYSTEM TABLE,TABLE");
}

/* "\" escapes a "_" in a pattern. */
UTEST_F(db, 6_63_tables_escape) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE a_b (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE axb (x INT)");
  VSQL_ASSERT_SUCCESS(SQLTables(utest_fixture->stmt, NULL, 0, NULL, 0,
                                (SQLCHAR *)"A\\_B", SQL_NTS, NULL, 0));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 3), "A_B");
}

UTEST_F(db, 6_63_tables_metadata_id) {
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID,
                                     INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_ERROR(SQLTables(utest_fixture->stmt, (SQLCHAR *)"", 0, NULL, 0,
                              (SQLCHAR *)"T", SQL_NTS, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}

/* The null pointers are checked before any length is read. */
UTEST_F(db, 6_63_tables_null_pointer_before_length) {
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID,
                                     INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_ERROR(SQLTables(utest_fixture->stmt, NULL, 0, (SQLCHAR *)"A", -5,
                              (SQLCHAR *)"T", SQL_NTS, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}
