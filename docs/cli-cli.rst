vsql cli
========

``cli`` gives a command prompt for SQL statements. If the file does not exist,
``cli`` creates it. It shows the results as a table, with numbers aligned on
the right. To stop, type ``exit`` (or push ctrl+d):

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

If you do not give a file (``vsql cli``), or if the file name is ``:memory:``,
the database is in memory (see :doc:`in-memory-database`).

The options are:

.. list-table::
  :header-rows: 1

  * - Option
    - What it does
    - Default

  * - ``-autocommit``
    - Commits each statement that is not in a transaction (see
      `Direct Invocation of SQL`_).
    - ``true``

  * - ``-execute``
    - Runs the statements and stops (see `Execute`_).
    - None

  * - ``-extension``
    - A shared library with dynamic extensions to load on each connection. You
      can give it more than one time, and they load in that order. See
      :ref:`language-c:Extensions`.
    - None

  * - ``-format``
    - How the rows of a result show (see `Formats`_).
    - ``table``

  * - ``-fs-read-only``, ``-fs-write-only`` and ``-fs-read-write``
    - Gives the file functions access to a file or directory (see
      `File Functions`_).
    - None

  * - ``-history``
    - The history file (see `History`_).
    - ``~/.vsql_history``

  * - ``-no-column-names``
    - Removes the column names from the results (see `Formats`_).
    - Off

  * - ``-null``
    - The text for a ``NULL`` (see `Formats`_).
    - ``NULL``

.. contents::
   :local:

Time
----

The time after each result is the time of the statement, in seconds (with a
maximum of 3 decimal places). If the statement waited for 0.01 seconds or
more, the time has two parts. One part is the time that it waited. The other
part is the time of the remaining work (execution). The two parts add up to the total. A statement can
wait for:

- A lock, such as for the SQL-transaction of a different connection to end.
- The disk, to read pages or to commit.
- ``SLEEP``.

.. code-block:: text

   vsql> UPDATE foo SET a = 2;
   UPDATE 1 (8.25s = 0.15s execution + 8.1s lock wait)

   vsql> SELECT COUNT(*) FROM genres;
   1 row (0.381s = 0.006s execution + 0.375s disk wait)

   vsql> VALUES SLEEP(2);
   1 row (2.001s = 0.001s execution + 2s sleep)

``VSQL.LAST_EXPLAIN`` shows more of the time of the last statement (see
:doc:`explain`).

Long Values and Wide Tables
---------------------------

A value with newlines shows on more than one line. A divider separates that
row from the rows next to it, thus it reads as one row:

.. code-block:: text

   vsql> SELECT * FROM (VALUES (1, U&'one\000Aline'), (2, 'two lines')) AS t (id, s);
   ID | S
   ---+----------
    1 | one
      | line
   ---+----------
    2 | two lines
   2 rows (0s)

A table that is wider than the terminal shows in numbered bands of columns.
The column names have one line for each band. Each row has the same lines,
with the number of the band at the start. Thus, the values align under their
names. If one column is wider than the terminal, its values wrap.

This occurs
only when the output is a terminal. In a file, in a pipe or with ``-execute``,
the table does not change. You can also use ``-format vertical`` (see
`Formats`_) for a wide table:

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

Execute
-------

``-execute`` runs statements and stops. It does not read them from the input.
It prints only the results (not the version or a prompt):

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

- The last statement does not need a semicolon, the same as ``psql -c``.
- You can give ``-execute`` more than one time. ``cli`` runs them in order.
- It stops at the first statement that fails, and the exit code is 1.
  Otherwise, the exit code is 0.
- When a statement is complete, ``cli`` commits it (autocommit), the same as
  the shell. With ``-autocommit=false``, ``cli`` commits the SQL-transaction
  after the last statement. If a statement fails, ``cli`` rolls it back.

File Functions
--------------

``-fs-read-only``, ``-fs-write-only`` and ``-fs-read-write`` give a file or
directory to the file functions (such as ``READ_FILE``). The functions can
read it, change it, or read and change it. Give it as ``path`` or
``path:name``. You can give each option more than one time. Each connection
uses them (also ``CONNECT TO``):

