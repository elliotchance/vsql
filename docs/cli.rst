Command Line Interface (CLI)
============================

.. contents::

Installing
----------

See :doc:`install` for how to install the ``vsql`` command. The prebuilt
binaries don't need V to be installed. Run ``vsql up`` to update it (see
`up`_).

Commands
--------

Run ``vsql help`` to list the commands, or ``vsql <command> -help`` to see the
options for a command.

app
^^^

``app`` starts a web server to browse and query database files in a browser.
Open the address it prints in a browser. See :doc:`app` for what it can do.

With no file, ``app.vsql`` in the current directory is used (it's created if it
doesn't exist). More than one file can be given, the other files are attached
as catalogs. An in-memory database (``:memory:``) can't be used, since each
request opens the files again.

.. code-block:: text

   $ vsql app mydb.vsql
   ready on http://127.0.0.1:3211

   $ vsql app    # uses app.vsql
   ready on http://127.0.0.1:3211

Options are:

- ``-host``: Address to listen on (default 127.0.0.1). Use ``0.0.0.0`` or
  ``::`` to accept connections from other machines.
- ``-isolation``: The isolation level of a transaction that doesn't have one
  (see :doc:`transactions`): ``read-uncommitted``, ``read-committed``,
  ``repeatable-read`` or ``serializable``. The default is ``read-committed``, so
  that the app can still be used while a file is being imported, which is in
  one transaction. Imports are run at the same level.
- ``-port`` or ``-p``: Port number (default 3211).

bench
^^^^^

``bench`` runs a benchmark, in memory unless ``-file`` is used:

.. code-block:: sh

   vsql bench                                       # in memory
   vsql bench -file bench.vsql                      # on disk, in bench.vsql
   vsql bench -suite speedtest1 -size 1             # SQLite's speedtest1, a quick test

See :ref:`benchmark:Usage` for the suites and the options (``-memory``,
``-file``, ``-suite``, ``-size``, ``-duration``, ``-isolation`` and
``-full-fsync``).

cli
^^^

``cli`` provides a command prompt for running SQL statements. The file is
created if it doesn't exist. Results are shown as a table, with numbers
right-aligned. Type ``exit`` (or press ctrl+c) to leave:

.. code-block:: text

   $ vsql cli test.vsql
   vsql> CREATE TABLE foo (a INT);
   CREATE TABLE 1 (0 ms)

   vsql> INSERT INTO foo (a) VALUES (1234);
   INSERT 1 (1 ms)

   vsql> SELECT * FROM foo;
      A
   ----
   1234
   1 row (0 ms)

   vsql> exit

Without a file (``vsql cli``), or with ``:memory:`` as the file name, the
database is in memory (see :doc:`in-memory-database`).

In a terminal, the line being typed can be edited:

- Left and right move the cursor, and Home and End (or ctrl+a and ctrl+e) go
  to the start and end of the line. Backspace and Delete work anywhere in the
  line, ctrl+w deletes the word before the cursor and ctrl+u deletes the whole
  line.
- Up and down go through the statements entered before in the same session. A
  statement over many lines is one entry, with its lines joined by a space.
  The history is kept in a file, so it's shared with other sessions (see
  below).
- ctrl+d on an empty line ends the input, like ``exit``.
- Lines that are pasted, or typed while a statement runs, are shown after the
  prompt of each line when they're read, as if they were typed there.

When the input isn't a terminal (such as ``echo "VALUES 1;" | vsql cli``, or a
script), plain lines are read, so the keys aren't interpreted. On Windows, the
console's own line editing and history are used.

In a terminal, the history is kept in ``~/.vsql_history``, so every session
shares it. The history starts with the statements in the file, so up starts
with the last one, and each statement entered is appended to the file as one
line. A statement that's the same as the one before it isn't added again, and
``exit`` isn't added. ``-history`` uses another file (which is created if it
doesn't exist), and ``-history ''`` doesn't use a file:

