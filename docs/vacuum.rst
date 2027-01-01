
VACUUM
======

.. contents::

Syntax
------

.. code-block:: text

  VACUUM [ ON <object> ... ] [ <option> ... ]
  VACUUM ANALYZE [ ON <object> ... ] [ SAMPLE <percent> PERCENT ]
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
    | INTO <character string literal>
    | TIMEOUT <seconds>

``VACUUM`` makes the database files of the catalogs smaller. With ``INTO``,
it writes a new file (see `INTO`_).

A database file never gets smaller automatically. vsql keeps the pages that it
does not use now (such as after a ``DELETE`` or ``DROP TABLE``) for the next
rows (see :doc:`file-format`). The other pages are frequently only partly full.
``VACUUM`` puts the rows, index entries and large values into fewer pages, and
makes the file shorter.

``VACUUM ANALYZE`` does not change the pages. It finds how much space each table
and index uses, and what ``VACUUM`` can make it (see `ANALYZE`_). It also collects the statistics of the tables that the query
planner uses (see `Statistics`_).

The data does not change: the rows, tables, indexes and sequences are the same.
After the ``VACUUM``, vsql can read the database faster, because there are
fewer pages to read.

The options can be in any sequence, but each option only one time. Only one of
``COMPACT``, ``FULL`` and ``FREE PAGES`` is permitted. Otherwise, the result is
a ``42601`` error.

Objects
^^^^^^^

The objects come after ``ON``, such as ``VACUUM ON TABLE foo TABLE bar``.
With ``INTO``, the default is the current catalog. For the other modes,
the default is ``ALL``, each catalog of the connection. Each catalog has
its own file (see :doc:`set-catalog`). If you give objects, ``VACUUM``
packs only their pages. With ``COMPACT``, it also makes the file of
each of their catalogs shorter (see `COMPACT`_).

.. list-table::
  :header-rows: 1

  * - Object
    - What ``VACUUM`` packs

  * - ``CATALOG``
    - Each object of a catalog. The name is an identifier. Thus, it must be
      delimited if it is not uppercase (such as ``CATALOG ":memory:"``).

  * - ``SCHEMA``
    - Each table of a schema, with their indexes and large objects.

  * - ``TABLE``
    - The rows of a table, and its indexes and large values. ``WITHOUT
      INDEXES`` and ``WITHOUT LARGE OBJECTS`` (in any sequence) remove them.

  * - ``INDEX``
    - Only the entries of an index.

vsql finds the names in the same way as all other names. Thus, a table or index
without a schema is in the current schema of the current catalog. The objects
can overlap (such as ``ON TABLE a INDEX a_v``). vsql examines the objects before
it changes a page. The errors are:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``42P01``
    - The table does not exist.

  * - ``42704``
    - The index does not exist.

  * - ``3F000``
    - The schema does not exist.

  * - ``3D000``
    - The catalog does not exist.

  * - ``42601``
    - ``ALL`` is not alone.

  * - ``42601``
    - ``WITH`` or ``WITHOUT`` is in the statement more than one time for
      ``INDEXES`` or for ``LARGE OBJECTS``.

To pack only some objects is faster than to pack all objects. For example, use
it for a table that gets many new rows while the other tables do not change.
The pages at the start and end of an object can also have the objects of
another table or index. ``VACUUM`` also packs these objects.

COMPACT
^^^^^^^

``COMPACT`` is the default without ``INTO``. It does three steps:

1. It moves the objects of each page of the B-tree into the page before it,
   while they fit, and frees a page that becomes empty. It packs only the pages
   that have the same parent page together. Thus, the pages are not always as
   full as ``FULL`` makes them. A file from vsql before v1.7.18 can have pages
   that became empty when their rows were deleted. ``COMPACT`` also frees these
   pages.

2. It moves the pages at the end of the file into the free pages, and cuts the
   file after the last page that it uses. After this step, there are no free
   pages.

3. It puts the leaf pages (the pages with the rows, index entries and large
   values) into the sequence of their keys. Then a scan of a table reads pages
   that are adjacent in the file. This is much faster on a disk that must
   seek. Only the leaf pages change places. Thus, the pages above them do not
   move.

It does each step in batches of approximately 1,000 pages, and commits each
batch. Thus, other connections can read and change the database between the
batches, and it does not need much memory.

