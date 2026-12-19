VACUUM
======

.. contents::

Syntax
------

.. code-block:: text

  VACUUM [ ON <object> ... ] [ <option> ... ]
  VACUUM ANALYZE [ ON <object> ... ] [ TABLESAMPLE SYSTEM ( <percent> ) ]
    [ TIMEOUT <seconds> ]

  <object> ::=
      ALL
    | CATALOG <catalog name>
    | SCHEMA <schema name>
    | TABLE <table name> [ { WITH | WITHOUT } INDEXES ]
        [ { WITH | WITHOUT } LARGE OBJECTS ]
    | INDEX <index name>

  <option> ::=
      COMPACT
    | FULL
    | FREE PAGES
    | TIMEOUT <seconds>

Make the database files of the catalogs smaller.

A database file never gets smaller on its own. The pages that are no longer
needed (such as after a ``DELETE`` or ``DROP TABLE``) are kept for the rows that
are added next (see :doc:`file-format`), and the pages that are left are often
only partly full. ``VACUUM`` puts the rows, index entries and large values into
fewer pages, and makes the file shorter. ``VACUUM ANALYZE`` doesn't change
the pages, it finds out how much space each table and index takes, and what
``VACUUM`` would make it (see `ANALYZE`_). It also collects the statistics of
the tables that the query planner uses (see `Statistics`_).

Nothing that can be seen changes: the rows, tables, indexes and sequences are
the same. Reading the database can be faster afterwards, because there are
fewer pages to read.

The options can be in any order, but each can only be given once, and only one
of ``COMPACT``, ``FULL`` and ``FREE PAGES`` (otherwise it's a ``42601``
error).

Objects
^^^^^^^

The objects come after ``ON``, such as ``VACUUM ON TABLE foo TABLE bar``.
Without any objects, it's ``ALL``: every catalog of the connection (each one is
its own file, see :doc:`set-catalog`). Otherwise, only the pages of the objects
are packed, but the file of each of their catalogs is always shrunk (see
`COMPACT`_):

- ``CATALOG`` is every object of a catalog. The name is an identifier, so it
  must be delimited if it isn't upper case (such as ``CATALOG ":memory:"``).
- ``SCHEMA`` is every table of a schema, with their indexes and large objects.
- ``TABLE`` is the rows of a table, and its indexes and large values, unless
  they're ``WITHOUT INDEXES`` or ``WITHOUT LARGE OBJECTS`` (in either order).
- ``INDEX`` is only the entries of an index.