.. code-block:: text

   $ vsql cli -history ./project_history test.vsql

If the file can't be written, a warning is shown when the shell starts and the
statements aren't saved for the rest of the session, so the shell has to be
restarted after fixing it. The file isn't used when the input isn't a terminal,
so scripts don't add to it, or on Windows.

The shell is direct invocation of SQL (ISO/IEC 9075-2:2023, Clause 22,
"Direct invocation of SQL"):

- Each statement ends with a semicolon, so it can be over many lines (``->``
  is shown until the statement is finished). A statement without a semicolon at
  the end of the input is a syntax error.
- A statement can't contain a parameter (``?`` or ``:name``), since there's
  nothing to provide its value.
- By default, a statement that isn't inside a :doc:`start-transaction` is
  committed when it finishes (autocommit). The SQL standard doesn't have
  autocommit, so use ``-autocommit=false`` to follow it: any statement other
  than ``SET CATALOG``, ``SET SCHEMA`` and ``SET CONSTRAINTS`` then starts a
  transaction (if there isn't one), which stays active until a :doc:`commit`
  or :doc:`rollback`. ``START TRANSACTION`` must be the first statement of a
  transaction, otherwise it's ``25001``, and other connections don't see the
  changes until it's committed. At the end of the input (or ``exit``), an active
  transaction is committed.
- A transaction that is still active when the shell stops any other way (such
  as with ctrl+c), or a ``START TRANSACTION`` that isn't finished with
  autocommit, is rolled back.
- The file is the default connection. :doc:`connect` opens other files as
  other connections, and :doc:`set-connection` and :doc:`disconnect` select
  and close them. Only one connection can have an active transaction.
- A query with no rows raises ``02000`` (no data), which is shown as a notice.
- The null value is shown as ``NULL``.

.. code-block:: text

   $ vsql cli -autocommit=false test.vsql
   vsql> INSERT INTO foo (a)
      ->   VALUES (5678);
   INSERT 1 (1 ms)

   vsql> COMMIT;
   COMMIT (0 ms)

``-format`` changes how the rows of a result are shown:

- ``table`` is the default.
- ``json`` is an array of objects with the column names as keys, with each
  value on its own line (the same as ``vsql out -format json``).
- ``compactjson`` is the same as ``json`` on one line.
- ``csv`` and ``tsv`` are the same as ``vsql out -format csv`` and
  ``vsql out -format tsv``.
- ``sqlite`` is the values separated by ``|``, without padding or quotes, like
  the list mode of ``sqlite3``. It's shorter than a ``table``, but a value with
  a ``|`` in it can't be told apart.

The JSON values are the same as ``vsql out`` (see :ref:`cli:out`): integers are
numbers, booleans are ``true`` or ``false``, ``NULL`` and ``UNKNOWN`` are
``null``, and everything else is a string:

.. code-block:: text

   $ vsql cli -format json test.vsql
   vsql> SELECT * FROM foo;
   [
     {
       "A": 1234
     },
     {
       "A": 5678
     }
   ]
   2 rows (0 ms)

   $ vsql cli -format compactjson test.vsql
   vsql> SELECT * FROM foo;
   [{"A":1234},{"A":5678}]
   2 rows (0 ms)

``-no-column-names`` leaves out the column names. For a ``table``, that's the
first two lines. For ``csv``, ``tsv`` and ``sqlite``, it's the first line. For
``json`` and ``compactjson``, each row is an array of its values instead of an
object:

.. code-block:: text

   $ vsql cli -format sqlite -no-column-names test.vsql
   vsql> SELECT * FROM foo;
   1234|a
   5678|b
   2 rows (0 ms)

   $ vsql cli -format compactjson -no-column-names test.vsql
   vsql> SELECT * FROM foo;
   [[1234,"a"],[5678,"b"]]
   2 rows (0 ms)

``-null`` changes how a ``NULL`` is shown in a ``table``, ``csv``, ``tsv`` or
``sqlite``, which is ``NULL`` by default. In JSON it's always ``null``, so
``-null`` is an error with ``json`` or ``compactjson``:

.. code-block:: text

   $ vsql cli -format csv -null '' test.vsql

Any other files after the first one are attached as more catalogs (see
:doc:`catalogs-and-schemas`). Each catalog is named after its file, up to the
first ``.``, and the name needs double quotes if it isn't upper case:

.. code-block:: text

   $ vsql cli main.vsql archive.vsql
   vsql> SELECT * FROM "archive".public.orders;

in
^^

``in`` is used to load a SQL, CSV, TSV or JSON file into a database:

.. code-block:: text

   $ vsql in mydatabase.vsql < myfile.sql

Only problems are printed. ``-verbose`` also prints a line for each statement
that's run:

.. code-block:: text

   $ vsql in -file myfile.sql -single-transaction -verbose mydatabase.vsql
   0 0/1589 START TRANSACTION
   2 45/1589 CREATE TABLE 1
   9 212/1589 WARNING 01003 null value eliminated in set function
   9 212/1589 SELECT 3
   14 260/1589 ERROR 23505 violates unique constraint: PRIMARY KEY on "mydatabase".PUBLIC.T
   0 260/1589 ROLLBACK

Every line has the line of the file that it's for (0 if it isn't in the file), the
bytes read of the file including that statement, and the size of the file (``?``
for stdin). Then it's the result of the statement, where a statement that returns
rows has the number of rows, or ``ERROR``, ``WARNING`` or ``NOTICE`` with a SQLSTATE
and the message. The SQLSTATE is ``HY000`` for a problem that doesn't have its own,
such as a row that can't be read. So ``awk '$3 == "ERROR"'`` is only the errors.

