/*
 * Each of the libvsql unit tests (the std_..._test.c files) includes test.h.
 * test.c implements the shared helpers, and the build links it with the tests.
 *
 * Each test examines one case. The name of the test comes from the Subclause
 * of ISO/IEC 9075-3 for the routine that it tests (such as 6_30_get_data_...
 * for 6.30, GetData). The test is in the file that has the name of the V file
 * for that Subclause. A fixture
 * gives each test its own handles:
 *
 *   env  An environment and a connection that is not connected yet.
 *   db   An environment, a connection to a new in-memory database and a
 *        statement.
 *   row  The same as db, with the row from ROW_SQL fetched.
 */

#ifndef LIBVSQL_TEST_H
#define LIBVSQL_TEST_H

#include <stdio.h>
#include <string.h>

#include "utest.h"

/* The VSQL_TEST_ macros (see "Testing" in libvsql.h) compare with utest.h. */
#define VSQL_TEST_EQUAL(Actual, Expected, StatementText)                       \
  EXPECT_STREQ_MSG(Actual, Expected, StatementText)

#include "libvsql.h"

/* INTEGER_VALUE and SMALLINT_VALUE pass a value by reference, such as the Value
 * of SQLSetStmtAttr. HANDLE_VALUE passes a descriptor handle the same way. */
#define INTEGER_VALUE(n) ((SQLPOINTER)(&(SQLINTEGER){(n)}))
#define SMALLINT_VALUE(n) ((SQLPOINTER)(&(SQLSMALLINT){(n)}))
#define HANDLE_VALUE(h) INTEGER_VALUE(h)

/* EXPECT_STATE checks the SQLSTATE of the first diagnostic record. */
#define EXPECT_STATE(type, handle, expected)                                   \
  EXPECT_STREQ(sqlstate(type, handle), expected)

const char *sqlstate(SQLSMALLINT type, SQLINTEGER handle);

SQLRETURN run_sql(SQLHSTMT stmt, const char *sql);

/* vsql_arm_fault makes a fault (see "Directive: fault" in docs/testing.rst)
 * fail the nth time the program gets to it. It returns 0, or 1 if it cannot arm
 * the fault. It is only for the tests, so it is not in libvsql.h. */
int vsql_arm_fault(const char *name, int nth);

/* connect_default connects to the default server (an empty ServerName). */
SQLRETURN connect_default(SQLHDBC dbc);

SQLRETURN connect_memory(SQLHDBC dbc);

/* diag_int reads an SQLINTEGER header field. */
SQLINTEGER diag_int(SQLSMALLINT type, SQLINTEGER handle, SQLSMALLINT field);

/* diag_string reads a string field of the first record (or a header field). */
const char *diag_string(SQLSMALLINT type, SQLINTEGER handle, SQLSMALLINT field);

/* stmt_desc returns a descriptor of a statement, such as
 * SQL_ATTR_IMP_ROW_DESC. */
SQLHDESC stmt_desc(SQLHSTMT stmt, SQLINTEGER attribute);

/* desc_int reads an SQLINTEGER field of a descriptor. */
SQLINTEGER desc_int(SQLHDESC desc, SQLSMALLINT rn, SQLSMALLINT field);

/* desc_short reads an SQLSMALLINT field of a descriptor. */
SQLSMALLINT desc_short(SQLHDESC desc, SQLSMALLINT rn, SQLSMALLINT field);

/* desc_string reads a string field of a descriptor. */
const char *desc_string(SQLHDESC desc, SQLSMALLINT rn, SQLSMALLINT field);

/* fetch_strings fetches every row of the cursor and joins the string value of
 * a column of each row with ",", then closes the cursor. A NULL is "NULL". */
const char *fetch_strings(SQLHSTMT stmt, SQLSMALLINT column);

