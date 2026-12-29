#include "test.h"

/* 6.60 SpecialColumns */

UTEST_F(db, 6_60_special_columns) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INT, b VARCHAR(10), c INT, PRIMARY KEY "
                   "(b, a))");

#define SPECIAL(column, scope)                                                 \
  (SQLSpecialColumns(utest_fixture->stmt, SQL_BEST_ROWID, NULL, 0, NULL, 0,    \
                     (SQLCHAR *)"T", SQL_NTS, scope,                           \
                     SQL_NO_NULLS) == SQL_SUCCESS                              \
       ? fetch_strings(utest_fixture->stmt, column)                            \
       : "(error)")

  EXPECT_STREQ(SPECIAL(1, SQL_SCOPE_CURROW), "2,2");
  EXPECT_STREQ(SPECIAL(2, SQL_SCOPE_CURROW), "B,A");
  EXPECT_STREQ(SPECIAL(3, SQL_SCOPE_CURROW), "12,4");
  EXPECT_STREQ(SPECIAL(4, SQL_SCOPE_CURROW), "CHARACTER VARYING,INTEGER");
  EXPECT_STREQ(SPECIAL(5, SQL_SCOPE_CURROW), "10,10");
  EXPECT_STREQ(SPECIAL(8, SQL_SCOPE_CURROW), "1,1");
  EXPECT_STREQ(SPECIAL(2, SQL_SCOPE_SESSION), "B,A");
#undef SPECIAL
}

/* A UNIQUE column that permits nulls cannot identify a row. */
UTEST_F(db, 6_60_special_columns_no_key) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INT UNIQUE)");
  VSQL_ASSERT_SUCCESS(SQLSpecialColumns(
      utest_fixture->stmt, SQL_BEST_ROWID, NULL, 0, NULL, 0, (SQLCHAR *)"T",
      SQL_NTS, SQL_SCOPE_CURROW, SQL_NULLABLE));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 2), "");
}

#define BEST_ROWID(table)                                                      \
  (SQLSpecialColumns(utest_fixture->stmt, SQL_BEST_ROWID, NULL, 0, NULL, 0,    \
                     (SQLCHAR *)table, SQL_NTS, SQL_SCOPE_CURROW,              \
                     SQL_NULLABLE) == SQL_SUCCESS                              \
       ? fetch_strings(utest_fixture->stmt, 2)                                 \
       : "(error)")

/* Without a PRIMARY KEY, the UNIQUE constraint with the fewest columns (then
 * the first by name) whose columns are all NOT NULL. */
UTEST_F(db, 6_60_special_columns_unique) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INT NOT NULL, b INT NOT NULL, c INT, "
                   "d INT NOT NULL, CONSTRAINT zz UNIQUE (a), "
                   "CONSTRAINT yy UNIQUE (d), CONSTRAINT xx UNIQUE (c), "
                   "CONSTRAINT ww UNIQUE (a, b))");
  EXPECT_STREQ(BEST_ROWID("T"), "D");

  /* The columns are in the order of the constraint. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE u (a INT NOT NULL, b INT NOT NULL, c INT, "
                   "UNIQUE (b, a), UNIQUE (a, c))");
  EXPECT_STREQ(BEST_ROWID("U"), "B,A");

  /* Each UNIQUE constraint has a column that permits nulls. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE v (a INT NOT NULL, b INT, UNIQUE (a, b))");
  EXPECT_STREQ(BEST_ROWID("V"), "");
}

/* The PRIMARY KEY comes first, even when a UNIQUE constraint has fewer
 * columns. */
UTEST_F(db, 6_60_special_columns_primary_key_first) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INT NOT NULL UNIQUE, b INT, c INT, "
                   "CONSTRAINT aa PRIMARY KEY (b, c))");
  EXPECT_STREQ(BEST_ROWID("T"), "B,C");
}

/* Each table has its own key (A1 of T2 comes before the constraints of T1). */
UTEST_F(db, 6_60_special_columns_unique_each_table) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t1 (a INT NOT NULL UNIQUE, b INT NOT NULL "
                   "UNIQUE)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t2 (a INT NOT NULL, b INT NOT NULL, "
                   "CONSTRAINT a1 UNIQUE (b))");
  EXPECT_STREQ(BEST_ROWID("T1"), "A");
  EXPECT_STREQ(BEST_ROWID("T2"), "B");
}
#undef BEST_ROWID

UTEST_F(db, 6_60_special_columns_invalid) {
  VSQL_ASSERT_ERROR(SQLSpecialColumns(utest_fixture->stmt, 2, NULL, 0, NULL, 0,
                                      (SQLCHAR *)"T", SQL_NTS, SQL_SCOPE_CURROW,
                                      SQL_NULLABLE));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY097");
  VSQL_ASSERT_ERROR(SQLSpecialColumns(utest_fixture->stmt, SQL_BEST_ROWID, NULL,
                                      0, NULL, 0, (SQLCHAR *)"T", SQL_NTS, 3,
                                      SQL_NULLABLE));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY098");
  VSQL_ASSERT_ERROR(SQLSpecialColumns(utest_fixture->stmt, SQL_BEST_ROWID, NULL,
                                      0, NULL, 0, (SQLCHAR *)"T", SQL_NTS,
                                      SQL_SCOPE_CURROW, 2));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY099");
  VSQL_ASSERT_ERROR(SQLSpecialColumns(utest_fixture->stmt, SQL_BEST_ROWID, NULL,
                                      0, NULL, 0, NULL, 0, SQL_SCOPE_CURROW,
                                      SQL_NULLABLE));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}

/* The null pointers are checked before any length is read. */
UTEST_F(db, 6_60_special_columns_null_pointer_before_length) {
  VSQL_ASSERT_ERROR(SQLSpecialColumns(utest_fixture->stmt, SQL_BEST_ROWID, NULL,
                                      0, (SQLCHAR *)"A", -5, NULL, 0,
                                      SQL_SCOPE_CURROW, SQL_NO_NULLS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");

  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID,
                                     INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_ERROR(SQLSpecialColumns(utest_fixture->stmt, SQL_BEST_ROWID, NULL,
                                      0, (SQLCHAR *)"A", -5, (SQLCHAR *)"T",
                                      SQL_NTS, SQL_SCOPE_CURROW, SQL_NO_NULLS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}