Everything goes to stdout. A ``NOTICE`` needs ``-verbose``. A ``ROLLBACK`` is always
printed. The exit code is non-zero if anything failed.

The file is read as it's imported, so a problem is only found when it gets there.

You can generate a valid SQL file from an existing database with ``vsql out``.

Options must be before the file. These can be used with each ``-format``:

.. list-table::
   :header-rows: 1

   * - Option
     - ``sql``
     - ``csv``
     - ``tsv``
     - ``json``
   * - ``-compat``
     - ✅
     -
     -
     -
   * - ``-continue-on-error``
     - ✅
     - ✅
     - ✅
     - ✅
   * - ``-create-table``
     -
     - ✅
     - ✅
     - ✅
   * - ``-file``
     - ✅
     - ✅
     - ✅
     - ✅
   * - ``-format``
     - ✅
     - ✅
     - ✅
     - ✅
   * - ``-ignore-unsupported``
     - ✅
     -
     -
     -
   * - ``-isolation``
     - ✅
     - ✅
     - ✅
     - ✅
   * - ``-map``
     -
     - ✅
     - ✅
     - ✅
   * - ``-schema``
     - ✅
     - ✅
     - ✅
     - ✅
   * - ``-single-transaction``
     - ✅
     -
     -
     -
   * - ``-table``
     -
     - ✅
     - ✅
     - ✅
   * - ``-verbose``
     - ✅
     - ✅
     - ✅
     - ✅

The options are:

- ``-compat``: The dialect of a SQL file. It's ``vsql`` by default, or ``sqlite3``
  (see below).
- ``-continue-on-error``: Show errors, but continue to process the input. A
  non-zero exit code will be returned if any of the statements failed.
- ``-create-table``: Create ``-table`` with these definitions of its columns, such
  as ``"ID INTEGER, NAME VARCHAR(100)"``.
- ``-file``: Read from this file instead of stdin.
- ``-format``: ``sql``, ``csv``, ``tsv`` or ``json``. The default is the
  extension of ``-file``, otherwise ``sql``.
