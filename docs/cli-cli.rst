vsql cli
========

``cli`` provides a command prompt for running SQL statements. The file is
created if it doesn't exist. Results are shown as a table, with numbers
right-aligned. Type ``exit`` (or press ctrl+d) to leave:

.. code-block:: text

   $ vsql cli test.vsql
   vsql> CREATE TABLE foo (a INT);
   CREATE TABLE 1 (0s)

   vsql> INSERT INTO foo (a) VALUES (1234);
   INSERT 1 (0.001s)

   vsql> SELECT * FROM foo;
      A
   ----
   1234
   1 row (0s)

   vsql> exit

The time after each result is how long the statement took, in seconds (with
no more than 3 decimal places). When the statement waited for at least 0.01
seconds, the time is split into the time that it waited and the time of the
rest of the statement (execution). It can wait for a lock (such as for the
SQL-transaction of a different connection to end), for the disk (to read
pages, or to commit), or for ``SLEEP``. The parts add up to the total:

.. code-block:: text

   vsql> UPDATE foo SET a = 2;
   UPDATE 1 (8.25s = 0.15s execution + 8.1s lock wait)

   vsql> SELECT COUNT(*) FROM genres;
   1 row (0.381s = 0.006s execution + 0.375s disk wait)

   vsql> VALUES SLEEP(2);
   1 row (2.001s = 0.001s execution + 2s sleep)

``VSQL.LAST_EXPLAIN`` shows more of the time of the last statement (see
:doc:`explain`).

A value with newlines is shown on more than one line. A divider separates
that row from the rows next to it, so it reads as one row:

.. code-block:: text

   vsql> SELECT * FROM (VALUES (1, U&'one\000Aline'), (2, 'two lines')) AS t (id, s);
   ID | S
   ---+----------
    1 | one
      | line
   ---+----------
    2 | two lines
   2 rows (0s)

A table that is wider than the terminal is shown in numbered bands of columns.
The column names have one line for each band, and each row has the same
lines, with the number of the band at the start, so the values line up under
their names. A column that is wider than the terminal on its own is wrapped.
This only occurs when the output is a terminal: in a file, a pipe or with
``-execute`` the table is not changed. ``-format vertical`` (see below) is
another way to show a wide table:

.. code-block:: text

   vsql> SELECT * FROM products;
   1 | ID | NAME
   2 | DESCRIPTION                 | PRICE
   --+------------------------------------
   1 |  1 | Bagel
   2 | Freshly baked every morning |  2.25
   --+------------------------------------
   1 |  2 | Toast
   2 | Sliced and toasted to order |  3.50
   2 rows (0s)

Without a file (``vsql cli``), or with ``:memory:`` as the file name, the
database is in memory (see :doc:`in-memory-database`).

``-execute`` runs statements and exits, instead of reading them from the
input. Only the results are printed (not the version or a prompt):

.. code-block:: text

   $ vsql cli mydb.vsql -execute "VALUES 1; VALUES 'a'"
   COL1
   ----
      1
   1 row (0s)

   COL1
   ----
   a
   1 row (0s)

- Like ``psql -c``, the last statement doesn't need a semicolon.
- ``-execute`` can be given more than once, and they're run in order.
- It stops at the first statement that fails, and the exit code is 1.
  Otherwise it's 0.
- Each statement is committed when it finishes (autocommit), the same as the
  shell. With ``-autocommit=false``, the SQL-transaction is committed after the
  last statement, or rolled back when a statement fails.

``-fs-read-only``, ``-fs-write-only`` and ``-fs-read-write`` give the file
functions (such as ``READ_FILE``) a file or directory that they can read,
change, or read and change, as ``path`` or ``path:name``. Each can be given
more than once, and they're used for each connection (also ``CONNECT TO``):

.. code-block:: text

   $ vsql cli -fs-read-only data:/in -fs-write-only out.csv -execute "VALUES WRITE_FILE('/out.csv', READ_FILE('/in/a.csv'))"

See :doc:`functions-file`.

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
- ctrl+c discards the line, and a statement over many lines that isn't
  finished, and shows a new prompt.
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

When the output is a terminal, a result shown as a table (the default
``-format``) has colors. The column names are bold, the lines between the cells
are gray, and each family of types has one color:

- Strings are green.
- Numbers are cyan.
- Dates, times, timestamps and intervals are yellow.
- Booleans are magenta.
- Binary strings are blue.
- ``NULL`` is gray, so it's different from the string ``'NULL'`` (green).

