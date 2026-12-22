.. vernacular: checked

SHOW CREATE
===========

``SHOW CREATE`` is a vsql extension, not standard SQL. It gives one row with a
``DEFINITION`` column, which is the SQL that creates the object again. vsql
makes the SQL from the object as it is now, the same as
:doc:`vsql out <cli-out>`. Thus, it has the same meaning as the statement that
created the object, but:

- The layout can be different.
- The names have quotes and their schema.
- It contains the values that the statement omitted (such as the defaults of a
  sequence).
- A string with a control character (such as a newline or a tab) is a Unicode
  string. Thus, ``'a`` and ``b'`` on two lines is ``U&'a\000Ab'``.

The ``INFORMATION_SCHEMA`` and ``VSQL`` schemas, and their views, are not in
the database. Thus, ``SHOW CREATE`` cannot show them. ``SHOW CREATE`` is not a
query, thus you cannot use ``EXPLAIN`` with it.

.. contents::
   :local:

SHOW CREATE SEQUENCE
--------------------

.. code-block:: text

  SHOW CREATE SEQUENCE <sequence name>

``SHOW CREATE SEQUENCE`` gives the ``CREATE SEQUENCE``. It does not have the
current value of the sequence.

Its flag is ``V012-01``.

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

``SHOW CREATE TABLE`` gives the ``CREATE TABLE``, with all of its constraints
and ``FOREIGN KEY``\ s, and then a ``CREATE INDEX`` for each of its indexes. It
does not give the index of a ``UNIQUE`` or ``PRIMARY KEY`` constraint, because
the constraint creates it.

Its flag is ``V013-01``. The flag of ``ONLY`` is ``V013-02``, and of
``WITHOUT`` is ``V013-03`` (see `ONLY and WITHOUT`_).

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

``ONLY`` and ``WITHOUT`` give only some parts of the table. Each part of a
table is one of these types:

.. list-table::
  :header-rows: 1

  * - Type
    - Parts

  * - ``COLUMNS``
    - The columns, with their data types, defaults, identity, generation and
      ``NOT NULL``.

  * - ``PRIMARY KEY``, ``UNIQUE``, ``FOREIGN KEYS``, ``CHECKS``
    - The constraints of that type.

  * - ``CONSTRAINTS``
    - The four types of constraint.

  * - ``INDEXES``
    - The indexes that :doc:`create-index` created (not the indexes of the
      constraints).

``ONLY`` gives the parts of the types in the list, and ``WITHOUT`` gives the
parts of all of the other types. Without ``ONLY`` or ``WITHOUT``, the result has
all of the types. The types can be in any sequence, but each type only one time
(also as part of ``CONSTRAINTS``). Otherwise, the result is a ``42601`` error.
The SQL is:

- With ``COLUMNS``, a ``CREATE TABLE`` with the columns and the constraints of
  the other types in the result.
- Without ``COLUMNS``, an ``ALTER TABLE ... ADD CONSTRAINT`` for each
  constraint in the result (see :doc:`alter-table`). They are in the sequence
  ``PRIMARY KEY``, ``UNIQUE``, ``CHECK`` and then ``FOREIGN KEY``. Thus, a
  ``FOREIGN KEY`` of the table comes after the key that it refers to.
- With ``INDEXES``, a ``CREATE INDEX`` for each index, at the end.

Each constraint has its name, also a name that vsql gave it. If the table has no
parts of the types, the SQL is empty.

``ONLY`` and ``WITHOUT`` with the same list always give all of the table
together. Run the SQL that has ``COLUMNS`` first, because it creates the table.
For example, ``ONLY PRIMARY KEY`` is only the ``ALTER TABLE`` that adds the
``PRIMARY KEY``, and ``WITHOUT PRIMARY KEY`` is all of the rest of the table.
Use this to load many rows into a table without its constraints and indexes,
and then add them again:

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

An ``ALTER TABLE`` reads all of the rows to examine a constraint. A new
``PRIMARY KEY`` writes all of the rows again, because vsql keeps the rows in
the sequence of the key. To keep the ``PRIMARY KEY`` while you load the rows,
use ``ONLY COLUMNS, PRIMARY KEY`` and then ``WITHOUT COLUMNS, PRIMARY KEY``.
Rows that you load without the constraints can disagree with them. Then the
``ALTER TABLE`` of that constraint fails, and vsql does not add the constraint.

A ``FOREIGN KEY`` can refer to a key of a different table. Thus, for more than
one table, add the keys of all of the tables before the ``FOREIGN KEY``\ s.

SHOW CREATE VIEW
----------------

.. code-block:: text

  SHOW CREATE VIEW <view name>

``SHOW CREATE VIEW`` gives the ``CREATE VIEW``. The query of the view is the same
text as in the statement that created it.

Its flag is ``V014-01``.

.. code-block:: sql

   CREATE TABLE t1 (x INT);
   CREATE VIEW v1 (a) AS SELECT x * 2 FROM t1 WHERE x > 1;

   SHOW CREATE VIEW v1;
   -- DEFINITION: CREATE VIEW "PUBLIC"."V1" ("A") AS SELECT x * 2 FROM t1 WHERE x > 1;
