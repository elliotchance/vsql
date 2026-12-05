SHOW
====

``SHOW`` returns the names of one kind of object of the current catalog or
schema, such as its tables. Each subcommand of ``SHOW`` is a short way to write
a query of the :doc:`INFORMATION_SCHEMA <information-schema>` (or the
:doc:`VSQL schema <vsql-schema>`), so its rows are the same as the rows of that
query.

.. contents::
   :local:

Syntax
------

.. code-block:: text

  SHOW EXPLAIN
  SHOW FUNCTIONS [ LIKE <pattern> ]
  SHOW SCHEMAS [ LIKE <pattern> ]
  SHOW SEQUENCES [ IN <schema> ] [ LIKE <pattern> ]
  SHOW TABLES [ IN <schema> ] [ LIKE <pattern> ]
  SHOW VIEWS [ IN <schema> ] [ LIKE <pattern> ]

  <schema> ::= CURRENT_SCHEMA | <schema name>

The subcommand can be in any case, like a keyword. Each subcommand is described
below. The subcommands have some of the same options, which can be in any order,
but each one only one time:

- ``LIKE <pattern>`` only returns the names that match the pattern, which is a
  string (see :ref:`expressions:LIKE`). It ignores the case of the letters,
  like ``ILIKE``, so ``'artists%'`` matches a table named ``ARTISTS``.
- ``IN <schema>`` returns the objects of a different schema. Without it,
  they're the objects of the current schema (see :doc:`set-schema`). Only the
  subcommands of the objects of a schema can have ``IN``.

The rows are sorted. For example, ``SHOW TABLES IN s1 LIKE 'a%'`` is the same
as this query:

.. code-block:: sql

   SELECT table_name
   FROM information_schema.tables
   WHERE table_catalog = CURRENT_CATALOG
     AND table_schema = 'S1'
     AND table_type = 'BASE TABLE'
     AND table_name ILIKE 'a%'
   ORDER BY table_name

A ``SHOW`` is a query, so it can be prepared, and :doc:`explain` shows the plan
of its query.

``SHOW`` is a vsql extension, not standard SQL. Each subcommand has its own
Feature ID (see :doc:`sql-flagging`): ``VXXX-01`` is the subcommand,
``VXXX-02`` is ``LIKE`` and ``VXXX-03`` is ``IN``. The features of its query
aren't flagged, because the statement doesn't have the query in it.

SHOW EXPLAIN
------------

.. code-block:: text

  SHOW EXPLAIN

``SHOW EXPLAIN`` returns the steps of the plan of the statement before it,
with the rows, loops and time of each step that ran. It's a query of
``VSQL.LAST_EXPLAIN`` (see :ref:`explain:After a Statement Runs`):

.. code-block:: sql

   SELECT step, description, actual_rows, actual_loops, actual_time_ms
   FROM vsql.last_explain
   ORDER BY step

It can't have ``IN`` or ``LIKE``. It's flagged as ``V012-01``.

.. code-block:: sql

   SELECT name FROM products WHERE price > 10;
   SHOW EXPLAIN;
   -- STEP: 1 DESCRIPTION: Read all of PRODUCTS ACTUAL_ROWS: 3 ACTUAL_LOOPS: 1 ACTUAL_TIME_MS: 0.012
   -- STEP: 2 DESCRIPTION: Keep the rows of step 1 where PRICE > 10 ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1 ACTUAL_TIME_MS: 0.004
   -- STEP: 3 DESCRIPTION: Calculate NAME from step 2 ACTUAL_ROWS: 2 ACTUAL_LOOPS: 1 ACTUAL_TIME_MS: 0.003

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

``LIKE`` only matches the name of the function, not the rest of the prototype.
``SHOW FUNCTIONS`` can't have ``IN``, because a function isn't in a schema.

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
``INFORMATION_SCHEMA.SCHEMATA`` (see :doc:`information-schema`). It can't have ``IN``, because a schema
isn't in a schema.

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

SHOW TABLES
-----------

.. code-block:: text

  SHOW TABLES [ IN <schema> ] [ LIKE <pattern> ]

``SHOW TABLES`` returns the ``TABLE_NAME`` of each base table of a schema. A
view isn't a base table (see `SHOW VIEWS`_). It's a query of
``INFORMATION_SCHEMA.TABLES`` (see :doc:`information-schema`).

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
query of ``INFORMATION_SCHEMA.TABLES`` (see :doc:`information-schema`).

It's flagged as ``V011-01``, ``LIKE`` as ``V011-02`` and ``IN`` as
``V011-03``.

.. code-block:: sql

   CREATE TABLE t1 (x INT);
   CREATE VIEW v2 AS SELECT * FROM t1;
   CREATE VIEW v1 AS SELECT * FROM t1;

   SHOW VIEWS;
   -- TABLE_NAME: V1
   -- TABLE_NAME: V2
