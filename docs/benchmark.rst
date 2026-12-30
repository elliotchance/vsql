Benchmark
=========

The main focus of vsql is compatibility with the SQL standard, and its
features. Speed is also important, but less important. Many mature databases
are already tuned for speed. Use the benchmark to compare the relative
performance of two versions, or of a change.

To run the on-disk and memory benchmarks, use this command:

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

.. list-table::
  :header-rows: 1

  * - Option
    - Description

  * - ``-memory``
    - Run the benchmark in memory. This is the default, thus you use it only
      to be explicit. You cannot use it with ``-file``.

  * - ``-file``
    - Run the benchmark on disk, in this file. If the file does not exist, the
      benchmark creates it. It can be a database that exists, because the
      benchmark uses only its own schema (see `Schema`_). You cannot use it
      with ``-memory``.

  * - ``-suite``
    - What to run (see `Suites`_). The default is ``tpc-b``.

  * - ``-size``
    - Multiplies the number of rows of each table (see `Process`_), like the
      scale factor of pgbench. The default is 1. ``-size 10`` creates
      1,000,000 accounts, 100 tellers and 10 branches. You cannot use it with
      ``tpc-b-oltp`` or ``tpc-b-check``, which use the size of the tables in
      the file. For ``big``, it is the total size of the values in MiB (at
      least 10, the default is 100). For ``speedtest1``, see `speedtest1`_.

  * - ``-page-size``
    - The size of each page in bytes (see
      :vfield:`page_size <ConnectionOptions.page_size>`). The default is 16384.
      To compare vsql with a different database, use the same page size for the
      two. (The default of SQLite is 4096.) You cannot use it with a ``-file``
      that exists, because the file keeps the page size that it has.

  * - ``-duration``
    - The number of seconds of transactions (default 60).

  * - ``-isolation``
    - The isolation level of each transaction: ``read-committed``,
      ``repeatable-read`` or ``serializable`` (the default). There is only one
      connection. Thus, this measures the cost of the isolation level only
      (see :doc:`transactions`). You cannot use ``read-uncommitted``, because
      it is always ``READ ONLY``. (It operates the same as
      ``read-committed``.)

  * - ``-full-fsync``
    - Use ``F_FULLFSYNC`` to sync the file on macOS (see
      :ref:`durability:Power Failures on macOS`). It has no effect on other
      systems, with ``-memory``, or with ``-suite speedtest1``.

Suites
------

``-suite`` selects what the benchmark runs:

.. list-table::
  :header-rows: 1

  * - Suite
    - What it does

  * - ``tpc-b-setup``
    - Creates the ``TPC_B`` schema and its tables, and inserts the rows (steps
      1 to 5 of `Process`_). It inserts 1,000 accounts in each transaction. It
      fails if the ``TPC_B`` schema already exists.

  * - ``tpc-b-oltp``
    - Reads all of the accounts, and then runs the transactions (step 6 of
      `Process`_). It needs a ``-file`` that ``tpc-b-setup`` created.

  * - ``tpc-b-check``
    - Checks the rows and totals (see below). It needs a ``-file`` that
      ``tpc-b-setup`` created.

  * - ``tpc-b`` (the default)
    - Runs ``tpc-b-setup``, ``tpc-b-oltp`` and then ``tpc-b-check``.

  * - ``big``
    - Inserts large values and reads them again (see `Big Values`_).

  * - ``speedtest1``
    - Runs the tests of speedtest1 from SQLite (see `speedtest1`_).

``tpc-b-oltp`` and ``tpc-b-check`` need a ``-file``, because a new in-memory
database does not have rows.

``tpc-b-check`` makes sure that ``ACCOUNTS``, ``TELLERS`` and ``BRANCHES`` have
the number of rows that ``tpc-b-setup`` inserted. It also makes sure that the
balances of each table add up to the total of the deltas in ``HISTORY``. Each
transaction adds its delta to one row of each table. Thus, the totals are
different only if a transaction was lost, partly applied, or applied more than
one time. If a check fails, it stops with an error that tells what is wrong.

``big`` creates the ``BIG`` schema and its ``OBJECTS`` table. It inserts values
of 1 to 10 MiB, one at a time, until their total is ``-size`` MiB. Then it
reads each value by its ``ID``. It fails if a byte of the value, or its
``CHAR_LENGTH``, is different from the value that it inserted.