- ``-ignore-unsupported``: Show a warning for ``CREATE VIEW``, ``CREATE TRIGGER``
  and ``CREATE INDEX`` if they can't be run, instead of an error. ``CREATE VIEW``
  and ``CREATE INDEX`` are supported (see :doc:`create-view` and
  :doc:`create-index`), but some forms of them aren't, such as an index with a
  ``WHERE``. The import can then finish without them, so anything that relies on
  them (such as a ``UNIQUE`` index) isn't there.
- ``-isolation``: The isolation level of each transaction (see
  :doc:`transactions`): ``read-uncommitted``, ``read-committed``,
  ``repeatable-read`` or ``serializable`` (the default). Other connections can't
  commit during a ``serializable`` transaction, such as an import with
  ``-single-transaction``.
- ``-map``: ``field=column`` puts a field of the file into a column, and can be
  used more than once. Fields that aren't mapped aren't imported. The default is
  that each field goes to the column with its name.
- ``-schema``: The current schema for a SQL file, or the schema of ``-table``.
  The default is ``PUBLIC``.
- ``-single-transaction``: Run a SQL file in one transaction. If it stops at an
  error, it's rolled back so nothing is changed. It's an error if the file has its
  own ``START TRANSACTION``, ``COMMIT`` or ``ROLLBACK``.
- ``-table``: The table to import a CSV, TSV or JSON file into. A name is in
  upper case unless it's in double quotes.
- ``-verbose`` or ``-v``: Print each statement as above.

A CSV, TSV or JSON file is always in one transaction, with ``INSERT``\ s of up to
200 rows. If one fails, its rows are run one at a time to find those that are
wrong. A row that can't be read (such as a quote that's never closed) always stops
the import and rolls it back, even with ``-continue-on-error``.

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
~~~~~~~~~~~~~~~~~~~~~

``-compat sqlite3`` loads SQL that's written for SQLite, such as the output of
its ``.dump`` command:

.. code-block:: text

   $ vsql in -file Chinook_Sqlite.sql -compat sqlite3 -ignore-unsupported -single-transaction mydatabase.vsql

This is what's different:

- A name is in upper case, whether it's written as ``[Album]``, ``"Album"``, in
  backticks or as ``Album``, because names aren't case sensitive in SQLite. So all
  of these are the table ``ALBUM``.

- ``NVARCHAR`` is ``VARCHAR``, ``NCHAR`` is ``CHARACTER``, and ``DATETIME`` is
  ``TIMESTAMP(0) WITHOUT TIME ZONE``. Strings are converted for a ``DATETIME``
  column in the ``VALUES`` of an ``INSERT``.

- ``DROP TABLE IF EXISTS`` is fine if the table doesn't exist. It still fails if
  another table has a ``FOREIGN KEY`` to it, so a file that drops its tables first
  can only be loaded once into the same database.

- A ``CREATE INDEX`` is run after everything else, so that each index is built
  once, instead of being changed by every ``INSERT``. Its line is still its own
  line.

- A ``FOREIGN KEY`` of a table is added after everything else (including the
  indexes, so that it uses an index on its columns), so it can refer to a table
  that's created later, and it's checked once all of the rows are there. Its line
  is the line of the table.

- ``PRAGMA`` is ignored. ``BEGIN`` and ``END`` are ``START TRANSACTION`` and
  ``COMMIT``.

Anything else that isn't supported by vsql, such as ``AUTOINCREMENT`` or a column
without a type, is an error.

module
^^^^^^

``module`` compiles an SQL-client module (with ``LANGUAGE C``) into a C header
and source file next to it, which call libvsql (see :doc:`sql-client-modules`):

.. code-block:: sh

   vsql module example.mod     # creates example.h and example.c

If the module has an error, nothing is created and the error is shown, such as
``Error 42601: syntax error: procedure add_item: host parameter :id is not
declared``.

precompile
^^^^^^^^^^

``precompile`` turns an embedded SQL C program (with ``EXEC SQL`` statements)
into a C file next to it, which calls libvsql (see :doc:`embedded-sql-c`):

