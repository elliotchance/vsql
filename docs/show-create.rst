SHOW CREATE
===========

``SHOW CREATE`` is a vsql extension, not standard SQL. It returns one row with
a ``DEFINITION`` column, which is the SQL that creates the object again. vsql
builds the SQL from the object as it is now, the same way as :doc:`vsql out
<cli-out>`. So it means the same as the statement that created the object, but
the layout can be different, the names are quoted and have their schema, and
values that were left out (such as the defaults of a sequence) are there. A
string with a control character (such as a newline or a tab) is a Unicode
string, so ``'a`` and ``b'`` on two lines is ``U&'a\000Ab'``. The
``INFORMATION_SCHEMA`` and ``VSQL`` schemas, and their views, aren't in the
database, so they can't be shown. ``SHOW CREATE`` isn't a query, so it can't be
explained.

.. contents::
   :local:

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