The third step does not always put all leaf pages in sequence. Sometimes only
a small number of leaf pages are out of sequence, such as the new page of a
page that split. To put all of them in sequence, each leaf page after them
must move by one place. Then the step moves only that small number of leaf
pages, into the places of each other. It does this when it moves less than
half of the pages of a full sequence. Then a scan seeks only before and after
each of these pages.

``FULL`` always writes all pages in sequence. With objects, ``COMPACT`` puts
only the leaf pages of each object in sequence.

FULL
^^^^

You can use ``FULL`` only for ``ALL`` or a ``CATALOG`` (otherwise, the result
is a ``42601`` error). It copies each row, index entry and large value into new
pages that are as full as possible, in sequence. These pages replace all pages
of the file. The file is as small as possible, but ``FULL`` does all of the
work in one operation:

- The other connections wait for it.
- It uses the page cache and keeps one new page in memory for each level
  of the B-tree. When a page is full, vsql writes it to the log. It copies
  a large value one part at a time.
- The log needs approximately as much disk space as the new file. After
  the commit, vsql copies one page at a time from the log to the file.
  It also does this when it recovers the file after a stop.

If the file does not get fewer pages, ``FULL`` does not change it. This can
occur when there is nothing to remove. For example, vsql divides a large value
into pieces of half a page, and it cannot pack them closer.

INTO
^^^^

Use ``INTO`` to write a packed copy of one catalog. The source does not
change. You can also save a catalog that is in memory to a file.

For example, give vsql a directory that exists and that it can write to.

.. code-block:: sh

   vsql cli -fs-write-only backups:/out shop.vsql

Then, to copy the current catalog, execute this statement.

.. code-block:: sql

   VACUUM INTO '/out/shop-copy.vsql';

The copy is ``backups/shop-copy.vsql``. You can open it as a database.
To copy a different catalog, give its name.

.. code-block:: sql

   VACUUM ON CATALOG accounts INTO '/out/accounts.vsql' TIMEOUT 30;

The name of the new file is a character string literal. It has the same
rules as the name of a new file for ``WRITE_FILE`` (see :doc:`functions-file`).
By default, the connection cannot write files. For a client of a server,
the directory and the file are on the server.

The file must not exist. A write-ahead log of the same name with ``.wal``
after it must not exist either. Otherwise, the result is a ``22023`` error.

vsql writes a temporary file in the same directory and syncs it. Then it
uses a hard link to give it the specified name. This step cannot replace
a file. The file system must permit hard links. If the process stops, the
directory can have a temporary file. The new file is either complete or
absent.

``INTO`` always packs the pages as for ``FULL``. You can give ``FULL``
or omit it. You cannot give ``COMPACT``, ``FREE PAGES``, ``ANALYZE``
or an object other than one ``CATALOG`` (otherwise, the result is a
``42601`` error).

The copy has the schema, sequences, indexes and large values. All of
them are from the same time. Only committed changes are in the copy. For
example, if a transaction changed a row and did not commit, the copy has
the row before the change. There are no active transactions in the copy.

vsql holds a read lock on the source while it copies the pages and the
header. Other connections can read the source. Changes must wait.

FREE PAGES
^^^^^^^^^^

``FREE PAGES`` does only the second step of ``COMPACT``. It removes the free
pages from the file, but it does not pack the pages that are only partly full.
It reads very little of the file. Thus, it is the fastest procedure to get back
the space of deleted rows.

Result
^^^^^^

The result is ``VACUUM``, the number of pages that it read (and moved), and the
number of pages that it removed from the files. For example,
``VACUUM 2400 2150``.
``VSQL.LAST_VACUUM`` shows what it did to each object (see `LAST_VACUUM`_).

TIMEOUT
^^^^^^^

``TIMEOUT`` is the maximum number of seconds (such as ``30`` or ``0.5``) for the
statement. When the time is up, it stops after the batch that it is in, and
keeps what it did. This is not an error. The result counts only what it did
(and ``LAST_VACUUM`` shows what it did not complete).

``FULL`` does not use batches. Thus, it completes all of its work or it
changes nothing. If the time runs out during ``INTO``, vsql does not give
the copy its name.

ANALYZE
-------