.. code-block:: sh

   vsql precompile example.sqc           # creates example.c
   vsql precompile -module example.sqc   # also creates example.mod

If the program has an error, nothing is created and the error is shown, such as
``Error 42601: syntax error: line 12: host variable :id is not defined``.

out
^^^

``out`` will export schema and data in SQL format, or the result of a query as
CSV, TSV or JSON:

.. code-block:: text

   $ vsql out mydatabase.vsql > myfile.sql
   $ cat myfile.sql
   START TRANSACTION;

   CREATE TABLE "PUBLIC"."BAR" (
     "X" INTEGER
   );

   INSERT INTO "PUBLIC"."BAR" ("X") VALUES (1234);

   COMMIT;

The output can be loaded into a new database with the ``in`` command, so it can
be used as a backup. All names are quoted so that their case is kept. Sequences
are restored to the same next value. The indexes of a table (see
:doc:`create-index`) are created after its rows, so that each one is built once.
The index of a ``UNIQUE`` constraint isn't in the output, because the constraint
creates it.

A table comes after the tables that its foreign keys reference (otherwise the
tables are in the order of their names), so its foreign keys are part of its
``CREATE TABLE`` and its rows come after the rows that they reference. A foreign
key is added with ``ALTER TABLE ... ADD CONSTRAINT`` at the end instead when
that's not possible:

- The tables reference each other (a cycle). The first of them by name is
  created first, and its foreign keys to the others are added at the end.
- The table references itself, because its rows might reference a row that comes
  after them. With ``-schema-only`` there are no rows, so it's part of the
  ``CREATE TABLE``.
- It references a table in a schema that comes after it, or a table that isn't
  in the output.
- It uses an index of the table that isn't made by its ``CREATE TABLE``, or it
  has its own index as well as the index of a ``UNIQUE`` constraint, so that the
  table ends up with the same indexes.

Views (see :doc:`create-view`) come last, with the query as it was written. A
view comes after the views that it reads (otherwise they're in the order of
their names). With ``-no-schema``, the names in the query don't change, so they
need to be found in the schema that the output is loaded into. ``-data-only``
leaves them out.

Options must be before the file. These can be used with each ``-format``:

.. list-table::
   :header-rows: 1

   * - Option
     - ``sql``
     - ``csv``
     - ``tsv``
     - ``json``
   * - ``-compat``
     - ✅
     -
     -
     -
   * - ``-create-public-schema``
     - ✅
     -
     -
     -
   * - ``-data-only``
     - ✅
     -
     -
     -
   * - ``-exclude``
     - ✅
     -
     -
     -
   * - ``-file``
     - ✅
     - ✅
     - ✅
     - ✅
   * - ``-format``
     - ✅
     - ✅
     - ✅
     - ✅
   * - ``-include``
     - ✅
     -
     -
     -
   * - ``-no-column-names``
     -
     - ✅
     - ✅
     - ✅
   * - ``-no-schema``
     - ✅
     -
     -
     -
   * - ``-no-transaction``
     - ✅
     -
     -
     -
   * - ``-null``
     -
     - ✅
     - ✅
     -
   * - ``-query``
     -
     - ✅
     - ✅
     - ✅
   * - ``-schema-only``
     - ✅
     -
     -
     -

The options are:

- ``-compat``: With ``sql``, write it for ``vsql`` (the default), ``sqlite3``,
  ``mysql`` or ``postgresql``. See `Loading into another database`_.
- ``-create-public-schema``: With ``sql``, ``CREATE SCHEMA "PUBLIC";`` will be
  included in the output. By default it is not included because it is provided
  implicitly with a vsql database.
- ``-data-only``: With ``sql``, write only the rows, and the positions of sequences
  and identity columns (not the indexes). The tables are in the same order as
  without it, so a table comes after the tables that it references, other than
  in the cases above. It can't be used with
  ``-schema-only``.
