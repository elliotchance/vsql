Testing
=======

.. contents::

vsql is tested in a variety of ways, but most functional tests are SQL files
(see `sql-test`_). Each section below is a test suite, named after the
``make`` target that runs it.

``make test`` runs all of them except ``app-test``, since the app isn't needed
for the database itself (and its tests need Python and a browser),
``zig-example``, since it needs Zig, and ``amalgamation-test``, which CI runs at the end on the released amalgamation. See
`Continuous Integration`_ for what CI runs on each platform.

The V tests in ``vsql/`` are optimized like the binaries that are released,
with the ``CFLAGS`` for the C compiler (``-O2``), but without ``-prod``, since
it removes every ``assert``. ``TEST_OPTIMIZE=`` builds them with V's default C
compiler instead, which is quicker to build but slower to run (see
:doc:`contributing` for which one CI uses on each platform). The other tests
are always built with V's default C compiler. Each program that has vsql takes
time to build, so ``make test`` builds as few of them as it can: `all-test`_
runs `btree-test`_, `sql-test`_ and `unit-test`_ from one build, and
`examples-test`_ builds all of the examples as one program.

all-test
--------

``make all-test`` runs all of the V tests in ``vsql/`` (``vsql/*_test.v``: the
SQL, unit and B-tree tests) as one program, so vsql is only built once for
them. ``scripts/all-tests.sh`` puts them in ``vsql/all_test.v`` (which isn't
committed). The test files can't have the same names as each other at the top
level, and a test that runs itself in another process does it from
``testsuite_begin`` (see ``vsql/sql_test.v`` and ``vsql/storage_test.v``), so
that nothing else runs in that process.

Like ``make coverage``, it fails unless the tests cover every line of
``vsql/`` (see Coverage in `sql-test`_). ``make test`` runs it rather than
``make sql-test``, ``make unit-test``, ``make btree-test`` and ``make
coverage``, which each build vsql on their own, and are best for running one of
them.

amalgamation-test
-----------------

The amalgamation is the C for vsql and libvsql (``vsql.c`` and ``libvsql.c``)
that the release has, so that they can be built without V (see
``scripts/amalgamation.sh``). Most of the tests can't run on it, since V builds
them from the source (such as ``sql-test``), so it has its own test suite,
which only needs the binaries and the library built from it:

.. code-block:: sh

   make amalgamation-test

It runs ``make amalgamation`` first, which makes ``amalgamation/`` for the
current OS and architecture, and builds ``bin/vsql`` and the library from it
with its own ``Makefile``, like a user without V would. Then it runs:

- ``.github/workflows/hello-test.sh``, which creates a database file, writes a
  row to it and reads it back in another process.
- ``cli-test``, which covers files (creating, updating, locking, read-only
  and crash recovery), importing and exporting, and the server with clients
  connecting to it, including ``psql``.
- ``libvsql-c-test`` (``libvsql-test`` without the check of the constants,
  which needs V), ``libvsql-example``, ``module-test`` and ``embed-test``, for
  libvsql.
- ``make example`` in ``amalgamation/``, which builds and runs its
  ``example.c``.

CI runs it once, at the end (see `Continuous Integration`_), after the
amalgamation of every OS and architecture is merged into ``amalgamation/``.
Once it passes, ``amalgamation/`` is what's zipped for the release.

app-test
--------

The tests for ``vsql app`` (see :doc:`app`, the app is the ``app/`` module)
use the page in a headless Chromium like a user would, with
`Playwright <https://playwright.dev/python/>`_ and pytest. They are in
``app/tests/``, with a file for each feature (such as ``test_tabs.py``), so a
new feature gets its own file:

- ``conftest.py`` has the fixtures to create a file (with ``vsql in``) and
  start ``vsql app`` on it. Each test starts its own app on a free port. The
  ``ui`` fixture is the page of an app started on ``db.vsql``, which has a few
  tables.
- ``pages.py`` has ``AppPage``, which finds things on the page (such as
  ``ui.editor`` or ``ui.tab(title)``) and uses them (such as
  ``ui.run(sql)``). Tests should use it rather than their own selectors, so a
  change to the HTML is mostly made in ``pages.py``.

They need the packages in ``app/tests/requirements.txt`` and Chromium for
Playwright, which are best installed in a virtual environment:

.. code-block:: sh

   python3 -m venv .venv
   . .venv/bin/activate
   pip install -r app/tests/requirements.txt
   playwright install chromium

Then, with the virtual environment active, to run all of the app tests:

.. code-block:: sh

   make app-test

Instead of ``playwright install chromium``, they can use a Google Chrome that's
already installed, which is what CI does:

.. code-block:: sh

   make app-test PYTEST="--browser-channel chrome"

pytest options can be passed with ``PYTEST``, such as to run one test and see
the browser:

.. code-block:: sh

   make app-test PYTEST="-k test_run --headed"

big-test
--------

``make big-test`` runs the ``big`` suite of ``vsql bench`` (see
:doc:`benchmark`) with ``-size 1000``, in memory and then in a file. It inserts
about 1 GiB of values of 1 to 10 MiB, which are split into blob and fragment
objects, fails unless every value is read back exactly as it was inserted, and
prints how long it took to write and read them. It's run as part of ``make
test``, or on its own with:

.. code-block:: sh

   make big-test

``$MAX_RUN_TIME`` also checks how long it takes: each run (in memory, and in a
file) must take less than that many seconds. Each one takes about 30 to 55
seconds on the CI runners, so CI runs it with 100 seconds, except on the Intel
macOS runner, which is about three times slower and gets 250 seconds:

.. code-block:: sh

   MAX_RUN_TIME=100 make big-test

btree-test
----------

The ``btree_test.v`` stress tests the B-Tree (on-disk and in-memory)
implementation by creating a variety of sized trees/files with randomly ordered
keys. This test suite more specifically verifies:

1. Trees of different sizes (1, 10, 100 and 1000 keys) can be created by
   inserting keys in a random order (one at a time).
2. All keys are correctly iterated and in order.
3. Keys can be expired by a transaction, which is how rows are deleted and
   updated.

The B-Tree tests are run as part of ``make test``. However, you can run this
suite alone with:

.. code-block:: sh

   make btree-test

Note: by default, btree_test.v will do just one iteration, which is faster,
and ok while developing, but before making a PR or a release, you should use:

.. code-block:: sh

   TIMES=10 make btree-test

or even ideally:

.. code-block:: sh

   TIMES=100 make btree-test

cli-test
--------

CLI tests are a collection of shell scripts that are executed. The vast majority
of these are used to test the ``vsql`` executable itself, however, since they
are shell scripts they are not limited to this.

To run all CLI tests:

.. code-block:: sh

   make cli-test

Or, to run a single command test use the path without the ``.sh`` suffix:

.. code-block:: sh

   make cmd/tests/in

Each shell file must return a 0 (success) exit code. However, there are many
ways to verify that certain commands fail on purpose within the script itself.

The server tests connect with ``psql``. They are skipped if ``psql`` is not
installed, except on CI (when ``CI`` is set) where they fail instead.

There are some things to consider when writing CLI tests:

1. The file must end with ``.sh`` and contain a
   `shebang <https://en.wikipedia.org/wiki/Shebang_(Unix)>`_ on the first line.

2. Remember to put ``set -e`` before any other commands. This will ensure that
   if a command fails, that the script itself will halt and return the exit
   code.

3. A ``$VSQL`` will be provided for the true location of the ``vsql``
   executable, you should not hardcode the binary location. This also makes it
   easy to test the same scripts against different versions of vsql in the
   future.

Debugging
^^^^^^^^^

Modify the ``set -e`` at the start of the file to be ``set -ex``. This will
print out each of the commands before they run.

Temporary Files
^^^^^^^^^^^^^^^

Your test files should make temporary files as needed. This will prevent race
conditions and other errors with inconsistent state. Create a temporary file
with (replace the ``.vsql`` extension, if needed):

.. code-block:: sh

   VSQL_FILE="$(mktemp).vsql" || exit 1

Assertions
^^^^^^^^^^

You can use the following to verify that a file contains a string (it will not
match the whole line):

.. code-block:: sh

   grep -R 'CREATE TABLE "PUBLIC"."FOO"' $SQL_FILE

Conversely, ``grep -vR`` can be used to check a file does not contain a string.

To verify that a command failed (specifically did not succeed), you can use:

.. code-block:: sh

   (echo 'CREATE foo (bar INT);' | $VSQL in $VSQL_FILE) && exit 1 || true

Where ``echo 'CREATE foo (bar INT);' | $VSQL in $VSQL_FILE`` is the command to
be tested.

concurrency-test
----------------

``make concurrency-test`` runs the TPC-B benchmark (see :doc:`benchmark`) on
one file from 10 processes at the same time, to find transactions that are
lost, applied twice or only partly applied when connections change the same
rows (see :doc:`transactions`):

1. ``vsql bench -suite tpc-b-setup`` creates the tables.
2. 10 ``vsql bench -suite tpc-b-oltp -isolation serializable`` run their
   transactions for 5 seconds at the same time.
3. ``vsql bench -suite tpc-b-check`` checks the balances. None of the
   transactions may have failed, since ``SERIALIZABLE`` transactions take turns.
4. 10 ``vsql bench -suite tpc-b-oltp -isolation read-committed`` run for 5
   seconds at the same time.
5. ``vsql bench -suite tpc-b-check`` checks the balances again. Transactions
   that fail with a ``40001`` serialization failure (because another one is
   changing the same row) are rolled back, which is allowed for up to 90% of
   them.

Each check also checks that ``HISTORY`` has exactly one row for each
transaction that was committed. It fails if any of them fail. The number of
connections, seconds and the most failures allowed can be changed with
``CONNECTIONS``, ``DURATION`` and ``MAX_FAILURE_PERCENT``, such as:

.. code-block:: sh

   make concurrency-test CONNECTIONS=20 DURATION=60

embed-test
----------

``make embed-test`` tests the C that ``vsql precompile`` generates for embedded
SQL (see :doc:`embedded-sql-c`). It's run as part of ``make test``, or on its own
with:

.. code-block:: sh

   make embed-test

This precompiles ``libvsql/embed/test.sqc`` into ``libvsql/embed/test.c``
(which isn't committed), compiles it against libvsql and runs it. Like
`module-test`_, it's compiled as C99 and as C++11, with ``-pedantic-errors
-Wall -Wextra -Werror``, and run both ways. ``CHECK()`` prints the line of each
check that fails and keeps going, and the program exits with 1 if any failed.

examples-test
-------------

The ``examples/`` directory contains simple programs that are both aimed at
demonstrating concepts and features but are also a test suite in their own
right.

Run all examples with:

.. code-block:: sh

   make examples-test

Or, you can run a single example with (notice there is no ``.v`` extension on
the path):

.. code-block:: sh

   make examples/virtual-tables

``make examples-test`` builds all of the examples as one program
(``examples/all/main.v``, see ``scripts/all-examples.sh``), so vsql is only
built once for them. Each example has a ``main()`` and an ``example()``, and
they can't have the same names as each other at the top level otherwise. It
also runs the C examples in the :doc:`C/C++ page <language-c>`, :doc:`sql-client-modules` and
:doc:`embedded-sql-c`, with ``make libvsql-example``, ``make module-example``
and ``make embed-example``.

libvsql-test
------------

The unit tests for libvsql, the SQL/CLI (Part 3) shared library for C programs
(see :doc:`sql-compliance-9075-3`), are next to the V file that they test: the tests
for ``libvsql/std_3_6_30_get_data.v`` are in
``libvsql/std_3_6_30_get_data_test.c``. ``libvsql/test.h`` has the helpers and
fixtures that they share (implemented in ``libvsql/test.c``). The tests are
run as part of ``make test``, or on their own with:

.. code-block:: sh

   make libvsql-test

This builds the shared library (``bin/libvsql.so``, ``bin/libvsql.dylib`` on
macOS or ``bin/libvsql.dll`` on Windows), then runs
``scripts/check-libvsql-constants.vsh``, which checks that every ``#define
SQL_...`` in ``libvsql/libvsql.h`` has a ``const sql_...`` with the same value
in ``libvsql/*.v``, and the other way around. Then it compiles
``libvsql/test.c`` and the ``libvsql/*_test.c`` files against the library into
one program, and runs it. ``libvsql/first_call.c`` is its own program, run many
times, since a process only has one first call. ``libvsql/load_thread.c`` is
also its own program, since it loads the library (which a process does once)
from a thread that then exits.

Then ``make libvsql-coverage`` builds the library again with V's coverage (in
``bin/coverage/``), and runs the same tests and programs with it. Like ``make
coverage``, it fails unless they cover every line of ``libvsql/``. ``make
libvsql-coverage-uncovered`` prints each line that they didn't cover, and the
results are in ``coverage/libvsql.lcov``. It's skipped with ``COVERAGE=0``, and
on Windows.

The tests use `utest.h <https://github.com/sheredom/utest.h>`_
(``libvsql/utest.h``). Each test checks one case of a CLI routine, and is named
after the routine's Subclause of ISO/IEC 9075-3 (such as
``6_30_get_data_null_needs_indicator`` for 6.30, GetData). A fixture gives each
test its own handles, so the tests don't depend on each other:

- ``env``: an environment and a connection that isn't connected yet.
- ``db``: an environment, a connection to a new in-memory database and a
  statement.
- ``row``: the same as ``db``, with a row of different data types fetched.

Add a test with ``UTEST_F()`` (or ``UTEST()`` without a fixture), using the
``EXPECT_*()`` and ``ASSERT_*()`` macros of utest.h, and ``EXPECT_STATE()`` for
the SQLSTATE of the first diagnostic record of a handle:

.. code-block:: c

   UTEST_F(db, 6_21_fetch_no_statement) {
     EXPECT_EQ(SQLFetch(utest_fixture->stmt), SQL_ERROR);
     EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
   }

A failed ``EXPECT_*()`` prints its line and keeps going, so every failure is
shown. ``ASSERT_*()`` stops the test, for a step that the rest of the test
depends on.

The tests, ``libvsql/example.c`` and ``libvsql/libvsql.h`` must be C99, so
they're compiled with ``-std=c99 -pedantic-errors -Wall -Wextra -Werror``.
``make examples-test`` runs the example in the :doc:`C/C++ page <language-c>`, and also compiles
``libvsql/example.c`` as C++ (``-std=c++11``).

module-test
-----------

``make module-test`` tests the C that ``vsql module`` generates for an
SQL-client module (see :doc:`sql-client-modules`). It's run as
part of ``make test``, or on its own with:

.. code-block:: sh

   make module-test

This compiles ``libvsql/module/test.mod`` into ``libvsql/module/test.h`` and
``libvsql/module/test.c`` (which aren't committed), then compiles them with
``libvsql/module/test_main.c`` against libvsql, and runs the program. Like the
libvsql tests, it's compiled as C99 and as C++11, with ``-pedantic-errors -Wall
-Wextra -Werror``, and run both ways.

``libvsql/module/test.mod`` has a procedure for each statement that the tests call.
``libvsql/module/test_main.c`` calls them in order, and uses ``EXPECT()`` to check the
SQLSTATE that each one returns:

.. code-block:: c

   EXPECT(connect_default(sqlstate), "08002");

A failed ``EXPECT()`` prints its line and keeps going, and the program exits
with 1 if any failed. Since the connections and transactions of a module carry
over from one call to the next, a new test usually goes where the program is
already in the state that it needs. The comments give the rule of ISO/IEC
9075-2 that each part tests.

The V code of the compiler (``vsql/std_2_13_*.v``) is tested by
``test_module_compile()`` and ``test_module_errors()`` in
``vsql/module_test.v``, so it's covered by `unit-test`_.

sql-test
--------

The SQL test suite contains most of the functional tests. This is likely the
only test suite you will use when adding functionality or fixing bugs in vsql.

Run all SQL tests with:

.. code-block:: sh

   make sql-test

All tests are in the ``tests/`` directory. Each file contains blocks of
statements separated by an empty line:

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

This describes two blocks, where each block is given a brand new database (ie.
no tables are carried between blocks). A block is only a way of grouping the
statements that need the same database, so variations of the same thing can
share a block, written as the statements followed by their outputs (as above).
A case that needs its own explanation (a ``-- #`` comment), or a database that
the statements before it haven't changed, gets its own block. Statements that every block needs go in the setup (see
`Directive: setup`_), and statements that only some blocks need can be
defined once and included (see `Directive: define`_).

Each block is run twice, first with an in-memory database and then with a
database file, and only passes if both pass. A block in a file that ends with
``_explain.sql`` is only run in memory, because a plan is the same on disk. Both use 256 byte pages so that
even small tests split pages and store large values across several pages. Tests
that use the ``connection`` directive only run on disk, and catalogs from
``create_catalog`` are always in memory.

The statements are sent through the PostgreSQL server, which is embedded in the
test like an application would (see :doc:`server`), by a PostgreSQL client over
TCP. One server is shared by all of the tests. A PostgreSQL client can't use
some of the directives, so tests with ``types``, ``flags``, ``params``,
``fault``, ``disconnect``, ``create_catalog``, ``virtual_table``,
``external_function``, ``out``, ``in`` or ``clock`` use the database directly
instead. When the database is used directly, every value is also read with the
getters of a row (such as ``get_int``), which must give the same value.

A failure shows which one failed, such as ``(on disk through server)``.

All SQL statements are executed and each of the results collected and compared
to the comment immediately below.

A statement can span multiple lines but must be terminated by a ``;``.

Errors will be in the form of ``error SQLSTATE: message``.

Naming Test Files
^^^^^^^^^^^^^^^^^

The name of a test file says what it tests, so that ``$TEST`` (see `Running
Specific Test Files`_) can run every test for one part of the standard, one
extension or one part of vsql. Each name starts with one of these prefixes,
followed by a title in lower case:

- ``std_PART_SUBCLAUSE_``: a Subclause of the SQL standard (see
  :doc:`standard-index`), with ``_`` instead of each ``.``. For example,
  ``std_11_5_21_columns.sql`` tests the COLUMNS view (Part 11, 5.21).
- ``vNNN_`` or ``vNNN_NN_``: a vsql extension, by its Feature ID (see
  :doc:`sql-flagging`). For example, ``v302_01_ilike.sql`` tests V302-01.
- ``qNNN_``: a query optimization, by its group code (see
  :doc:`query-optimizations`). For example, ``q301_hash_join.sql`` tests
  Q301. The file tests each rule of the optimization in the docs. A test of a
  case that uses the optimization runs the query with it, and again after
  ``SET OPTIMIZATIONS DISABLE`` (see :doc:`set-optimizations`), so it shows
  what the optimization changes in the plan that runs. A test of a case that
  the rules leave out runs the query one time, to show that the optimization
  isn't used. Tests of plans that are more broad, such as how optimizations
  work together, are in the ``_explain.sql`` files.
- ``impl_AREA_``: how vsql is implemented, where the standard doesn't say
  anything. ``AREA`` is one of ``storage`` (pages, the B-tree, the WAL and
  MVCC), ``planner`` (how a query finds its rows), ``api`` (the V API, such as
  virtual tables and custom functions), ``server``, ``dump``, ``catalog``
  (catalogs as separate files) or ``harness`` (the test runner itself). For
  example, ``impl_planner_primary_key_range.sql``.

Several files can have the same prefix with different titles, so that tests
that need a different setup are kept apart (such as
``std_11_5_1_information_schema.sql`` and
``std_11_5_1_information_schema_transactions.sql``). A file is named after the
Subclause that its tests are mostly about, and a test can also be repeated in
the files of each Subclause that it tests.

A file that ends with ``_explain.sql`` has the tests of the plans of its
queries, and the file without ``_explain`` has the tests of their results. For
example, ``std_2_7_10_inner_join.sql`` tests which rows an ``INNER JOIN``
returns, and ``std_2_7_10_inner_join_explain.sql`` tests how they're found
(see :doc:`explain`). A test that only shows that a query can be explained, or
the error of a statement that can't be explained, stays with the results.
``TEST=_explain`` runs only the tests of plans.

The default weights of ``ACTUAL_COST`` (see :doc:`explain` and
:doc:`set-costs`) are in ``vsql/cost_weights.v``. ``make calibrate-costs`` runs
``SET COSTS ALL TO CALIBRATED`` in memory, which runs queries on large tables
and finds the weights that best match the time of each step. It shows the
weights and the steps that take much more or less time than their cost (from
``VSQL.LAST_CALIBRATION``), which is work that isn't counted yet. ``make
calibrate-costs WRITE=1`` also updates ``vsql/cost_weights.v``. Run it again
after a change to the work that's counted, or to how fast the work is.

Behaviour that the standard leaves to the implementation (implementation-defined)
is still tested in the ``std_`` file of its Subclause.

Each prefix ends with ``_``, so that ``TEST=std_11_5_1_`` doesn't also run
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

Ordinary comments are collected for the expected output. If you want to place an
ignored comment line you can prefix the line with ``-- #`` and a space:

.. code-block:: sql

   -- # This test adds some numbers.
   VALUES 1 + 2;
   -- COL1: 3

A line that comes from a directive, and not from the statement, starts with
``-- #`` and the name of the directive, without a space: ``#flags``, ``#out``
and ``#params`` (see `Directive: flags`_, `Directive: out`_ and
`Directive: params`_). The rest of
the line is the output of that directive, which has its own format. This
separates them from the rows, because a row starts with the name of a column,
and a column can have any name.

While the placement of comment lines does not matter, it is by convention that
comments pertaining to specific statements be joined (without a blank line) and
comments relating to the entire file or group of blocks below use a empty line
separator:

.. code-block:: sql

   -- # The following tests are arithmetic.

   VALUES 1 + 2;
   -- COL1: 3
   -- # Multiplication is before addition.
   VALUES 2 + 3 * 4;
   -- COL1: 14

Unicode and Whitespace Characters
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

Unicode characters can be placed in tests as regular characters:

.. code-block:: sql

   VALUES '✌️';
   -- That's a peace sign (or the logo for V) if the character cannot be read.

However, due to editors/IDEs sometimes handling whitespace in different ways
you can add a placeholder for a specific Unicode point using ``<U+####>``:

.. code-block:: sql

   VALUES<U+0009>'hi';
   -- U+0009 is a horizontal tab, equal to \t in most languages.

This will be replaced with the correct character before the test runs.

This is only a feature of SQL Tests, so will not work in any other context.

Debugging Tests
^^^^^^^^^^^^^^^

Verbose Output
**************

By default tests will be silent, only outputting contextual information on
failure. A summary of the SQL tests is printed at the end, including the
location of each failed block:

.. code-block:: text

   SQL tests: 57412 statements, 48210 assertions, 1 failed, 52.31 seconds
     FAILED tests/std_2_6_30_arithmetic.sql:3 (in memory through server, on disk through server)

The "Summary for running V tests" line printed by V counts all of the SQL
tests as the one V test ``test_all``, so check the SQL tests summary to see
which ones failed. The number of statements is every statement that was run,
including each time that the setup or an include was run, and in each mode. The
number of assertions is every ``--`` line that was checked against the output,
in each mode. The time is how long they took to run, not counting the build.
CI shows the same counts (but not the time) in the "Stats for nerds" status of
each commit, from the Linux x86-64 job, with the number of rules in the standard
index (see :doc:`standard-index`) and the mandatory and optional features that
are supported (see :doc:`sql-compliance`).

However, in some cases (such as debugging crashes) you might want more
verbose output.

You can set the environment variable ``$VERBOSE`` to any value other than empty,
such as:

.. code-block:: sh

   VERBOSE=1 make sql-test

Running Tests at the Same Time
******************************

The SQL tests are split between several processes that run at the same time,
one for each CPU. ``$SQL_TEST_JOBS`` sets how many there are, and ``1`` runs
them all in one process:

.. code-block:: sh

   SQL_TEST_JOBS=1 make sql-test

Processes are used rather than threads, because V's garbage collector makes
threads wait on each other each time they allocate memory. With ``$VERBOSE``
or ``$TEST``, the tests always run in one process, in order, so that the output
isn't mixed up.

Running In Memory, On Disk or Without the Server
************************************************

Each test runs in memory and on disk. To only run one of them, set ``$MEMORY``
or ``$FILE`` to ``0``. ``SERVER=0`` uses the database directly for every test
instead of through the server:

.. code-block:: sh

   # only run tests on disk
   MEMORY=0 make sql-test

   # only run tests in memory
   FILE=0 make sql-test

   # don't run tests through the server
   SERVER=0 make sql-test

Tests that use the ``connection`` or ``fault`` directive only run on disk, so
they are skipped with ``FILE=0``. These can be combined with ``$TEST`` below.

Running Specific Test Files
***************************

If you need to debug a specific sql test file, or just want quicker iterations,
you can use the ``$TEST`` environment variable:

.. code-block:: sh

   # only run tests/std_2_17_1_transaction.sql
   TEST=std_2_17_1_transaction make sql-test

Running Specific Tests
**********************

Even more specific than test files, you can run a single test by including the
line referenced in the output. This is the same as the last line of the expected
output.

For example the output a failed test output might be:

.. code-block:: text

       Left value:
         at tests/std_2_7_6_subquery.sql:32 (in memory):
   X: 123 Y: hello
       Right value:
         at tests/std_2_7_6_subquery.sql:32 (in memory):
   error 42703: no such column: Y

Running the specific test again can be done with:

.. code-block:: sh

   TEST=subquery:32 make sql-test

Coverage
^^^^^^^^

``make sql-test`` and ``make unit-test`` each print how many lines in
``vsql/`` they run:

.. code-block:: text

   SQL test coverage: 87.22% (3379 of 3874 lines, run "make sql-test-uncovered" to see the rest)
   Unit test coverage: 64.59% (4811 of 7449 lines, run "make unit-test-uncovered" to see the rest)

Between them, they must cover every line. ``make coverage`` runs both, and
fails unless every line is covered by one or the other. ``make all-test``
(which ``make test`` runs) checks the same thing, from one run of all of the
tests.
This is every line that V measures: V's coverage doesn't measure some
statements, such as a function call on its own line (including one ending in
``!``), an ``if`` condition or assigning to a map key. ``make
coverage-uncovered`` prints each line that wasn't covered by the last ``make
coverage`` (``make sql-test-uncovered`` and ``make unit-test-uncovered`` do the
same for one suite):

.. code-block:: text

   vsql/table.v:73: mut names := []string{}
   vsql/table.v:78: return names

The same results are in ``coverage/vsql.lcov`` (and ``coverage/sql.lcov`` and
``coverage/unit.lcov`` for each suite), which can be opened with any LCOV viewer
(such as the "Coverage Gutters" extension for VS Code). When only some of the
SQL tests are run (such as with ``$TEST``, ``$MEMORY`` or ``$FILE``), ``make
coverage`` doesn't require every line to be covered.

Code that can't be reached with SQL (such as the V API, the server, or a check
for something that can't happen) is tested by the unit tests (see
`unit-test`_). A panic stops the process, so ``run_in_child()`` runs it in a
child process and checks the message. The child's coverage is still counted
because it's written when the process exits. The coverage build is compiled
with ``-d coverage`` so that the code can tell (see ``crash_point()``, which
would otherwise exit without writing it).

The helpers that the SQL tests and the unit tests share (such as
``run_in_child()`` and the PostgreSQL client that the tests use) are in
``vsql/testing_d_vsqltest.v``. V compiles each ``_test.v`` file on its own, so
the helpers can't be in one of them. That file is only compiled with ``-d
vsqltest`` (see ``VSQL_TEST_OPTIONS`` in the Makefile), and it isn't counted in
the coverage.

``make test`` runs ``make all-test``, and the ORM tests with ``make
vorm-test``, so CI also shows the coverage (in the log and the summary of the
run).

Coverage makes the tests a few seconds slower. Set ``$COVERAGE`` to ``0`` to
turn it off:

.. code-block:: sh

   COVERAGE=0 make sql-test
   COVERAGE=0 make unit-test
   COVERAGE=0 make vorm-test

``make vorm-test`` doesn't require 100% coverage of ``vorm/`` when it's turned
off.

Using Different V Versions
^^^^^^^^^^^^^^^^^^^^^^^^^^

Sometimes there are V language changes which might break tests, or otherwise
cause issues on newer versions. Fortunately there is an ``oldv`` tool which can
be used to compile another version of ``v`` for testing. You can run tests
simply by supplying a different version of V:

.. code-block:: sh

   OLDV=a853af2 make sql-test

You can use any commit or tag for ``OLDV``. All tags can be
`found here <https://github.com/vlang/v/tags>`_.

``OLDV`` also works with the other suites that are V tests: ``btree-test``,
``unit-test`` and ``vorm-test``.

Directive: clock
^^^^^^^^^^^^^^^^

Every test has the same time, 2022-07-04 09:05:03.120056 UTC, in a time zone
of +05:00. A ``clock`` directive changes the time zone of the current
connection, such as ``/* clock -05:00 */``, or ``/* clock real */`` uses the
real time and time zone (so the output can't include them):

.. code-block:: sql

   /* clock -05:00 */
   VALUES CURRENT_TIME;
   -- COL1: 04:05:03-0500

``/* clock tick */`` starts at the same time, but it's a second later each time
the clock is read. Every statement reads it when it starts (for its statement
timestamp), so the next statement has a later time:

.. code-block:: sql

   /* clock tick */
   VALUES CURRENT_TIME = CURRENT_TIME;
   VALUES CURRENT_TIME;
   -- COL1: TRUE
   -- COL1: 14:05:04+0500

A test with ``clock`` doesn't run through the server.

Directive: connection
^^^^^^^^^^^^^^^^^^^^^

A test can use more than one connection (such as to test transactions). The
``connection`` directive opens a connection by name, or uses again a connection
that is already open:

.. code-block:: sql

   /* connection 1 */
   START TRANSACTION;
   /* connection 2 */
   START TRANSACTION;
   -- 1: msg: START TRANSACTION
   -- 2: msg: START TRANSACTION

The connections only exist for the lifetime of the test. The first time that a
test uses a connection name, a new connection opens. After that, the name
refers to the same connection.

The statements still run one at a time, in order. The output of each statement
starts with the name of its connection.

A connection name can be any single word, such as a number.

The named connections share the database file ``test.vsql``. This file isn't
the database of the default connection, so a statement before the first
``connection`` directive uses a different database. Thus, put the
``connection`` directive before the first statement of the test. The test
runner doesn't check this. The default connection has no name, so its output
has no prefix.

Directive: create_catalog
^^^^^^^^^^^^^^^^^^^^^^^^^

If a test needs to use more than one catalog, you can use the ``create_catalog``
directive:

.. code-block:: sql

   /* create_catalog FOO */
   CREATE TABLE foo.public.bar (baz INTEGER);
   EXPLAIN SELECT * FROM foo.public.bar;
   -- msg: CREATE TABLE 1
   -- STEP: 1 DESCRIPTION: Read all of BAR
   -- STEP: 2 DESCRIPTION: Calculate BAZ from step 1

Directive: define
^^^^^^^^^^^^^^^^^

``/* define name */`` at the start of a block names its statements, so that they
can be run by another block with an include (see `Directive: include`_). The
block isn't a test, so it can only have statements (and includes), not an
expected output or other directives:

.. code-block:: sql

   /* define required */
   CREATE TABLE required (x INT NOT NULL);

   /* include required */
   INSERT INTO required (x) VALUES (NULL);
   -- error 23502: violates non-null constraint: column X

A define must be before each block that includes it, and must be included at
least once.

Directive: disconnect
^^^^^^^^^^^^^^^^^^^^^

A ``disconnect`` directive closes a connection without rolling back its
transaction, like a process that stopped:

.. code-block:: sql

   /* connection 1 */
   CREATE TABLE t (x INT);
   START TRANSACTION;
   INSERT INTO t (x) VALUES (1);
   /* disconnect 1 */
   /* connection 2 */
   SELECT * FROM t;

If a connection can't be opened (such as because of a fault), the error is in
the output, after the name of the connection, and the current connection
doesn't change.

Directive: extensions
^^^^^^^^^^^^^^^^^^^^^

A test can only use standard SQL, so that the tests show how to write SQL that
works on other databases. Language that only vsql has (see
:doc:`sql-flagging`) must be listed by its Feature ID in an
``/* extensions */`` directive, and each Feature ID that's listed must be used
by at least one statement in the test:

.. code-block:: sql

   /* extensions V001-01 */
   EXPLAIN VALUES 1;
   -- STEP: 1 DESCRIPTION: VALUES (COL1 SMALLINT) = ROW(1)

A test fails if it uses an extension that isn't listed, or lists one that it
doesn't use. The setup and the statements of a define (see `Directive: setup`_
and `Directive: define`_) can't use any extensions, so write
``DROP TABLE t RESTRICT`` rather than ``DROP TABLE t``.

Directive: fault
^^^^^^^^^^^^^^^^

A ``fault`` directive makes an operation fail the next time it's reached, so
that the code that handles the error can be tested:

.. code-block:: sql

   CREATE TABLE t (x INT);
   /* fault wal_write */
   INSERT INTO t (x) VALUES (1);
   SELECT * FROM t;
   -- msg: CREATE TABLE 1
   -- error 58030: wal_write failed (fault injected by test)

A number after the name makes it fail the nth time it's reached instead, such
as ``/* fault lock_shared 2 */``.

The C tests of libvsql can't use a directive, so they call
``vsql_arm_fault("wal_write", 1)`` (declared in ``libvsql/test.h``) instead.

The faults are:

.. list-table::
   :header-rows: 1

   * - Fault
     - What fails
   * - ``accept``
     - A server accepting a client. A test with a ``fault`` doesn't run through the server, so this is only used by the server tests in ``vsql/server_test.v``.
   * - ``calibration_size``
     - ``SET COSTS ... TO CALIBRATED`` makes small tables and runs each query once, so that it's fast enough for a test. The time of each step is its cost with the default weights, so the weights are always the same. This isn't an error.
   * - ``calibration_time``
     - ``SET COSTS ... TO CALIBRATED`` finds no step that took long enough to time, so it can't find the weights.
   * - ``checkpoint``
     - Copying a committed statement from the write-ahead log into the database file (including when it's recovered).
   * - ``constraint_index``
     - A new table doesn't get the indexes of its constraints, like a table from an older version of vsql. This isn't an error.
   * - ``create_file``
     - Creating a new database file.
   * - ``empty_leaf``
     - A leaf page of the B-tree that's left without objects is kept, like vsql before v1.7.18. This isn't an error.
   * - ``isolation_end``
     - Ending the isolation block of an operation on the file, which removes the rows that were deleted outside of a transaction.
   * - ``isolation_lock``
     - Locking the isolation file, for a ``SERIALIZABLE`` transaction or to commit changes.
   * - ``isolation_start``
     - Starting the isolation block of an operation on the file.
   * - ``lazy_schema``
     - Reading a view, or the indexes of a table, when a statement first needs them.
   * - ``lock``
     - Locking the database file to write to it.
   * - ``lock_shared``
     - Locking the database file to read it.
   * - ``open``
     - Opening the database file.
   * - ``read_header``
     - Reading the header of the database file.
   * - ``read_page``
     - Reading a page from the database file.
   * - ``recover``
     - Copying a statement that was left in the write-ahead log into the database file.
   * - ``remove_log``
     - Removing the write-ahead log when the last connection to the database file is closed.
   * - ``session_shared``
     - Changing the session lock back to shared, after recovering the transactions of a connection that stopped.
   * - ``wal_bad_header``
     - The header of the write-ahead log has the wrong checksum.
   * - ``wal_bad_magic``
     - The write-ahead log doesn't start with its magic number.
   * - ``wal_corrupt_frame``
     - The commit frame in the write-ahead log has the wrong checksum.
   * - ``wal_torn_frame``
     - Only half of the commit frame is written to the write-ahead log.
   * - ``wal_unknown_frame``
     - The write-ahead log has a frame of an unknown kind.
   * - ``wal_write``
     - Writing a statement to the write-ahead log, before it's committed.
   * - ``write_version``
     - The file needs a newer version of vsql to be changed.

Each fault is a ``fault_point()`` or ``fault_reached()`` call in the code, see
``vsql/fault.v``. A test with a fault only runs on disk.

Directive: flags
^^^^^^^^^^^^^^^^

Use the ``/* flags */`` directive to include the features outside of Core SQL
that each statement uses (see :doc:`sql-flagging`):

.. code-block:: sql

   /* flags */
   SELECT DISTINCT COUNT(DISTINCT x) FROM t;
   -- #flags F801
   -- COL1: 1

Every feature that can be flagged, including the vsql extensions, must be in
the flags of at least one test with ``/* flags */``, otherwise the SQL tests
fail. A feature that a test only happens to use doesn't count.

Directive: fs
^^^^^^^^^^^^^

The file functions (see :doc:`functions-file`) can only use the files that a
test gives them with ``fs``. It's followed by the access, then the path:

- ``read_only`` is the same as ``-fs-read-only`` of ``vsql cli``.
- ``write_only`` is the same as ``-fs-write-only``.
- ``read_write`` is the same as ``-fs-read-write``.

The path is in the directory of the test, which is empty when it starts and
removed after. A path that ends with ``/`` is a directory, which the test
creates:

.. code-block:: sql

   /* fs read_write data/ */
   /* fs read_only data/:/r */
   VALUES WRITE_FILE('/data/a.txt', 'a');
   VALUES READ_FILE('/r/a.txt');
   -- COL1: 1
   -- COL1: a

It can be given more than once. The files are used for every connection of the
test, in memory and on disk, and through the server.

Directive: generate
^^^^^^^^^^^^^^^^^^^

A ``generate`` directive makes a table with many rows, such as for a test of a
plan (see `Naming Test Files`_). It gives the name of the table, the number of
rows and then each column:

.. code-block:: sql

   /* setup */
   /* generate orders 10000: id serial primary key, customer_id range 1 100 index, amount range 0 1000 nulls 10, status skew 90, note text 200 */

Each column is a name, a kind of value and then options. The column is an
``INTEGER``, but a ``text`` column is a ``CHARACTER VARYING``. These are the
kinds:

- ``serial``: 1, 2, 3 and so on, in the order of the rows.
- ``unique``: each number from 1 to the number of rows one time, but not in
  the order of the rows.
- ``range A B``: a number from ``A`` to ``B``.
- ``skew P``: 1 in about ``P`` percent of the rows, and a number from 2 to the
  number of rows plus one in the other rows.
- ``text N``: ``N`` characters, with the number of the row at the end, so each
  value is different.

These are the options:

- ``nulls P``: about ``P`` percent of the values are ``NULL``.
- ``primary key``: the column is the ``PRIMARY KEY``.
- ``index``: an index of only that column, named ``TABLE_COLUMN``.

The values aren't random, so they're the same each time. The directive can be
in the setup, in a define (see `Directive: define`_) or in a test. Its output
isn't checked, and it can use vsql extensions without the ``extensions``
directive. A table can have 0 rows.

Directive: in
^^^^^^^^^^^^^

The ``in`` directive replaces the database with a new one, which the last dump
(see `Directive: out`_) is loaded into like ``vsql in``. Only the errors from loading the dump are in the output. The
statements after it use the restored database, so they can check that it's the
same:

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

``out`` and ``in`` can't be used with the ``connection`` directive.

Directive: include
^^^^^^^^^^^^^^^^^^

``/* include name ... */`` runs the statements of each define (see
`Directive: define`_), in the order they're listed, where the directive is in
the block. Like the setup, their output isn't checked, and the test fails if one
of them fails. An include can be anywhere in a block, such as to put a table
back the way it was:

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

The ``out`` directive dumps the database like ``vsql out`` (see :doc:`cli-out`).
Each line of the dump is in the output, after ``#out``. The ``in`` directive
loads the last dump into a new database (see `Directive: in`_).

Directive: page_size
^^^^^^^^^^^^^^^^^^^^

Every database in a test has 256-byte pages, so that even a few rows are split
across several pages (see ``sql_test_options`` in ``vsql/testing_d_vsqltest.v``). A test
that relies on how its rows are laid out in the pages, such as one that needs a
page to be split at a certain point, should say what page size it needs with a
``page_size`` directive. Then it still tests the same thing if the default
changes:

.. code-block:: sql

   /* page_size 256 */
   /* connection 1 */
   CREATE TABLE t (id INT, x INT);
   INSERT INTO t (id, x) VALUES (1, 0), (2, 0);

It's used for every database the test opens (a file keeps the page size it was
created with), in memory and on disk, and through the server.

Directive: params
^^^^^^^^^^^^^^^^^

The values of the dynamic parameters (each ``?``) are set with
``/* params value ... */``, in order. They're used by the statements that follow
it, until the next ``params`` or the end of the test. Each statement that has a
``?`` with a value also shows the statement with each value in place of its
``?``, so that the values can be checked:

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

Each value is one of:

- A number, such as ``123``, which is a ``DOUBLE PRECISION``.
- A string, such as ``'it''s'``.
- ``NULL`` followed by its type, such as ``NULL BOOLEAN``.

``/* params */`` on its own removes all of the values.

Directive: postgresql
^^^^^^^^^^^^^^^^^^^^^

The functions and virtual tables that the server registers for PostgreSQL
clients (such as ``version()`` and ``pg_class``) are only registered for a test
with the ``postgresql`` directive, so that the test has them whether or not it
runs through the server:

.. code-block:: sql

   /* postgresql */
   SELECT * FROM pg_database;
   -- DATNAME: vsql

Directive: setup
^^^^^^^^^^^^^^^^

A ``/* setup */`` block is run before every block of statements in the file, so
it can only be before the first one:

.. code-block:: sql

   /* setup */
   CREATE TABLE t1 (x FLOAT);
   INSERT INTO t1 (x) VALUES (0);

   SELECT 1 FROM t1;
   -- COL1: 1

   UPDATE t1 SET x = 2;
   -- msg: UPDATE 1

The output of the setup isn't checked, and the test fails if one of its
statements fails. Statements that only some of the blocks need can be defined
instead (see `Directive: define`_).

Directive: types
^^^^^^^^^^^^^^^^

Use the ``/* types */`` directive to include each value type in the output. This
is useful to verify that literals or expressions are being represented as the
expected type.

.. code-block:: sql

   /* types */
   VALUES ROW(2 + 3 * 5, (2 + 3) * 5);
   -- COL1: 17 (INTEGER) COL2: 25 (INTEGER)

Directive: virtual_table
^^^^^^^^^^^^^^^^^^^^^^^^

A ``virtual_table`` directive registers a virtual table (see
:ref:`language-v:Virtual Tables`) on the current connection. It's a ``CREATE VIRTUAL TABLE``,
followed by ``AS`` and a query for its rows:

.. code-block:: sql

   /* virtual_table CREATE VIRTUAL TABLE fruits (id INT, name VARCHAR(10)) AS VALUES ROW(1, 'kiwi'), ROW(2, 'pear') */
   SELECT * FROM fruits;
   -- ID: 1 NAME: kiwi
   -- ID: 2 NAME: pear

The query is run when the virtual table is registered. If it can't be
registered, the error is in the output.

Directive: external_function
^^^^^^^^^^^^^^^^^^^^^^^^^^^^

An ``external_function`` directive registers a function from a
``CREATE FUNCTION`` (the same as ``VSQLCreateFunction`` in
:doc:`libvsql.h`) on the current connection. It must return an ``INTEGER``,
which is the number of its arguments that are ``NULL``, so a test can tell
whether it was called:

.. code-block:: sql

   /* external_function CREATE FUNCTION count_nulls(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL RETURNS NULL ON NULL INPUT EXTERNAL */
   VALUES ROW(count_nulls(1), count_nulls(CAST(NULL AS INTEGER)));
   -- COL1: 0 COL2: NULL

Or it returns a ``CHARACTER VARYING``, which is each of its arguments between
square brackets, so a test can see the values that the function gets:

.. code-block:: sql

   /* external_function CREATE FUNCTION show_args(x CHARACTER(3), y INTEGER) RETURNS VARCHAR(50) LANGUAGE C NO SQL EXTERNAL */
   VALUES show_args('a', 12);
   -- COL1: [a  ][12]

If it can't be registered, the error is in the output.

unit-test
---------

``make unit-test`` runs the V tests in ``vsql/`` (the ``vsql/*_test.v`` files),
except ``vsql/btree_test.v`` (see `btree-test`_) and ``vsql/sql_test.v`` (see
`sql-test`_), which have their own targets. They test what the SQL tests can't
reach, with a file for each area, such as the server (``server_test.v``),
modules and embedded SQL (``module_test.v``), dumps (``dump_test.v``) and the
isolation levels (``isolation_test.v``). ``api_test.v`` has the rest of the V
API. They're run as part of ``make test``, or on their own with:

.. code-block:: sh

   make unit-test

Write an SQL test whenever you can. A unit test is for something that SQL can't
show, such as the exact bytes that are written (``vsql/bytes_test.v``), a
``Row`` that doesn't match its table (``vsql/row_test.v``), a database that's
closed and opened again, or several connections at the same time
(``vsql/connection_test.v``).

Run a single file with (``-d vsqltest`` adds the helpers that the tests share,
see Coverage in `sql-test`_):

.. code-block:: sh

   v -d vsqltest test vsql/row_test.v

Like ``make sql-test``, it prints how many lines of ``vsql/`` the unit tests
cover. Every line must be covered by the SQL tests or the unit tests, see
Coverage in `sql-test`_.

vorm-test
---------

``vorm/vorm_test.v`` tests the ORM driver (see :doc:`v-orm`) with V's
``sql db { ... }`` syntax. It's run as part of ``make test``, or on its own
with:

.. code-block:: sh

   make vorm-test

Like ``make sql-test``, it also prints how many lines of ``vorm/`` are covered
(see Coverage in `sql-test`_). ``make vorm-test-uncovered`` prints each line that wasn't
covered.

The tests must cover every line of ``vorm/``, so ``make vorm-test`` fails if
they don't (unless ``$COVERAGE`` is ``0``).

zig-example
-----------

``make zig-example`` runs ``libvsql/example.zig`` (see :doc:`language-zig`)
against libvsql. It makes ``libvsql.zig`` from ``libvsql.h`` with ``zig
translate-c``, both in ``bin/zig-example/``. ``ZIG`` is the ``zig`` to use:

.. code-block:: sh

   make zig-example ZIG=~/zig-aarch64-macos-0.17.1/zig

Continuous Integration
----------------------

CI (``.github/workflows/ci.yml``) runs on every pull request and tag, on
Linux, macOS and Windows, each on x86-64 and ARM64, with V master:

- **Every job** builds the release binary and runs a few statements with it
  (``.github/workflows/hello-test.sh``), then runs ``make test`` (``make -k
  test`` on Windows). If V master doesn't build on a job, it uses an earlier
  commit that does (see ``.github/workflows/setup-v.sh``).
- **Linux** also runs the checks that don't depend on the OS:
  ``make fmt-verify`` (the code is formatted with ``make fmt``),
  ``make check-standard-index``, ``make check-function-index``,
  ``make check-vernacular``,
  ``make clean-docs docs`` (warnings are errors, and
  ``docs/v-api.rst`` and ``docs/libvsql.h.rst`` must not
  change), ``make app-test`` and
  ``make zig-example`` (with the Zig release that the example is written for).
- **Windows** on ARM64 builds V and everything else with llvm-mingw's native
  toolchain.

The binaries (``bin/vsql`` and the library) are always built from the
amalgamation, locally and on CI (``make amalgamation``, see the Makefile and
``scripts/amalgamation.sh``). V only generates the C, so the binaries that are
tested are built the same way as the released ones. The V tests (such as
``make sql-test`` and ``make unit-test``) are still built by V. Once every job
has passed, the release job merges the C from each job
(``amalgamation/generated/``) into ``vsql.c`` and ``libvsql.c`` (see
``scripts/amalgamation-merge.py``), runs `amalgamation-test`_ on it, on Linux
x86-64, and zips it.
