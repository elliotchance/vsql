SHOW
====

``SHOW`` returns the names of one kind of object of the current catalog or
schema, such as its tables. Each subcommand of ``SHOW`` is a short way to write
a query of the :doc:`INFORMATION_SCHEMA <information-schema>` (or the
:doc:`VSQL schema <vsql-schema>`), so its rows are the same as the rows of that
query. ``SHOW CREATE`` is different: it returns the SQL of one object (see
`SHOW CREATE TABLE`_, for example). ``SHOW STORAGE`` returns how much of the
file each table and index uses (see `SHOW STORAGE`_).

.. contents::
   :local:

The subcommand can be in any case, like a keyword. The options of a
subcommand can be in any order, but each one only one time.

A ``SHOW`` (other than ``SHOW CREATE`` and ``SHOW STORAGE``) is a query, so it can be prepared, and
:doc:`explain` shows the plan of its query. Its rows are sorted. For example, ``SHOW TABLES IN s1
LIKE 'a%'`` is the same as this query:

.. code-block:: sql

   SELECT table_name
   FROM information_schema.tables
   WHERE table_catalog = CURRENT_CATALOG
     AND table_schema = 'S1'
     AND table_type = 'BASE TABLE'
     AND table_name ILIKE 'a%'
   ORDER BY table_name

``SHOW`` is a vsql extension, not standard SQL. Each subcommand has its own
Feature ID (see :doc:`sql-flagging`). For the subcommands that return names,
``VXXX-01`` is the subcommand, ``VXXX-02`` is ``LIKE`` and ``VXXX-03`` is
``IN``. The features of its query aren't flagged, because the statement doesn't
have the query in it.

``SHOW CREATE`` returns one row with a ``DEFINITION`` column, which is the SQL
that creates the object again. vsql builds the SQL from the object as it is
now, the same way as :doc:`vsql out <cli-out>`. So it means the same as the
statement that created the object, but the layout can be different, the names
are quoted and have their schema, and values that were left out (such as the
defaults of a sequence) are there. A string with a control character (such as
a newline or a tab) is a Unicode string, so ``'a`` and ``b'`` on two lines is
``U&'a\000Ab'``. The ``INFORMATION_SCHEMA`` and ``VSQL``
schemas, and their views, aren't in the database, so they can't be shown.
``SHOW CREATE`` isn't a query, so it can't be explained.

SHOW CREATE SEQUENCE
--------------------

.. code-block:: text

  SHOW CREATE SEQUENCE <sequence name>

``SHOW CREATE SEQUENCE`` is the ``CREATE SEQUENCE``. It doesn't have the
current value of the sequence.

It's flagged as ``V012-01``.

.. code-block:: sql

   CREATE SEQUENCE seq1 START WITH 10 INCREMENT BY 5;

   SHOW CREATE SEQUENCE seq1;
   -- DEFINITION: CREATE SEQUENCE "PUBLIC"."SEQ1" START WITH 10 INCREMENT BY 5;

SHOW CREATE TABLE
-----------------

.. code-block:: text

  SHOW CREATE TABLE <table name> [ { ONLY | WITHOUT } <part> [ , <part> ]... ]

  <part> ::= COLUMNS | PRIMARY KEY | UNIQUE | FOREIGN KEYS | CHECKS
    | CONSTRAINTS | INDEXES

``SHOW CREATE TABLE`` is the ``CREATE TABLE``, with all of its constraints and
``FOREIGN KEY``\ s, and then a ``CREATE INDEX`` for each of its indexes. The
index of a ``UNIQUE`` or ``PRIMARY KEY`` constraint isn't there, because the
constraint creates it.

It's flagged as ``V013-01``, ``ONLY`` as ``V013-02`` and ``WITHOUT`` as
``V013-03`` (see `ONLY and WITHOUT`_).

.. code-block:: sql

   CREATE TABLE albums (
     id INT PRIMARY KEY,
     title VARCHAR(100) DEFAULT 'untitled'
   );
   CREATE INDEX albums_title ON albums (title);

   SHOW CREATE TABLE albums;
   -- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
   --   "ID" INTEGER NOT NULL,
   --   "TITLE" CHARACTER VARYING(100) DEFAULT 'untitled',
   --   PRIMARY KEY ("ID")
   -- );
   -- CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");

