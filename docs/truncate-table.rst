TRUNCATE TABLE
===============

.. contents::

Syntax
------

.. code-block:: text

  TRUNCATE TABLE <table_name>
  [ CONTINUE IDENTITY | RESTART IDENTITY ]

Deletes all of the rows of a table. The table and its definition are kept, and
so are its indexes (which are empty), its constraints and the views that read
it. A table that a ``FOREIGN KEY`` references cannot be truncated, even a
``FOREIGN KEY`` of the table itself, see `Errors`_.

With ``CONTINUE IDENTITY`` (the default), the sequence of an identity column
(see :doc:`create-table`) continues after the rows are deleted, so the next
row gets the next value. ``RESTART IDENTITY`` restarts the sequence with its
``START WITH`` value, like ``ALTER SEQUENCE ... RESTART``, so the next row gets
the first value again.

``TRUNCATE`` is a data change: it is in the write-ahead log (see
:doc:`file-format`), so a transaction can roll it back (see
:doc:`transactions`), and a ``READ ONLY`` transaction cannot run it (``25006``).

The result (such as ``TRUNCATE TABLE 3``) contains the number of rows deleted.
If no rows are deleted, the result is ``TRUNCATE TABLE 0`` with the completion
condition ``02000`` (no data), like ``DELETE``, see :doc:`sqlstate`.

Examples
--------

.. code-block:: sql

  CREATE TABLE products (name VARCHAR(50));
  INSERT INTO products (name) VALUES ('Coffee'), ('Bagel');
  TRUNCATE TABLE products;
  SELECT * FROM products;
  INSERT INTO products (name) VALUES ('Tea');
  SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: TRUNCATE TABLE 2
  -- msg: INSERT 1
  -- NAME: Tea

.. code-block:: sql

  CREATE TABLE items (id INT GENERATED ALWAYS AS IDENTITY, name VARCHAR(50));
  INSERT INTO items (name) VALUES ('a'), ('b');
  TRUNCATE TABLE items;
  INSERT INTO items (name) VALUES ('c');
  SELECT * FROM items;
  TRUNCATE TABLE items RESTART IDENTITY;
  INSERT INTO items (name) VALUES ('d');
  SELECT * FROM items;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: TRUNCATE TABLE 2
  -- msg: INSERT 1
  -- ID: 3 NAME: c
  -- msg: TRUNCATE TABLE 1
  -- msg: INSERT 1
  -- ID: 1 NAME: d

Errors
------

The table must exist, and it must be a base table. A view is an error
``42601``, and a table of the ``INFORMATION_SCHEMA`` is an error ``42501``
(read-only).

A ``FOREIGN KEY`` cannot reference a table without rows, so the SQL standard
does not permit the ``TRUNCATE`` of a table that one references. It is an
error ``2BP01``, the same as ``DROP TABLE ... RESTRICT`` (see
:doc:`drop-table`), also when the referencing table has no rows. SR 4 makes no
exception for a ``FOREIGN KEY`` of the table itself, so that is an error too:
``42601`` (a Syntax Rule is a class 42 error). Drop the other table (or its
``FOREIGN KEY``) first.

.. code-block:: sql

  CREATE TABLE parent (id INT PRIMARY KEY);
  CREATE TABLE child (parent_id INT REFERENCES parent (id));
  TRUNCATE TABLE parent;
  -- msg: CREATE TABLE 1
  -- msg: CREATE TABLE 1
  -- error 2BP01: dependent objects still exist on ":memory:".PUBLIC.PARENT

.. code-block:: sql

  CREATE TABLE t (id INT PRIMARY KEY, parent_id INT REFERENCES t (id));
  TRUNCATE TABLE t;
  -- msg: CREATE TABLE 1
  -- error 42601: syntax error: FOREIGN KEY of ":memory:".PUBLIC.T references the table itself

``TRUNCATE TABLE`` cannot be used with ``EXPLAIN``.

See Also
--------

- :doc:`create-table`
- :doc:`delete`
- :doc:`drop-table`
