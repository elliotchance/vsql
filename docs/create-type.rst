CREATE TYPE
===========

``CREATE TYPE`` creates a distinct type, which is a new data type that stores
its values the same as a predefined type (see :doc:`distinct-types`).

.. contents::

Syntax
------

.. code-block:: text

  CREATE TYPE <type name> AS <predefined type> [ FINAL ]

``<predefined type>`` is the source type. It is one of the types in
:doc:`data-types`. It cannot be a domain or a different distinct type.

A distinct type is always final. Thus, ``FINAL`` has no effect, and
``NOT FINAL`` is an error.

A type is in a schema, like a table. If the name has no schema, the type is in
the current schema. A type and a domain in the same schema cannot have the same
name.

``CREATE TYPE`` is Feature S011 (see :doc:`sql-flagging`). The first type in a
file changes the version of the file, and older versions of vsql cannot open the
file after that (see :ref:`file-format:Compatibility`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``3F000``
    - The schema does not exist.

  * - ``42601``
    - The source type is not a predefined type.

  * - ``42710``
    - The schema has a type or a domain with the same name.

Examples
--------

.. code-block:: sql

  CREATE TYPE euros AS NUMERIC(10, 2);
  CREATE TABLE prices (id INTEGER, amount euros);
  INSERT INTO prices VALUES (1, 9.5);
  SELECT * FROM prices;
  -- msg: CREATE TYPE 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- ID: 1 AMOUNT: 9.50

See Also
--------

- :doc:`drop-type`
- :doc:`distinct-types`
- :doc:`create-domain`
- :doc:`data-types`
