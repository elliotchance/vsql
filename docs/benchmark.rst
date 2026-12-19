Benchmark
=========

The main focus of vsql is on compatibility and features of the SQL standard.
Speed still matters, but less so, since there are already many mature databases
that are tuned for it. The benchmark is useful to compare the relative performance of
two versions, or of a change.

Use the following command to run the on-disk and memory benchmarks:

.. code-block:: sh

   make bench

.. contents::

Usage
-----

.. code-block:: sh

   vsql bench                                       # in memory
   vsql bench -file bench.vsql                      # on disk, in bench.vsql
   vsql bench -size 10                              # 10 times the rows
   vsql bench -duration 5                           # a quicker test
   vsql bench -isolation read-committed             # READ COMMITTED transactions
   vsql bench -file bench.vsql -suite tpc-b-setup   # only insert the rows
   vsql bench -file bench.vsql -suite tpc-b-oltp    # only run the transactions
   vsql bench -file bench.vsql -suite tpc-b-check   # only check the rows and totals
   vsql bench -suite big                            # 100 MiB of large values
   vsql bench -suite big -size 1000                 # 1,000 MiB of large values
   vsql bench -suite speedtest1 -size 1             # SQLite's speedtest1, a quick test

The options are:

- ``-memory``: Run the benchmark in memory. This is the default, so it's only
  needed to be explicit. It can't be used with ``-file``.

- ``-file``: Run the benchmark on disk, in this file, which is created if it
  doesn't exist. It can be an existing database, since the benchmark only uses
  its own schema (see `Schema`_). It can't be used with ``-memory``.

- ``-suite``: What to run (see `Suites`_):

  - ``big``: Insert large values, and read them back.
  - ``estimates``: How close the estimates of the query planner are (see
    `Estimates`_).
  - ``speedtest1``: The tests of speedtest1 from SQLite (see `speedtest1`_).
  - ``tpc-b``: ``tpc-b-setup``, ``tpc-b-oltp`` and ``tpc-b-check``, in that
    order (the default).
  - ``tpc-b-check``: Check the rows and totals.
  - ``tpc-b-oltp``: Run the transactions.
  - ``tpc-b-setup``: Create the tables and insert the rows.

- ``-size``: Multiplies the number of rows of each table (see `Process`_), like
  the scale factor of pgbench. The default is 1, and ``-size 10`` creates
  1,000,000 accounts, 100 tellers and 10 branches. It can't be used with the
  ``tpc-b-oltp`` or ``tpc-b-check`` suites, which use the size of the tables in
  the file. For the ``big`` suite, it's the total size of the values in MiB
  instead, which must be at least 10 (the default is 100). For the
  ``estimates`` suite, each size is 1,000 customers and 10,000 orders.

- ``-duration``: The number of seconds to run transactions for (default 60).

- ``-isolation``: The isolation level of each transaction: ``read-committed``,
  ``repeatable-read`` or ``serializable`` (the default). Since there's only one
  connection, this measures the cost of the isolation level itself (see
  :doc:`transactions`). ``read-uncommitted`` can't be used, because it's always
  ``READ ONLY`` (it runs the same way as ``read-committed`` anyway).

- ``-full-fsync``: Use ``F_FULLFSYNC`` to sync the file on macOS (see
  :ref:`durability:Power Failures on macOS`). It makes no difference on
  other systems, or with ``-memory``.

Suites
------

``-suite`` chooses what the benchmark runs:

- ``tpc-b-setup`` creates the ``TPC_B`` schema and its tables, and inserts the
  rows (steps 1 to 5 of `Process`_). The accounts are inserted 1,000 rows to a
  transaction. It fails if the ``TPC_B`` schema already exists.

- ``tpc-b-oltp`` reads every account and then runs the transactions (step 6 of
  `Process`_) on a file that ``tpc-b-setup`` created. It needs ``-file``, since a
  new in-memory database wouldn't have any rows.

