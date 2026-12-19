Browser App
===========

``vsql app`` browses, queries and changes database files in a web browser. Start
it with one or more files, then open the address that it prints:

.. code-block:: text

   $ vsql app shop.vsql
   ready on http://127.0.0.1:3211

See :doc:`cli-app` for its options, such as the port. The colors follow the light
or dark setting of the system. The ⓘ next to a statement (such as a
``CREATE TABLE``) or a part of the app links to its page in these docs.

Files
-----

Each file is a catalog, named after its file up to the first ``.`` (so
``shop.vsql`` is ``shop``). The first file is the current catalog, and the
others are attached to it. Each file has its own colored dot, which is next to
its name in the sidebar and in front of each of its tabs.

Every tab belongs to a file: its SQL runs in that file, and its tabs and history
are saved in that file (see `What the App Keeps in a File`_). The tabs are there
again the next time the file is opened.

Sidebar
-------

The sidebar has a heading for each file (with the size of the file next to it),
with its tabs and then its schemas.
Each schema has its tables (then its views, and then its sequences). Each
table has its columns, then its indexes and constraints, and each view has the
columns of its result. Only the ``PUBLIC`` schema starts open. Clicking a
schema or table opens or closes it, and the browser remembers which ones are
open or closed. The sidebar can be
made wider or narrower by dragging its edge, and double-clicking the edge puts it
back to its default width.

A column has a colored square for its type: blue for numbers, green for
strings, orange for dates and times and purple for ``BOOLEAN``. The name of a
``NOT NULL`` column is underlined, and a column in the ``PRIMARY KEY`` has a
key.

The menu of a file can:

- **Create schema**: Enter the name of a new schema, which shows the
  ``CREATE SCHEMA`` that's run.
- **Import**: Import a file (see `Importing`_).
- **Load demo data**: See `Demo Data`_.
- **Export**: Export the file (see `Exporting`_).
- **Vacuum** or **Vacuum analyze**: See `Vacuum`_.
- **Query History**: See `Query History`_.
- **Help**: Open these docs.

The menu of a schema can **Add table** (see `Creating and Altering Tables`_),
**Add sequence** (see `Creating and Changing Sequences`_), **Add view** (see
`Creating and Changing Views`_), **Import** into the schema, **Export** the
schema, **Vacuum** or **Vacuum analyze** it (see `Vacuum`_), or
**Drop schema**. The menu of a table can:

- **Select**: Open a new tab that runs ``SELECT *`` on the table.
- **Alter table**: See `Creating and Altering Tables`_.
- **Create index**: Choose the columns of the index (in order), each ``ASC`` or
  ``DESC``, and its name, which shows the ``CREATE INDEX`` that's run. The name
  is made from the names of the table and columns until it's changed.
  **Unique** makes it a ``CREATE UNIQUE INDEX``, so no two rows can have the
  same values in its columns (unless one of them is ``NULL``). A unique index
  has a snowflake in the sidebar instead of a card index.
- **Add constraint**: Add a ``CHECK``, ``UNIQUE`` or ``FOREIGN KEY``
  constraint, which shows the ``ALTER TABLE ... ADD`` that's run. The name is
  optional (one is made when it's left out). A ``CHECK`` has its expression, and
  the columns of a ``UNIQUE`` or ``FOREIGN KEY`` are in the order they're
  chosen. A ``FOREIGN KEY`` references a table in the same file, and its columns
  (in order) or, if none are chosen, its ``PRIMARY KEY``, with an optional
  ``ON DELETE`` and ``ON UPDATE`` action. The ``PRIMARY KEY`` is changed with
  **Alter table**.
- **Import** into the table, or **Export** it.
- **Vacuum** or **Vacuum analyze**: See `Vacuum`_.
- **Drop table**.

Hovering over a sequence shows its ``CREATE SEQUENCE`` and the value that
``NEXT VALUE FOR`` would return next (or "none" when it has reached its limit
without ``CYCLE``), without taking it. The menu of a sequence can:

- **Next value**: Open a new tab with ``SELECT NEXT VALUE FOR`` the sequence.
  It isn't run until **Run**, since that takes the value.
- **Edit sequence**: See `Creating and Changing Sequences`_.
- **Drop sequence**.

The menu of a view can **Select** (like a table), **Edit view** (see
`Creating and Changing Views`_), **Export** it, or **Drop view**.

An index or a constraint has a menu to drop it. A ``PRIMARY KEY`` or ``UNIQUE``
constraint that a ``FOREIGN KEY`` references is dropped with ``CASCADE``, which
drops the ``FOREIGN KEY`` too. Each drop shows the statement to confirm it
before it's run. ``INFORMATION_SCHEMA``, ``VSQL`` (the functions that vsql has
beyond the SQL standard) and ``VSQL_APP`` (see `What the App Keeps in a File`_)
don't have these menus, and start closed.

