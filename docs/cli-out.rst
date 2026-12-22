.. vernacular: checked

``NULL``. A variable that is set but empty is an empty string.
after the functions that it calls. A view comes after the views that it reads.
A procedure comes after the procedures that its body calls. Otherwise, they
are in the order of their names. If a table calls a function (in a ``CHECK``
constraint or a generated column), the functions come before the tables. All
of the schemas come before the functions.
.. vernacular: checked

vsql out
========

.. contents::
   :local:

``out`` exports the schema and the data as SQL, or the result of a query as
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

The ``in`` command (see :doc:`cli-in`) can load the output into a new
database. Thus, you can use it as a backup:

- All names have quotes, thus they keep their case.
- The collations of a schema (see :doc:`create-collation`) come before its
  sequences and tables.
- Each sequence gets the same next value again.
- ``out`` creates the indexes of a table (see :doc:`create-index`) after its
  rows. Thus, ``in`` builds each index one time.
- The index of a ``UNIQUE`` constraint is not in the output, because the
  constraint creates it.

A table comes after the tables that its foreign keys refer to. Otherwise, the
tables are in the order of their names. Thus, the foreign keys of a table are
part of its ``CREATE TABLE``, and its rows come after the rows that they refer
to. In these cases, that is not possible. Then, ``out`` adds the foreign key
at the end with ``ALTER TABLE ... ADD CONSTRAINT``:

- The tables refer to each other (a cycle). The first table by name comes
  first, and ``out`` adds its foreign keys to the other tables at the end.
- The table refers to itself, because its rows can refer to a row that comes
  after them. With ``-schema-only``, there are no rows. Thus, the foreign key
  is part of the ``CREATE TABLE``.
- It refers to a table in a schema that comes after it, or a table that is not
  in the output.
- It uses an index of the table that its ``CREATE TABLE`` does not make. Or, it
  has its own index and also the index of a ``UNIQUE`` constraint. This makes
  sure that the table gets the same indexes.

SQL functions (see :doc:`create-function`), then views (see
:doc:`create-view`) and then procedures (see :doc:`create-procedure`) come
last, with the ``RETURN``, query or body as it was written. A function comes
after the functions that it calls. A view comes after the views that it reads.
A procedure comes after the procedures that its body calls. Otherwise, they
are in the order of their names. If a table calls a function (in a ``CHECK``
constraint or a generated column), the functions come before the tables, and
all of the schemas come before the functions.

With ``-no-schema``, the names in the query do not change. Thus, the schema
that you load the output into must have the objects of these names.
``-data-only`` leaves the functions, views and procedures out.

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
    - Writes the SQL for ``vsql`` (the default), ``sqlite3``, ``mysql`` or
      ``postgresql``. See `Loading into another database`_.

  * - ``-create-public-schema``
    - ``sql``
    - Adds ``CREATE SCHEMA "PUBLIC";`` to the output. Without it, the output
      does not have this statement, because each vsql database has this
      schema. You cannot use it with ``-no-schema``, or with a ``-compat``
      other than ``vsql``.

  * - ``-data-only``
    - ``sql``
    - Writes only the rows, and the positions of sequences and identity
      columns (not the indexes). The tables are in the same order as without
      it. Thus, a table comes after the tables that it refers to, but not in
      the cases above. You cannot use it with ``-schema-only``.

  * - ``-exclude``
    - ``sql``
    - Removes the objects that match this pattern, also if ``-include``
      selects them (see `Selecting objects`_). You can give it more than one
      time.

  * - ``-file``
    - All
    - Writes to this file, not to stdout. If the export fails, the file does
      not change.

  * - ``-format``
    - All
    - ``sql`` (the default), ``csv``, ``tsv`` or ``json``. Each format other
      than ``sql`` needs ``-query``. You cannot use ``sql`` with ``-query``.

  * - ``-include``
    - ``sql``
    - Selects only the objects that match this pattern (see
      `Selecting objects`_). You can give it more than one time. Without it,
      ``out`` selects all objects, which is the same as ``*.*``. If a pattern
      does not match an object, it is an error.

  * - ``-no-column-names``
    - ``csv``, ``tsv`` and ``json``
    - Removes the column names. For ``csv`` or ``tsv``, it removes the first
      line. For ``json``, each row is an array of its values, not an object.

  * - ``-no-schema``
    - ``sql``
    - Removes the schema from each name, and does not write
      ``CREATE SCHEMA``. Thus, all of the objects go into the current schema
      (see below).

  * - ``-no-transaction``
    - ``sql``
    - Removes ``START TRANSACTION`` and ``COMMIT``. By default, they are
      around the output, thus the load works fully or changes nothing.

  * - ``-null``
    - ``csv`` and ``tsv``
    - Writes ``NULL`` as this text, such as ``-null '\N'``. By default, a
      ``NULL`` is empty.

  * - ``-query``
    - ``csv``, ``tsv`` and ``json``
    - Exports the result of a query, not the schema and the data (see
      `Exporting a query`_). You cannot use it with ``-include`` or
      ``-exclude``.

  * - ``-schema-only``
    - ``sql``
    - Writes only the definitions, without the rows or the positions of
      sequences and identity columns. You cannot use it with ``-data-only``.

