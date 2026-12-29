#include "test.h"

/* 6.19 ExecDirect */

UTEST_F(db, 6_19_exec_direct_error) {
  SQLCHAR msg[64];
  SQLSMALLINT msg_length;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM missing");
  VSQL_ASSERT_SUCCESS(SQLGetDiagRec(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                    NULL, NULL, msg, sizeof(msg), &msg_length));
  EXPECT_TRUE(strstr((char *)msg, "MISSING") != NULL);
}

UTEST_F(db, 6_19_exec_direct_empty) {
  VSQL_ASSERT_ERROR(SQLExecDirect(utest_fixture->stmt, (SQLCHAR *)"", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
}

UTEST_F(db, 6_19_exec_direct_negative_length) {
  VSQL_ASSERT_ERROR(
      SQLExecDirect(utest_fixture->stmt, (SQLCHAR *)"VALUES 1", -10));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
}

UTEST_F(db, 6_19_exec_direct_null_text) {
  VSQL_ASSERT_ERROR(SQLExecDirect(utest_fixture->stmt, NULL, SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}

/* The length gives the end of the text, not a null character. */
UTEST_F(db, 6_19_exec_direct_length) {
  VSQL_ASSERT_SUCCESS(SQLExecDirect(
      utest_fixture->stmt, (SQLCHAR *)"CREATE TABLE t (x INT)garbage", 22));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT * FROM t");
}

UTEST_F(db, 6_19_exec_direct_open_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "24000", "VALUES 1");
}

/* A DELETE, INSERT or UPDATE of no rows returns the completion condition no
 * data, without a status record. The statement still executes (with a row
 * count of 0), and it does not end the SQL-transaction. See 5.2 GR 5.b.ii,
 * and ISO/IEC 9075-2:2023 14.9 GR 10, 14.11 GR 9 and 14.14 GR 15. */
UTEST_F(db, 6_19_exec_direct_no_data) {
  const char *statements[] = {
      "DELETE FROM t",
      "DELETE FROM t WHERE x > 1",
      "UPDATE t SET x = 2",
      "INSERT INTO t SELECT * FROM t",
  };
  SQLINTEGER rows;
  size_t i;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  for (i = 0; i < sizeof(statements) / sizeof(statements[0]); i++) {
    rows = 123;
    VSQL_ASSERT_EXEC(utest_fixture->stmt, "02000", statements[i]);
    EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER),
              0);
    VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
    EXPECT_EQ(rows, 0);
  }

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "02000", "DELETE FROM t WHERE x > 1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "UPDATE t SET x = 2 WHERE x = 1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "DELETE FROM t");
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
}

/* If there is no transaction, ExecDirect starts one. The transaction stays
 * active after an error. */
UTEST_F(db, 6_19_exec_direct_starts_transaction) {
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      0);
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
}

/* Only EndTran can end a transaction. */
UTEST_F(db, 6_19_exec_direct_transaction_statements) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42000", "START TRANSACTION");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42000", "COMMIT");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42000", " rollback");
}

/* A ROLLBACK TO SAVEPOINT is also a rollback statement. Thus, you must use
 * SQLEndTran for it, as the error message tells you. */
UTEST_F(db, 6_19_exec_direct_rollback_to_savepoint) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SAVEPOINT a");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42000", "ROLLBACK TO SAVEPOINT a");
  EXPECT_TRUE(strstr(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                                 SQL_DIAG_MESSAGE_TEXT),
                     "rollback to savepoint can only be done with "
                     "SQLEndTran") != NULL);
}

/* The CLI routines (such as SQLFetch) do the cursor statements. SQLConnect and
 * SQLDisconnect do the connection statements. Thus, these statements are not
 * preparable. */
UTEST_F(db, 6_19_exec_direct_not_preparable) {
  const char *statements[] = {
      "DECLARE c CURSOR FOR VALUES 1",
      "OPEN c",
      "FETCH NEXT FROM c",
      "CLOSE c",
      "CONNECT TO DEFAULT",
      "SET CONNECTION DEFAULT",
      "DISCONNECT CURRENT",
  };

  for (size_t i = 0; i < sizeof(statements) / sizeof(statements[0]); i++) {
    VSQL_ASSERT_EXEC(utest_fixture->stmt, "42000", statements[i]);
  }

  /* DISCONNECT did not execute. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
}

UTEST_F(db, 6_19_exec_direct_simple_comment) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42000", "VALUES 1 -- one");
}

/* "--" in a literal or a delimited identifier is not a simple comment. */
UTEST_F(db, 6_19_exec_direct_not_simple_comment) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES '--', 'it''s --'");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT x AS \"a--\" FROM (VALUES 1) AS t (x)");
}

/* A bracketed comment is permitted. A "--" in a bracketed comment is not a
 * simple comment, thus the statement runs and returns 1. */