ONLY and WITHOUT
^^^^^^^^^^^^^^^^

``ONLY`` and ``WITHOUT`` return only some parts of the table. Each part of a
table is one of these kinds:

- ``COLUMNS`` are the columns, with their data types, defaults, identity,
  generation and ``NOT NULL``.
- ``PRIMARY KEY``, ``UNIQUE``, ``FOREIGN KEYS`` and ``CHECKS`` are the
  constraints of that kind. ``CONSTRAINTS`` is all four of them.
- ``INDEXES`` are the indexes that :doc:`create-index` created (not the
  indexes of the constraints).

``ONLY`` returns the parts of the kinds in the list, and ``WITHOUT`` returns
the parts of all of the other kinds. Without ``ONLY`` or ``WITHOUT``, all of
the kinds are returned. The kinds can be in any order, but each kind only one
time (also as part of ``CONSTRAINTS``), else it's a ``42601`` error. The SQL
is:

- With ``COLUMNS``, a ``CREATE TABLE`` with the columns and the constraints of
  the other kinds that are returned.
- Without ``COLUMNS``, an ``ALTER TABLE ... ADD CONSTRAINT`` for each
  constraint that's returned (see :doc:`alter-table`). They're in the order
  ``PRIMARY KEY``, ``UNIQUE``, ``CHECK`` and then ``FOREIGN KEY``, so a
  ``FOREIGN KEY`` of the table comes after the key that it references.
- With ``INDEXES``, a ``CREATE INDEX`` for each index, at the end.

Each constraint has its name, also a name that vsql gave it. The SQL is empty
if the table doesn't have parts of the kinds.

``ONLY`` and ``WITHOUT`` with the same list always return all of the table
between them. Run the SQL that has ``COLUMNS`` first, because it creates the
table. For example, ``ONLY PRIMARY KEY`` is only the ``ALTER TABLE`` that
adds the ``PRIMARY KEY``, and ``WITHOUT PRIMARY KEY`` is all of the rest of
the table. This is how to load a lot of rows into a table without its
constraints and indexes, and then add them back:

.. code-block:: sql

   SHOW CREATE TABLE albums ONLY COLUMNS;
   -- DEFINITION: CREATE TABLE "PUBLIC"."ALBUMS" (
   --   "ID" INTEGER NOT NULL,
   --   "TITLE" CHARACTER VARYING(100) DEFAULT 'untitled'
   -- );

   -- Load the rows.

   SHOW CREATE TABLE albums WITHOUT COLUMNS;
   -- DEFINITION: ALTER TABLE "PUBLIC"."ALBUMS" ADD CONSTRAINT "ALBUMS_PRIMARY_KEY" PRIMARY KEY ("ID");
   -- CREATE INDEX "ALBUMS_TITLE" ON "PUBLIC"."ALBUMS" ("TITLE");

An ``ALTER TABLE`` reads all of the rows to check a constraint, and a new
``PRIMARY KEY`` writes all of the rows again, because the rows are stored by
it. To keep the ``PRIMARY KEY`` while the rows are loaded, use
``ONLY COLUMNS, PRIMARY KEY`` and then ``WITHOUT COLUMNS, PRIMARY KEY``. Rows
that are loaded without the constraints can break them. Then the
``ALTER TABLE`` of that constraint fails, and the constraint isn't added.

A ``FOREIGN KEY`` can reference a key of a different table. Thus, for more
than one table, add the keys of all of the tables before the ``FOREIGN KEY``\ s.

SHOW CREATE VIEW
----------------

.. code-block:: text

  SHOW CREATE VIEW <view name>

``SHOW CREATE VIEW`` is the ``CREATE VIEW``. The query of the view is the same
text as it was written.

It's flagged as ``V014-01``.

.. code-block:: sql

   CREATE TABLE t1 (x INT);
   CREATE VIEW v1 (a) AS SELECT x * 2 FROM t1 WHERE x > 1;

   SHOW CREATE VIEW v1;
   -- DEFINITION: CREATE VIEW "PUBLIC"."V1" ("A") AS SELECT x * 2 FROM t1 WHERE x > 1;

SHOW EXPLAIN
------------

.. code-block:: text

  SHOW EXPLAIN