- ``-exclude``: Leave out the objects that match this pattern, even if they were
  included. It can be used more than once. An index is in the output with its
  table, so it's matched by the name of the table.
- ``-file``: Write to this file instead of stdout. If the export fails, the file
  isn't changed.
- ``-format``: ``sql`` (the default), ``csv``, ``tsv`` or ``json``. All except
  ``sql`` need ``-query``, and ``sql`` can't be used with it.
- ``-include``: Only include the objects that match this pattern. It can be used
  more than once. Without it, all objects are included, which is the same as
  ``*.*``. It's an error if a pattern doesn't match anything.
- ``-no-column-names``: With ``csv`` or ``tsv``, leave out the first line of
  column names. With ``json``, each row is an array of its values instead of an
  object.
- ``-no-schema``: With ``sql``, leave the schema out of every name and don't write
  ``CREATE SCHEMA``, so everything is loaded into the current schema. Tables or
  sequences with the same name in different schemas will have the same name in
  the output, so use ``-include`` or ``-exclude`` if that's a problem. It can't be
  used with ``-create-public-schema``.
- ``-no-transaction``: With ``sql``, leave out ``START TRANSACTION`` and
  ``COMMIT``. By default they're around the output, so that loading it either
  works or doesn't change anything.
- ``-null``: With ``csv`` or ``tsv``, write ``NULL`` as this instead of leaving
  it empty, such as ``-null '\N'``.
- ``-query``: Export the result of a query, instead of the schema and data. It
  can't be used with ``-include`` or ``-exclude``.
- ``-schema-only``: With ``sql``, write only the definitions, without the rows or
  the positions of sequences and identity columns. It can't be used with
  ``-data-only``.

Loading into another database
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

``-compat`` writes SQL that can be loaded by another database:

.. code-block:: sh

   $ vsql out -compat sqlite3 mydatabase.vsql | sqlite3 my.db
   $ vsql out -compat mysql mydatabase.vsql | mysql mydb
   $ vsql out -compat postgresql mydatabase.vsql | psql mydb

A name that wasn't delimited is stored in upper case by vsql, and it's written in
lower case, so that ``SELECT * FROM foo`` still works. Other names don't change.
Tables in ``PUBLIC`` go into the default schema of the connection. Other schemas
are ``CREATE SCHEMA`` in PostgreSQL and MySQL (where it's a database). SQLite
doesn't have schemas, so ``foo.bar`` becomes the table ``foo_bar`` (and an index
``baz`` of that table becomes ``foo_baz``). An index has the same name as it does
in vsql, so it can't be the same as the name of a table (or, in PostgreSQL, a
``UNIQUE`` or ``PRIMARY KEY`` constraint) in the same schema.

Each database has its own types for these, and any other type doesn't change:

.. list-table::
   :header-rows: 1

   * - vsql
     - ``sqlite3``
     - ``mysql``
   * - ``CHARACTER(n)``, over 255
     -
     - ``VARCHAR(n)``
   * - ``CHARACTER VARYING``, without a length or over 768
     -
     - ``LONGTEXT``
   * - ``REAL``
     -
     - ``FLOAT``
   * - ``DECIMAL`` or ``NUMERIC``, without a precision
     -
     - ``DECIMAL(65, 30)``
   * - ``DATE``
     - ``DATE``, stored as text
     -
   * - ``TIME WITHOUT TIME ZONE``
     - ``TIME``, stored as text
     - ``TIME(p)``
   * - ``TIME WITH TIME ZONE``
     - ``TIME``, stored as text with the offset
     - ``VARCHAR(30)``, so that the offset is kept
   * - ``TIMESTAMP WITHOUT TIME ZONE``
     - ``TIMESTAMP``, stored as text
     - ``DATETIME(p)``
   * - ``TIMESTAMP WITH TIME ZONE``
     - ``TIMESTAMP``, stored as text with the offset
     - ``DATETIME(p)``, stored as UTC

