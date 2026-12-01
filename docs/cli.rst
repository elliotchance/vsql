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

The JSON values are the same as ``vsql out`` (see :doc:`cli-out`): integers are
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

``in`` loads a SQL, CSV, TSV or JSON file into a database. See :doc:`cli-in`.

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

``out`` exports the schema and data of a database as SQL, or the result of a
query as CSV, TSV or JSON. See :doc:`cli-out`.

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