``VACUUM ANALYZE`` finds how much of the file each table, each index and the
large values of each table use. It also finds what each of ``COMPACT``,
``FULL`` and ``FREE PAGES`` would leave, but it does not change the pages. The
result is in ``VSQL.LAST_VACUUM_ANALYZE`` (see `LAST_VACUUM_ANALYZE`_):

.. code-block:: sql

  VACUUM ANALYZE ON TABLE my_table;
  SELECT object_name, object_type, total_bytes, used_bytes
  FROM vsql.last_vacuum_analyze;

The objects are the same as for ``VACUUM`` (see `Objects`_), and the
``TIMEOUT`` stops it after the batch that it is in. It cannot have ``COMPACT``,
``FULL`` or ``FREE PAGES`` (otherwise, the result is a ``42601`` error).

It reads each leaf page of the objects (or of the B-tree, without objects), and
the free pages. It writes only the statistics of the tables (see
`Statistics`_). It reads in batches of approximately 1,000 pages, the same as
``COMPACT``. Other connections can change the database between the batches.
Thus, the numbers can be a little incorrect when the database changes. It does
not wait for a transaction of another connection while it reads, and it can be
in a transaction.

The result is ``VACUUM ANALYZE`` and the number of pages that it read, such as
``VACUUM ANALYZE 2400``.

Statistics
^^^^^^^^^^

While it reads the rows of a table, ``VACUUM ANALYZE`` also collects the
statistics of the table. The query planner uses them to estimate the number of
rows of each step of a plan (see :ref:`explain:Estimated Rows`). It also uses
them to select an index or a scan (see Q202-02 in
:doc:`query-optimizations-q2xx`). The statistics are:

- The number of rows, the number of leaf pages of the table, and the depth of
  the B-tree (the pages from its top to a leaf page).
- For each column, the number of ``NULL`` values and of distinct values (an
  estimate, when there are more than 256).
- For each column that is a number, its smallest and largest values.

The file keeps the statistics (see :doc:`file-format`). Thus, each connection
uses them. The next ``VACUUM ANALYZE`` of the table replaces them:

- ``VACUUM ANALYZE ON TABLE`` collects them for only that table.
- ``ON INDEX`` does not collect statistics.
- vsql keeps them only for a table that it read all of the rows of. Thus, if a
  ``TIMEOUT`` stops it first, the table keeps its old statistics.
- An ``INSERT``, ``UPDATE`` or ``DELETE`` does not change them. Thus, run
  ``VACUUM ANALYZE`` again after the rows change much.
- ``DROP TABLE`` removes them.
- For a large table, ``SAMPLE`` collects them from only some of the pages of
  the table (see `SAMPLE`_).

To save them is a change to the database. Thus, at the end, ``VACUUM ANALYZE``
waits for a ``SERIALIZABLE`` transaction of another connection that changed
the database. All other statements that change the database also do this (see
`Transactions`_). In a transaction, a ``ROLLBACK`` removes them.

SAMPLE
^^^^^^

``VACUUM ANALYZE`` reads each row of a table. This can use much time for a
large table. With ``SAMPLE``, it collects the statistics from only some of the
leaf pages of each table:

.. code-block:: sql

  VACUUM ANALYZE SAMPLE 10 PERCENT;
  VACUUM ANALYZE ON TABLE big_table SAMPLE 1 PERCENT TIMEOUT 60;

``<percent>`` is the quantity of the leaf pages of each table that it reads,
from ``0`` to ``100`` (a larger number is a ``22023`` error). It reads full
pages, as ``TABLESAMPLE SYSTEM`` does in a query.

It finds the leaf pages of a table from the pages above them (there are many
fewer of these). It divides the leaf pages into parts of the same size, and
reads one random page of each part. It always reads the first and the last
page. Thus, ``0`` reads only those two pages. It reads the same pages each
time. Thus, the statistics do not change if the rows do not change.

It estimates the number of rows, ``NULL`` values and distinct values for the
full table from the pages that it read:

- A value that is in the sample more than one time is probably in many rows.
- A value that is in the sample only one time is probably one of many values
  that are not in the sample. Thus, it counts these values for more.
- The smallest and largest values are those in the sample.
- The number of leaf pages is exact.