Queries
-------

The ``+`` in the tab bar (or next to the tabs of a file in the sidebar) adds a
tab, which starts with ``SELECT * FROM INFORMATION_SCHEMA.TABLES``. **Run** (or
Ctrl+Enter, or Cmd+Enter on a Mac) runs every statement in the editor, and shows
the result of the last one with the number of rows (or the message of the
statement) and how long they took. An error stops at the statement that failed.
Going back to a tab shows its last result, it doesn't run it again. Closing the
tab that's showing goes back to the tab that was showing before it.

Under the result's column names are their types. Clicking a column sorts the
rows by it, clicking it again sorts the other way, and a third time goes back to
the order of the query. The query itself is sorted, by adding an ``ORDER BY``
and running it again (a query that has its own ``ORDER BY``, ``FETCH``,
``OFFSET`` or ``LIMIT`` is sorted as a subquery). A column without a name, such
as ``COL1``, can't be sorted.

A string that's longer than 50 characters is cut short, with a button to see all
of it and copy it. At most 10,000 rows are shown, change the query (such as with
``FETCH FIRST``) to see others.

The schema next to the file is the schema that the tab runs in (``PUBLIC`` by
default), so a name doesn't need its schema. Each tab remembers its own schema.

**Explain** runs the statement with ``EXPLAIN`` in front of it and shows the
plan (see :doc:`explain`), without changing the SQL of the tab.

Parameters
^^^^^^^^^^