PostgreSQL has all of the types, except that an identity column can't be
``DECIMAL`` or ``NUMERIC``, so it's a ``BIGINT``.

The output always has to load, so anything that the database doesn't have is left
out with a ``--`` comment above the statement it would have been in:

- A sequence, in SQLite and MySQL.
- An identity column becomes ``AUTO_INCREMENT`` in MySQL and ``AUTOINCREMENT`` in
  SQLite, if it's an integer that counts up by 1. In SQLite it also has to be the
  only column of the ``PRIMARY KEY``. Otherwise, it's a normal column that keeps
  its values.
- A ``CHECK`` or generated column that has anything other than columns, literals,
  ``ABS``, ``COALESCE``, ``LOWER``, ``NULLIF``, ``UPPER``, the logical and
  comparison operators, ``+``, ``-``, ``*`` and ``||``. A generated column that's
  left out is a normal column that keeps its values.
- A ``DEFAULT`` of ``CURRENT_CATALOG`` or ``CURRENT_SCHEMA``, in SQLite and MySQL.
- An index in MySQL that has a ``LONGTEXT`` column, or a key that can be over
  3072 bytes (four for each character of a ``CHAR`` or ``VARCHAR`` column).
- A view, in every database, because its query is vsql's SQL. Its comment is at
  the end, and has the ``CREATE VIEW`` so that it can be rewritten by hand.

These are left out without a comment: ``NOT NULL`` constraint names,
``DEFERRABLE`` and ``INITIALLY DEFERRED`` in SQLite and MySQL (the constraint is
checked immediately), and ``SET DEFAULT`` of a foreign key in MySQL, because InnoDB
doesn't have it.

MySQL needs to be at least 8.0.19. It commits at each ``CREATE`` and ``ALTER``, so
a failed load can't be completely undone, even with the transaction. A key on a
``CHARACTER VARYING`` that's over 768 characters or has no length won't load,
because the key would be too long.

Selecting objects
~~~~~~~~~~~~~~~~~

The patterns of ``-include`` and ``-exclude`` are in the form ``schema.name``,
where each part can have the wildcards ``*``, ``?`` and ``[...]``. Case is
ignored, so there's no way to select ``"foo"`` but not ``FOO``. Remember to quote
them so that they aren't expanded by your shell.

.. code-block:: text

   $ vsql out -include 'sales.*' -exclude '*.tmp_*' mydatabase.vsql

They select sequences, tables (with their rows), foreign keys and views, by the
name of each. Other constraints and identity columns are part of their table. A schema
is included if any of its objects are, and a schema with nothing in it is
included unless it's ruled out by the schema of the patterns, such as
``-exclude 'foo.*'``.

Nothing else is added or removed for you, so the output might not load. For
example, leaving out a table doesn't leave out the foreign keys that reference
it, use another ``-exclude`` for those.

``INFORMATION_SCHEMA`` is never included, and it's an error to include it by
name. ``VSQL_APP`` (the tabs and history of ``vsql app``) is included
like any other schema, so use ``-exclude 'VSQL_APP.*'`` to leave it out.

Exporting a query
~~~~~~~~~~~~~~~~~

``-query`` must be one query. It's also how to export a table as CSV, TSV or
JSON, since ``TABLE foo`` is short for ``SELECT * FROM foo``:

.. code-block:: text

   $ vsql out -format csv -query 'TABLE foo' mydatabase.vsql

- ``csv`` follows RFC 4180, with ``\r\n`` at the end of each line. ``tsv`` has
  the same rules, with a tab between values and ``\n`` at the end of each line. A
  ``NULL`` is empty (see ``-null``). A string that's empty, or the same as
  ``-null``, is written in quotes to tell it apart.
- ``json`` is an array of objects with the column names as keys, and each value
  on its own line. Integers are numbers, booleans are ``true`` or ``false``,
  ``NULL`` and ``UNKNOWN`` are ``null``, and everything else is a string as it's
  shown in a result, so decimals stay exact.