/* inactive_stmt allocates a statement on a new connection (other_dbc) to a
 * different in-memory database. Then, it starts a transaction on the
 * connection of stmt. Thus, a routine on the new statement makes its
 * connection current while the other connection has an active transaction,
 * which is not 0A001 (see 5.3 ImplicitSetConnection). It returns
 * SQL_NULL_HANDLE if that fails.
 * free_inactive_stmt rolls back the transaction (of dbc) and frees the new
 * handles. */
SQLHSTMT inactive_stmt(SQLHENV env, SQLHSTMT stmt, SQLHDBC *other_dbc);
void free_inactive_stmt(SQLHDBC dbc, SQLHDBC other_dbc, SQLHSTMT other_stmt);

/* The handles are freed even if the test already freed some of them, so the
 * return values are ignored. */
void free_handles(SQLHENV env, SQLHDBC dbc, SQLHSTMT stmt);

struct env {
  SQLHENV env;
  SQLHDBC dbc;
};

UTEST_F_SETUP(env) {
  ASSERT_EQ(
      SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &utest_fixture->env),
      SQL_SUCCESS);
  ASSERT_EQ(
      SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &utest_fixture->dbc),
      SQL_SUCCESS);
}

UTEST_F_TEARDOWN(env) {
  free_handles(utest_fixture->env, utest_fixture->dbc, SQL_NULL_HANDLE);
}

struct db {
  SQLHENV env;
  SQLHDBC dbc;
  SQLHSTMT stmt;
};

UTEST_F_SETUP(db) {
  ASSERT_EQ(
      SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &utest_fixture->env),
      SQL_SUCCESS);
  ASSERT_EQ(
      SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &utest_fixture->dbc),
      SQL_SUCCESS);
  ASSERT_EQ(connect_memory(utest_fixture->dbc), SQL_SUCCESS);
  ASSERT_EQ(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &utest_fixture->stmt),
      SQL_SUCCESS);
}

UTEST_F_TEARDOWN(db) {
  free_handles(utest_fixture->env, utest_fixture->dbc, utest_fixture->stmt);
}

/* The columns of ROW_SQL. */
#define COL_NULL 1    /* INT, NULL */
#define COL_VARCHAR 2 /* VARCHAR(20), 'hello world' */
#define COL_DOUBLE 3  /* DOUBLE PRECISION, 4.56 */
#define COL_DATE 4    /* DATE, 2026-10-25 */
#define COL_BIGINT 5  /* BIGINT, 100000 */
#define COL_NUMERIC 6 /* NUMERIC(5, 2), 12.5 */
#define ROW_SQL                                                                \
  "SELECT CAST(NULL AS INT), CAST('hello world' AS VARCHAR(20)), "             \
  "CAST(4.56 AS DOUBLE PRECISION), DATE '2026-10-25', CAST(100000 AS "         \
  "BIGINT), CAST(12.5 AS NUMERIC(5, 2)) FROM (VALUES 1) AS t (x)"

struct row {
  SQLHENV env;
  SQLHDBC dbc;
  SQLHSTMT stmt;
};

UTEST_F_SETUP(row) {
  ASSERT_EQ(
      SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &utest_fixture->env),
      SQL_SUCCESS);
  ASSERT_EQ(
      SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &utest_fixture->dbc),
      SQL_SUCCESS);
  ASSERT_EQ(connect_memory(utest_fixture->dbc), SQL_SUCCESS);
  ASSERT_EQ(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &utest_fixture->stmt),
      SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, ROW_SQL), SQL_SUCCESS);
  ASSERT_EQ(SQLFetch(utest_fixture->stmt), SQL_SUCCESS);
}

UTEST_F_TEARDOWN(row) {
  free_handles(utest_fixture->env, utest_fixture->dbc, utest_fixture->stmt);
}

/* column is what SQLDescribeCol returns for a column, see describe. */
struct column {
  SQLCHAR name[32];
  SQLSMALLINT name_length, type, digits, nullable;
  SQLINTEGER size;
};

/* describe calls SQLDescribeCol for column n. */
SQLRETURN describe(SQLHSTMT stmt, SQLSMALLINT n, struct column *col);

#endif
