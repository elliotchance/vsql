Testing
=======

.. contents::

There are many types of tests for vsql, but most functional tests are SQL files
(see `sql-test`_). Each section below is a test suite. The name of the section
is the ``make`` target that runs it.

``make test`` runs all of the suites, except these:

.. list-table::
  :header-rows: 1

  * - Suite
    - Why ``make test`` does not run it

  * - ``app-test``
    - The database does not need the app, and its tests need Python and a
      browser.

  * - ``zig-example``
    - It needs Zig.

  * - ``amalgamation-test``
    - CI runs it at the end, on the amalgamation of the release.

See `Continuous Integration`_ for what CI runs on each platform.

The V tests in ``vsql/`` are optimized like the released binaries, with the
``CFLAGS`` of the C compiler (``-O2``). But they do not use ``-prod``, because
it removes every ``assert``. ``TEST_OPTIMIZE=`` builds them with the default C
compiler of V. This is quicker to build, but slower to run (see
:doc:`contributing` for the option that CI uses on each platform). The other
tests always use the default C compiler of V.

Each program that has vsql takes time to build. Thus, ``make test`` builds as
few programs as possible:

- `all-test`_ runs `btree-test`_, `sql-test`_ and `unit-test`_ from one build.
- `examples-test`_ builds all of the examples as one program.

all-test
--------

