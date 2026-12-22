.. vernacular: checked

vsql in
=======

.. contents::
   :local:

``in`` loads an SQL, CSV, TSV or JSON file into a database:

.. code-block:: text

   $ vsql in mydatabase.vsql < myfile.sql

``in`` prints only the problems. With ``-verbose``, it also prints a line for
each statement that it runs:

.. code-block:: text

   $ vsql in -file myfile.sql -single-transaction -verbose mydatabase.vsql
   0 0/1589 START TRANSACTION
   2 45/1589 CREATE TABLE 1
   9 212/1589 WARNING 01003 null value eliminated in set function
   9 212/1589 SELECT 3
   14 260/1589 ERROR 23505 violates unique constraint: PRIMARY KEY on "mydatabase".PUBLIC.T
   0 260/1589 ROLLBACK

Each line has these fields:

#. The line of the file for the statement (0 if the statement is not in the
   file).
#. The bytes of the file that ``in`` read, up to the end of the statement, and
   the size of the file (``?`` for stdin).
#. The result of the statement. For a statement that returns rows, this is the
   number of rows. Or, it is ``ERROR``, ``WARNING`` or ``NOTICE``, with an
   SQLSTATE and the message.

The SQLSTATE is ``HY000`` for a problem that has no SQLSTATE, such as a row
that ``in`` cannot read. Thus, ``awk '$3 == "ERROR"'`` gives only the errors.

All of the output goes to stdout. A ``NOTICE`` shows only with ``-verbose``.
``in`` always prints a ``ROLLBACK``. If a statement fails, the exit code is not
zero.

``in`` reads the file while it imports it. Thus, it finds a problem only when
it gets to that problem.

To make an SQL file from a database, use ``vsql out`` (see :doc:`cli-out`).

Options
-------

The options are:

.. list-table::
  :header-rows: 1

  * - Option
    - Formats
    - What it does

  * - ``-compat``
    - ``sql``
    - The dialect of an SQL file: ``vsql`` (the default) or ``sqlite3`` (see
      `Loading a SQLite file`_).

  * - ``-continue-on-error``
    - All
    - Shows the errors, but continues with the input. If a statement fails,
      the exit code is not zero.

  * - ``-create-table``
    - ``csv``, ``tsv`` and ``json``
    - Creates ``-table`` with these column definitions, such as
      ``"ID INTEGER, NAME VARCHAR(100)"``.

  * - ``-file``
    - All
    - Reads from this file, not from stdin.

  * - ``-format``
    - All
    - ``sql``, ``csv``, ``tsv`` or ``json``. The default is the extension of
      ``-file``. If there is no such extension, the default is ``sql``.

  * - ``-fs-read-only``, ``-fs-write-only`` and ``-fs-read-write``
    - All
    - A file or directory that the file functions (such as ``READ_FILE``) can
      read, change, or read and change. Give it as ``path`` or ``path:name``.
      You can give each option more than one time. See :doc:`functions-file`.

  * - ``-ignore-unsupported``
    - ``sql``
    - Shows a warning, not an error, for a ``CREATE VIEW``, ``CREATE TRIGGER``
      or ``CREATE INDEX`` that vsql cannot run (see below).

  * - ``-isolation``
    - All
    - The isolation level of each transaction (see :doc:`transactions`):
      ``read-uncommitted``, ``read-committed``, ``repeatable-read`` or
      ``serializable`` (the default).

  * - ``-map``
    - ``csv``, ``tsv`` and ``json``
    - ``field=column`` puts a field of the file into a column. You can give it
      more than one time. ``in`` does not import the fields that are not in a
      ``-map``. By default, each field goes to the column with its name.

  * - ``-schema``
    - All
    - The current schema for an SQL file, or the schema of ``-table``. The
      default is ``PUBLIC``.

  * - ``-single-transaction``
    - ``sql``
    - Runs an SQL file in one transaction. If it stops at an error, it rolls
      back the transaction, thus nothing changes. If the file has its own
      ``START TRANSACTION``, ``COMMIT`` or ``ROLLBACK``, it is an error.

  * - ``-table``
    - ``csv``, ``tsv`` and ``json``
    - The table for the CSV, TSV or JSON file. A name is in uppercase, but not
      when it is in double quotes.

  * - ``-verbose`` or ``-v``
    - All
    - Prints each statement, as above.

``CREATE VIEW`` and ``CREATE INDEX`` are supported (see :doc:`create-view` and
:doc:`create-index`). But vsql does not support some forms of them, such as an
index with a ``WHERE``. With ``-ignore-unsupported``, the import can complete
without them. Thus, the items that need them (such as a ``UNIQUE`` index) are
not in the database.

At the ``serializable`` level, other connections cannot commit during the
transaction, such as an import with ``-single-transaction``.

CSV, TSV and JSON Files
-----------------------

``in`` imports a CSV, TSV or JSON file in one transaction, with ``INSERT``
statements of a maximum of 200 rows. If an ``INSERT`` fails, ``in`` runs its
rows one at a time, to find the incorrect rows. If ``in`` cannot read a row
(such as a quote that does not close), the import always stops and rolls back.
This also occurs with ``-continue-on-error``.

For example:

.. code-block:: text

   $ vsql in -file people.csv -schema STAFF -table PEOPLE -create-table "ID INTEGER, NAME VARCHAR(100)" -verbose mydatabase.vsql
   0 0/9120 START TRANSACTION
   0 0/9120 CREATE TABLE 1
   2 4100/9120 INSERT 200
   202 8200/9120 INSERT 200
   402 9120/9120 INSERT 45
   0 9120/9120 COMMIT

   $ vsql in -file people.csv -table PEOPLE -map surname=LAST_NAME -map id=ID mydatabase.vsql

Loading a SQLite file
---------------------

``-compat sqlite3`` loads SQL for SQLite, such as the output of its ``.dump``
command:

.. code-block:: text

   $ vsql in -file Chinook_Sqlite.sql -compat sqlite3 -ignore-unsupported -single-transaction mydatabase.vsql

These are the differences:

- A name is in uppercase, because names are not case sensitive in SQLite. Thus,
  ``[Album]``, ``"Album"``, ``Album`` in backticks and ``Album`` are all the
  table ``ALBUM``.

- ``NVARCHAR`` is ``VARCHAR``, ``NCHAR`` is ``CHARACTER``, and ``DATETIME`` is
  ``TIMESTAMP(0) WITHOUT TIME ZONE``. In the ``VALUES`` of an ``INSERT``,
  ``in`` converts the strings for a ``DATETIME`` column.

- ``DROP TABLE IF EXISTS`` is not an error if the table does not exist. But it
  fails if a different table has a ``FOREIGN KEY`` to it. Thus, you can load a
  file that drops its tables first only one time into the same database.

- ``in`` runs each ``CREATE INDEX`` after all of the other statements. Thus,
  ``in`` builds each index one time, and each ``INSERT`` does not change it.
  Its line is still its own line.

- ``in`` adds the ``FOREIGN KEY`` constraints of a table after all of the other
  statements (also the indexes, thus it uses an index on its columns). Thus,
  it can refer to a table that the file creates after it. ``in`` checks it
  one time, when all of the rows are in the table. Its line is the line of the
  table.

- ``in`` ignores ``PRAGMA``. ``BEGIN`` is ``START TRANSACTION``, and ``END`` is
  ``COMMIT``.

All other items that vsql does not support are errors, such as
``AUTOINCREMENT`` or a column without a type.