- ``tpc-b-check`` checks that ``ACCOUNTS``, ``TELLERS`` and ``BRANCHES`` have
  the number of rows that ``tpc-b-setup`` inserted, and that the balances of
  each table add up to the total of the deltas in ``HISTORY``. Every
  transaction adds its delta to one row of each table, so the totals would only
  be different if a transaction was lost, partly applied or applied more than
  once. If a check fails, it stops with an error that says what's wrong. Like
  ``tpc-b-oltp``, it needs ``-file``.

- ``tpc-b`` (the default) runs ``tpc-b-setup``, ``tpc-b-oltp`` and then
  ``tpc-b-check``.

- ``big`` creates the ``BIG`` schema and its ``OBJECTS`` table, and inserts
  values of 1 to 10 MiB, one at a time, until they add up to ``-size`` MiB.
  Then it reads each value back by its ``ID``, and fails unless every byte, and
  its ``CHAR_LENGTH``, is the same as the value that was inserted. See `Big
  Values`_.

- ``estimates`` creates the ``EST`` schema and its ``CUSTOMERS`` and ``ORDERS``
  tables, and measures how close the estimates of the query planner are. See
  `Estimates`_.

Running the suites separately means the rows only need to be inserted once, and
the transactions can then be run (and measured) as many times as needed:

.. code-block:: sh

   vsql bench -file bench.vsql -suite tpc-b-setup -size 10
   vsql bench -file bench.vsql -suite tpc-b-oltp
   vsql bench -file bench.vsql -suite tpc-b-oltp -isolation read-committed
   vsql bench -file bench.vsql -suite tpc-b-check

Each ``tpc-b-oltp`` adds rows to the ``HISTORY`` table and changes the
balances, so the runs after the first one aren't on exactly the same data.

Schema
------

The tables are created in their own ``TPC_B`` schema, so the benchmark can be
run on an existing database without touching any of its other tables. The
suites never delete a file or drop anything. When the benchmark tables aren't
needed any more, drop them with:

.. code-block:: sql

   DROP SCHEMA tpc_b CASCADE;

``tpc-b-setup`` (and ``tpc-b``) fail if the ``TPC_B`` schema already exists,
rather than adding to (or replacing) tables that are already there. To run the
setup again on the same file, drop the schema first. ``make bench`` deletes its
``bench.vsql`` file before each run.

``big`` does the same with its ``BIG`` schema, which can be dropped with
``DROP SCHEMA big CASCADE``.

Process
-------

The ``tpc-b`` suite runs a TPC-B-like transactional test that is inspired by
(copied from)
`PostgreSQL's pgbench tool <https://www.postgresql.org/docs/current/pgbench.html>`_.
And executes the following (where *size* is ``-size``):

1. Create the ``TPC_B`` schema.
2. Create an ``ACCOUNTS`` table with 100,000 rows for each *size*.
3. Create a ``TELLERS`` table with 10 rows for each *size*.
4. Create a ``BRANCHES`` table with one row for each *size*.
5. Create a ``HISTORY`` table that is empty.
6. Will run as many transactions as it can within 60 seconds (``-duration``).

A transaction consists of 7 statements (in order):

1. ``START TRANSACTION`` (with ``ISOLATION LEVEL`` if ``-isolation`` is used)
2. ``UPDATE tpc_b.accounts SET abalance = abalance + <delta> WHERE aid = <aid>``
3. ``SELECT abalance FROM tpc_b.accounts WHERE aid = <aid>``
4. ``UPDATE tpc_b.tellers SET tbalance = tbalance + <delta> WHERE tid = <tid>``
5. ``UPDATE tpc_b.branches SET bbalance = bbalance + <delta> WHERE bid = <bid>``
6. ``INSERT INTO tpc_b.history (tid, bid, aid, delta, mtime) VALUES (<tid>, <bid>, <aid>, <delta>, CURRENT_TIMESTAMP)``
7. ``COMMIT``

Where ``<aid>``, ``<tid>`` and ``<bid>`` are random integers that are within
their respective ranges and ``<delta>`` is a random value between -5000 and 5000.

Big Values
----------

A value that's larger than half a page is split into blob and fragment objects
(see :doc:`file-format`), so with the default page size of 4096 bytes, each
value of the ``big`` suite is split into 512 to 5,120 of them. This measures
how quickly large values are stored and put back together.