``100`` gives the same statistics as ``VACUUM ANALYZE`` without ``SAMPLE``. But
the number of leaf pages can be a small quantity larger, because it counts each
page that can have rows of the table.

It does not find the space of the objects. Thus, ``VSQL.LAST_VACUUM_ANALYZE``
has no rows after it. The result is ``VACUUM ANALYZE`` and then the number of
leaf pages that it read. It reads each table in one operation, and a
``TIMEOUT`` stops it before the next page. If it did not read all of the sample
of a table, that table keeps its old statistics. But the tables before it get
their new statistics.

LAST_VACUUM
-----------

``VSQL.LAST_VACUUM`` is a view of what the last ``VACUUM`` of the connection
did (see :doc:`vsql-schema`). You can read it the same as all other views. For
example, you can filter it, or copy it into a table, also in a transaction:

.. code-block:: sql

  VACUUM;
  START TRANSACTION;
  CREATE TABLE vac AS (SELECT * FROM vsql.last_vacuum) WITH DATA;
  SELECT object_name, SUM(pages_read) FROM vac
  WHERE object_schema = 'PUBLIC' GROUP BY object_name;
  COMMIT;

The rows are part of the connection, and vsql keeps them only in memory:

- Another connection (such as another client of a :doc:`server <server>`) has
  its own rows.
- The rows are gone when the connection closes.
- The next ``VACUUM`` replaces them.
- They are empty before the first ``VACUUM`` of the connection, and after a
  ``VACUUM`` that fails.
- A ``COMMIT`` or ``ROLLBACK`` does not change them.
- ``LAST_VACUUM`` is the same in each catalog, with the rows of each catalog of
  the ``VACUUM``.
- It is read only.

There is a row for each table, each index and the large values of each table
that had pages packed (or that the ``VACUUM`` did not complete). The rows are
in the sequence of their names. Then, there is a row for the file, for each
catalog. The names and types of the columns are the same as for the views of
the ``INFORMATION_SCHEMA`` (see :doc:`information-schema`):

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
    - The pages that ``VACUUM`` read to pack the object. For the file, the
      pages that it moved into free pages or into the sequence of their keys
      (or that ``FULL`` read).

  * - ``PAGES_FREED``
    - The pages of the object that became empty, and that ``VACUUM`` freed.
      For the file, the pages that it removed from the file.

  * - ``IS_FINISHED``
    - ``NO`` if the ``TIMEOUT`` ran out before ``VACUUM`` packed the object
      (for the file, before it removed all free pages and put the leaf pages
      in sequence). Otherwise, ``YES``.

``VACUUM`` counts the numbers while it packs the pages. Thus, it does not read
more pages for them. For ``FULL``, ``FREE PAGES`` and ``INTO``, there is
only the row for the file.

For ``INTO``, ``PAGES_READ`` counts the pages that vsql read from the
source. ``PAGES_FREED`` is zero. ``IS_FINISHED`` is ``YES`` only if vsql
gave the copy its name.

For ``ALL`` or a ``CATALOG``, a page counts for the table or index of its first
row or entry. A page that has only the definitions of the schema does not count
for an object. Thus, the total of ``PAGES_READ`` can be less than the first
number of the result. When the ``TIMEOUT`` runs out, an object that ``VACUUM``
did not get to does not have a row. Otherwise, each page that ``VACUUM`` reads
for an object counts for it. This includes the pages at its start and end that
it shares with another table or index.

The flag of a read of ``LAST_VACUUM`` is ``V602-01`` (see :doc:`sql-flagging`).

LAST_VACUUM_ANALYZE
-------------------

``VSQL.LAST_VACUUM_ANALYZE`` is what the last ``VACUUM ANALYZE`` of the
connection found. Its rows have the same rules as the rows of ``LAST_VACUUM``,
but the next ``VACUUM ANALYZE`` replaces them. A ``VACUUM`` does not change
them.