``make all-test`` runs all of the V tests in ``vsql/`` (``vsql/*_test.v``: the
SQL, unit and B-tree tests) as one program. Thus, it builds vsql only one time
for them. ``scripts/all-tests.sh`` puts them in ``vsql/all_test.v`` (which is
not in git). The top-level names of the test files must be different. A test
that runs itself in a different process does this from ``testsuite_begin``
(see ``vsql/sql_test.v`` and ``vsql/storage_test.v``). Thus, no other test runs
in that process.

Like ``make coverage``, it fails if the tests do not cover every line of
``vsql/`` (see `Coverage`_). ``make test`` runs it, not ``make sql-test``,
``make unit-test``, ``make btree-test`` and ``make coverage``. Each of these
builds vsql again, so use them to run only one suite.

amalgamation-test
-----------------

The amalgamation is the C of vsql and libvsql (``vsql.c`` and ``libvsql.c``)
that is in the release. With it, you can build vsql without V (see
``scripts/amalgamation.sh``). Most of the tests cannot run on it, because V
builds them from the source (such as ``sql-test``). Thus, the amalgamation has
its own test suite, which needs only the binaries and the library that it
builds:

.. code-block:: sh

   make amalgamation-test

It runs ``make amalgamation`` first, which makes ``amalgamation/`` for the
current OS and architecture. Then it builds ``bin/vsql`` and the library from
it with its own ``Makefile``, the same as a user that does not have V. Then it
runs:

.. list-table::
  :header-rows: 1

  * - Test
    - What it tests

  * - ``.github/workflows/hello-test.sh``
    - It creates a database file, writes a row to it, and reads the row in a
      different process.

  * - ``cli-test``
    - Files (create, update, lock, read-only and crash recovery), import and
      export, and the server with clients (also ``psql``).

  * - ``libvsql-c-test``, ``libvsql-example``, ``module-test``, ``embed-test``
    - libvsql. ``libvsql-c-test`` is ``libvsql-test`` without the check of the
      constants, which needs V.

  * - ``make example`` in ``amalgamation/``
    - It builds and runs ``example.c``.

CI runs it one time, at the end (see `Continuous Integration`_). It runs after
CI merges the C for each OS and architecture into ``amalgamation/``.
When it passes, CI puts ``amalgamation/`` into the zip of the release.

app-test
--------

The tests of ``vsql app`` (see :doc:`app`, the app is the ``app/`` module) use
the page in a headless Chromium, the same as a user. They use
`Playwright <https://playwright.dev/python/>`_ and pytest. They are in
``app/tests/``, with a file for each feature (such as ``test_tabs.py``). Thus,
a new feature gets its own file:

- ``conftest.py`` has the fixtures that create a file (with ``vsql in``) and
  start ``vsql app`` on it. Each test starts its own app on a free port. The
  ``ui`` fixture is the page of an app on ``db.vsql``, which has some tables.
- ``pages.py`` has ``AppPage``, which finds items on the page (such as
  ``ui.editor`` or ``ui.tab(title)``) and uses them (such as ``ui.run(sql)``).
  Tests must use it, not their own selectors. Thus, when the HTML changes,
  most of the changes are in ``pages.py``.

They need the packages in ``app/tests/requirements.txt``, and Chromium for
Playwright. Install them in a virtual environment:

.. code-block:: sh

   python3 -m venv .venv
   . .venv/bin/activate
   pip install -r app/tests/requirements.txt
   playwright install chromium

Then, with the virtual environment active, run all of the app tests:

.. code-block:: sh

   make app-test

Instead of ``playwright install chromium``, the tests can use an installed
Google Chrome. CI does this:

.. code-block:: sh

   make app-test PYTEST="--browser-channel chrome"

``PYTEST`` gives options to pytest. For example, to run one test and see the
browser:

.. code-block:: sh

   make app-test PYTEST="-k test_run --headed"

big-test
--------

``make big-test`` runs the ``big`` suite of ``vsql bench`` (see
:doc:`benchmark`) with ``-size 1000``, in memory and then in a file. It inserts
approximately 1 GiB of values of 1 to 10 MiB. vsql divides these values into
blob and fragment objects. The test fails if it does not read each value
exactly as it inserted it. It shows the time to write and read the values.
``make test`` runs it, or you can run it with:

.. code-block:: sh

   make big-test

``$MAX_RUN_TIME`` also checks the time: each run (in memory, and in a file)
must take less than that number of seconds. Each run takes approximately 30 to
55 seconds on the CI runners. Thus, CI uses 100 seconds. The Intel macOS runner
is approximately three times slower, so it uses 250 seconds:

.. code-block:: sh

   MAX_RUN_TIME=100 make big-test

btree-test
----------

``btree_test.v`` does stress tests of the B-tree (on disk and in memory). It
creates trees and files of different sizes, with keys in a random sequence.
This test suite makes sure that:

1. It can create trees of different sizes (1, 10, 100 and 1000 keys) when it
   inserts the keys in a random sequence (one at a time).
2. It can iterate all of the keys, in the correct sequence.
3. A transaction can expire keys. This is how vsql deletes and updates rows.

``make test`` runs the B-tree tests. To run only this suite, use:

.. code-block:: sh

   make btree-test

By default, ``btree_test.v`` does only one iteration. This is quicker, and
satisfactory while you develop. But before you make a pull request or a
release, use:

.. code-block:: sh

   TIMES=10 make btree-test

or, better:

.. code-block:: sh

   TIMES=100 make btree-test

cli-test
--------

The CLI tests are shell scripts. Most of them test the ``vsql`` command. But
because they are shell scripts, they can also test other things. ``make
cli-test`` also runs the V tests in ``cmd/vsql-cli/``.

To run all of the CLI tests:

.. code-block:: sh

   make cli-test

To run one test, use its path without ``.sh``:

.. code-block:: sh

   make cmd/tests/in

Each shell file must return the exit code 0 (success). A script can make sure
that a command fails, as necessary (see `Assertions`_).

The server tests connect with ``psql``. If ``psql`` is not installed, they do
not run. But on CI (when ``CI`` is set), they fail.

When you write a CLI test:

1. Make sure that the file name ends with ``.sh``. Put a
   `shebang <https://en.wikipedia.org/wiki/Shebang_(Unix)>`_ on the first line.

2. Put ``set -e`` before all other commands. Then, if a command fails, the
   script stops and returns the exit code.

3. Use ``$VSQL`` for the location of the ``vsql`` command. Do not write the
   location of the binary in the script. Thus, you can test the same scripts
   with different versions of vsql.

Debugging
^^^^^^^^^

Change the ``set -e`` at the start of the file to ``set -ex``. Then the script
shows each command before it runs.

Temporary Files
^^^^^^^^^^^^^^^

Make temporary files in your tests as necessary. This prevents race conditions
and other errors from a state that is not consistent. To create a temporary
file, use this command (change the ``.vsql`` extension, if necessary):

.. code-block:: sh

   VSQL_FILE="$(mktemp).vsql" || exit 1

Assertions
^^^^^^^^^^

To make sure that a file contains a string (it does not have to be the full
line), use:

.. code-block:: sh

   grep -R 'CREATE TABLE "PUBLIC"."FOO"' $SQL_FILE

To make sure that a file does not contain a string, use ``grep -vR``.

To make sure that a command failed, use:

.. code-block:: sh

   (echo 'CREATE foo (bar INT);' | $VSQL in $VSQL_FILE) && exit 1 || true

``echo 'CREATE foo (bar INT);' | $VSQL in $VSQL_FILE`` is the command to test.

concurrency-test
----------------

``make concurrency-test`` runs the TPC-B benchmark (see :doc:`benchmark`) on
one file from 10 processes at the same time. It finds transactions that are
lost, applied two times, or partly applied when connections change the same
rows (see :doc:`transactions`):

1. ``vsql bench -suite tpc-b-setup`` creates the tables.
2. 10 ``vsql bench -suite tpc-b-oltp -isolation serializable`` run their
   transactions for 5 seconds at the same time.
3. ``vsql bench -suite tpc-b-check`` checks the balances. No transaction can
   fail, because ``SERIALIZABLE`` transactions run one after the other.
4. 10 ``vsql bench -suite tpc-b-oltp -isolation read-committed`` run for 5
   seconds at the same time.
5. ``vsql bench -suite tpc-b-check`` checks the balances again. A transaction
   that fails with a ``40001`` serialization failure (because a different
   transaction changes the same row) rolls back. Up to 90% of the
   transactions can fail.

Each check also makes sure that ``HISTORY`` has exactly one row for each
committed transaction. The test fails if a check fails. These variables
change the limits:

.. list-table::
  :header-rows: 1

  * - Variable
    - Meaning
    - Default

  * - ``CONNECTIONS``
    - The number of processes
    - 10

  * - ``DURATION``
    - The seconds of transactions
    - 5

  * - ``MAX_FAILURE_PERCENT``
    - The most failures that are permitted (step 5)
    - 90

For example:

.. code-block:: sh

   make concurrency-test CONNECTIONS=20 DURATION=60

embed-test
----------

``make embed-test`` tests the C that ``vsql precompile`` generates for embedded
SQL (see :doc:`embedded-sql-c`). ``make test`` runs it, or you can run it with:

.. code-block:: sh

   make embed-test

This precompiles ``libvsql/embed/test.sqc`` into ``libvsql/embed/test.c``
(which is not in git), compiles it with libvsql, and runs it. Like
`module-test`_, it compiles as C99 and as C++11, with ``-pedantic-errors
-Wall -Wextra -Werror``, and runs in the two ways. ``CHECK()`` shows the line
of each check that fails, and continues. If a check failed, the program exits
with 1.

examples-test
-------------

The ``examples/`` directory has simple programs. They show concepts and
features, and they are also a test suite.

To run all of the examples, use:

.. code-block:: sh

   make examples-test

To run one example, use its path without ``.v``:

.. code-block:: sh

   make examples/virtual-tables

``make examples-test`` builds all of the examples as one program
(``examples/all/main.v``, see ``scripts/all-examples.sh``). Thus, it builds
vsql only one time for them. Each example has a ``main()`` and an
``example()``. Their other top-level names must be different.

It also runs the C examples of the :doc:`C/C++ page <language-c>`,
:doc:`sql-client-modules` and :doc:`embedded-sql-c`, with
``make libvsql-example``, ``make module-example`` and ``make embed-example``.

libvsql-test
------------

libvsql is the SQL/CLI (Part 3) shared library for C programs (see
:doc:`sql-compliance-9075-3`). Its unit tests are near the V file that they
test. For example, the tests of ``libvsql/std_3_6_30_get_data.v`` are in
``libvsql/std_3_6_30_get_data_test.c``. ``libvsql/test.h`` has the helpers and
fixtures that they share (in ``libvsql/test.c``). ``make test`` runs the
tests, or you can run them with:

.. code-block:: sh

   make libvsql-test

This does these steps:

#. It builds the shared library (``bin/libvsql.so``, ``bin/libvsql.dylib`` on
   macOS or ``bin/libvsql.dll`` on Windows).
#. It runs ``scripts/check-libvsql-constants.vsh``. This makes sure that each
   ``#define SQL_...`` in ``libvsql/libvsql.h`` has a ``const sql_...`` with
   the same value in ``libvsql/*.v``, and the opposite.
#. It compiles ``libvsql/test.c`` and the ``libvsql/*_test.c`` files with the
   library into one program, and runs it.

``libvsql/first_call.c`` is a separate program, which runs many times, because
a process has only one first call. ``libvsql/load_thread.c`` is also a
separate program. It loads the library (which a process does one time) from a
thread that then exits.

Then ``make libvsql-coverage`` builds the library again with the coverage of
V (in ``bin/coverage/``). Then it runs the same tests and programs with that
library. Like ``make coverage``, it fails if the tests do not cover every line
of ``libvsql/``. ``make libvsql-coverage-uncovered`` shows each line that the
tests did not cover. The results are in ``coverage/libvsql.lcov``. It does not
run with ``COVERAGE=0``, or on Windows.

``.github/workflows/greeting-test.sh`` tests extensions (see :doc:`language-c`)
in the Release job of CI. It builds ``vsql`` and libvsql from the amalgamation
zip with ``EXTENSIONS=greeting.c``. Then the ``vsql`` command runs the function
and the virtual table of the extension, and ``libvsql/greeting_test.c`` runs
them with that libvsql. ``make libvsql-c-test`` does not include
``libvsql/greeting_test.c``, because its libvsql has no extension. Then the
script builds ``vsql`` without the extension, and the ``-extension`` option
loads it from a shared library.

``libvsql/extension_dynamic_test.c`` tests
``VSQLLoadExtension`` with shared libraries that the Makefile builds from
``libvsql/greeting.c`` and ``libvsql/failing_extension.c``.
``libvsql/extension_loader_test.v`` tests the extensions of a program that
opens its connections with ``vsql.open_database``, such as the ``vsql``
command. ``make libvsql-coverage`` also runs it.

The tests use `utest.h <https://github.com/sheredom/utest.h>`_
(``libvsql/utest.h``). Each test examines one case of a CLI routine. Its name
starts with the Subclause of the routine in ISO/IEC 9075-3 (such as
``6_30_get_data_null_needs_indicator`` for 6.30, GetData). A fixture gives each
test its own handles. Thus, the tests are independent:

.. list-table::
  :header-rows: 1

  * - Fixture
    - What it gives

  * - ``env``
    - An environment, and a connection that is not connected yet.

  * - ``db``
    - An environment, a connection to a new in-memory database, and a
      statement.

  * - ``row``
    - The same as ``db``, with a fetched row of different data types.

To add a test, use ``UTEST_F()`` (or ``UTEST()`` without a fixture). Use the
macros of the "Testing" section of ``libvsql.h`` (see :ref:`libvsql.h:Testing`).
A difference stops the test:

.. list-table::
  :header-rows: 1

  * - Macro
    - What it does

  * - ``VSQL_ASSERT_EXEC(stmt, states, sql, value, ...)``
    - Executes an SQL statement, and compares the SQLSTATE and the warnings.
      There is a value for each ``?``. In these tests, always use the full
      SQLSTATEs, not only the class.

  * - ``VSQL_ASSERT_ROWS(stmt, row, ...)``
    - Compares all of the remaining rows of a query.

  * - ``VSQL_ASSERT_NO_ROWS(stmt)``
    - Checks that a query has no more rows.

  * - ``VSQL_ASSERT_SUCCESS(call)``
    - Calls a routine, which must return ``SQL_SUCCESS``.

  * - ``VSQL_ASSERT_ERROR(call)``
    - Calls a routine, which must return ``SQL_ERROR``. There is one macro for
      each return code, such as ``VSQL_ASSERT_NO_DATA()``.

  * - ``VSQL_ASSERT_STATE(handle, state)``
    - Compares all of the SQLSTATEs of a handle. Use it immediately after the
      routine.

For example:

.. code-block:: c

   UTEST_F(db, 6_21_fetch_no_statement) {
     VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
     VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
   }

   UTEST_F(db, 6_19_exec_direct_insert) {
     SQLHSTMT stmt = utest_fixture->stmt;

     VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
     VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t (x) VALUES (?), (?)", "1", "2");
     VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t ORDER BY x");
     VSQL_ASSERT_ROWS(stmt, "X: 1", "X: 2");
     VSQL_ASSERT_EXEC(stmt, "42P01", "SELECT * FROM missing");
   }

``libvsql/test.h`` makes the macros of ``libvsql.h`` use utest.h. It defines
``VSQL_ASSERT_EQ()`` and ``VSQL_ASSERT_STREQ()``, which all of the others use,
before it includes ``libvsql.h``.

For other values, use the ``EXPECT_*()`` and ``ASSERT_*()`` macros of utest.h.
A failed ``EXPECT_*()`` shows its line and continues. Thus, the test shows all
of the failures. ``ASSERT_*()`` stops the test. Use it for a step that is
necessary for the remaining steps of the test.

The tests, ``libvsql/example.c`` and ``libvsql/libvsql.h`` must be C99. Thus,
they compile with ``-std=c99 -pedantic-errors -Wall -Wextra -Werror``.
``make examples-test`` runs the example of the :doc:`C/C++ page <language-c>`.
It also compiles ``libvsql/example.c`` as C++ (``-std=c++11``).

module-test
-----------

``make module-test`` tests the C that ``vsql module`` generates for an
SQL-client module (see :doc:`sql-client-modules`). ``make test`` runs it, or
you can run it with:

.. code-block:: sh

   make module-test

This compiles ``libvsql/module/test.mod`` into ``libvsql/module/test.h`` and
``libvsql/module/test.c`` (which are not in git). Then it compiles them with
``libvsql/module/test_main.c`` and libvsql, and runs the program. Like the
libvsql tests, it compiles as C99 and as C++11, with ``-pedantic-errors -Wall
-Wextra -Werror``, and runs in the two ways.

``libvsql/module/test.mod`` has a procedure for each statement that the tests
call. ``libvsql/module/test_main.c`` calls them in sequence. It uses
``EXPECT()`` to check the SQLSTATE that each procedure returns:

.. code-block:: c

   EXPECT(connect_default(sqlstate), "08002");

A failed ``EXPECT()`` shows its line and continues. If a check failed, the
program exits with 1. The connections and transactions of a module continue
from one call to the next. Thus, put a new test where the program is already in
the necessary state. The comments give the rule of ISO/IEC 9075-2 that each
part tests.

``test_module_compile()`` and ``test_module_errors()`` in
``vsql/module_test.v`` test the V code of the compiler (``vsql/std_2_13_*.v``).
Thus, `unit-test`_ covers it.

sql-test
--------

The SQL test suite has most of the functional tests. Usually, it is the only
test suite that you use when you add a feature or fix a bug in vsql.

To run all of the SQL tests, use:

.. code-block:: sh

   make sql-test

All of the tests are in the ``tests/`` directory. Each file has blocks of
statements. An empty line divides the blocks:

.. code-block:: sql

   SELECT 1 FROM t1;
   SELECT *
   FROM foo;
   -- COL1: 1
   -- error 42P01: no such table: ":memory:".PUBLIC.FOO
   
   SELECT 2 FROM t1;
   SELECT 3 FROM t1;
   -- COL1: 2
   -- COL1: 3

This shows two blocks. Each block gets a new database (no tables continue from
one block to the next). A block only puts together the statements that need
the same database. Thus, variations of the same thing can be in one block, as
the statements and then their output (as above).

These cases get their own block:

- A case that needs its own explanation (a ``-- #`` comment).
- A case that needs a database that the statements before it did not change.

The statements that all blocks need go in the setup (see
`Directive: setup`_). You can define the statements that only some blocks need
one time, and include them (see `Directive: define`_).

Each block runs in memory and in a database file, and passes only if the two
runs pass. Some blocks run in only one mode:

.. list-table::
  :header-rows: 1

  * - Block
    - Runs
    - Why

  * - In a file that ends with ``_explain.sql``
    - Only in memory
    - A plan is the same on disk.

  * - With the ``connection`` or ``fault`` directive
    - Only on disk
    - Connections cannot share a database in memory, and faults occur when
      vsql reads and writes the file.

The two modes use pages of 256 bytes. Thus, small tests also divide pages, and
put large values on many pages. Catalogs from ``create_catalog`` are always in
memory.

A PostgreSQL client sends the statements over TCP to the PostgreSQL server.
The test has the server in it, the same as an application (see :doc:`server`).
All of the tests share one server.

A PostgreSQL client cannot use some directives. Tests with ``types``, ``flags``, ``params``, ``fault``,
``disconnect``, ``create_catalog``, ``virtual_table``, ``extension``,
``external_function``, ``out``, ``in`` or ``clock`` use the database directly. When a test uses the
database directly, it also reads each value with the getters of a row (such as
``get_int``). These must give the same value.

A failure shows the run that failed, such as ``(on disk through server)``.

The test runs all of the SQL statements, and compares their results with the
comment immediately below them.

A statement can have many lines, but it must end with a ``;``.

An error has the form ``error SQLSTATE: message``.

Naming Test Files
^^^^^^^^^^^^^^^^^

The name of a test file tells what it tests. Thus, ``$TEST`` (see `Running
Specific Test Files`_) can run all of the tests of one part of the standard,
one extension, or one part of vsql. Each name starts with one of these
prefixes, and then a title in lower case:

.. list-table::
  :header-rows: 1

  * - Prefix
    - What it tests
    - Example

  * - ``std_PART_SUBCLAUSE_``
    - A Subclause of the SQL standard (see :doc:`standard-index`), with ``_``
      instead of each ``.``.
    - ``std_11_5_21_columns.sql`` tests the COLUMNS view (Part 11, 5.21).

  * - ``vNNN_`` or ``vNNN_NN_``
    - A vsql extension, by its Feature ID (see :doc:`sql-flagging`).
    - ``v302_01_ilike.sql`` tests V302-01.

  * - ``qNNN_``
    - A query optimization, by its group code (see
      :doc:`query-optimizations`).
    - ``q301_hash_join.sql`` tests Q301.

  * - ``impl_AREA_``
    - How vsql is implemented, where the standard does not tell.
    - ``impl_planner_primary_key_range.sql``

The ``AREA`` of an ``impl_`` file is one of these:

- ``storage`` (pages, the B-tree, the WAL and MVCC)
- ``planner`` (how a query finds its rows)
- ``api`` (the V API, such as virtual tables and custom functions)
- ``server``
- ``dump``
- ``catalog`` (catalogs as separate files)
- ``harness`` (the test runner)

A ``qNNN_`` file tests each rule of the optimization in the documentation. A
test of a case that uses the optimization runs the query with it. Then it runs
the query again after ``SET OPTIMIZATIONS DISABLE`` (see
:doc:`set-optimizations`). Thus, it shows how the optimization changes the plan
that runs. A test of a case that the rules do not include runs the query one
time, to show that vsql does not use the optimization.

The ``_explain.sql``
files have tests of more general plans, such as how optimizations operate
together.

Many files can have the same prefix with different titles. Thus, tests that
need a different setup are in different files (such as
``std_11_5_1_information_schema.sql`` and
``std_11_5_1_information_schema_transactions.sql``). The name of a file is the
Subclause that most of its tests are about. A test can also be in the files of
each Subclause that it tests.

A file that ends with ``_explain.sql`` has the tests of the plans of its
queries. The file without ``_explain`` has the tests of their results. For
example, ``std_2_7_10_inner_join.sql`` tests which rows an ``INNER JOIN``
returns. ``std_2_7_10_inner_join_explain.sql`` tests how vsql finds them (see
:doc:`explain`). A test that only shows that vsql can explain a query stays with
the results. The error of a statement that vsql cannot explain also stays
there.

``TEST=_explain`` runs only the tests of plans.

The default weights of ``ACTUAL_COST`` (see :doc:`explain` and
:doc:`set-costs`) are in ``vsql/cost_weights.v``. ``make calibrate-costs`` runs
``SET COSTS ALL TO CALIBRATED`` in memory. This runs queries on large tables,
and finds the weights that agree best with the time of each step.

It shows the weights, and the steps that take much more or less time than their
cost (from ``VSQL.LAST_CALIBRATION``). These steps do work that the cost does
not count yet. ``make calibrate-costs WRITE=1`` also updates ``vsql/cost_weights.v``. Run
it again after a change to the work that the cost counts, or to the speed of
the work.

The ``std_`` file of a Subclause also tests the behavior that the standard
lets the implementation decide (implementation-defined).

Each prefix ends with ``_``. Thus, ``TEST=std_11_5_1_`` does not also run
``std_11_5_14_check_constraints.sql``:

.. code-block:: sh

   # all of Part 11
   TEST=std_11_ make sql-test

   # the INFORMATION_SCHEMA Schema (5.1)
   TEST=std_11_5_1_ make sql-test

   # every vsql extension
   TEST=/v make sql-test

Comments
^^^^^^^^

The test compares ordinary comments with the output. To write a comment line
that the test ignores, start the line with ``-- #`` and a space:

.. code-block:: sql

   -- # This test adds some numbers.
   VALUES 1 + 2;
   -- COL1: 3

A line from a directive, not from the statement, starts with ``-- #`` and the
name of the directive, without a space: ``#flags``, ``#out`` and ``#params``
(see `Directive: flags`_, `Directive: out`_ and `Directive: params`_). The
remaining text of the line is the output of that directive, which has its own
format. This keeps them separate from the rows. A row starts with the name of a
column, and a column can have any name.

The location of comment lines is not important. But, by convention, put a
comment about a statement immediately before it (with no empty line). Put an
empty line after a comment about the full file or about the blocks below it:

.. code-block:: sql

   -- # The following tests are arithmetic.

   VALUES 1 + 2;
   -- COL1: 3
   -- # Multiplication is before addition.
   VALUES 2 + 3 * 4;
   -- COL1: 14

Unicode and Whitespace Characters
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

You can put Unicode characters in tests as usual characters:

.. code-block:: sql

   VALUES '✌️';
   -- That's a peace sign (or the logo for V) if the character cannot be read.

But some editors and IDEs change whitespace. Thus, you can use ``<U+####>`` as
a placeholder for a Unicode code point:

.. code-block:: sql

   VALUES<U+0009>'hi';
   -- U+0009 is a horizontal tab, equal to \t in most languages.

The test runner replaces it with the correct character before the test runs.

This works only in SQL tests.

Debugging Tests
^^^^^^^^^^^^^^^

Verbose Output
**************

By default, the tests show information only when a test fails. At the end, a
summary of the SQL tests shows the location of each failed block:

.. code-block:: text

   SQL tests: 57412 statements, 48210 assertions, 1 failed, 52.31 seconds
     FAILED tests/std_2_6_30_arithmetic.sql:3 (in memory through server, on disk through server)

V shows a "Summary for running V tests" line. This line counts all of the SQL
tests as one V test, ``test_all``. Thus, look at the summary of the SQL tests
to see which tests failed.

.. list-table::
  :header-rows: 1

  * - Count
    - Meaning

  * - Statements
    - All of the statements that ran, in each mode. This includes each run of
      the setup or of an include.

  * - Assertions
    - All of the ``--`` lines that the test compared with the output, in each
      mode.

  * - Seconds
    - The time of the tests, without the build.

CI shows the same counts (but not the time) in the "Stats for nerds" status of
each commit, from the Linux x86-64 job. The status also has the number of
rules in the standard index (see :doc:`standard-index`), and the supported
mandatory and optional features (see :doc:`sql-compliance`).

For some problems (such as a crash), you can get more output. Set the
environment variable ``$VERBOSE`` to a value that is not empty, such as:

.. code-block:: sh

   VERBOSE=1 make sql-test

Running Tests at the Same Time
******************************

The SQL tests run in many processes at the same time, one for each CPU.
``$SQL_TEST_JOBS`` sets the number of processes. ``1`` runs all of the tests
in one process:

.. code-block:: sh

   SQL_TEST_JOBS=1 make sql-test

The tests use processes, not threads. The garbage collector of V makes
threads wait for each other each time that they allocate memory. With
``$VERBOSE`` or ``$TEST``, the tests always run in one process, in sequence.
Thus, the output is not mixed.

Running In Memory, On Disk or Without the Server
************************************************

Each test runs in memory and on disk. To run only one of them, set ``$MEMORY``
or ``$FILE`` to ``0``. With ``SERVER=0``, each test uses the database directly,
not through the server:

.. code-block:: sh

   # only run tests on disk
   MEMORY=0 make sql-test

   # only run tests in memory
   FILE=0 make sql-test

   # don't run tests through the server
   SERVER=0 make sql-test

Tests that use the ``connection`` or ``fault`` directive run only on disk.
Thus, ``FILE=0`` skips them. You can use these variables together with
``$TEST`` (see below).

Running Specific Test Files
***************************

To debug one SQL test file, or to get quicker iterations, use the ``$TEST``
environment variable:

.. code-block:: sh

   # only run tests/std_2_17_1_transaction.sql
   TEST=std_2_17_1_transaction make sql-test

Running Specific Tests
**********************

To run only one test, add the line number from the output. This is the line of
the last expected output.

For example, the output of a failed test can be:

.. code-block:: text

       Left value:
         at tests/std_2_7_6_subquery.sql:32 (in memory):
   X: 123 Y: hello
       Right value:
         at tests/std_2_7_6_subquery.sql:32 (in memory):
   error 42703: no such column: Y

To run this test again, use:

.. code-block:: sh

   TEST=subquery:32 make sql-test

Coverage
^^^^^^^^

``make sql-test`` and ``make unit-test`` each show how many lines of ``vsql/``
they run:

.. code-block:: text

   SQL test coverage: 87.22% (3379 of 3874 lines, run "make sql-test-uncovered" to see the rest)
   Unit test coverage: 64.59% (4811 of 7449 lines, run "make unit-test-uncovered" to see the rest)

Together, they must cover all lines. ``make coverage`` runs the two suites. It
fails if a line is not covered by one of them. ``make all-test`` (which
``make test`` runs) checks the same thing, from one run of all of the tests.

These are all of the lines that V measures. The coverage of V does not measure
some statements. Examples are a function call on its own line (also one that
ends in ``!``), an ``if`` condition, or an assignment to a map key.

``make coverage-uncovered`` shows each line that the last ``make coverage`` did
not cover. ``make sql-test-uncovered`` and ``make unit-test-uncovered`` do the
same for one suite:

.. code-block:: text

   vsql/table.v:73: mut names := []string{}
   vsql/table.v:78: return names

The same results are in ``coverage/vsql.lcov`` (and ``coverage/sql.lcov`` and
``coverage/unit.lcov`` for each suite). Any LCOV viewer can open them (such as
the "Coverage Gutters" extension for VS Code). When only some of the SQL tests
run (such as with ``$TEST``, ``$MEMORY`` or ``$FILE``), ``make coverage`` does
not require that the tests cover all lines.

The unit tests (see `unit-test`_) test the code that SQL cannot get to (such as
the V API, the server, or a check for a condition that cannot occur). A panic
stops the process. Thus, ``run_in_child()`` runs it in a child process and
checks the message. The coverage of the child still counts, because the child
writes it when the process exits. The coverage build compiles with
``-d coverage``, so that the code knows about it (see ``crash_point()``, which
exits without writing the coverage if not).

The helpers that the SQL tests and the unit tests share (such as
``run_in_child()`` and the PostgreSQL client of the tests) are in
``vsql/testing_d_vsqltest.v``. V compiles each ``_test.v`` file separately.
Thus, the helpers cannot be in one of them. V compiles that file only with
``-d vsqltest`` (see ``VSQL_TEST_OPTIONS`` in the Makefile), and the coverage
does not count it.

``make test`` runs ``make all-test``, and the ORM tests with ``make
vorm-test``. Thus, CI also shows the coverage (in the log and the summary of
the run).

The coverage makes the tests a few seconds slower. To stop it, set
``$COVERAGE`` to ``0``:

.. code-block:: sh

   COVERAGE=0 make sql-test
   COVERAGE=0 make unit-test
   COVERAGE=0 make vorm-test

When the coverage is off, ``make vorm-test`` does not require 100% coverage of
``vorm/``.

Using Different V Versions
^^^^^^^^^^^^^^^^^^^^^^^^^^

Sometimes changes to the V language break tests, or cause other problems on
newer versions. The ``oldv`` tool of V can compile a different version of
``v`` for the tests. To run the tests with a different version of V, use:

.. code-block:: sh

   OLDV=a853af2 make sql-test

You can use any commit or tag for ``OLDV``. All of the tags are on
`the tags page of V <https://github.com/vlang/v/tags>`_.

``OLDV`` also works with the other suites that are V tests: ``all-test``,
``btree-test``, ``unit-test`` and ``vorm-test``.

Directive: clock
^^^^^^^^^^^^^^^^

All tests have the same time, 2022-07-04 09:05:03.120056 UTC, in the time zone
+05:00. A ``clock`` directive changes the time zone of the current connection,
such as ``/* clock -05:00 */``. ``/* clock real */`` uses the real time and
time zone (thus, the output cannot show them):

.. code-block:: sql

   /* clock -05:00 */
   VALUES CURRENT_TIME;
   -- COL1: 04:05:03-0500

``/* clock tick */`` starts at the same time, but the time increases by one
second each time that vsql reads the clock. Each statement reads it when it
starts (for its statement timestamp). Thus, the next statement has a later
time:

.. code-block:: sql

   /* clock tick */
   VALUES CURRENT_TIME = CURRENT_TIME;
   VALUES CURRENT_TIME;
   -- COL1: TRUE
   -- COL1: 14:05:04+0500

A test with ``clock`` does not run through the server.

Directive: connection
^^^^^^^^^^^^^^^^^^^^^

A test can use more than one connection (such as to test transactions). The
``connection`` directive opens a connection by name, or uses a connection that
is already open again:

.. code-block:: sql

   /* connection 1 */
   START TRANSACTION;
   /* connection 2 */
   START TRANSACTION;
   -- 1: msg: START TRANSACTION
   -- 2: msg: START TRANSACTION

The connections exist only for the duration of the test. The first time that
a test uses a connection name, a new connection opens. After that, the name
refers to the same connection.

The statements still run one at a time, in sequence. The output of each
statement starts with the name of its connection.

A connection name can be any single word, such as a number.

The named connections share the database file ``test.vsql``. This file is not
the database of the default connection. Thus, a statement before the first
``connection`` directive uses a different database. Put the ``connection``
directive before the first statement of the test. The test runner does not
check this. The default connection has no name, thus its output has no prefix.

Directive: create_catalog
^^^^^^^^^^^^^^^^^^^^^^^^^

If a test uses more than one catalog, use the ``create_catalog`` directive:

.. code-block:: sql

   /* create_catalog FOO */
   CREATE TABLE foo.public.bar (baz INTEGER);
   EXPLAIN SELECT * FROM foo.public.bar;
   -- msg: CREATE TABLE 1
   -- STEP: 1 DESCRIPTION: Read all of BAR
   -- STEP: 2 DESCRIPTION: Calculate BAZ from step 1

Directive: define
^^^^^^^^^^^^^^^^^

``/* define name */`` at the start of a block gives a name to its statements.
Then a different block can run them with an include (see
`Directive: include`_). The block is not a test. Thus, it can have only
statements (and includes), not an expected output or other directives:

.. code-block:: sql

   /* define required */
   CREATE TABLE required (x INT NOT NULL);

   /* include required */
   INSERT INTO required (x) VALUES (NULL);
   -- error 23502: violates non-null constraint: column X

A define must be before each block that includes it. One or more blocks must
include it.

Directive: disconnect
^^^^^^^^^^^^^^^^^^^^^

A ``disconnect`` directive closes a connection, but does not roll back its
transaction. This is the same as a process that stopped:

.. code-block:: sql

   /* connection 1 */
   CREATE TABLE t (x INT);
   START TRANSACTION;
   INSERT INTO t (x) VALUES (1);
   /* disconnect 1 */
   /* connection 2 */
   SELECT * FROM t;

If a connection cannot open (for example, because of a fault), the error is in
the output, after the name of the connection. The current connection does not
change.

Directive: extensions
^^^^^^^^^^^^^^^^^^^^^

A test can use only standard SQL. Thus, the tests show how to write SQL that
operates on other databases. You must put the Feature ID of each language
element that only vsql has (see :doc:`sql-flagging`) in an
``/* extensions */`` directive. One or more statements in the test must use
each Feature ID in the list:

.. code-block:: sql

   /* extensions V001-01 */
   EXPLAIN VALUES 1;
   -- STEP: 1 DESCRIPTION: VALUES (COL1 INTEGER) = ROW(1)

A test fails if it uses an extension that is not in the list. It also fails if
it does not use an extension in the list.

The setup (see `Directive: setup`_) cannot use extensions. The statements of a
define (see `Directive: define`_) also cannot use them. Thus, write
``DROP TABLE t RESTRICT``, not ``DROP TABLE t``.

Directive: fault
^^^^^^^^^^^^^^^^

A ``fault`` directive makes an operation fail the next time that vsql gets to
it. Thus, you can test the code that handles the error:

.. code-block:: sql

   CREATE TABLE t (x INT);
   /* fault wal_write */
   INSERT INTO t (x) VALUES (1);
   SELECT * FROM t;
   -- msg: CREATE TABLE 1
   -- error 58030: wal_write failed (fault injected by test)

A number after the name makes it fail the nth time instead, such as
``/* fault lock_shared 2 */``.

The C tests of libvsql cannot use a directive. Thus, they call
``vsql_arm_fault("wal_write", 1)`` (declared in ``libvsql/test.h``).

The faults are:

.. list-table::
   :header-rows: 1

   * - Fault
     - What fails

   * - ``accept``
     - A server accepts a client. A test with a ``fault`` does not run through
       the server. Thus, only the server tests in ``vsql/server_test.v`` use
       it.

   * - ``calibration_size``
     - ``SET COSTS ... TO CALIBRATED`` makes small tables and runs each query
       one time, so that it is fast enough for a test. The time of each step
       is its cost with the default weights. Thus, the weights are always the
       same. This is not an error.

   * - ``calibration_time``
     - ``SET COSTS ... TO CALIBRATED`` finds no step that is sufficiently long
       to measure. Thus, it cannot find the weights.

   * - ``checkpoint``
     - The copy of a committed statement from the write-ahead log into the
       database file (also during recovery).

   * - ``checkpoint_sync``
     - The sync of the database file before vsql sets the tail of a large
       statement to zero.

   * - ``constraint_index``
     - A new table does not get the indexes of its constraints, like a table
       from an older version of vsql. This is not an error.

   * - ``create_file``
     - The creation of a new database file.

   * - ``empty_leaf``
     - vsql keeps a leaf page of the B-tree that has no objects, like vsql
       before v1.7.18. This is not an error.

   * - ``isolation_end``
     - The end of the isolation block of an operation on the file. This
       removes the rows that were deleted outside of a transaction.

   * - ``isolation_lock``
     - The lock of the isolation file, for a ``SERIALIZABLE`` transaction or
       to commit changes.

   * - ``isolation_start``
     - The start of the isolation block of an operation on the file.

   * - ``lazy_schema``
     - vsql reads a view, or the indexes of a table, when a statement first
       needs them.

   * - ``lock``
     - The lock of the database file, to write to it.

   * - ``lock_shared``
     - The lock of the database file, to read it.

   * - ``open``
     - vsql opens the database file.

   * - ``read_header``
     - vsql reads the header of the database file.

   * - ``read_page``
     - vsql reads a page from the database file.

   * - ``recover``
     - The copy of a statement that stayed in the write-ahead log into the
       database file.

   * - ``remove_log``
     - vsql removes the write-ahead log when the last connection to the
       database file closes.

   * - ``session_shared``
     - vsql changes the session lock back to shared, after it recovers the
       transactions of a connection that stopped.

   * - ``vacuum_short_write``
     - The file takes only part of a page or the header of ``VACUUM INTO``.

   * - ``vacuum_timeout``
     - The time of ``VACUUM INTO`` ends after it writes the temporary file,
       before it gives the file its name.

   * - ``wal_bad_header``
     - The header of the write-ahead log has the wrong checksum.

   * - ``wal_bad_magic``
     - The write-ahead log does not start with its magic number.

   * - ``wal_corrupt_frame``
     - The commit frame in the write-ahead log has the wrong checksum.

   * - ``wal_torn_frame``
     - vsql writes only half of the commit frame to the write-ahead log.

   * - ``wal_unknown_frame``
     - The write-ahead log has a frame of an unknown type.

   * - ``wal_write``
     - vsql writes a statement to the write-ahead log, before the commit.

   * - ``write_version``
     - The file needs a newer version of vsql to change it.

Each fault is a ``fault_point()`` or ``fault_reached()`` call in the code (see
``vsql/fault.v``). A test with a fault runs only on disk.

Directive: flags
^^^^^^^^^^^^^^^^

Use the ``/* flags */`` directive to show the features outside of Core SQL that
each statement uses (see :doc:`sql-flagging`):

.. code-block:: sql

   /* flags */
   SELECT DISTINCT COUNT(DISTINCT x) FROM t;
   -- #flags F801
   -- COL1: 1

Each feature that vsql can flag (also the vsql extensions) must be in the flags
of one or more tests with ``/* flags */``. If not, the SQL tests fail. A feature
that a test uses without the directive does not count.

Directive: fs
^^^^^^^^^^^^^

The file functions (see :doc:`functions-file`) can use only the files that a
test gives them with ``fs``. The access and then the path follow it:

.. list-table::
  :header-rows: 1

  * - Access
    - The same as this option of ``vsql cli``

  * - ``read_only``
    - ``-fs-read-only``

  * - ``write_only``
    - ``-fs-write-only``

  * - ``read_write``
    - ``-fs-read-write``

The path is in the directory of the test. This directory is empty at the start,
and the test runner removes it after the test. A path that ends with ``/`` is a
directory, which the test creates:

.. code-block:: sql

   /* fs read_write data/ */
   /* fs read_only data/:/r */
   VALUES WRITE_FILE('/data/a.txt', 'a');
   VALUES READ_FILE('/r/a.txt');
   -- COL1: 1
   -- COL1: a

A test can have more than one ``fs``. The files are available to each
connection of the test, in memory and on disk, and through the server.

Directive: generate
^^^^^^^^^^^^^^^^^^^

A ``generate`` directive makes a table with many rows, such as for a test of a
plan (see `Naming Test Files`_). It gives the name of the table, the number of
rows, and then each column:

.. code-block:: sql

   /* setup */
   /* generate orders 10000: id serial primary key, customer_id range 1 100 index, amount range 0 1000 nulls 10, status skew 90, note text 200 */

Each column is a name, a type of value, and then options. The column is an
``INTEGER``, but a ``text`` column is a ``CHARACTER VARYING``. These are the
types of value:

.. list-table::
  :header-rows: 1

  * - Type
    - Values

  * - ``serial``
    - 1, 2, 3 and so on, in the sequence of the rows.

  * - ``unique``
    - Each number from 1 to the number of rows, one time, but not in the
      sequence of the rows.

  * - ``range A B``
    - A number from ``A`` to ``B``.

  * - ``skew P``
    - 1 in approximately ``P`` percent of the rows. In the other rows, a number
      from 2 to the number of rows plus one.

  * - ``text N``
    - ``N`` characters, with the number of the row at the end. Thus, each
      value is different.

These are the options:

.. list-table::
  :header-rows: 1

  * - Option
    - What it does

  * - ``nulls P``
    - Approximately ``P`` percent of the values are ``NULL``.

  * - ``primary key``
    - The column is the ``PRIMARY KEY``.

  * - ``index``
    - An index of only that column, with the name ``TABLE_COLUMN``.

The values are not random. Thus, they are the same each time. The directive can
be in the setup, in a define (see `Directive: define`_) or in a test. The test
does not check its output, and it can use vsql extensions without the
``extensions`` directive. A table can have 0 rows.

Directive: in
^^^^^^^^^^^^^

The ``in`` directive replaces the database with a new database. It loads the
last dump (see `Directive: out`_) into it, the same as ``vsql in``. The output
has only the errors from the load of the dump. The statements after it use the
restored database. Thus, they can make sure that it is the same:

.. code-block:: sql

   CREATE TABLE t (x INT);
   INSERT INTO t (x) VALUES (1);
   /* out */
   /* in */
   SELECT * FROM t;
   -- msg: CREATE TABLE 1
   -- msg: INSERT 1
   -- #out CREATE TABLE "PUBLIC"."T" (
   -- #out   "X" INTEGER
   -- #out );
   -- #out INSERT INTO "PUBLIC"."T" ("X") VALUES (1);
   -- X: 1

You cannot use ``out`` and ``in`` with the ``connection`` directive.

Directive: include
^^^^^^^^^^^^^^^^^^

``/* include name ... */`` runs the statements of each define (see
`Directive: define`_), in the sequence of the list, at the location of the
directive in the block. Like the setup, the test does not check their output,
and the test fails if one of them fails. An include can be at any location in a
block, such as to put a table back in its initial state:

.. code-block:: sql

   /* define t */
   CREATE TABLE t (x INT);
   INSERT INTO t (x) VALUES (1);

   /* include t */
   DELETE FROM t;
   DROP TABLE t RESTRICT;
   /* include t */
   SELECT * FROM t;
   -- msg: DELETE 1
   -- msg: DROP TABLE 1
   -- X: 1

Directive: out
^^^^^^^^^^^^^^

The ``out`` directive dumps the database, the same as ``vsql out`` (see
:doc:`cli-out`). Each line of the dump is in the output, after ``#out``. The
``in`` directive loads the last dump into a new database (see
`Directive: in`_).

Directive: page_size
^^^^^^^^^^^^^^^^^^^^

All databases in a test have pages of 256 bytes. Thus, vsql divides even a
small number of rows across many pages (see ``sql_test_options`` in
``vsql/testing_d_vsqltest.v``). Some tests need a specified layout of their
rows in the pages, such as a page that vsql divides at a known point. Such a
test must give the necessary page size with a ``page_size`` directive. Then it
still tests the same thing if the default changes:

.. code-block:: sql

   /* page_size 256 */
   /* connection 1 */
   CREATE TABLE t (id INT, x INT);
   INSERT INTO t (id, x) VALUES (1, 0), (2, 0);

It applies to each database that the test opens, in memory and on disk, and
through the server. (A file keeps the page size that it had when vsql created
it.)

Directive: params
^^^^^^^^^^^^^^^^^

``/* params value ... */`` sets the values of the dynamic parameters (each
``?``), in sequence. The statements after it use them, until the next
``params`` or the end of the test. Each statement that has a ``?`` with a value
also shows the statement with each value instead of its ``?``. Thus, you can
check the values:

.. code-block:: sql

   /* setup */
   CREATE TABLE t1 (x FLOAT, y VARCHAR(10));

   INSERT INTO t1 (x) VALUES (?);
   -- error 42P02: parameter does not exist: ?1

   /* params 2 'a' */
   INSERT INTO t1 (x, y) VALUES (?, ?);
   /* params 3 */
   UPDATE t1 SET x = x + ?;
   SELECT * FROM t1;
   -- #params INSERT INTO t1 (x, y) VALUES (2.0e0, 'a')
   -- msg: INSERT 1
   -- #params UPDATE t1 SET x = x + 3.0e0
   -- msg: UPDATE 1
   -- X: 5e0 Y: a

Each value is one of these:

- A number, such as ``123``, which is a ``DOUBLE PRECISION``.
- A string, such as ``'it''s'``.
- ``NULL`` and then its type, such as ``NULL BOOLEAN``.

``/* params */`` without values removes all of the values.

Directive: postgresql
^^^^^^^^^^^^^^^^^^^^^

The server registers functions and tables for PostgreSQL clients (such
as ``version()`` and ``pg_class``). A test gets them only with the
``postgresql`` directive. Thus, the test has them when it runs through the
server, and when it does not:

.. code-block:: sql

   /* postgresql */
   SELECT datname = current_database() FROM pg_database;
   -- COL1: TRUE

Directive: setup
^^^^^^^^^^^^^^^^

A ``/* setup */`` block runs before each block of statements in the file.
Thus, it can be only before the first block:

.. code-block:: sql

   /* setup */
   CREATE TABLE t1 (x FLOAT);
   INSERT INTO t1 (x) VALUES (0);

   SELECT 1 FROM t1;
   -- COL1: 1

   UPDATE t1 SET x = 2;
   -- msg: UPDATE 1

The test does not check the output of the setup, and the test fails if one of
its statements fails. You can define the statements that only some of the
blocks need (see `Directive: define`_).

Directive: types
^^^^^^^^^^^^^^^^

Use the ``/* types */`` directive to show the type of each value in the output.
Use it to make sure that literals or expressions have the expected type:

.. code-block:: sql

   /* types */
   VALUES ROW(2 + 3 * 5, (2 + 3) * 5);
   -- COL1: 17 (INTEGER) COL2: 25 (INTEGER)

Directive: virtual_table
^^^^^^^^^^^^^^^^^^^^^^^^

A ``virtual_table`` directive registers a virtual table (see
:ref:`language-v:Virtual Tables`) on the current connection. It is a
``CREATE VIRTUAL TABLE``, and then ``AS`` and a query for its rows:

.. code-block:: sql

   /* virtual_table CREATE VIRTUAL TABLE fruits (id INT, name VARCHAR(10)) AS VALUES ROW(1, 'kiwi'), ROW(2, 'pear') */
   SELECT * FROM fruits;
   -- ID: 1 NAME: kiwi
   -- ID: 2 NAME: pear

The query runs when the directive registers the virtual table. If the
registration fails, the error is in the output.

Directive: extension
^^^^^^^^^^^^^^^^^^^^

An ``extension`` directive adds an extension to the current connection (see
:doc:`show-extensions`). It is the name of the extension and its state, and then
optionally its version and its description. The state is ``disabled``,
``enabled`` (on this connection only) or ``enabled_on_connection`` (on each
connection when it starts):

.. code-block:: sql

   /* extension greeting enabled_on_connection 1.2.3 Says hello */
   SHOW EXTENSIONS;
   -- NAME: greeting VERSION: 1.2.3 DESCRIPTION: Says hello IS_ENABLED: YES IS_ENABLED_ON_CONNECTION: YES LINKAGE: STATIC

``SET EXTENSIONS`` enables the extension, and then the connection has the
function ``NAME()`` (which returns the name) and the virtual table
``NAME_table``. An extension with the name ``failing`` fails, one with the name
``nested`` runs statements, and one with the name ``basic`` has no code.

A ``dynamic_extension`` directive is the same, but the ``LINKAGE`` of the
extension is ``DYNAMIC``.

Directive: external_function
^^^^^^^^^^^^^^^^^^^^^^^^^^^^

An ``external_function`` directive registers a function from a
``CREATE FUNCTION`` (the same as ``VSQLCreateFunction`` in
:doc:`libvsql.h`) on the current connection. The function can return an
``INTEGER``, which is the number of its arguments that are ``NULL``. Thus, a
test can see if vsql called it:

.. code-block:: sql

   /* external_function CREATE FUNCTION count_nulls(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL RETURNS NULL ON NULL INPUT EXTERNAL */
   VALUES ROW(count_nulls(1), count_nulls(CAST(NULL AS INTEGER)));
   -- COL1: 0 COL2: NULL

It can also return a ``CHARACTER VARYING``, which has each of its arguments in
square brackets. Thus, a test can see the values that the function gets:

.. code-block:: sql

   /* external_function CREATE FUNCTION show_args(x CHARACTER(3), y INTEGER) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
   VALUES show_args('a', 12);
   -- COL1: [a  ][12]

Or it ``RETURNS`` a large object ``AS LOCATOR``. Then the function returns its
first argument as the locator. The first argument must be a locator or an
``INTEGER``:

.. code-block:: sql

   /* external_function CREATE FUNCTION same(x CLOB AS LOCATOR) RETURNS CLOB AS LOCATOR LANGUAGE C NO SQL EXTERNAL */
   VALUES same('abc');
   -- COL1: abc

If the registration fails, the error is in the output.

unit-test
---------

``make unit-test`` runs the V tests in ``vsql/`` (the ``vsql/*_test.v``
files). It does not run ``vsql/btree_test.v`` (see `btree-test`_) and
``vsql/sql_test.v`` (see `sql-test`_), which have their own targets. The unit
tests examine what the SQL tests cannot get to. There is a file for each area,
such as the server (``server_test.v``), modules and embedded SQL
(``module_test.v``), dumps (``dump_test.v``) and the isolation levels
(``isolation_test.v``). ``api_test.v`` has the remaining parts of the V API.
``make test`` runs them, or you can run them with:

.. code-block:: sh

   make unit-test

When possible, write an SQL test. A unit test is for something that SQL cannot
show, such as:

- The exact bytes that vsql writes (``vsql/bytes_test.v``).
- A ``Row`` that does not agree with its table (``vsql/row_test.v``).
- A database that closes and opens again, or many connections at the same time
  (``vsql/connection_test.v``).

To run one file, use this command (``-d vsqltest`` adds the helpers that the
tests share, see `Coverage`_):

.. code-block:: sh

   v -enable-globals -d vsqltest test vsql/row_test.v

Like ``make sql-test``, it shows how many lines of ``vsql/`` the unit tests
cover. The SQL tests or the unit tests must cover all lines (see `Coverage`_).

vorm-test
---------

``vorm/vorm_test.v`` tests the ORM driver (see :doc:`v-orm`) with the
``sql db { ... }`` syntax of V. ``make test`` runs it, or you can run it with:

.. code-block:: sh

   make vorm-test

Like ``make sql-test``, it also shows how many lines of ``vorm/`` it covers
(see `Coverage`_). ``make vorm-test-uncovered`` shows each line that it did not
cover.

The tests must cover all lines of ``vorm/``. If not, ``make vorm-test`` fails
(unless ``$COVERAGE`` is ``0``).

zig-example
-----------

``make zig-example`` runs ``libvsql/example.zig`` (see :doc:`language-zig`)
with libvsql. It makes ``libvsql.zig`` from ``libvsql.h`` with ``zig
translate-c``. The two files are in ``bin/zig-example/``. ``ZIG`` is the
``zig`` command to use:

.. code-block:: sh

   make zig-example ZIG=~/zig-aarch64-macos-0.17.1/zig

Continuous Integration
----------------------

CI (``.github/workflows/ci.yml``) runs on each pull request and tag, on Linux,
macOS and Windows. Each OS runs on x86-64 and ARM64, with V master:

- **Each job** builds the release binary and runs some statements with it
  (``.github/workflows/hello-test.sh``). Then it runs ``make test`` (``make -k
  test`` on Windows). If V master does not build on a job, the job uses an
  earlier commit that builds (see ``.github/workflows/setup-v.sh``).
- **Linux** (x86-64) also runs the checks that are the same on all OSes (see
  the table below).
- **Windows** on ARM64 builds V and all other parts with the native toolchain
  of llvm-mingw.

.. list-table::
  :header-rows: 1

  * - Check
    - What it does

  * - ``make fmt-verify``
    - The V code is formatted with ``make fmt``.

  * - ``make c-fmt-verify``
    - The C code is formatted with ``make c-fmt``.

  * - ``make check-standard-index``
    - See :doc:`standard-index`.

  * - ``make check-function-index``
    - The function tables of ``docs/functions-index.rst`` agree with the
      function pages.

  * - ``make check-docs-links``
    - Each link to the documentation goes to a page and heading that exist.

  * - ``make check-vernacular``
    - See :ref:`contributing:Comments`.

  * - ``make clean-docs docs``
    - Warnings are errors, and the generated pages must not change.

  * - ``make app-test``
    - See `app-test`_.

  * - ``make zig-example``
    - With the Zig release that the example is for.

The binaries (``bin/vsql`` and the library) always come from the amalgamation,
on your computer and on CI (``make amalgamation``, see the Makefile and
``scripts/amalgamation.sh``). V only generates the C. Thus, the tested binaries
are built the same way as the released binaries. V still builds the V tests
(such as ``make sql-test`` and ``make unit-test``).

The Linux x86-64 job also generates the C for every OS and architecture (``make
amalgamation-all``). When all jobs pass, the release job merges it into
``vsql.c`` and ``libvsql.c`` (see ``scripts/amalgamation-merge.py``). Then it
runs `amalgamation-test`_ on it, on Linux x86-64, and puts it in a zip.

Sometimes GitHub has no runner for a macOS job. The release then has the
amalgamation, but CI did not test it on that architecture. If a job starts and then fails, the release has no
amalgamation (see ``.github/workflows/amalgamation-ready.sh``).
