.. vernacular: checked

Browser App
===========

With ``vsql app``, you can look at, query and change database files in a web
browser. Start it with one or more files. Then open the address that it
prints:

.. code-block:: text

   $ vsql app shop.vsql
   vsql v1.10.0 2026-12-19
   ready on http://127.0.0.1:3211

For its options, such as the port, see :doc:`cli-app`. The colors follow the
light or dark setting of the system. The ⓘ next to a statement (such as a
``CREATE TABLE``) or a part of the app is a link to its page in these docs.

Files
-----

Each file is a catalog. The name of the catalog is the name of its file, up to
the first ``.`` (thus, ``shop.vsql`` is ``shop``). The first file is the
current catalog, and the app attaches the other files to it. Each file has its
own colored dot, next to its name in the sidebar and in front of each of its
tabs.

Each tab is for one file. Its SQL runs in that file, and the app keeps its tabs
and history in that file (see `What the App Keeps in a File`_). When you open
the file again, the tabs are there again.

Sidebar
-------

The sidebar has a heading for each file, with the size of the file next to it.
Under the heading are the tabs of the file, and then its schemas:

- Each schema has its tables, then its views, and then its sequences.
- Each table has its columns, then its indexes and constraints.
- Each view has the columns of its result.

Only the ``PUBLIC`` schema starts open. Click a schema or a table to open or
close it. The browser keeps a record of the open and closed items. To make the
sidebar wider or narrower, drag its edge. To put it back to its default width,
double-click the edge.

A column has a colored square for its type:

.. list-table::
  :header-rows: 1

  * - Color
    - Types

  * - Blue
    - Numbers

  * - Green
    - Strings

  * - Orange
    - Dates and times

  * - Purple
    - ``BOOLEAN``

The name of a ``NOT NULL`` column has a line under it. A column in the
``PRIMARY KEY`` has a key.

The menu of a file has these items:

.. list-table::
  :header-rows: 1

  * - Item
    - What it does

  * - **Create schema**
    - Asks for the name of a new schema, and shows the ``CREATE SCHEMA`` that
      it runs.

  * - **Import**
    - Imports a file (see `Importing`_).

  * - **Load demo data**
    - See `Demo Data`_.

  * - **Export**
    - Exports the file (see `Exporting`_).

  * - **Vacuum** or **Vacuum analyze**
    - See `Vacuum`_.

  * - **Query History**
    - See `Query History`_.

  * - **Help**
    - Opens these docs.

The menu of a schema has these items:

.. list-table::
  :header-rows: 1

  * - Item
    - What it does

  * - **Add table**
    - See `Creating and Altering Tables`_.

  * - **Add sequence**
    - See `Creating and Changing Sequences`_.

  * - **Add view**
    - See `Creating and Changing Views`_.

  * - **Import**
    - Imports a file into the schema (see `Importing`_).

  * - **Export**
    - Exports the schema (see `Exporting`_).

  * - **Vacuum** or **Vacuum analyze**
    - See `Vacuum`_.

  * - **Drop schema**
    - Drops the schema.

The menu of a table has these items:

.. list-table::
  :header-rows: 1

  * - Item
    - What it does

  * - **Select**
    - Opens a new tab that runs ``SELECT *`` on the table.

  * - **Alter table**
    - See `Creating and Altering Tables`_.

  * - **Create index**
    - Creates an index (see below).

  * - **Add constraint**
    - Adds a ``CHECK``, ``UNIQUE`` or ``FOREIGN KEY`` constraint (see below).

  * - **Import** or **Export**
    - Imports a file into the table, or exports the table.

  * - **Vacuum** or **Vacuum analyze**
    - See `Vacuum`_.

  * - **Drop table**
    - Drops the table.

**Create index** asks for the columns of the index (in order), with ``ASC`` or
``DESC`` for each column, and the name of the index. It shows the
``CREATE INDEX`` that it runs. Until you change the name, the app makes it from
the names of the table and the columns. **Unique** makes it a
``CREATE UNIQUE INDEX``. Then, two rows cannot have the same values in its
columns (but they can if one of the values is ``NULL``). In the sidebar, a
unique index has a snowflake, and other indexes have a card index.

**Add constraint** shows the ``ALTER TABLE ... ADD`` that it runs:

- The name is optional. If you do not give a name, the app makes one.
- A ``CHECK`` has its expression.
- The columns of a ``UNIQUE`` or ``FOREIGN KEY`` are in the order that you
  select them.
