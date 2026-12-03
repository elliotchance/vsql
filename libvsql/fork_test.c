/* fork() needs POSIX, which glibc hides in C99. Windows does not have
 * fork(). */
#ifndef _WIN32
#ifdef __linux__
#define _POSIX_C_SOURCE 200809L
#endif
#include <pthread.h>
#include <sys/wait.h>
#include <unistd.h>
#endif

#include "test.h"

#ifndef _WIN32

/* fork() (such as from subprocess in Python) must not crash the child (see
 * libvsql/fork.v). The thread that calls fork() is usually not registered with
 * the GC, because a thread is registered only while it runs a routine. */

/* child_query connects to a new in-memory database and runs a statement. It
 * returns 0 if it gets the correct value. */
static int child_query(void) {
  SQLHENV env;
  SQLHDBC dbc;
  SQLHSTMT stmt;
  SQLINTEGER value = 0;

  if (SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env) != SQL_SUCCESS ||
      SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc) != SQL_SUCCESS ||
      connect_memory(dbc) != SQL_SUCCESS ||
      SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt) != SQL_SUCCESS ||
      run_sql(stmt, "VALUES 123") != SQL_SUCCESS ||
      SQLFetch(stmt) != SQL_SUCCESS ||
      SQLGetData(stmt, 1, SQL_INTEGER, &value, 0, NULL) != SQL_SUCCESS ||
      value != 123) {
    return 1;
  }

  return 0;
}

/* fork_and_wait forks. If query is true, the child runs child_query. It
 * returns the exit status of the child, or -1 if a signal stopped the child.
 */
static int fork_and_wait(int query) {
  int status = 0;
  pid_t pid = fork();

  if (pid == 0) {
    _exit(query ? child_query() : 0);
  }
  if (pid < 0 || waitpid(pid, &status, 0) != pid || !WIFEXITED(status)) {
    return -1;
  }

  return WEXITSTATUS(status);
}

/* The child can exit, and it can also use libvsql. The parent can continue to
 * use libvsql. */
UTEST_F(db, fork_after_routine) {
  EXPECT_EQ(fork_and_wait(0), 0);
  EXPECT_EQ(fork_and_wait(1), 0);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES 7"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "7");
}

static void *fork_thread(void *status) {
  *(int *)status = fork_and_wait(1);
  return NULL;
}

/* A thread that never called a routine forks. */
UTEST(fork, fork_from_thread) {
  pthread_t thread;
  int status = -2;

  ASSERT_EQ(pthread_create(&thread, NULL, fork_thread, &status), 0);
  ASSERT_EQ(pthread_join(thread, NULL), 0);
  EXPECT_EQ(status, 0);
}

static VSQL_FUNCTION(fork_status) {
  SQLINTEGER status = fork_and_wait(0);

  (void)UserData;

  return VSQLSetResult(Call, SQL_INTEGER, &status, 0);
}

/* A custom function forks while a routine runs. Then the thread is already
 * registered. */
UTEST_F(db, fork_in_custom_function) {
  ASSERT_EQ(VSQL_CREATE_FUNCTION(utest_fixture->dbc,
                                 "CREATE FUNCTION fork_status() RETURNS "
                                 "INTEGER LANGUAGE C NO SQL EXTERNAL",
                                 fork_status),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES fork_status()"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "0");

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES 7"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "7");
}

#endif