With ``-no-schema``, tables or sequences with the same name in different
schemas get the same name in the output. If that is a problem, use
``-include`` or ``-exclude``.

Loading into another database
-----------------------------

``-compat`` writes SQL for a different database:

.. code-block:: sh

   $ vsql out -compat sqlite3 mydatabase.vsql | sqlite3 my.db
   $ vsql out -compat mysql mydatabase.vsql | mysql mydb
   $ vsql out -compat postgresql mydatabase.vsql | psql mydb

vsql keeps a name that is not delimited in uppercase. ``out`` writes it in
lowercase, thus ``SELECT * FROM foo`` continues to work. Other names do not
change:

- Tables in ``PUBLIC`` go into the default schema of the connection.
- Other schemas are ``CREATE SCHEMA`` in PostgreSQL and MySQL (where a schema
  is a database).
- SQLite does not have schemas. Thus, ``foo.bar`` becomes the table
  ``foo_bar``, and an index ``baz`` of that table becomes ``foo_baz``.
- An index has the same name as in vsql. Thus, it cannot have the same name as
  a table in the same schema. In PostgreSQL, it also cannot have the same name
  as a ``UNIQUE`` or ``PRIMARY KEY`` constraint.

Each database has its own types for these types. Other types do not change:

.. list-table::
  :header-rows: 1

  * - vsql
    - ``sqlite3``
    - ``mysql``

  * - ``CHARACTER(n)``, more than 255
    -
    - ``VARCHAR(n)``

  * - ``CHARACTER VARYING``, without a length or more than 768
    -
    - ``LONGTEXT``

  * - ``REAL``
    -
    - ``FLOAT``

  * - ``DECIMAL`` or ``NUMERIC``, without a precision
    -
    - ``DECIMAL(65, 30)``

  * - ``DATE``
    - ``DATE``, as text
    -

  * - ``TIME WITHOUT TIME ZONE``
    - ``TIME``, as text
    - ``TIME(p)``

  * - ``TIME WITH TIME ZONE``
    - ``TIME``, as text with the offset
    - ``VARCHAR(30)``, to keep the offset

  * - ``TIMESTAMP WITHOUT TIME ZONE``
    - ``TIMESTAMP``, as text
    - ``DATETIME(p)``

  * - ``TIMESTAMP WITH TIME ZONE``
    - ``TIMESTAMP``, as text with the offset
    - ``DATETIME(p)``, as UTC

PostgreSQL has all of the types. But an identity column cannot be ``DECIMAL``
or ``NUMERIC`` in PostgreSQL, thus it is a ``BIGINT``.

The output must always load. Thus, ``out`` removes the items that the database
does not have. A ``--`` comment above the statement tells about each item that
it removes:

- A sequence, in SQLite and MySQL.
- A collation, and the collation of a column (see :ref:`text:Collations`), in
  all of the other databases.
- An identity column becomes ``AUTO_INCREMENT`` in MySQL and
  ``AUTOINCREMENT`` in SQLite, if it is an integer that increases by 1. In
  SQLite, it must also be the only column of the ``PRIMARY KEY``. Otherwise, it
  is a usual column that keeps its values.