- A ``FOREIGN KEY`` refers to a table in the same file. It refers to the
  columns of that table that you select (in order), or to its ``PRIMARY KEY``
  if you select no columns. It can have an ``ON DELETE`` and an ``ON UPDATE``
  action.

To change the ``PRIMARY KEY``, use **Alter table**.

When you put the pointer on a sequence, the app shows its ``CREATE SEQUENCE``.
It also shows the value that ``NEXT VALUE FOR`` returns next, but it does not
take the value. If the sequence is at its limit without ``CYCLE``, the value is "none".
The menu of a sequence has these items:

.. list-table::
  :header-rows: 1

  * - Item
    - What it does

  * - **Next value**
    - Opens a new tab with ``SELECT NEXT VALUE FOR`` the sequence. The tab does
      not run it until you click **Run**, because that takes the value.

  * - **Edit sequence**
    - See `Creating and Changing Sequences`_.

  * - **Drop sequence**
    - Drops the sequence.

The menu of a view has **Select** (the same as for a table), **Edit view** (see
`Creating and Changing Views`_), **Export** and **Drop view**.

An index or a constraint has a menu to drop it. If a ``FOREIGN KEY`` refers to
a ``PRIMARY KEY`` or ``UNIQUE`` constraint, the app drops the constraint with
``CASCADE``, which also drops the ``FOREIGN KEY``. Before each drop, the app
shows the statement and asks you to confirm it.

These schemas do not have these menus, and start closed:

- ``INFORMATION_SCHEMA``.
- ``VSQL`` (the functions of vsql that are not in the SQL standard).
- ``VSQL_APP`` (see `What the App Keeps in a File`_).

Queries
-------

The ``+`` in the tab bar (or next to the tabs of a file in the sidebar) adds a
tab. A new tab starts with ``SELECT * FROM INFORMATION_SCHEMA.TABLES``.

**Run** (or Ctrl+Enter, or Cmd+Enter on a Mac) runs all of the statements in
the editor. It shows the result of the last statement, with the number of rows
(or the message of the statement) and the time of the statements. An error
stops the statements at the statement that failed. When you go back to a tab,
it shows its last result. It does not run the statements again. When you close
the tab that shows, the app goes back to the tab that showed before it.

The type of each column is under its name in the result. Click a column to
sort the rows by it. Click it again to sort in the opposite direction. Click it
a third time to go back to the order of the query.

The app sorts the query
itself: it adds an ``ORDER BY`` and runs the query again. If the query has its
own ``ORDER BY``, ``FETCH``, ``OFFSET`` or ``LIMIT``, the app sorts it as a
subquery. You cannot sort a column without a name, such as ``COL1``.

If a string has more than 50 characters, the app shows only its start. A
button shows all of the string, and copies it. The app shows a maximum of 10,000
rows. To see other rows, change the query (such as with ``FETCH FIRST``).

The schema next to the file is the schema that the tab runs in (``PUBLIC`` by
default). Thus, a name does not need its schema. Each tab keeps its own schema.

**Explain** runs the statement with ``EXPLAIN`` in front of it and shows the
plan (see :doc:`explain`). It does not change the SQL of the tab.

Parameters
^^^^^^^^^^

Each ``?`` in the SQL (but not in a string, a quoted name or a comment) has an
input under the editor for its value and its type. The app finds the type from
the value (``Text``, ``Number``, ``Boolean``, ``Date``, ``Time`` or
``Timestamp``), until you select a different type. ``TRUE``, ``FALSE``,
``UNKNOWN`` and ``NULL`` do not need a value. The app keeps the values with the
tab.

Transactions
^^^^^^^^^^^^

Each statement is a transaction of its own, unless the SQL starts a
transaction with ``START TRANSACTION``. If a run does not end its transaction,
the tab keeps the transaction open for its next runs. These runs see its
changes. Nothing is committed until you run ``COMMIT`` in the tab, and nothing
is undone until you run ``ROLLBACK``.

While the transaction is open, the tab shows these items:

- **TX** next to the title of the tab, in the tab bar and in the sidebar.
- **Transaction open** next to the result, with the **Commit** and
  **Rollback** buttons. These buttons end the transaction and keep the result.

An error in a statement does not end the transaction, unless the error rolls
back the transaction (such as a serialization failure). Changes to the rows of
a result (see `Editing Rows`_) are also part of the transaction.