If you run the suites separately, you insert the rows only one time. Then you
can run (and measure) the transactions as many times as necessary:

.. code-block:: sh

   vsql bench -file bench.vsql -suite tpc-b-setup -size 10
   vsql bench -file bench.vsql -suite tpc-b-oltp
   vsql bench -file bench.vsql -suite tpc-b-oltp -isolation read-committed
   vsql bench -file bench.vsql -suite tpc-b-check

Each ``tpc-b-oltp`` adds rows to the ``HISTORY`` table and changes the
balances. Thus, the data of each run after the first run is a little different.

Schema
------

The tables are in their own ``TPC_B`` schema. Thus, you can run the benchmark
on a database that exists, and it does not change its other tables. The suites
never delete a file or drop an object. When you do not need the benchmark
tables any more, drop them with:

.. code-block:: sql

   DROP SCHEMA tpc_b CASCADE;

If the ``TPC_B`` schema already exists, ``tpc-b-setup`` (and ``tpc-b``) fail.
They do not add to (or replace) the tables that are there. To run the setup
again on the same file, drop the schema first. ``make bench`` deletes its
``bench.vsql`` file before each run.

``big`` does the same with its ``BIG`` schema. To drop it, use
``DROP SCHEMA big CASCADE``.

Process
-------

The ``tpc-b`` suite runs a transactional test that is like TPC-B. It is a copy
of the test of
`PostgreSQL's pgbench tool <https://www.postgresql.org/docs/current/pgbench.html>`_.
It does these steps (*size* is ``-size``):

1. Create the ``TPC_B`` schema.
2. Create an ``ACCOUNTS`` table with 100,000 rows for each *size*.
3. Create a ``TELLERS`` table with 10 rows for each *size*.
4. Create a ``BRANCHES`` table with one row for each *size*.
5. Create a ``HISTORY`` table that is empty.
6. Run as many transactions as possible in 60 seconds (``-duration``).

A transaction has 7 statements (in this sequence):

1. ``START TRANSACTION`` (with ``ISOLATION LEVEL`` if you use ``-isolation``)
2. ``UPDATE tpc_b.accounts SET abalance = abalance + <delta> WHERE aid = <aid>``
3. ``SELECT abalance FROM tpc_b.accounts WHERE aid = <aid>``
4. ``UPDATE tpc_b.tellers SET tbalance = tbalance + <delta> WHERE tid = <tid>``
5. ``UPDATE tpc_b.branches SET bbalance = bbalance + <delta> WHERE bid = <bid>``
6. ``INSERT INTO tpc_b.history (tid, bid, aid, delta, mtime) VALUES (<tid>, <bid>, <aid>, <delta>, CURRENT_TIMESTAMP)``
7. ``COMMIT``

``<aid>``, ``<tid>`` and ``<bid>`` are random integers in the range of their
table. ``<delta>`` is a random value from -5000 to 5000.

Big Values
----------

vsql divides a value that is larger than half a page into blob and fragment
objects (see :doc:`file-format`). The default page size is 16384 bytes. Thus,
vsql divides each value of the ``big`` suite into approximately 130 to 1,300
objects. This measures how quickly vsql stores large values and puts them
together again.

The size of each value is random, from 1 MiB to 10 MiB. But the size of the
last value is only the remaining part of ``-size``. The sizes come from a fixed
seed. Thus, they are the same on each run, and you can compare the runs.
``-size`` must be 10 or more, so that the size of one or more values is not
cut.

Each value is pseudo-random, and is different from all other values. Most of
its characters are ASCII letters. But some characters have 2, 3 or 4 bytes in
UTF-8. Thus, the length in characters is less than the length in bytes, and
some characters are divided between two blob objects.

A value is incorrect if vsql puts it together from the wrong blob objects, in
the wrong sequence, or with a changed byte. Then the error tells where the
first different byte is.

``vsql bench -suite big`` shows output like this:

.. code-block:: text

   # big
   values=20
   insert_mib=100
   insert_seconds=1.249
   insert_mib_per_second=80.038
   select_mib=100
   select_seconds=0.930
   select_mib_per_second=107.518

``values`` is the number of values. ``insert_*`` and ``select_*`` are the times
to write and read them. These times include only the ``INSERT`` and ``SELECT``
statements, not the time to make each value or to check it.

Output
------

The output is one ``name=value`` line for each setting and result. Each suite
that ran has a ``#`` heading. For example, ``vsql bench`` shows output like
this:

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