.. code-block:: text

   $ vsql cli -fs-read-only data:/in -fs-write-only out.csv -execute "VALUES WRITE_FILE('/out.csv', READ_FILE('/in/a.csv'))"

See :doc:`functions-file`.

Line Editing
------------

In a terminal, you can edit the line that you type:

.. list-table::
  :header-rows: 1

  * - Key
    - What it does

  * - Left and right
    - Move the cursor.

  * - Home and End (or ctrl+a and ctrl+e)
    - Go to the start and to the end of the line.

  * - Backspace and Delete
    - Delete a character. They work at all positions in the line.

  * - ctrl+w
    - Deletes the word before the cursor.

  * - ctrl+u
    - Deletes the full line.

  * - Up and down
    - Go through the statements that you entered before (see `History`_). A
      statement on many lines is one entry, with a space between its lines.

  * - ctrl+d on an empty line
    - Ends the input, the same as ``exit``.

  * - ctrl+c
    - Discards the line and the statement that is not complete, and shows a
      new prompt.

When you paste lines, or type lines while a statement runs, ``cli`` shows each
line after its prompt when it reads the line. Thus, they show as if you typed
them there.

When the input is not a terminal (such as a pipe or a script), ``cli`` reads
plain lines, and the keys have no special function.
On Windows, ``cli`` uses the line editing and history of the console.

History
-------

In a terminal, ``cli`` keeps the history in ``~/.vsql_history``, and all
sessions share it. The history starts with the statements in the file. Thus,
up starts with the last statement. ``cli`` adds each statement that you enter
to the end of the file, as one line. It does not add a statement that is the
same as the statement before it, and it does not add ``exit``.

``-history`` uses a different file. If the file does not exist, ``cli``
creates it. ``-history ''`` uses no file:

.. code-block:: text

   $ vsql cli -history ./project_history test.vsql

If ``cli`` cannot write to the file, it shows a warning when it starts. It does
not keep the statements of that session. Correct the problem, and then start
``cli`` again. ``cli`` does not use the file on Windows, or when the input is
not a terminal. Thus, scripts do not add to it.

Direct Invocation of SQL
------------------------

When the output is a terminal, a result shown as a table (the default
``-format``) has colors. The column names are bold, the lines between the cells
are gray, and each family of types has one color:

- Strings are green.
- Numbers are cyan.
- Dates, times, timestamps and intervals are yellow.
- Booleans are magenta.
- Binary strings are blue.
- ``NULL`` is gray, so it is different from the string ``'NULL'`` (green).

The colors are only on the text, so the columns still line up. The start of an
error (such as ``Error 42601:``) is red, the start of a warning (such as
``Warning 01004:``) is yellow, and the start of a notice (such as
``Notice 02000:``) is gray. The colors are the terminal's standard colors, so
they follow its theme.

In a terminal, the SQL also has colors while it is typed. A value has the same
color as in a table, such as ``'abc'`` (green), ``DATE '2026-12-02'`` (yellow,
but not the qualifier of an interval, such as ``DAY``), ``TRUE`` (magenta),
``X'BEEF'`` (blue) and ``NULL`` (gray). The other key words are bold blue,
parameters (``?`` and ``$1``) are underlined, comments are gray and italic (if
the terminal can show italic), and the prompt (``vsql>`` and ``->``) is gray. A
string or comment that is not finished on one line carries on into the next
lines of the same statement.