The other tabs, the sidebar and **Export** do not use the transaction. Thus,
they see only the committed changes. When you close the tab, the app rolls
back the transaction. When you load the page again, the transaction stays
open, because the app keeps it. When you stop the app, the app rolls it back.

The transaction stays open until you end it. Thus, a transaction that you
forget can stop other changes to the same rows. These changes fail with a
serialization failure.

Each tab has an isolation level and an access mode for its transactions, next
to the schema. The default isolation level is the level of the app (see
:doc:`cli-app`). The access mode is ``READ WRITE`` or ``READ ONLY``. You cannot
change them while a transaction is open.

Only a ``READ COMMITTED`` transaction can stay open. The app cannot save its
tabs and history while a ``REPEATABLE READ`` or ``SERIALIZABLE`` transaction is
open. If such a transaction does not end in its run, the app rolls it back at
the end of the run, with an error.

Editing Rows
------------

You can change the rows of a result when the query is ``SELECT *`` from one
table that has a ``PRIMARY KEY``. The query can have a ``WHERE``,
``ORDER BY``, ``OFFSET`` or ``FETCH``. For other queries, the **Edit** button is
disabled, because the app cannot find which row to change.

With **Edit**, you can change the cells. Click a cell to change it:

.. list-table::
  :header-rows: 1

  * - Key
    - What it does

  * - Enter
    - Keeps the value.

  * - Escape
    - Puts back the value from before.

  * - Tab
    - Goes to the next cell.

In a cell, an empty value is the ``DEFAULT`` of the column, ``\N`` is
``NULL``, and ``""`` is an empty string. You cannot change a generated column,
or an identity column that is ``GENERATED ALWAYS``.

The app keeps the changes until you save them:

- A changed row is yellow, with a button to undo the change.
- A row to delete is red.
- A new row is green. To add a row, click ``+`` at the end.

**Save** runs all of the changes in one transaction, or in the transaction
that is open on the tab (see `Transactions`_). Each change must change one row
only. If a change fails, nothing changes, and the app keeps the changes
to try again. **Cancel edit** discards them.

Creating and Altering Tables
----------------------------

**Add table** in the menu of a schema opens a tab with the schema, the name of
the table and its columns. It starts with an identity ``ID`` column as the
``PRIMARY KEY``. Each column has a name, a type, ``NOT NULL``,
``PRIMARY KEY``, how it is generated, and ``DEFAULT``. These are the ways to
generate a column:

.. list-table::
  :header-rows: 1

  * - Item
    - Statement
    - Value

  * - **Identity (by default)**
    - ``GENERATED BY DEFAULT AS IDENTITY``
    - The next number, when you do not give a value.

  * - **Identity (always)**
    - ``GENERATED ALWAYS AS IDENTITY``
    - Always the next number (if you do not override it).

  * - **Expression**
    - ``GENERATED ALWAYS AS (expression)``
    - Always the value of the expression next to it, such as
      ``price * quantity``.

A generated column cannot have a ``DEFAULT``. A table can have only one
identity column. Thus, when you make a column an identity column, the other
column stops being one. The app shows the ``CREATE TABLE`` while you make it.
**Create table** runs it, closes the tab and opens the new table in a query
tab.

**Alter table** in the menu of a table opens a tab for the table, which is
almost the same. You can add a column (but not an identity column if the table
already has one). For a column that is already in the table, you can:

- Change its type (``SET DATA TYPE``, which can only make it wider).
- Add or remove its ``NOT NULL`` (but not if it is in the ``PRIMARY KEY``).
- Change its ``DEFAULT``.
- Add it to the ``PRIMARY KEY``, or remove it from the ``PRIMARY KEY``.
- Remove the column.

A column that is already in the table shows how it is generated. But it cannot
become an identity column or a generated column. For an identity column:

- You can change it between **Identity (by default)** and
  **Identity (always)** (``SET GENERATED``).
- Its options are after the columns: ``INCREMENT BY``, ``MINVALUE`` and
  ``MAXVALUE`` (empty for ``NO MINVALUE`` or ``NO MAXVALUE``), ``CYCLE`` and
  ``RESTART WITH`` (empty to continue from the current value).
- You cannot change its type and ``NOT NULL``, but **None** drops the identity
  (``DROP IDENTITY``).

You cannot change the expression of a generated column. But **None** makes it a
usual column that keeps its values (``DROP EXPRESSION``).

The app shows the ``ALTER TABLE`` statements while you make them. **Alter
table** runs them in one transaction (thus, if one fails, nothing changes). It
then closes the tab and opens the table in a query tab.