Each ``?`` in the SQL (that isn't in a string, a quoted name or a comment) has
an input under the editor for its value, and a type. The type is guessed from
the value (``Text``, ``Number``, ``Boolean``, ``Date``, ``Time`` or
``Timestamp``) until another one is chosen. ``TRUE``, ``FALSE``, ``UNKNOWN`` and
``NULL`` don't need a value. The values are saved with the tab.

Transactions
^^^^^^^^^^^^

Each statement is a transaction of its own, unless the SQL starts one with
``START TRANSACTION``. If a run leaves a transaction open, the tab keeps it for
its next runs: they see its changes, and nothing is committed until ``COMMIT``
(or undone until ``ROLLBACK``) is run in the tab. While it's open, the tab has
**TX** next to its title (in the tab bar and the sidebar), and **Transaction
open** with **Commit** and **Rollback** buttons next to the result, which end it
and keep the result. An error in a statement doesn't end it, unless the error
rolls back the transaction (such as a serialization failure). Changes to the
rows of a result (see `Editing Rows`_) are part of it too.

The other tabs, the sidebar and **Export** don't use the transaction, so they
only see what's committed. Closing the tab rolls it back. Loading the page again
keeps it, since it's in the app, but stopping the app rolls it back. It stays
open until it's ended, so a transaction that's forgotten can stop other changes
to the same rows (they fail with a serialization failure).

Next to the schema, each tab has its isolation level (the level of the app by
default, see :doc:`cli-app`) and access mode (``READ WRITE`` or ``READ ONLY``),
for each of its transactions. They can't be changed while a transaction is open.
Only a ``READ COMMITTED`` transaction can be left open, since the app couldn't
save its tabs and history while a ``REPEATABLE READ`` or ``SERIALIZABLE`` one is
open. So one of those is rolled back at the end of the run, with an error, unless
it ends in the same run.

Editing Rows
------------

The rows of a result can be changed when the query is ``SELECT *`` from a single
table that has a ``PRIMARY KEY`` (optionally with ``WHERE``, ``ORDER BY``,
``OFFSET`` or ``FETCH``). Otherwise the **Edit** button is disabled, since there
would be no way to say which row to change.

**Edit** makes the cells editable. Clicking a cell changes it: Enter keeps the
value, Escape puts it back and Tab goes to the next cell. In a cell, an empty
value is the column's ``DEFAULT``, ``\N`` is ``NULL`` and ``""`` is an empty
string. A generated column, or an identity column that's ``GENERATED ALWAYS``,
can't be changed.

The changes are collected until they're saved: a changed row is yellow (with a
button to undo it), a row to be deleted is red, and a new row (added with ``+``
at the end) is green. **Save** runs every change in one transaction (or in the
transaction that's open on the tab, see `Transactions`_), and each must change
exactly one row. If any of them fails nothing is changed, and the changes are
kept to try again. **Cancel edit** throws them away.

Creating and Altering Tables
----------------------------

**Add table** in the menu of a schema opens a tab with the schema, the name of
the table and its columns, which starts with an identity ``ID`` column as the
``PRIMARY KEY``. Each column has a name, a type, ``NOT NULL``, ``PRIMARY KEY``,
how it's generated and ``DEFAULT``. A column can be generated as:

- **Identity (by default)** is ``GENERATED BY DEFAULT AS IDENTITY``, which is
  the next number when no value is given.
- **Identity (always)** is ``GENERATED ALWAYS AS IDENTITY``, which is always
  the next number (unless it's overridden).
- **Expression** is ``GENERATED ALWAYS AS (expression)``, which is always the
  value of the expression (entered next to it), such as ``price * quantity``.

A generated column can't have a ``DEFAULT``, and a table can only have one
identity column, so choosing identity for a column takes it from any other
column. The ``CREATE TABLE`` is shown as it's built. **Create table** runs it,
closes the tab and opens the new table in a query tab.

**Alter table** in the menu of a table opens a similar tab for the table. Any
column can be added (except an identity column while the table still has
one). A column that's already there can have its type changed
(``SET DATA TYPE``, which can only make it wider), its ``NOT NULL`` added or
removed (unless it's in the ``PRIMARY KEY``), its ``DEFAULT`` changed, be added
to or removed from the ``PRIMARY KEY``, or be removed.

A column that's already there shows how it's generated, but it can't become an
identity or generated column. An identity column can be changed between
**Identity (by default)** and **Identity (always)** (``SET GENERATED``), and its
options are after the columns: ``INCREMENT BY``, ``MINVALUE`` and ``MAXVALUE``
(empty for ``NO MINVALUE`` or ``NO MAXVALUE``), ``CYCLE`` and ``RESTART WITH``
(empty to keep counting from where it is). Its type and ``NOT NULL`` can't be
changed, unless **None** drops the identity (``DROP IDENTITY``). The
expression of a generated column can't be changed, but **None** makes it a
normal column that keeps its values (``DROP EXPRESSION``).

The ``ALTER TABLE`` statements are shown as they're built. **Alter table** runs
them in one transaction (so nothing is changed if one fails), closes the tab and
opens the table in a query tab.

Creating and Changing Sequences
-------------------------------

**Add sequence** in the menu of a schema opens a tab with the schema, the name
of the sequence and its options: its data type, ``START WITH``,
``INCREMENT BY``, ``MINVALUE``, ``MAXVALUE`` and ``CYCLE`` (see
:doc:`create-sequence`). An option that's left empty is left out, so it has its
default. The ``CREATE SEQUENCE`` is shown as it's built, and
**Create sequence** runs it and closes the tab.

**Edit sequence** in the menu of a sequence opens the same tab with the
sequence as it is, and shows the ``ALTER SEQUENCE`` (see :doc:`alter-sequence`)
with only the options that are changed. An empty ``MINVALUE`` or ``MAXVALUE``
is ``NO MINVALUE`` or ``NO MAXVALUE``. The schema, name, data type and
``START WITH`` of a sequence can't be changed. **RESTART** shows the next value
of the sequence, and can go back to its ``START WITH`` or restart it with
another value. **Save sequence** runs it and closes the tab. If it fails, the
sequence isn't changed and the error is shown on the tab.

Creating and Changing Views
---------------------------

**Add view** in the menu of a schema opens a tab with the schema, the name of
the view, the names of its columns (which can be left empty to use the names
from the query), its query, and its ``CHECK OPTION``. The ``CREATE VIEW`` is
shown as it's built. ``CHECK OPTION`` is **None**, **CASCADED** (written as
``WITH CHECK OPTION``, as it's the default) or **LOCAL**. What the chosen one
does is shown under it, and the icon next to it links to
:ref:`create-view:WITH CHECK OPTION`. **Run** runs only the query, in a new query tab in the
schema of the view (where the names in it are looked up), and keeps the tab of
the view. **Create view** runs it, closes the tab and opens the new
view in a query tab.

**Edit view** in the menu of a view opens the same tab with the view as it is.
The names of its columns are only filled in when they're different from the
names the query gives. **Save view** drops the view and creates it again (so it
can also be renamed or moved to another schema) in one transaction, so nothing
is changed if it fails. A view that another view uses can't be dropped, so it
can't be changed until that view is dropped.

Importing
---------

**Import** (in the menu of a file, schema or table) opens a tab to import a
``.sql``, ``.csv``, ``.tsv`` or ``.json`` file. It's the same as
:doc:`cli-in`, and the tab shows the ``vsql in`` command with a button to copy
it.

Choosing a file shows roughly how many rows (or statements) and fields it has,
and the options for its type:

- A SQL file has the schema that statements without a schema run in, which
  dialect it's in (``vsql`` or ``sqlite3``), whether to ignore
  ``CREATE VIEW``, ``CREATE TRIGGER`` and ``CREATE INDEX``, and whether to run
  it in one transaction.
- A CSV, TSV or JSON file goes into an existing table or a new table. Each field
  of the file goes into a column (the one with the same name to start with), or
  is skipped. For a new table, the columns and their types are guessed from the
  first rows of the file, and can be changed.

**On failure** either stops at the first failure or continues. **Import** shows
the progress while the file is imported in the background, which can be
cancelled. Afterwards the tab shows what was done (such as the rows inserted),
any errors and warnings with the line of the file, and a button to view the
table. The import runs at the isolation level of ``-isolation`` (see
:doc:`cli-app`), so the app can still be used while a big file is imported.

Demo Data
^^^^^^^^^

**Load demo data** in the menu of a file opens a tab to choose something to load
into a schema of its own (``chinook`` or ``countries``, which can be changed):

- **Chinook**: A digital media store with 11 tables and about 15,000 rows
  (about 600 KB to download).
- **Countries**: A ``COUNTRIES`` table with the 249 countries and territories of
  ISO 3166 (about 21 KB to download).

The browser downloads the file from its project on GitHub, then it's imported
like any other file. The tab describes each one and links to where it's from.

Exporting
---------

**Export** opens a tab to export a file, schema or table, or the last statement
of a query tab (with the **Export** button next to the result). It's the same as
:doc:`cli-out`, and the tab shows the ``vsql out`` command with a button to copy
it. **Export** downloads the file.

A file, schema or table can be exported as SQL, which has a checkbox for each
schema and object to choose what to export, and the options of ``vsql out``
(such as which database it's for, and whether it's the schema, the data or
both). A table or query can also be exported as CSV, TSV or JSON. ``VSQL_APP``
isn't selected when a whole file is exported.

Vacuum
------

**Vacuum** in the menu of a file, schema or table opens a new tab of the file to
choose the options of the ``VACUUM`` (see :doc:`vacuum`), which shows the
``VACUUM`` as they change. The menu it's opened from only chooses the first
options:

- **ANALYZE** doesn't change anything. It finds out how much space each table
  and index takes, and what each mode would leave. **Vacuum analyze** in the
  menu opens the tab with it chosen.
- **On**: the whole **File**, a **Schema** or a **Table** of the file (the one
  of the menu it was opened from). Choosing a schema or table in its list also
  chooses it. For a table, **Indexes** and **Large objects** unchecked are
  ``WITHOUT INDEXES`` or ``WITHOUT LARGE OBJECTS``.
- **Mode**: ``COMPACT`` (the default), ``FULL`` (only for the whole file) or
  ``FREE PAGES``. They're not used with **ANALYZE**.
- **TIMEOUT**: the seconds it can take, or empty for no limit.

**Run** opens a new tab of the file that runs the ``VACUUM``, and then shows
what it did to each table, index and the file (from ``VSQL.LAST_VACUUM``). With
**ANALYZE**, it shows the size of each table, index, the large values of each
table and the file (from ``VSQL.LAST_VACUUM_ANALYZE``, with ``FORMAT_SIZE``):
their total size, the size of their rows, and what ``VACUUM`` and
``VACUUM FULL`` would leave. Those only last as long as the connection, so
running that tab again runs the ``VACUUM`` again. The ``VACUUM`` tab stays open,
so the options can be changed and it can be run again.

A file is only the file of that menu (``VACUUM ON CATALOG``), not every file of
the app. The size of the file next to its heading is smaller afterwards when
there was space to give back, such as after rows were deleted.

Query History
-------------

Each query that's run is saved in the history of its tab, with when it ran and
the number of rows, its message or its error. **Query History** next to the
result shows the history of the tab: choosing a query puts it in the editor
without running it.

**Query History** in the menu of a file opens a tab with the history of every tab
of the file, the latest first. Choosing a query opens it in a new tab without
running it. Both can be searched, in the SQL and its outcome.

The last 100 queries of each tab are kept, and the history of a tab is removed
when the tab is closed.

Functions
---------

**Functions** in a query tab shows every function that can be called in its
file, from ``VSQL.FUNCTIONS`` and ``VSQL.FUNCTION_PARAMETERS`` (see
:doc:`vsql-schema`). Each one shows its parameters
(with their names and types), its category (as in :doc:`functions`), what it
returns and a short description, and its long description when the pointer is
over it. The functions that can return a different result for the same
arguments, such as ``NOW``, say they're not deterministic. There's a line for
each overload of a function, such as ``ACOSH`` of a ``DOUBLE PRECISION`` and of
a ``DECFLOAT``. The rest of the arguments of a function such as ``CONCAT`` are
shown as ``...``, and a function that's part of the SQL grammar, such as
``SUBSTRING``, only shows its name.

The functions can be shown for one category (or **All**), each with how many
of its functions match the search, and searched as it's typed, in all of that. Choosing one puts
an empty call to it, such as ``CBRT()``, in the SQL where the cursor is
(replacing what's selected), without running it. The cursor is after the
``(``, to type the arguments. A function that's part of the SQL grammar, such
as ``CURRENT_DATE``, is only its name, with the cursor after it.

What the App Keeps in a File
----------------------------

The app keeps its tabs (with their SQL, parameters and options) in
``VSQL_APP.TABS``, and the history in ``VSQL_APP.HISTORY``, in each file. It
creates them when it opens a file. Use ``-exclude 'VSQL_APP.*'`` with
``vsql out`` to leave them out of an export (see :doc:`cli-out`).

The last result of each tab isn't kept, so it's empty when the app is started
again until the tab is run.