``SHOW EXPLAIN`` returns the steps of the plan of the statement before it,
with the rows, loops and time of each step that ran. It's a query of
``VSQL.LAST_EXPLAIN`` (see :ref:`explain:After a Statement Runs`):

.. code-block:: sql

   SELECT step, description, actual_rows, actual_loops, actual_time
   FROM vsql.last_explain
   ORDER BY step

It can't have ``IN`` or ``LIKE``. It's flagged as ``V015-01``.

.. code-block:: sql

   SELECT name FROM products WHERE price > 10;
   SHOW EXPLAIN;
   -- STEP: 1 DESCRIPTION: Read all of PRODUCTS ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1 ACTUAL_TIME: 0.000012
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where PRICE > 10 ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1 ACTUAL_TIME: 0.000004
   -- STEP: 3 DESCRIPTION: Calculate NAME from step 2 ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1 ACTUAL_TIME: 0.000003

SHOW FUNCTIONS
--------------

.. code-block:: text

  SHOW FUNCTIONS [ LIKE <pattern> ]

``SHOW FUNCTIONS`` returns a ``PROTOTYPE`` for each function, also the ones
that are built in, such as ``GCD(A INTEGER, B INTEGER) RETURNS INTEGER``. Each
overload of a function is a different row. A function that's part of the
grammar (such as ``SUBSTRING``) is only its name. It's a query of
``VSQL.FUNCTIONS`` and ``VSQL.FUNCTION_PARAMETERS`` (see :doc:`vsql-schema`).

Some functions are part of the grammar but also have parameters. Their
prototype is written as you call them, with the optional parts in brackets:
``POSITION`` has ``IN`` between its parameters, ``POSITION`` (of character
strings), ``CHAR_LENGTH`` and ``CHARACTER_LENGTH`` can have ``USING``, and
``COUNT(*)`` is its own row.

``LIKE`` only returns the functions whose name matches the pattern (see
`SHOW TABLES`_), not the rest of the prototype. ``SHOW FUNCTIONS`` can't have
``IN``, because a function isn't in a schema.

It's flagged as ``V007-01``, and ``LIKE`` as ``V007-02``.

.. code-block:: sql

   SHOW FUNCTIONS LIKE 'gcd';
   -- PROTOTYPE: GCD(A BIGINT, B BIGINT) RETURNS BIGINT
   -- PROTOTYPE: GCD(A BIGINT, B INTEGER) RETURNS BIGINT
   -- ...

   SHOW FUNCTIONS LIKE 'substring';
   -- PROTOTYPE: SUBSTRING

   SHOW FUNCTIONS LIKE 'position';
   -- PROTOTYPE: POSITION(BINARY LARGE OBJECT IN BINARY LARGE OBJECT) RETURNS INTEGER
   -- ...
   -- PROTOTYPE: POSITION(CHARACTER VARYING IN CHARACTER VARYING [ USING { CHARACTERS | OCTETS } ]) RETURNS INTEGER

SHOW SCHEMAS
------------

.. code-block:: text

  SHOW SCHEMAS [ LIKE <pattern> ]

``SHOW SCHEMAS`` returns the ``SCHEMA_NAME`` of each schema of the current
catalog, also the ``INFORMATION_SCHEMA`` and ``VSQL`` schemas. It's a query of
``INFORMATION_SCHEMA.SCHEMATA`` (see :doc:`information-schema`). For ``LIKE``,
see `SHOW TABLES`_. It can't have ``IN``, because a schema isn't in a schema.

It's flagged as ``V008-01``, and ``LIKE`` as ``V008-02``.

.. code-block:: sql

   CREATE SCHEMA s1;

   SHOW SCHEMAS;
   -- SCHEMA_NAME: INFORMATION_SCHEMA
   -- SCHEMA_NAME: PUBLIC
   -- SCHEMA_NAME: S1
   -- SCHEMA_NAME: VSQL

   SHOW SCHEMAS LIKE 'p%';
   -- SCHEMA_NAME: PUBLIC

SHOW SEQUENCES
--------------

.. code-block:: text

  SHOW SEQUENCES [ IN <schema> ] [ LIKE <pattern> ]