Creating and Changing Sequences
-------------------------------

**Add sequence** in the menu of a schema opens a tab with the schema, the name
of the sequence and its options (see :doc:`create-sequence`). The options are
the data type, ``START WITH``, ``INCREMENT BY``, ``MINVALUE``, ``MAXVALUE`` and
``CYCLE``. If
an option is empty, the statement does not have it, thus it has its default.
The app shows the ``CREATE SEQUENCE`` while you make it. **Create sequence**
runs it and closes the tab.

**Edit sequence** in the menu of a sequence opens the same tab with the current
sequence. It shows the ``ALTER SEQUENCE`` (see :doc:`alter-sequence`), with
only the options that you change. An empty ``MINVALUE`` or ``MAXVALUE`` is
``NO MINVALUE`` or ``NO MAXVALUE``.

You cannot change the schema, the name, the
data type or ``START WITH`` of a sequence. **RESTART** shows the next value of
the sequence. It can go back to its ``START WITH``, or restart it with a
different value. **Save sequence** runs the statement and closes the tab. If it
fails, the sequence does not change, and the tab shows the error.

Creating and Changing Views
---------------------------

**Add view** in the menu of a schema opens a tab with these items:

- The schema and the name of the view.
- The names of its columns. If they are empty, the view uses the names from
  the query.
- Its query.
- Its ``CHECK OPTION``: **None**, **CASCADED** (written as
  ``WITH CHECK OPTION``, because it is the default) or **LOCAL**. The tab shows
  what the selected option does under it. The icon next to it is a link to
  :ref:`create-view:WITH CHECK OPTION`.

The app shows the ``CREATE VIEW`` while you make it. **Run** runs only the
query, in a new query tab in the schema of the view (where the app finds the
names of the query). The tab of the view stays open. **Create view** runs the
statement, closes the tab and opens the new view in a query tab.

**Edit view** in the menu of a view opens the same tab with the current view.
The names of its columns are in the tab only when they are different from the
names of the query. **Save view** drops the view and creates it again in one
transaction. Thus, you can also rename it or move it to a different schema,
and if it fails, nothing changes. You cannot drop a view that a different view
uses. Thus, you cannot change it until you drop that view.

Importing
---------

**Import** (in the menu of a file, a schema or a table) opens a tab to import a
``.sql``, ``.csv``, ``.tsv`` or ``.json`` file. It is the same as
:doc:`cli-in`. The tab shows the ``vsql in`` command, with a button to copy it.

When you select a file, the app shows the approximate number of rows (or
statements) and fields in it, and the options for its type:

- An SQL file has these options: the schema for the statements without a
  schema, its dialect (``vsql`` or ``sqlite3``), and whether to ignore
  ``CREATE VIEW``, ``CREATE TRIGGER`` and ``CREATE INDEX``. It also has an
  option to run it in one transaction.
- A CSV, TSV or JSON file goes into a table that exists, or into a new table.
  Each field of the file goes into a column (at the start, the column with the
  same name), or the import skips it. For a new table, the app finds the
  columns and their types from the first rows of the file. You can change them.

**On failure** stops at the first failure, or continues. **Import** shows the
progress while the import runs in the background. You can cancel it. Then the
tab shows the result (such as the inserted rows), the errors and the warnings
with their line of the file, and a button to see the table. The import runs at
the isolation level of ``-isolation`` (see :doc:`cli-app`). Thus, you can use
the app during the import of a large file.

Demo Data
^^^^^^^^^

**Load demo data** in the menu of a file opens a tab, where you select the data
to load. The app loads the data into its own schema (``chinook`` or
``countries``, which you can change):

.. list-table::
  :header-rows: 1

  * - Item
    - Data
    - Download

  * - **Chinook**
    - A digital media store with 11 tables and approximately 15,000 rows.
    - Approximately 600 KB

  * - **Countries**
    - A ``COUNTRIES`` table with the 249 countries and territories of ISO 3166.
    - Approximately 21 KB

The browser downloads the file from its project on GitHub. Then the app imports
it the same as all other files. The tab tells about each item, and has a link to
its source.

Exporting
---------

**Export** opens a tab to export a file, a schema, a table, or the last
statement of a query tab (with the **Export** button next to the result). It is
the same as :doc:`cli-out`. The tab shows the ``vsql out`` command, with a
button to copy it. **Export** downloads the file.