- A ``CHECK`` or a generated column that has items other than these: columns,
  literals, ``ABS``, ``COALESCE``, ``LOWER``, ``NULLIF``, ``UPPER``, the logical
  and comparison operators, ``+``, ``-``, ``*`` and ``||``. A generated column
  that ``out`` removes becomes a usual column that keeps its values.
- A ``DEFAULT`` of ``CURRENT_CATALOG`` or ``CURRENT_SCHEMA``, in SQLite and
  MySQL.
- An index in MySQL that has a ``LONGTEXT`` column, or a key that can be more
  than 3072 bytes (four bytes for each character of a ``CHAR`` or ``VARCHAR``
  column).
- A view, in all of the databases, because its query is in the SQL of vsql. Its
  comment is at the end, with the ``CREATE VIEW``. Thus, you can write the view
  again.

``out`` removes these items without a comment:

- The names of ``NOT NULL`` constraints.
- ``DEFERRABLE`` and ``INITIALLY DEFERRED`` in SQLite and MySQL. These
  databases check the constraint immediately.
- ``SET DEFAULT`` of a foreign key in MySQL, because InnoDB does not have it.

MySQL must be version 8.0.19 or later. MySQL commits at each ``CREATE`` and
``ALTER``. Thus, if a load fails, the transaction cannot undo all of it. A key
on a ``CHARACTER VARYING`` with more than 768 characters, or with no length,
does not load, because the key is too long.

Selecting objects
-----------------

The patterns of ``-include`` and ``-exclude`` have the form ``schema.name``.
Each part can have the wildcards ``*``, ``?`` and ``[...]``. The case of the
letters is ignored. Thus, you cannot select ``"foo"`` without ``FOO``. Put
quotes around the patterns, thus your shell does not expand them:

.. code-block:: text

   $ vsql out -include 'sales.*' -exclude '*.tmp_*' mydatabase.vsql

The patterns select collations, sequences, tables (with their rows), foreign
keys and views, by the name of each object. Other constraints and identity
columns are part of their table. An index is part of its table, thus the
patterns match the name of the table. ``out`` includes a schema if it includes
an object of the schema. It also includes a schema with no objects, but not if
the schema part of a pattern removes it, such as ``-exclude 'foo.*'``.

``out`` does not add or remove other items for you. Thus, it is possible that
the output does not load. For example, if you remove a table, ``out`` does not
remove the foreign keys that refer to it. Use a different ``-exclude`` for
them.

``out`` never includes ``INFORMATION_SCHEMA``. If you include it by name, it is
an error. ``VSQL_APP`` (the tabs and the history of ``vsql app``) is the same
as all other schemas. To remove it, use ``-exclude 'VSQL_APP.*'``.

Exporting a query
-----------------

``-query`` must be one query. Use it also to export a table as CSV, TSV or
JSON, because ``TABLE foo`` is the short form of ``SELECT * FROM foo``:

.. code-block:: text

   $ vsql out -format csv -query 'TABLE foo' mydatabase.vsql

.. list-table::
  :header-rows: 1

  * - Format
    - Output

  * - ``csv``
    - RFC 4180, with ``\r\n`` at the end of each line. A ``NULL`` is empty
      (see ``-null``). A string that is empty, or the same as ``-null``, has
      quotes, thus it is different from a ``NULL``.

  * - ``tsv``
    - The same rules as ``csv``, with a tab between the values and ``\n`` at
      the end of each line.

  * - ``json``
    - An array of objects, with the column names as keys, and each value on
      its own line (see below).

In ``json``, integers are numbers, and booleans are ``true`` or ``false``.
``NULL`` and ``UNKNOWN`` are ``null``. All other values are strings, the same
as in a result. Thus, decimals stay exact.

Each ``?`` in the query gets its value from an environment variable: ``P1``
for the first ``?``, ``P2`` for the second ``?``, and so on. The value is not
part of the SQL, thus it does not need escape characters:

.. code-block:: text

   $ P1="O'Brien" vsql out -format json -query 'SELECT * FROM t WHERE name = ?' mydatabase.vsql

If a variable is not set, it is an error. A value is always a string. For
other types, use a ``CAST``, such as ``CAST(? AS INTEGER)``. ``\N`` is
``NULL``. A variable that is set but empty is an empty string.