Each ``?`` in the query gets its value from an environment variable: ``P1`` for
the first, ``P2`` for the second, and so on. Since the value isn't part of the
SQL, it doesn't need to be escaped:

.. code-block:: text

   $ P1="O'Brien" vsql out -format json -query 'SELECT * FROM t WHERE name = ?' mydatabase.vsql

It's an error if any of them aren't set. A value is always a string, so use a
``CAST`` for anything else, such as ``CAST(? AS INTEGER)``. ``\N`` is ``NULL``, and
a variable that's set but empty is an empty string.

server
^^^^^^

``server`` will start the PostgreSQL-compatible server for a database file. You
may connect to it with one of the :doc:`supported PostgreSQL clients
<postgresql-clients>`. See :doc:`server`.

.. code-block:: text

   $ vsql server mydb.vsql
   ready on 127.0.0.1:3210

Options are:

- ``-host``: Address to listen on (default 127.0.0.1). Use ``0.0.0.0`` or
  ``::`` to accept clients from other machines.
- ``-port`` or ``-p``: Port number (default 3210).
- ``-verbose`` or ``-v``: Verbose (show all messages in and out of the server).

up
^^

``up`` replaces the ``vsql`` binary that's running with the one from the
`latest release <https://github.com/elliotchance/vsql/releases/latest>`_ for the
same OS and architecture, so that it can be kept up to date:

.. code-block:: text

   $ vsql up
   Downloading vsql-v1.6.78-macos-arm64.zip
   Replaced /Users/me/.local/bin/vsql with vsql v1.6.78

The latest release is the newest one that has a zip for the OS and architecture
(a release's zips are added a while after it's published). It does nothing if
it's already the latest release. It needs ``curl``, which
macOS, Windows 10 and most Linux distributions include, and it must be able to
write to the directory of the binary (use ``sudo`` for one that's installed in
``/usr/local/bin``). Only the ``vsql`` binary is replaced, not the library in
the zip (see :doc:`language-c`).

On Windows the binary can't be replaced while it's running, so the old one is
renamed to ``vsql.exe.old``, which the next ``vsql up`` deletes.

Options are:

- ``-force`` or ``-f``: Replace it even if it's already the latest release, or
  if it wasn't built for a release (such as one compiled from source, which has
  no version or one like ``v1.8.5-12-g1a2b3c4``), which is otherwise an error.

version
^^^^^^^

``version`` shows the current version:

.. code-block:: sh

   vsql version

Options are:

- ``-verbose`` or ``-v``: Show how vsql was built, as shell variables, sorted
  by name:

.. code-block:: text

   VSQL_BUILD_COMMIT='6b3d76f0a1c2e4d5b6a7f8091a2b3c4d5e6f7081'
   VSQL_BUILD_C_COMPILER='clang'
   VSQL_BUILD_DATE='2026-11-12'
   VSQL_BUILD_VERSION='v1.5.0'
   VSQL_BUILD_V_COMMIT='5634a1f'
   VSQL_BUILD_V_VERSION='0.5.2'

The variable is empty when the item has no value, such as
``VSQL_BUILD_COMMIT`` for a build that isn't a release or from a git checkout
(see :doc:`functions-build`). The output can be run
by a shell:

.. code-block:: sh

   eval "$(vsql version -v)"
   echo "$VSQL_BUILD_COMMIT"

The same values are returned by ``vsql.build_commit()``,
``vsql.build_c_compiler()``, ``vsql.build_date()``, ``vsql.build_version()``,
``vsql.build_v_commit()`` and ``vsql.build_v_version()`` in V.
In SQL, they're returned by ``BUILD_COMMIT()``, ``BUILD_C_COMPILER()``,
``BUILD_DATE()``, ``BUILD_VERSION()``, ``BUILD_V_COMMIT()`` and
``BUILD_V_VERSION()`` (see :doc:`functions-build`).
