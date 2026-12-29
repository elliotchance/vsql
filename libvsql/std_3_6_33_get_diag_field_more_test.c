#include "test.h"

/* 6.33 GetDiagField, General Rules 11.f: The value of MORE, and the conditions
 * that are in the diagnostics area, which depend on the DIAGNOSTICS SIZE. */

#define TWO_WARNINGS                                                           \
  "SELECT CAST('abc' AS CHAR(1)) AS a, CAST('xyz' AS CHAR(1)) AS b "           \
  "FROM (VALUES 1) AS t (x)"

UTEST_F(db, 6_33_get_diag_field_more_every_condition_kept) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "01004 01004", TWO_WARNINGS);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 2);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MORE), 0);
}

UTEST_F(db, 6_33_get_diag_field_more_condition_dropped) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SET TRANSACTION DIAGNOSTICS SIZE 1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "01004", TWO_WARNINGS);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 1);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MORE), 1);

  /* The next statement of the SQL-transaction starts again. */
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 0);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MORE), 0);
}

UTEST_F(db, 6_33_get_diag_field_more_conditions_fit) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SET TRANSACTION DIAGNOSTICS SIZE 2");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "01004 01004", TWO_WARNINGS);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 2);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MORE), 0);
}

/* The exception condition is the first condition, so it needs a condition area
 * of its own. */
UTEST_F(db, 6_33_get_diag_field_more_exception) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SET TRANSACTION DIAGNOSTICS SIZE 1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22012",
                   "SELECT CAST('abc' AS CHAR(1)) AS a, 1 / x AS b "
                   "FROM (VALUES 0) AS t (x)");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 1);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MORE), 1);
}

UTEST_F(db, 6_33_get_diag_field_more_exception_fits) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22012 01004",
                   "SELECT CAST('abc' AS CHAR(1)) AS a, 1 / x AS b "
                   "FROM (VALUES 0) AS t (x)");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 2);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MORE), 0);
}

/* A <set transaction statement> does not start an SQL-transaction, and you
 * cannot execute it in an SQL-transaction. The limit is only for the next
 * SQL-transaction. */
UTEST_F(db, 6_33_get_diag_field_more_set_transaction) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SET TRANSACTION DIAGNOSTICS SIZE 1");
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      0);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "01004", TWO_WARNINGS);
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "25001",
                   "SET TRANSACTION DIAGNOSTICS SIZE 1");

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "01004 01004", TWO_WARNINGS);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 2);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MORE), 0);
}

/* A warning of a <set transaction statement>, when the limit is too big. */
UTEST_F(db, 6_33_get_diag_field_more_limit_reduced) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "01012",
                   "SET TRANSACTION DIAGNOSTICS SIZE 101");
}

/* A completion condition: no data does not have a status record. */
UTEST_F(db, 6_33_get_diag_field_more_no_data) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE foo (x INTEGER)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "02000", "DELETE FROM foo");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 0);
}
