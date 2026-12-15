vsql out
========

.. contents::
   :local:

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
be used as a backup. All names are quoted so that their case is kept. The
collations of a schema (see :doc:`create-collation`) come before its sequences
and tables. Sequences are restored to the same next value. The indexes of a table (see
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

User-defined casts (see :doc:`create-cast`) are not in a schema, so they come
before everything else (after ``START TRANSACTION``, if there is one).
``-data-only`` leaves them out.

These options can be used with each ``-format``:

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
-----------------------------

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
- A collation, and the collation of a column (see :ref:`text:Collations`), in
  every other database.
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
-----------------

The patterns of ``-include`` and ``-exclude`` are in the form ``schema.name``,
where each part can have the wildcards ``*``, ``?`` and ``[...]``. Case is
ignored, so there's no way to select ``"foo"`` but not ``FOO``. Remember to quote
them so that they aren't expanded by your shell.

.. code-block:: text

   $ vsql out -include 'sales.*' -exclude '*.tmp_*' mydatabase.vsql

They select collations, sequences, tables (with their rows), foreign keys and
views, by the name of each. Other constraints and identity columns are part of their table. A schema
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
-----------------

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