There is a row for each table and index (and the large values of each table that
has them), in the sequence of their names. Then, there is a row for the file,
for each catalog. Without objects, that is each table and index of the catalog,
also the empty ones.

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
      ``PAGE_SIZE``). For the file, all pages, also the free pages and the
      pages above the leaves. This is the size of the file.

  * - ``USED_BYTES``
    - The bytes of the rows, index entries or large values (and their
      versions), without the free space in the pages.

  * - ``VERSIONS``, ``EXPIRED_VERSIONS``
    - The versions of the rows (or index entries) that the file keeps, and how
      many of them a committed transaction deleted or replaced. vsql keeps them
      while another transaction can see them.

  * - ``INTERNAL_PAGES``, ``FREE_PAGES``
    - The pages of the file above the leaf pages, and the free pages. ``NULL``
      for an object.

  * - ``PAGES_AFTER_COMPACT``, ``PAGES_AFTER_FULL``, ``PAGES_AFTER_FREE_PAGES``
    - The pages that ``VACUUM COMPACT``, ``FULL`` or ``FREE PAGES`` (of the same
      objects) would leave.

  * - ``TOTAL_BYTES_AFTER_COMPACT``, ``TOTAL_BYTES_AFTER_FULL``,
      ``TOTAL_BYTES_AFTER_FREE_PAGES``
    - The same, in bytes.

  * - ``IS_FINISHED``
    - ``NO`` if the ``TIMEOUT`` ran out before ``VACUUM ANALYZE`` read all pages
      of the object (or the file).

The numbers of pages are ``CARDINAL_NUMBER``, and the numbers of bytes are
``BIGINT`` (because a file can be larger than a ``CARDINAL_NUMBER``).

A page counts for the table or index of its first row or entry:

- A small table that shares a page with another table can have ``USED_BYTES``
  without ``PAGES``.
- The total of the ``PAGES`` of the objects is the number of leaf pages of the
  file (but not the pages that have only the definitions of the schema).

``VACUUM ANALYZE`` packs the pages in the same way as ``COMPACT`` to find
``PAGES_AFTER_COMPACT``, but it does not change them. Thus, it is what
``COMPACT`` would leave, if nothing else changes the database before it.
``PAGES_AFTER_FULL`` is an estimate. The leaf pages of the rows and index
entries are exact, but large values and the pages above the leaves can use some
more pages. ``PAGES_AFTER_FREE_PAGES`` is the same as ``PAGES`` for an object,
because ``FREE PAGES`` only moves the pages.

With objects, some columns of the file are ``NULL``:

- ``USED_BYTES``, ``VERSIONS``, ``EXPIRED_VERSIONS`` and ``INTERNAL_PAGES``,
  because they need each leaf page.
- ``PAGES_AFTER_FULL`` and ``TOTAL_BYTES_AFTER_FULL``, because you can use
  ``FULL`` only for full catalogs.

The flag of a read of ``LAST_VACUUM_ANALYZE`` is ``V602-02`` (see
:doc:`sql-flagging`).

Transactions
------------

``VACUUM`` does not need the database to be offline. It can run while other
connections (such as the clients of a :doc:`server <server>`) are connected and
have transactions. In the source, vsql keeps each version of each row.
This includes the rows that a transaction added, changed or deleted and did
not commit.

- The transaction can ``COMMIT`` or ``ROLLBACK`` after the ``VACUUM``.
- A ``REPEATABLE READ`` transaction sees the same rows as before.
- ``VACUUM`` cannot remove the pages of the rows that a transaction uses until
  the transaction ends.

Each batch waits for a ``SERIALIZABLE`` transaction that changed the database to
end, the same as all other statements that change the database. This is because
that transaction has the file only for itself until it ends. After the lock
timeout, the result is a ``40001`` error (see :doc:`transactions`). A batch does
not wait for a ``READ COMMITTED`` or ``REPEATABLE READ`` transaction, or for a
transaction that only read.

``VACUUM`` cannot be in a transaction (otherwise, the result is a ``25001``
error). This is because it changes pages, not rows, and a ``ROLLBACK`` cannot
remove these changes. But ``VACUUM ANALYZE`` can be in a transaction, because it
changes only the statistics.

The same as all other statements, vsql writes each batch through the write-ahead
log. Thus, if the process stops, the file has each batch that vsql committed,
and nothing of the batch that it did not commit.

On ``:memory:``, it packs the pages in memory unless you give ``INTO``.

``VACUUM`` is a vsql extension, not standard SQL. Its flag is ``V004-01``.
``INTO`` also has the flag ``V004-02`` (see :doc:`sql-flagging`).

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