The colors are only on the text, so the columns still line up. The start of an
error (such as ``Error 42601:``) is red, the start of a warning (such as
``Warning 01004:``) is yellow, and the start of a notice (such as
``Notice 02000:``) is gray. The colors are the terminal's standard colors, so
they follow its theme.

In a terminal, the SQL also has colors while it's typed. A value has the same
color as in a table, such as ``'abc'`` (green), ``DATE '2026-12-02'`` (yellow,
but not the qualifier of an interval, such as ``DAY``), ``TRUE`` (magenta),
``X'BEEF'`` (blue) and ``NULL`` (gray). The other key words are bold blue,
parameters (``?`` and ``$1``) are underlined, comments are gray and italic (if
the terminal can show italic), and the prompt (``vsql>`` and ``->``) is gray. A
string or comment that isn't finished on one line carries on into the next
lines of the same statement.

There are no colors in the SQL when the input isn't a terminal, and none in a
table when the output isn't a terminal (such as when it goes to a pipe or a
file). There are no colors on Windows. Use ``-no-color``, or set the
``NO_COLOR`` environment variable (see https://no-color.org), to turn them off:

.. code-block:: text

   $ vsql cli -no-color test.vsql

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
- ctrl+c while a statement runs stops only that statement. It fails with
  ``57014`` (query canceled) and leaves the database as it was. An active
  transaction stays active, and the shell shows the next prompt.
- ctrl+c while the rows of a result are shown stops them with ``57014`` (query
  canceled). ctrl+c never stops the shell.
- A ``START TRANSACTION`` that isn't finished with autocommit is rolled back.
- The file is the default connection. :doc:`connect` opens other files as
  other connections, and :doc:`set-connection` and :doc:`disconnect` select
  and close them. Only one connection can have an active transaction.
- A query with no rows raises ``02000`` (no data), which is shown as a notice.
- The null value is shown as ``NULL``.

.. code-block:: text

   $ vsql cli -autocommit=false test.vsql
   vsql> INSERT INTO foo (a)
      ->   VALUES (5678);
   INSERT 1 (0.001s)

   vsql> COMMIT;
   COMMIT (0s)

``-format`` changes how the rows of a result are shown:

- ``table`` is the default.
- ``vertical`` is each value on its own line, after its column name, with a
  divider between the rows. It's easier to read than a ``table`` when a row
  has many columns, or long values.
- ``json`` is an array of objects with the column names as keys, with each
  value on its own line (the same as ``vsql out -format json``).
- ``compactjson`` is the same as ``json`` on one line.
- ``csv`` and ``tsv`` are the same as ``vsql out -format csv`` and
  ``vsql out -format tsv``.
- ``sqlite`` is the values separated by ``|``, without padding or quotes, like
  the list mode of ``sqlite3``. It's shorter than a ``table``, but a value with
  a ``|`` in it can't be told apart.

.. code-block:: text

   $ vsql cli -format vertical test.vsql
   vsql> SELECT * FROM products;
   NAME  | Bagel
   PRICE | 2.25
   ------+-------
   NAME  | Coffee
   PRICE | 4.50
   2 rows (0s)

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
   2 rows (0s)

   $ vsql cli -format compactjson test.vsql
   vsql> SELECT * FROM foo;
   [{"A":1234},{"A":5678}]
   2 rows (0s)

``-no-column-names`` leaves out the column names. For a ``table``, that's the
first two lines. For ``vertical``, each line is only the value. For ``csv``,
``tsv`` and ``sqlite``, it's the first line. For ``json`` and ``compactjson``,
each row is an array of its values instead of an object:

.. code-block:: text

   $ vsql cli -format sqlite -no-column-names test.vsql
   vsql> SELECT * FROM foo;
   1234|a
   5678|b
   2 rows (0s)

   $ vsql cli -format compactjson -no-column-names test.vsql
   vsql> SELECT * FROM foo;
   [[1234,"a"],[5678,"b"]]
   2 rows (0s)

``-null`` changes how a ``NULL`` is shown in a ``table``, ``vertical``,
``csv``, ``tsv`` or ``sqlite``, which is ``NULL`` by default. In JSON it's
always ``null``, so ``-null`` is an error with ``json`` or ``compactjson``:

.. code-block:: text

   $ vsql cli -format csv -null '' test.vsql

Any other files after the first one are attached as more catalogs (see
:doc:`catalogs-and-schemas`). Each catalog is named after its file, up to the
first ``.``, and the name needs double quotes if it isn't upper case:

.. code-block:: text

   $ vsql cli main.vsql archive.vsql
   vsql> SELECT * FROM "archive".public.orders;