You can export a file, a schema or a table as SQL. The tab then has a checkbox
for each schema and object to select what to export. It also has the options of
``vsql out``. For example, the database that the SQL is for, and whether to
export the schema, the data, or both. You can also export a table or a query as CSV,
TSV or JSON. When you export a full file, ``VSQL_APP`` is not selected.

Vacuum
------

**Vacuum** in the menu of a file, a schema or a table opens a new tab of the
file. In the tab, you select the options of the ``VACUUM`` (see :doc:`vacuum`),
and the tab shows the ``VACUUM`` when they change. The menu selects only the
first options:

.. list-table::
  :header-rows: 1

  * - Option
    - What it does

  * - **ANALYZE**
    - Changes nothing. It finds the space of each table and index, and what
      each mode can make free. **Vacuum analyze** in the menu opens the tab
      with this option selected.

  * - **On**
    - The full **File**, a **Schema** or a **Table** of the file (the item of
      the menu). If you select a schema or a table in its list, this option
      also changes. For a table, if you clear **Indexes** or **Large
      objects**, the statement has ``WITHOUT INDEXES`` or
      ``WITHOUT LARGE OBJECTS``.

  * - **Mode**
    - ``COMPACT`` (the default), ``FULL`` (only for the full file) or
      ``FREE PAGES``. **ANALYZE** does not use them.

  * - **TIMEOUT**
    - The maximum number of seconds, or empty for no limit.

**Run** opens a new tab of the file that runs the ``VACUUM``. Then it shows
what the ``VACUUM`` did to each table, each index and the file (from
``VSQL.LAST_VACUUM``).

With **ANALYZE**, the tab shows these sizes for each table, each index, the
large values of each table, and the file (from ``VSQL.LAST_VACUUM_ANALYZE``,
with ``FORMAT_SIZE``):

- The total size.
- The size of the rows.
- The size after ``VACUUM`` and after ``VACUUM FULL``.

These values are kept only for the duration of the connection. Thus, when you
run that tab again, it runs the ``VACUUM`` again. The ``VACUUM`` tab stays
open, thus you can change the options and run it again.

The file is only the file of that menu (``VACUUM ON CATALOG``), not all of the
files of the app. If the ``VACUUM`` made space free (such as after you delete
rows), the size of the file next to its heading becomes smaller.

Query History
-------------

The app keeps each query that runs in the history of its tab. It keeps the
time that the query ran, and the number of rows, the message or the error. **Query
History** next to the result shows the history of the tab. When you select a
query, the app puts it in the editor, but it does not run it.

**Query History** in the menu of a file opens a tab with the history of all of
the tabs of the file. The latest query is first. When you select a query, the
app opens it in a new tab, but it does not run it. You can search the SQL and
its result in the two histories.

The app keeps the last 100 queries of each tab. When you close a tab, the app
removes its history.

Functions
---------

**Functions** in a query tab shows all of the functions that the file can call,
from ``VSQL.FUNCTIONS`` and ``VSQL.FUNCTION_PARAMETERS`` (see
:doc:`vsql-schema`). For each function, it shows:

- Its parameters, with their names and types.
- Its category (the same as in :doc:`functions`).
- What it returns.
- A short description. When the pointer is on it, the long description shows.

Some functions can return a different result for the same arguments, such as
``NOW``. They show that they are not deterministic. Each overload of a
function has its own line, such as ``ACOSH`` of a ``DOUBLE PRECISION`` and of
a ``DECFLOAT``. For a function such as ``CONCAT``, the remaining arguments show
as ``...``. A function that is part of the SQL grammar, such as ``SUBSTRING``,
shows only its name.

You can show the functions of one category (or **All**). Each category shows
how many of its functions match the search. The search changes while you type,
in all of these items.

When you select a function, the app puts an empty call to it in the SQL at the
cursor, such as ``CBRT()``. It does not run it. If text is selected, the call replaces it. The cursor is after the ``(``, where
you type the arguments. A function that is part of the SQL grammar, such as
``CURRENT_DATE``, is only its name, with the cursor after it.

What the App Keeps in a File
----------------------------

In each file, the app keeps its tabs (with their SQL, parameters and options)
in ``VSQL_APP.TABS``, and the history in ``VSQL_APP.HISTORY``. It creates these
tables when it opens a file. To remove them from an export, use
``-exclude 'VSQL_APP.*'`` with ``vsql out`` (see :doc:`cli-out`).

The app does not keep the last result of each tab. Thus, when you start the app
again, the result is empty until you run the tab.