``SHOW SEQUENCES`` returns the ``SEQUENCE_NAME`` of each sequence of a schema.
It's a query of ``INFORMATION_SCHEMA.SEQUENCES`` (see :doc:`information-schema`).
For ``IN`` and ``LIKE``, see `SHOW TABLES`_.

It's flagged as ``V009-01``, ``LIKE`` as ``V009-02`` and ``IN`` as
``V009-03``.

.. code-block:: sql

   CREATE SEQUENCE seq2;
   CREATE SEQUENCE seq1;
   CREATE SEQUENCE s1.seq3;

   SHOW SEQUENCES;
   -- SEQUENCE_NAME: SEQ1
   -- SEQUENCE_NAME: SEQ2

   SHOW SEQUENCES IN s1;
   -- SEQUENCE_NAME: SEQ3

SHOW STORAGE
------------

.. code-block:: text

  SHOW STORAGE [ FOR { ALL | <kind> [ { , <kind> }... ] } ]
    [ IN { CURRENT_SCHEMA | <schema name> } ] [ LIKE <pattern> ]
    [ ORDER BY <sort key> [ { , <sort key> }... ] ]

  SHOW STORAGE FOR CATALOG

  <kind> ::= TABLES | INDEXES | LARGE OBJECTS

  <sort key> ::= <column> [ ASC | DESC ]

