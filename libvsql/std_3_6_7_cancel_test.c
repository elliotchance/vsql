#include "test.h"

#ifdef _WIN32
#include <windows.h>
#else
#include <pthread.h>
#include <unistd.h>
#endif

/* 6.7 Cancel */

/* With nothing to cancel, Cancel only empties the diagnostics area. */
UTEST_F(db, 6_7_cancel) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "");
}

/* The cursor stays open. */
UTEST_F(db, 6_7_cancel_open_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
}

UTEST_F(db, 6_7_cancel_invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(SQLCancel(utest_fixture->dbc));
}

/* Cancel cancels a query that executes in a different thread. The join
 * compares 4096 * 4096 pairs of rows, which takes much longer than the test
 * waits. */
struct running {
  SQLHSTMT stmt;
  SQLRETURN rc;
  char sqlstate[6];
};

static void run_long_query(struct running *r) {
  r->rc = run_sql(r->stmt, "SELECT COUNT(*) FROM t AS a JOIN t AS b "
                           "ON a.x + b.x < 0");
  SQLGetDiagRec(SQL_HANDLE_STMT, r->stmt, 1, (SQLCHAR *)r->sqlstate, NULL, NULL,
                0, NULL);
}

#ifdef _WIN32
static DWORD WINAPI run_running(LPVOID r) {
  run_long_query((struct running *)r);
  return 0;
}
#else
static void *run_running(void *r) {
  run_long_query((struct running *)r);
  return NULL;
}
#endif

UTEST_F(db, 6_7_cancel_running) {
  struct running r;
  int i;
#ifdef _WIN32
  HANDLE thread;
#else
  pthread_t thread;
#endif

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1)");
  for (i = 0; i < 12; i++) {
    VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                     "INSERT INTO t SELECT x FROM t");
  }

  r.stmt = utest_fixture->stmt;
  r.rc = SQL_SUCCESS;
  r.sqlstate[0] = '\0';
#ifdef _WIN32
  thread = CreateThread(NULL, 0, run_running, &r, 0, NULL);
  ASSERT_TRUE(thread != NULL);
  Sleep(1000);
#else
  ASSERT_EQ(pthread_create(&thread, NULL, run_running, &r), 0);
  sleep(1);
#endif

  /* Cancel does not wait for the query to finish. */
  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));
#ifdef _WIN32
  WaitForSingleObject(thread, INFINITE);
  CloseHandle(thread);
#else
  pthread_join(thread, NULL);
#endif
  VSQL_ASSERT_ERROR(r.rc);
  EXPECT_STREQ(r.sqlstate, "HY008");

  /* You can use the statement and the table again. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT COUNT(*) FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 4096");
}
