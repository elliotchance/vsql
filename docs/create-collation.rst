CREATE COLLATION
================

``CREATE COLLATION`` creates a collation in a schema. A collation tells how to
compare and sort character strings (see :ref:`text:Collations`).

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ TEMPORARY ] COLLATION <collation_name>
    FOR <character_set_name>
    FROM <existing_collation_name>
    [ NO PAD | PAD SPACE ]

The new collation is a copy of a collation that exists. ``NO PAD`` or
``PAD SPACE`` changes how it compares the spaces at the end of a string.
Without them, the new collation has the pad characteristic of the collation
that it copies.

.. list-table::
  :header-rows: 1

  * - Name
    - Rule

  * - ``<collation_name>``
    - If it has no schema, it is in the current schema (see
      :doc:`set-schema`). It cannot be in ``INFORMATION_SCHEMA``.

  * - ``<character_set_name>``
    - ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` or ``SQL_IDENTIFIER``, with or
      without the ``INFORMATION_SCHEMA`` schema.

  * - ``<existing_collation_name>``
    - If it has no schema, it is in ``INFORMATION_SCHEMA``, like the name in a
      ``COLLATE``.

Each collation is a collation of all of the character sets. Thus, the new
collation is also a collation of all of them, for all values of
``<character_set_name>``.

A column (see :doc:`create-table`) or a ``CAST`` can use the collation with
its schema, such as ``COLLATE public.ci``. A ``COLLATE`` after an expression
can also use it.

The first collation of a database file increases its Write Version to 9 (see
:doc:`file-format`). An older version of vsql can still read the file.

You cannot use ``CREATE COLLATION`` with :doc:`explain`.

Temporary Collations
--------------------

``CREATE TEMPORARY COLLATION`` creates a collation that only this connection can
use. vsql drops the collation when the connection closes, and does not write it
to a file.

.. code-block:: sql

  CREATE TEMPORARY COLLATION ci FOR utf8 FROM ucs_basic_ci NO PAD;
  VALUES 'Bob' COLLATE public.ci = 'BOB';
  -- COL1: TRUE

- The collation is in a schema, the same as a different collation. Thus, a
  ``COLLATE`` must have the name of the schema. The schema cannot have a permanent
  collation with the same name (``42710``). No connection can create one while the
  temporary collation exists (see :ref:`catalogs-and-schemas:Temporary Objects`).
- A column of a temporary table can use the collation, and so can the definition
  of a temporary table or view. The definition of a permanent object cannot
  (``42704``).
- A column of a temporary table cannot use a permanent collation (``42704``).

``CREATE TEMPORARY COLLATION`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V125-01`` (see :doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2C000``
    - The character set is not one of the four character sets.

  * - ``42501``
    - The new collation is in ``INFORMATION_SCHEMA``.

  * - ``42704``
    - The collation to copy does not exist.

  * - ``42710``
    - A collation with the same name is in the schema.

Examples
--------

.. code-block:: sql

  CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci NO PAD;
  CREATE TABLE users (name VARCHAR(50) COLLATE public.ci PRIMARY KEY);
  INSERT INTO users (name) VALUES ('Bob');
  INSERT INTO users (name) VALUES ('BOB');
  SELECT * FROM users WHERE name = 'bob';
  -- msg: CREATE COLLATION 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.USERS
  -- NAME: Bob

See Also
--------

- :doc:`drop-collation`
- :ref:`text:Collations`