``SHOW STORAGE`` does a ``VACUUM ANALYZE`` of the schema (see :doc:`vacuum`),
and returns a row for each table and index, ordered by ``OBJECT_NAME`` and then
``OBJECT_TYPE`` (unless there's an ``ORDER BY``). The options can be in any
order, and each one can only be there one time:

- ``FOR`` only returns the kinds of object in its list, such as
  ``FOR TABLES, LARGE OBJECTS``. Each kind can only be in the list one time.
  ``LARGE OBJECTS`` are the large values of each table that has any. Without
  ``FOR`` (or with ``ALL``), it returns all three kinds.
- ``IN`` and ``LIKE`` are the same as for the other names (see `SHOW TABLES`_).
- ``ORDER BY`` sorts the rows by the columns in its list (see the columns
  below). It isn't the ``ORDER BY`` of a query: it can only have the names of
  the columns, not expressions, and each column can only be in the list one
  time. Each column is sorted ``ASC`` (from the smallest, the default) or
  ``DESC`` (from the largest). ``TOTAL_SIZE`` and ``RECLAIMABLE`` are sorted by
  their bytes, so ``2 kB`` is after ``512 B``. A ``NULL`` ``ESTIMATED_ROWS``
  or ``UTILIZATION`` is before any other value for ``ASC``, and after them for
  ``DESC``. The rows that have the same values are then ordered by
  ``OBJECT_NAME`` and ``OBJECT_TYPE``.

``FOR CATALOG`` returns only one row, for the whole current catalog (its file,
see :doc:`catalogs-and-schemas`). Its ``OBJECT_NAME`` is the name of the
catalog, and its ``OBJECT_TYPE`` is ``CATALOG``. It analyzes the whole catalog,
not only one schema. The catalog isn't a table or index, so no other ``FOR``
(not even ``ALL``) returns it, and ``FOR CATALOG`` can't have any other
options (not even ``ORDER BY``).

.. list-table::
   :header-rows: 1

   * - Column
     - Description

   * - ``OBJECT_NAME``, ``OBJECT_TYPE``
     - The table or index, and ``TABLE``, ``INDEX`` or ``LARGE OBJECTS`` (the
       large values of a table). Or the catalog and ``CATALOG``.

   * - ``ESTIMATED_ROWS``
     - The rows of a table, or the entries of an index (``VERSIONS`` minus
       ``EXPIRED_VERSIONS``, see :doc:`vacuum`). It's an estimate, because a
       transaction that hasn't committed changes it: its new rows are
       counted, and the rows that it deleted are still counted. ``NULL`` for
       ``LARGE OBJECTS`` and ``CATALOG``. To get the exact number of rows that
       a transaction can see, use ``SELECT COUNT(*)``.

   * - ``TOTAL_SIZE``
     - The size of the pages of the object (see ``FORMAT_SIZE``).

   * - ``UTILIZATION``
     - How much of the pages has data, from ``0`` to ``1`` (to 3 decimal
       places). It's ``NULL`` for an object without pages. A small object can
       share a page with another one, which the page is counted for, so it can
       also be more than ``1``.

   * - ``RECLAIMABLE``
     - The size that ``VACUUM`` (``COMPACT``) can remove from the object.

It reads every page of the schema (or catalog), so it can be slow for a large
file. It doesn't change ``VSQL.LAST_VACUUM_ANALYZE``. ``SHOW STORAGE`` isn't a
query, so it can't be explained. Each kind of object is flagged as its own
extension: ``TABLES`` as ``V006-01``, ``INDEXES`` as ``V006-02``,
``LARGE OBJECTS`` as ``V006-03`` and ``CATALOG`` as ``V006-04``. ``ALL`` (or no
``FOR``) is flagged as all three kinds that it returns. ``LIKE`` is flagged as
``V006-05``, ``IN`` as ``V006-06`` and ``ORDER BY`` as ``V006-07``.

.. code-block:: sql

   SHOW STORAGE FOR TABLES;
   -- OBJECT_NAME: ALBUMS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 54210 TOTAL_SIZE: 9 MB UTILIZATION: 0.902 RECLAIMABLE: 1.2 MB
   -- OBJECT_NAME: ARTISTS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 312 TOTAL_SIZE: 41 kB UTILIZATION: 0.713 RECLAIMABLE: 0 B

   SHOW STORAGE FOR TABLES ORDER BY utilization;
   -- OBJECT_NAME: ARTISTS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 312 TOTAL_SIZE: 41 kB UTILIZATION: 0.713 RECLAIMABLE: 0 B
   -- OBJECT_NAME: ALBUMS OBJECT_TYPE: TABLE ESTIMATED_ROWS: 54210 TOTAL_SIZE: 9 MB UTILIZATION: 0.902 RECLAIMABLE: 1.2 MB

SHOW TABLES
-----------

.. code-block:: text

  SHOW TABLES [ IN <schema> ] [ LIKE <pattern> ]

``SHOW TABLES`` returns the ``TABLE_NAME`` of each base table of a schema. A
view isn't a base table (see `SHOW VIEWS`_). It's a query of
``INFORMATION_SCHEMA.TABLES`` (see :doc:`information-schema`).

- ``IN <schema>`` returns the tables of a different schema. ``<schema>`` is a
  schema name or ``CURRENT_SCHEMA``. Without ``IN``, they're the tables of the
  current schema (see :doc:`set-schema`).
- ``LIKE <pattern>`` only returns the names that match the pattern, which is a
  string (see :ref:`expressions:LIKE`). It ignores the case of the letters,
  like ``ILIKE``, so ``'artists%'`` matches a table named ``ARTISTS``.

It's flagged as ``V010-01``, ``LIKE`` as ``V010-02`` and ``IN`` as
``V010-03``.

.. code-block:: sql

   CREATE TABLE artists (id INT PRIMARY KEY, name VARCHAR(100));
   CREATE TABLE artist_albums (artist_id INT, album_id INT);
   CREATE TABLE albums (id INT PRIMARY KEY, title VARCHAR(100));

   SHOW TABLES;
   -- TABLE_NAME: ALBUMS
   -- TABLE_NAME: ARTISTS
   -- TABLE_NAME: ARTIST_ALBUMS

   SHOW TABLES LIKE 'artist%';
   -- TABLE_NAME: ARTISTS
   -- TABLE_NAME: ARTIST_ALBUMS

SHOW VIEWS
----------

.. code-block:: text

  SHOW VIEWS [ IN <schema> ] [ LIKE <pattern> ]

``SHOW VIEWS`` returns the ``TABLE_NAME`` of each view of a schema. It's a
query of ``INFORMATION_SCHEMA.TABLES`` (see :doc:`information-schema`). For
``IN`` and ``LIKE``, see `SHOW TABLES`_.

It's flagged as ``V011-01``, ``LIKE`` as ``V011-02`` and ``IN`` as
``V011-03``.

.. code-block:: sql

   CREATE TABLE t1 (x INT);
   CREATE VIEW v2 AS SELECT * FROM t1;
   CREATE VIEW v1 AS SELECT * FROM t1;

   SHOW VIEWS;
   -- TABLE_NAME: V1
   -- TABLE_NAME: V2