The names are found the same way as any other name, so a table or index without
a schema is in the current schema of the current catalog. It's an error if the
table (``42P01``), index (``42704``), schema (``3F000``) or catalog (``3D000``)
doesn't exist, which is checked before anything is changed. The objects can
overlap (such as ``ON TABLE a INDEX a_v``), but ``ALL`` must be on its own, and
``WITH`` or ``WITHOUT`` can only be given once for each of ``INDEXES`` and
``LARGE OBJECTS`` (otherwise it's a ``42601`` error).

Packing only some of the objects is quicker than packing every object, such as
for a table that has a lot of rows replaced while the others don't change. The
pages at the start and end of an object may also have the objects of another
table or index, which are packed as well.

COMPACT
^^^^^^^

``COMPACT`` is the default. It does two things:

1. The objects of each page of the B-tree are moved into the page before it
   while they fit, and a page that's left empty is freed. Only the pages that
   have the same parent page are packed together, so the pages aren't always
   as full as ``FULL`` makes them. A file from vsql before v1.7.18 can have
   pages that were left empty when their rows were deleted, which are freed as
   well.

2. The pages at the end of the file are moved into the free pages, and the file
   is cut after the last page that's used. Afterwards, there are no free pages.

Both are done in batches of about 1,000 pages, each of which is committed on its
own, so other connections can read and change the database in between, and it
doesn't need much memory.

FULL
^^^^

``FULL`` can only be used for ``ALL`` or a ``CATALOG``. It copies every row,
index entry and large value into new pages that are as full as possible, in
order, which replace every page of the file. The file is
as small as it can be, but it's done in one go: the other connections wait for
it, and it needs about as much memory as the size of the rebuilt file (and as
much disk space again for the log). The file isn't changed when it wouldn't have
fewer pages, which can happen when there's nothing to remove, because a large
value is split into pieces of half a page that can't be packed any closer.

FREE PAGES
^^^^^^^^^^

``FREE PAGES`` only does the second step of ``COMPACT``: the free pages are
removed from the file, but the pages that are only partly full aren't packed. It
reads very little of the file, so it's the quickest way to give back the space
of rows that were deleted.

Result
^^^^^^

The result is ``VACUUM`` followed by the number of pages that were read (and
moved), and the number of pages that were removed from the files, such as
``VACUUM 2400 2150``. What was done to each object is in ``VSQL.LAST_VACUUM``
(see `LAST_VACUUM`_).

TIMEOUT
^^^^^^^

``TIMEOUT`` is the most seconds (such as ``30`` or ``0.5``) that it should take.
Once the time is up, it stops after the batch that it's in, and keeps what it
has done. That isn't an error, the result counts only what was done (and
``LAST_VACUUM`` shows what wasn't finished). ``FULL`` isn't done in batches, so
it's either finished or doesn't change anything.

ANALYZE
-------

``VACUUM ANALYZE`` finds out how much of the file each table, index and the
large values of each table take, and what each of ``COMPACT``, ``FULL`` and
``FREE PAGES`` would leave, without changing the pages. It's in
``VSQL.LAST_VACUUM_ANALYZE`` (see `LAST_VACUUM_ANALYZE`_):

.. code-block:: sql

  VACUUM ANALYZE ON TABLE my_table;
  SELECT object_name, object_type, total_bytes, used_bytes
  FROM vsql.last_vacuum_analyze;

The objects are the same as for ``VACUUM`` (see `Objects`_), and the
``TIMEOUT`` stops it after the batch that it's in, but it can't have
``COMPACT``, ``FULL`` or ``FREE PAGES`` (that's a ``42601`` error).

It reads every leaf page of the objects (or of the B-tree, without any), and
the free pages. It only writes the statistics of the tables (see
`Statistics`_). It's read in batches of about
1,000 pages, like ``COMPACT``, and other connections can change the database in
between, so the numbers might not add up exactly when the database is being
changed. It doesn't wait for a transaction of another connection while it
reads, and it can be in a transaction.

The result is ``VACUUM ANALYZE`` followed by the number of pages that were
read, such as ``VACUUM ANALYZE 2400``.

Statistics
^^^^^^^^^^

While it reads the rows of a table, ``VACUUM ANALYZE`` also collects the
statistics of the table, which the query planner uses to estimate the number
of rows of each step of a plan (see :ref:`explain:Estimated Rows`), and to
choose between an index and a scan (see Q202-02 in
:doc:`query-optimizations-q2xx`):

- The number of rows, the number of leaf pages of the table, and the depth of
  the B-tree (the pages from its top to a leaf page).
- For each column, the number of ``NULL`` values and of distinct values (an
  estimate, when there are more than 256).
- For each column that's a number, its smallest and largest values.

The statistics are kept in the file (see :doc:`file-format`), so every
connection uses them, and they're replaced by the next ``VACUUM ANALYZE`` of the
table. ``VACUUM ANALYZE ON TABLE`` collects them for only that table, and
``ON INDEX`` doesn't collect any. They're saved only for a table that it read
all of the rows of, so a ``TIMEOUT`` that stops it first leaves the statistics
that the table had. They aren't changed by an ``INSERT``, ``UPDATE`` or
``DELETE``, so run ``VACUUM ANALYZE`` again after the rows have changed a lot.
``DROP TABLE`` removes them.

For a large table, ``TABLESAMPLE SYSTEM`` collects them from only some of the
pages of the table (see `TABLESAMPLE`_).

Saving them is a change to the database, so at the end it waits for a
``SERIALIZABLE`` transaction of another connection that has changed the
database, like any other statement that changes the database (see
`Transactions`_). In a transaction, a ``ROLLBACK`` undoes them.

TABLESAMPLE
^^^^^^^^^^^

``VACUUM ANALYZE`` reads every row of a table, which can take a long time for a
large table. With ``TABLESAMPLE SYSTEM``, it collects the statistics from only
some of the leaf pages of each table:

.. code-block:: sql

  VACUUM ANALYZE TABLESAMPLE SYSTEM (10);
  VACUUM ANALYZE ON TABLE big_table TABLESAMPLE SYSTEM (1) TIMEOUT 60;

``<percent>`` is how much of the leaf pages of each table it reads, from ``0``
to ``100`` (a larger number is a ``22023`` error). It's like the
``TABLESAMPLE SYSTEM`` of a query in the SQL standard, which also takes whole
pages. ``BERNOULLI`` isn't allowed, because it takes rows, so it would read
every page anyway.

It finds the leaf pages of a table from the pages above them, which are a lot
fewer. It splits them into parts of the same size, and reads one random page
of each part. The first and the last page are always read, so ``0`` reads only
those two pages. The pages are the same each time, so the statistics don't
change if the rows don't change.

The number of rows, ``NULL`` values and distinct values are estimated for the
whole table from the pages that it read. A value that's in the sample more than
once is probably in a lot of rows. But a value that's in the sample only once
is probably one of many values that aren't in the sample, so those count for
more. The smallest and largest values are the ones in the sample, and the
number of leaf pages is exact.

``100`` gives the same statistics as without ``TABLESAMPLE``. The number of
leaf pages can be slightly larger, because it counts each page that can have
rows of the table.

It doesn't find out the space of the objects, so ``VSQL.LAST_VACUUM_ANALYZE``
has no rows after it. The result is ``VACUUM ANALYZE`` followed by the number
of leaf pages that it read. It reads each table in one go, and a ``TIMEOUT``
stops it before the next page. A table that it didn't read all of the sample of
keeps the statistics that it had, but the tables before it get their new
statistics.

LAST_VACUUM
-----------

``VSQL.LAST_VACUUM`` is a view of what the last ``VACUUM`` of the connection
did (see :doc:`vsql-schema`). It can be read like any other view, such as to
filter it, or to copy it into a table, including in a transaction:

.. code-block:: sql

  VACUUM;
  START TRANSACTION;
  CREATE TABLE vac AS (SELECT * FROM vsql.last_vacuum) WITH DATA;
  SELECT object_name, SUM(pages_read) FROM vac
  WHERE object_schema = 'PUBLIC' GROUP BY object_name;
  COMMIT;

The rows belong to the connection, and are only kept in memory: another
connection (such as another client of a :doc:`server <server>`) has its own, and
they're gone when the connection is closed. The next ``VACUUM`` replaces them.
They're empty before the first ``VACUUM`` of the connection, and after a
``VACUUM`` that fails, and they aren't changed by a ``COMMIT`` or ``ROLLBACK``.
``LAST_VACUUM`` is the same in every catalog, with the rows of every catalog
that the ``VACUUM`` was of. It's read-only.

There's a row for each table, each index and the large values of each table that
had pages packed (or that weren't finished), in order of their names, and then a
row for the file, for each catalog. The columns are named and typed like the
views of the ``INFORMATION_SCHEMA`` (see :doc:`information-schema`):

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``OBJECT_CATALOG``, ``OBJECT_SCHEMA``, ``OBJECT_NAME``
    - The table or index. ``OBJECT_SCHEMA`` and ``OBJECT_NAME`` are ``NULL``
      for the file.

  * - ``OBJECT_TYPE``
    - ``TABLE`` (its rows), ``INDEX``, ``LARGE OBJECTS`` (the large values of a
      table) or ``FILE``.

  * - ``PAGES_READ``
    - The pages that were read to pack the object. For the file, the pages that
      were moved into free pages (or read by ``FULL``).

  * - ``PAGES_FREED``
    - The pages of the object that were left empty, and freed. For the file,
      the pages that were removed from the file.

  * - ``IS_FINISHED``
    - ``NO`` if the ``TIMEOUT`` ran out before the object was packed (for the
      file, before every free page was removed), otherwise ``YES``.

The numbers are counted while the pages are packed, so ``VACUUM`` doesn't read
any more pages for them. ``FULL`` and ``FREE PAGES`` don't pack the objects, so
there's only the row for the file.

For ``ALL`` or a ``CATALOG``, a page is counted for the table or index of its
first row or entry. A page that only has the definitions of the schema isn't
counted for any object, so ``PAGES_READ`` can add up to less than the first
number of the result. When the ``TIMEOUT`` runs out, an object that wasn't
reached doesn't have a row. Otherwise, each page that's read for an object is
counted for it, including the pages at its start and end that it shares with
another table or index.

Reading ``LAST_VACUUM`` is flagged as ``V602-01`` (see :doc:`sql-flagging`).

LAST_VACUUM_ANALYZE
-------------------

``VSQL.LAST_VACUUM_ANALYZE`` is what the last ``VACUUM ANALYZE`` of the
connection found. Like ``LAST_VACUUM``, it belongs to the connection, is only
kept in memory, is the same in every catalog, is replaced by the next ``VACUUM
ANALYZE``, is empty before the first one and after one that fails, and is
read-only. A ``VACUUM`` doesn't change it.

There's a row for each table and index (and the large values of each table that
has any), in order of their names, and then a row for the file, for each
catalog. Without objects, that's every table and index of the catalog, even
the ones that are empty.

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``OBJECT_CATALOG``, ``OBJECT_SCHEMA``, ``OBJECT_NAME``, ``OBJECT_TYPE``
    - The same as ``LAST_VACUUM``.

  * - ``PAGE_SIZE``
    - The size of each page of the file, in bytes (see :doc:`file-format`).

  * - ``PAGES``, ``TOTAL_BYTES``
    - The leaf pages of the object, and their size (``PAGES`` times
      ``PAGE_SIZE``). For the file, every page, including the free pages and
      the pages above the leaves, which is the size of the file.

  * - ``USED_BYTES``
    - The bytes of the rows, index entries or large values (and their
      versions), without the free space in the pages.

  * - ``VERSIONS``, ``EXPIRED_VERSIONS``
    - The versions of the rows (or index entries) that are stored, and how
      many of them were deleted or replaced by a transaction that has
      committed. They're kept while another transaction can still see them.

  * - ``INTERNAL_PAGES``, ``FREE_PAGES``
    - The pages of the file above the leaf pages, and the free pages. ``NULL``
      for an object.

  * - ``PAGES_AFTER_COMPACT``, ``PAGES_AFTER_FULL``, ``PAGES_AFTER_FREE_PAGES``
    - The pages that would be left after ``VACUUM COMPACT``, ``FULL`` or
      ``FREE PAGES`` (of the same objects).

  * - ``TOTAL_BYTES_AFTER_COMPACT``, ``TOTAL_BYTES_AFTER_FULL``,
      ``TOTAL_BYTES_AFTER_FREE_PAGES``
    - The same, in bytes.

  * - ``IS_FINISHED``
    - ``NO`` if the ``TIMEOUT`` ran out before every page of the object (or
      the file) was read.

The number of pages and bytes are ``CARDINAL_NUMBER`` and ``BIGINT``
(since a file can be larger than a ``CARDINAL_NUMBER``).

A page is counted for the table or index of its first row or entry, so a small
table that shares a page with another one can have ``USED_BYTES`` without any
``PAGES``, and the ``PAGES`` of the objects add up to the leaf pages of the
file (except the pages that only have the definitions of the schema).

``PAGES_AFTER_COMPACT`` is found by packing the pages the same way as
``COMPACT``, without changing them, so it's what ``COMPACT`` would leave when
nothing else changes the database in between. ``PAGES_AFTER_FULL`` is an
estimate: the leaf pages of the rows and index entries are exact, but large
values and the pages above the leaves can take a few more pages.
``PAGES_AFTER_FREE_PAGES`` is the same as ``PAGES`` for an object, since
``FREE PAGES`` only moves the pages.

With objects, the columns of the file that need every leaf page (``USED_BYTES``,
``VERSIONS``, ``EXPIRED_VERSIONS`` and ``INTERNAL_PAGES``) are ``NULL``, and so
are ``PAGES_AFTER_FULL`` and ``TOTAL_BYTES_AFTER_FULL`` (``FULL`` can only be
used for whole catalogs).

Reading ``LAST_VACUUM_ANALYZE`` is flagged as ``V602-02`` (see
:doc:`sql-flagging`).

Transactions
------------

``VACUUM`` doesn't need the database to be taken offline. It can run while
other connections (such as the clients of a :doc:`server <server>`) are still
connected and have transactions. Every version of every row is kept, including
the rows that a transaction has added, changed or deleted and hasn't committed
yet, so the transaction can still ``COMMIT`` or ``ROLLBACK`` afterwards, and a
``REPEATABLE READ`` transaction still sees the rows it saw before. So the pages
of the rows that a transaction is still using can't be removed until it ends.

Like any other statement that changes the database, each batch waits for a
``SERIALIZABLE`` transaction that has changed the database to end, since that
transaction has the file to itself until then (it's a ``40001`` error after
the lock timeout, see :doc:`transactions`). It doesn't wait for a ``READ
COMMITTED`` or ``REPEATABLE READ`` transaction, or a transaction that has only
read.

``VACUUM`` itself can't be in a transaction (that's a ``25001`` error, except
``VACUUM ANALYZE``, which only changes the statistics), because it changes pages,
rather than rows, which can't be undone by a ``ROLLBACK``.
Like any other statement, each batch is written through the write-ahead log, so
if the process stops, the file has every batch that was committed, and none of
the batch that wasn't.

On ``:memory:`` it packs the pages in memory.

``VACUUM`` is a vsql extension, not standard SQL. It's flagged as ``V004-01``
(see :doc:`sql-flagging`).

Examples
--------

.. code-block:: sql

   CREATE TABLE events (id INT PRIMARY KEY, body VARCHAR(100));
   DELETE FROM events;
   VACUUM;
   VACUUM FREE PAGES TIMEOUT 5;
   VACUUM ON TABLE events WITHOUT INDEXES;
   -- msg: CREATE TABLE 1
   -- warning 02000: no data
   -- msg: DELETE 0
   -- msg: VACUUM 1 0
   -- msg: VACUUM 0 0
   -- msg: VACUUM 0 0

See Also
--------

- :doc:`file-format`
- :doc:`vsql-schema`