UTEST_F(db, 6_19_exec_direct_bracketed_comment) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES 1 /* -- not a simple comment */");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 1");
}

/* You must bind all of the parameters. */
UTEST_F(db, 6_19_exec_direct_parameters) {
  SQLINTEGER x = 7;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001", "VALUES CAST(? AS INTEGER)");

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x), NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES ? + 1");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 8");
}

/* A bound parameter after the last "?" is an error. After an unbind, it is
 * not an error. */
UTEST_F(db, 6_19_exec_direct_too_many_parameters) {
  SQLINTEGER x = 7, y = 8;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x), NULL));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 2,
                                       SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &y, sizeof(y), NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001", "VALUES CAST(? AS INTEGER)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001", "VALUES 1");

  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_RESET_PARAMS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
}

/* The IPD must be valid. */
UTEST_F(db, 6_19_exec_direct_invalid_ipd) {
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);
  SQLINTEGER x = 7;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_VARCHAR, 0, 0, &x, sizeof(x), NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001",
                   "VALUES CAST(? AS VARCHAR(10))");

  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_LENGTH, INTEGER_VALUE(10), 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES CAST(? AS VARCHAR(10))");
}

/* The PRECISION of a datetime in the IPD must be valid. */
UTEST_F(db, 6_19_exec_direct_invalid_ipd_datetime_precision) {
  char s[] = "12:34:56";
  SQLSMALLINT invalid[] = {-1, 7, 100};
  size_t i;

  for (i = 0; i < sizeof(invalid) / sizeof(invalid[0]); i++) {
    VSQL_ASSERT_SUCCESS(
        SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_CHAR,
                         SQL_TYPE_TIME, 8, invalid[i], s, sizeof(s), NULL));
    VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001", "VALUES CAST(? AS TIME)");
  }

  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_CHAR,
                       SQL_TYPE_TIME, 8, 6, s, sizeof(s), NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES CAST(? AS TIME)");
}

/* The length of a character parameter must be more than 0 (zero) or SQL_NTS.
 * Thus, an empty string must end with a null character. */
UTEST_F(db, 6_19_exec_direct_character_length) {
  SQLHDESC apd = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_PARAM_DESC);
  char s[] = "";
  SQLINTEGER x = 7;
  SQLINTEGER len = 0;
  SQLINTEGER ind = SQL_NULL_DATA;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR,
                                       5, 0, s, sizeof(s), &len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001",
                   "VALUES CAST(? AS VARCHAR(5))");

  /* A negative length that has no meaning is also not valid. */
  len = -100;
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001",
                   "VALUES CAST(? AS VARCHAR(5))");

  /* When the value is NULL, the length is not important. */
  len = 0;
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(apd, 1, SQL_DESC_INDICATOR_POINTER, &ind, 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES CAST(? AS VARCHAR(5))");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(apd, 1, SQL_DESC_INDICATOR_POINTER, NULL, 0));

  len = SQL_NTS;
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES CHAR_LENGTH(?)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 0");

  /* The rule is only for character and binary string types. */
  len = 0;
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x), &len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES CAST(? AS VARCHAR(5))");
}

/* A statement that fails does not replace the executed statement. */
UTEST_F(db, 6_19_exec_direct_failed_keeps_executed) {
  SQLINTEGER rows = 123;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (x INT PRIMARY KEY)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "23505",
                   "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
  EXPECT_EQ(rows, 0);
}

/* The cursor of a positioned statement must be of a different statement. An
 * invalid cursor name does not remove the prepared statement. */
UTEST_F(db, 6_19_exec_direct_positioned_invalid_cursor) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "34000",
                   "DELETE FROM t WHERE CURRENT OF c1");

  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt2, (SQLCHAR *)"VALUES 1", SQL_NTS));
  VSQL_ASSERT_EXEC(stmt2, "34000", "DELETE FROM t WHERE CURRENT OF c2");
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt2));
}

/* The execution of a different statement on the handle removes the cursor,
 * and the prepared statements that refer to it. They do not use a later cursor
 * with the same name. */
UTEST_F(db, 6_19_exec_direct_positioned_destroyed) {
  SQLHSTMT stmt2;
  SQLHSTMT stmt = utest_fixture->stmt;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x) VALUES (1), (2)");
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLPrepare(
      stmt2, (SQLCHAR *)"DELETE FROM t WHERE CURRENT OF c1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));

  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_ERROR(SQLExecute(stmt2));
  VSQL_ASSERT_STATE(stmt2, "HY010");

  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_ROWS(stmt, "X: 1", "X: 2");
}

/* "--" in a bracketed comment that does not end is not a simple comment. */
UTEST_F(db, 6_19_exec_direct_unterminated_bracketed_comment) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42601", "VALUES 1 /* --");
  EXPECT_STRNE(sqlstate(SQL_HANDLE_STMT, utest_fixture->stmt), "42000");
}
