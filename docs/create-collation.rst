CREATE COLLATION
================

.. contents::

Syntax
------

.. code-block:: text

  CREATE COLLATION <collation_name>
    FOR <character_set_name>
    FROM <existing_collation_name>
    [ NO PAD | PAD SPACE ]

Create a collation in a schema. A collation is how character strings are
compared and ordered (see :ref:`text:Collations`).

The new collation is a copy of an existing collation. ``NO PAD`` or
``PAD SPACE`` changes how it compares the spaces at the end of a string.
Without them, the new collation has the pad characteristic of the existing
collation.

``<character_set_name>`` must be ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` or
``SQL_IDENTIFIER``, with or without the ``INFORMATION_SCHEMA`` schema. Any
other name is an error ``2C000``. Each collation is a collation of every
character set, so the new collation is too, whichever character set you name.

``<collation_name>`` is in the current schema (see :doc:`set-schema`) when it
doesn't have a schema. A collation with the same name in the same schema is an
error ``42710``. ``INFORMATION_SCHEMA`` can't have a new collation.

``<existing_collation_name>`` is in ``INFORMATION_SCHEMA`` when it doesn't
have a schema, like the name in a ``COLLATE``. A collation that doesn't exist
is an error ``42704``.

A column (see :doc:`create-table`) or a ``CAST`` can use the collation with
its schema, such as ``COLLATE public.ci``. A ``COLLATE`` after an expression
can also use it.

The first collation of a database file raises its Write Version to 9 (see
:doc:`file-format`). An older version of vsql can still read the file.

``CREATE COLLATION`` can't be explained, see :doc:`explain`.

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