There are no colors in the SQL when the input is not a terminal. A table has no
colors when the output is not a terminal (such as when it goes to a pipe or a
file). There are no colors on Windows. Use ``-no-color``, or set the
``NO_COLOR`` environment variable (see https://no-color.org), to turn them off:

.. code-block:: text

   $ vsql cli -no-color test.vsql

The shell is direct invocation of SQL (ISO/IEC 9075-2:2023, Clause 22,
"Direct invocation of SQL"):

- Each statement ends with a semicolon. Thus, a statement can be on many
  lines (the prompt is ``->`` until the statement is complete). A statement
  without a semicolon at the end of the input is a syntax error.
- A statement cannot contain a parameter (``?`` or ``:name``), because nothing
  gives its value.
- By default, ``cli`` commits each statement that is not in a
  :doc:`start-transaction` when it is complete (autocommit). The SQL standard
  does not have autocommit. To follow the standard, use ``-autocommit=false``
  (see below).
- ctrl+c while a statement runs stops only that statement. The statement fails
  with ``57014`` (query canceled), and the database does not change. An active
  transaction stays active, and the shell shows the next prompt.
- ctrl+c while the rows of a result show stops them with ``57014`` (query
  canceled). ctrl+c never stops the shell.
- With autocommit, if a ``START TRANSACTION`` is not complete at the end, ``cli``
  rolls it back.
- The file is the default connection. :doc:`connect` opens other files as
  other connections. :doc:`set-connection` selects a connection, and
  :doc:`disconnect` closes it. Only one connection can have an active
  transaction.
- A query with no rows raises ``02000`` (no data), which shows as a notice.
- The null value shows as ``NULL``.

With ``-autocommit=false``:

- A statement starts a transaction if there is no transaction. But
  ``SET CATALOG``, ``SET SCHEMA`` and ``SET CONSTRAINTS`` do not start a
  transaction.
- The transaction stays active until a :doc:`commit` or a :doc:`rollback`.
  Other connections do not see the changes until the commit.
- ``START TRANSACTION`` must be the first statement of a transaction.
  Otherwise, it is a ``25001`` error.
- At the end of the input (or ``exit``), ``cli`` commits an active
  transaction.

.. code-block:: text

   $ vsql cli -autocommit=false test.vsql
   vsql> INSERT INTO foo (a)
      ->   VALUES (5678);
   INSERT 1 (0.001s)

   vsql> COMMIT;
   COMMIT (0s)

Formats
-------

``-format`` changes how the rows of a result show:

.. list-table::
  :header-rows: 1

  * - Format
    - How the rows show

  * - ``table``
    - As a table. This is the default.

  * - ``vertical``
    - Each value on its own line, after its column name, with a divider
      between the rows. It is easier to read than a ``table`` when a row has
      many columns, or long values.

  * - ``json``
    - An array of objects, with the column names as keys. Each value is on its
      own line (the same as ``vsql out -format json``).

  * - ``compactjson``
    - The same as ``json``, on one line.

  * - ``csv`` and ``tsv``
    - The same as ``vsql out -format csv`` and ``vsql out -format tsv``.

  * - ``sqlite``
    - The values with ``|`` between them, without padding or quotes, the same
      as the list mode of ``sqlite3``. It is shorter than a ``table``. But if a
      value contains a ``|``, you cannot see where the value ends.

.. code-block:: text

   $ vsql cli -format vertical test.vsql
   vsql> SELECT * FROM products;
   NAME  | Bagel
   PRICE | 2.25
   ------+-------
   NAME  | Coffee
   PRICE | 4.50
   2 rows (0s)

The JSON values are the same as for ``vsql out`` (see :doc:`cli-out`).
Integers are numbers, and booleans are ``true`` or ``false``. ``NULL`` and
``UNKNOWN`` are ``null``. All other values are strings:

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

``-no-column-names`` removes the column names:

.. list-table::
  :header-rows: 1

  * - Format
    - What it removes

  * - ``table``
    - The first two lines.

  * - ``vertical``
    - The name before each value. Each line is only the value.

  * - ``csv``, ``tsv`` and ``sqlite``
    - The first line.

  * - ``json`` and ``compactjson``
    - The keys. Each row is an array of its values, not an object.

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

``-null`` changes the text for a ``NULL`` in a ``table``, ``vertical``,
``csv``, ``tsv`` or ``sqlite``. The default is ``NULL``. In JSON, a ``NULL`` is
always ``null``. Thus, a different ``-null`` with ``json`` or ``compactjson`` is
an error:

.. code-block:: text

   $ vsql cli -format csv -null '' test.vsql

Catalogs
--------

``cli`` attaches all files after the first file as more catalogs (see
:doc:`catalogs-and-schemas`). The name of each catalog is the name of its
file, up to the first ``.``. If the name is not in uppercase, it must have
double quotes:

.. code-block:: text

   $ vsql cli main.vsql archive.vsql
   vsql> SELECT * FROM "archive".public.orders;