.. list-table::
  :header-rows: 1

  * - Name
    - Meaning

  * - ``build_*``
    - How vsql was built, the same as ``vsql version -v`` (see
      :doc:`cli-version`).

  * - ``suite``, ``file``, ``size``
    - The options. For ``tpc-b-oltp`` and ``tpc-b-check``, ``size`` comes from
      the file.

  * - ``duration_seconds``, ``isolation``
    - The options. They show only when the transactions run (and
      ``isolation`` shows for ``speedtest1``).

  * - ``insert_rows*``
    - The speed of the ``INSERT`` statements into the largest table,
      ``ACCOUNTS``.

  * - ``select_rows*``
    - The speed of one ``SELECT`` with a simple filter (``abalance = 0``),
      which reads the full table.

  * - ``transactions*``
    - The result of the transactions (see `Process`_). It counts only the
      transactions that were committed.

  * - ``serialization_failures``
    - The number of transactions that failed with a ``40001`` serialization
      failure, because of a transaction on a different connection (see
      :doc:`transactions`). The benchmark rolls back each one, and continues
      with the next transaction.

  * - ``values``, ``insert_mib*``, ``select_mib*``
    - The results of the ``big`` suite (see `Big Values`_).

  * - ``check_history_rows``
    - The number of rows in ``HISTORY`` (all of the transactions that ran on
      the file).

  * - ``check_total``
    - The total of the deltas in ``HISTORY``. The balances of each table add
      up to this total.

  * - ``peak_memory_mib``
    - The most memory (resident set size) that the process used for the full
      benchmark, in MiB. The benchmark samples it while it runs. Thus, it can
      miss a short spike between samples. It does not show on a platform that
      cannot give it.

Each name shows only one time. If a value has spaces or other special
characters, it has quotes (as a shell uses them). Thus, a script can read the
output. For example, to get one value:

.. code-block:: sh

   vsql bench -duration 5 | grep '^transactions_per_second=' | cut -d= -f2

Or to load all of them as shell variables (the ``#`` lines are comments):

.. code-block:: sh

   source <(vsql bench -duration 5)
   echo "$transactions_per_second"

Errors (and failed checks) go to stderr, and the exit code is not 0.

Notes
-----

1. Each ``INSERT`` statement inserts only one row (not many rows in one
   statement).

2. The benchmark uses only one connection. To benchmark many connections at
   the same time, run separate processes. Each process runs its own
   ``tpc-b-oltp`` on the same ``-file``. ``make concurrency-test`` does this
   (see :doc:`testing`).

3. The pgbench documentation tells you not to trust a benchmark that runs for
   only a few seconds. Run it for one minute or more (the default). Run it
   more than one time to see how much the results change.

speedtest1
----------

``vsql bench -suite speedtest1`` runs the same numbered tests as
`speedtest1 from SQLite <https://sqlite.org/src/file/test/speedtest1.c>`_, with
the same random data. It runs each test one time and shows its time, and then
the total.

- ``-size`` changes the number of rows. Most tables have 500 rows for each
  size (the default is 10). For a quicker test, use
  ``vsql bench -suite speedtest1 -size 1``.
- It runs in memory, unless you use ``-file``.
- ``-isolation`` sets the isolation level of each transaction.
- You cannot use ``-duration``, because each test runs one time.

The tables are in the default schema. Thus, a ``-file`` must not have tables
with the names ``Z1``, ``Z2``, ``T3``, ``T4``, ``T5`` or ``T6``.

vsql does not have what some tests need yet. The benchmark skips these tests,
and shows them as skipped with the reason:

- 980: ``PRAGMA integrity_check``
- 990: ``ANALYZE``

The other tests are as similar as possible. The only difference is that
``REPLACE`` is an ``UPDATE``, and then an ``INSERT`` if there was no row.

Each test runs in one transaction (or none) where the SQLite test does. A table
with a key has a ``PRIMARY KEY``. Thus, to compare with SQLite on disk, run
the speedtest1 of SQLite with ``--primarykey`` (if not, the keys are
``UNIQUE``). Also use ``--journal wal`` (vsql also commits through a log):

.. code-block:: text

   vsql bench -suite speedtest1 -file speedtest1.vsql
   speedtest1 --size 10 --primarykey --journal wal speedtest1.db

To compare two versions of vsql, compare each test that ran in both, with the
same ``-size``. If the skipped tests are different, do not compare the total.