The size of each value is random, from 1 MiB to 10 MiB, except that the last one
is cut to what's left of ``-size``. The sizes come from a fixed seed, so they
are the same on every run, and runs can be compared. ``-size`` must be at least
10, so that at least one value is never cut.

Each value is pseudo-random, and is different from every other value. Most of
its characters are ASCII letters, but there are also characters of 2, 3 and 4
bytes in UTF-8, so the length in characters is less than the length in bytes,
and some characters are split between blob objects. A value that's put back
together from the wrong blob objects, in the wrong order, or with a byte that
changed, doesn't match, and the error says where the first different byte is.

``vsql bench -suite big`` reports something like:

.. code-block:: text

   # big
   values=20
   insert_mib=100
   insert_seconds=1.249
   insert_mib_per_second=80.038
   select_mib=100
   select_seconds=0.930
   select_mib_per_second=107.518

``values`` is the number of values, and ``insert_*`` and ``select_*`` are how
long it took to write and read them. Only the time of the ``INSERT`` and
``SELECT`` statements is counted, not the time to make each value or to check
it.

Estimates
---------

The ``estimates`` suite measures how close the estimates of the query planner
are to what each step of a query really does (see :ref:`explain:Estimated
Rows`). It doesn't measure speed, so the results are the same on each run, and
a change to the planner can be compared with the version before it.

It creates the ``EST`` schema, with 1,000 customers and 10,000 orders for each
``-size``. Some columns have values that are spread evenly, and some have
values that are much more common than others. Half of the orders are for 20
customers, and each country of a customer is in only one region. The orders
have an index on their customer and on their day.

Then it collects the statistics, with ``VACUUM ANALYZE ON SCHEMA est`` (named
``full``) and then with ``TABLESAMPLE SYSTEM (10)`` (named ``sample_10``, see
:ref:`vacuum:TABLESAMPLE`). Each time, it runs 20 queries, and reads
``ESTIMATE_ERROR`` and the costs of each step from ``VSQL.LAST_EXPLAIN``.
``ESTIMATE_ERROR`` is how many times more or fewer rows a step gave than it was
estimated to, so ``1`` is exact and ``10`` is ten times wrong.

``vsql bench -suite estimates`` reports something like:

.. code-block:: text

   # estimates full
   full_analyze_seconds=0.064
   full_q1_error=1.00
   full_q2_error=2.80
   ...
   full_q20_error=1000.00
   full_steps=65
   full_median_error=1.01
   full_p90_error=25.00
   full_max_error=2500.00
   full_cost_median_error=1.27
   full_cost_max_error=27.96

Where:

- ``qN_error`` is the largest error of the steps of query ``N``.
- ``steps`` is the number of steps of all of the queries that have an estimate,
  and ``median_error``, ``p90_error`` and ``max_error`` are of their errors.
- ``cost_median_error`` and ``cost_max_error`` are the same for the total
  ``ESTIMATED_COST`` and ``ACTUAL_COST`` of each query.

The queries are in ``cmd/vsql-cli/bench_estimates.v``.

Output
------

The output is one ``name=value`` line for each setting and result, with a
``#`` heading for each suite that ran. For example, ``vsql bench`` reports
something like:

.. code-block:: text

   # vsql bench
   build_version=v1.5.0
   build_commit=6b3d76f0a1c2e4d5b6a7f8091a2b3c4d5e6f7081
   build_date=2026-12-01
   build_v_version=0.5.2
   build_v_commit=5634a1f
   build_c_compiler=clang
   suite=tpc-b
   file=:memory:
   size=1
   duration_seconds=60
   isolation=serializable

   # tpc-b-setup
   insert_rows=100000
   insert_seconds=12.588
   insert_rows_per_second=7943.792

   # tpc-b-oltp
   select_rows=100000
   select_seconds=0.169
   select_rows_per_second=593127.286
   transactions=42341
   transactions_seconds=60.001
   transactions_per_second=705.672
   serialization_failures=0

   # tpc-b-check
   check_history_rows=42341
   check_total=-66522
   check_seconds=0.490

   peak_memory_mib=253.4

Where:

- ``build_*`` are how vsql was built, the same as ``vsql version -v`` (see
  :doc:`cli-version`), and ``suite``, ``file`` and ``size`` are the options
  (``size`` is read from the file for ``tpc-b-oltp`` and ``tpc-b-check``).
  ``duration_seconds`` and ``isolation`` are only shown when the transactions
  run.
- ``insert_*`` is the raw INSERT rate into the largest table, ``ACCOUNTS``.
- ``select_*`` is the raw SELECT read rate with a simple filter
  (``abalance = 0``), which reads the entire table.
- ``transactions*`` is the result from the transactions explained above, only
  counting the ones that were committed.
- ``serialization_failures`` is the number of transactions that failed with a
  ``40001`` serialization failure, because of a transaction on another
  connection (see :doc:`transactions`). Each one was rolled back, and the
  benchmark carried on with the next one.
- ``values``, ``insert_mib*`` and ``select_mib*`` are from the ``big`` suite
  (see `Big Values`_).
- ``check_history_rows`` is the number of rows in ``HISTORY`` (every
  transaction that has ever run on the file) and ``check_total`` is the total
  of their deltas, which all the balances added up to.
- ``peak_memory_mib`` is the most memory (resident set size) that the process
  used for the whole benchmark, in MiB. It's sampled while the benchmark runs,
  so a short spike between samples may not be seen. It isn't shown on a
  platform that can't report it.

Every name is only used once, and a value is quoted (like a shell would) if it
has spaces or other special characters, so the output can be read by a script.
For example, to get one value:

.. code-block:: sh

   vsql bench -duration 5 | grep '^transactions_per_second=' | cut -d= -f2

Or to load them all as shell variables (the ``#`` lines are comments):

.. code-block:: sh

   source <(vsql bench -duration 5)
   echo "$transactions_per_second"

Errors (including a failed check) are written to stderr, and the exit code is
not 0.

Notes
-----

1. ``INSERT`` only inserts one row per statement (rather than inserting many
   rows with a single statement).

2. The benchmark only uses one connection. Benchmarks with several connections
   at the same time are run from separate processes, each with its own
   ``tpc-b-oltp`` on the same ``-file``. ``make concurrency-test`` does that (see
   :doc:`testing`).

3. As the pgbench documentation says, don't trust a benchmark that only runs for
   a few seconds. Run it for at least a minute (the default), and run it more
   than once to see how much the results change.

speedtest1
----------

``vsql bench -suite speedtest1`` runs the same numbered tests as
`speedtest1 from SQLite <https://sqlite.org/src/file/test/speedtest1.c>`_, with
the same random data. It runs each test once and prints how long it took, then
the total. ``-size`` changes how many rows are used, such as
``vsql bench -suite speedtest1 -size 1`` for a quicker test (the default is
10). It runs in memory unless ``-file`` is used, and ``-isolation`` sets the
isolation level of each transaction. ``-duration`` can't be used, since each
test runs once.

The tables are created in the default schema, so a ``-file`` must not already
have tables called ``Z1``, ``Z2``, ``T3``, ``T4``, ``T5`` or ``T6``.

Some tests are skipped, and shown as skipped with the reason, because vsql
doesn't have what they need yet:

- 980: ``PRAGMA integrity_check``
- 990: ``ANALYZE``

The rest of the tests are the same as far as possible, with two differences:

- ``REPLACE`` is an ``UPDATE`` followed by an ``INSERT`` if there was no row.
- The four-way joins of test 310 use ``JOIN ... ON``, rather than listing the
  tables after ``FROM`` and joining them in the ``WHERE``, which vsql would run
  as a cross join of all four tables.

Each test runs in one transaction (or none) where SQLite's does, and a table
with a key has a ``PRIMARY KEY``. So, to compare it with SQLite on disk, run
SQLite's speedtest1 with ``--primarykey`` (otherwise the keys are ``UNIQUE``)
and ``--journal wal`` (vsql also commits through a log):

.. code-block:: text

   vsql bench -suite speedtest1 -file speedtest1.vsql
   speedtest1 --size 10 --primarykey --journal wal speedtest1.db

To compare two versions of vsql, compare each test that ran in both, with the
same ``-size``. Don't compare the total if the skipped tests aren't the same.
