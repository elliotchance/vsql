SET SCHEMA
==========

``SET SCHEMA`` changes the current schema. The current schema is where vsql
finds and creates objects (such as tables and sequences).

.. contents::

Syntax
------

.. code-block:: text

  SET SCHEMA <expr>

The value is a character string with the name of the schema as an identifier.
Thus, ``SET SCHEMA 'foo'`` selects the schema ``FOO``, the same as a table
named ``foo`` is ``FOO``. For a name that is not upper case, put double quotes
in the string. For example, use ``SET SCHEMA '"foo"'`` for a schema from
``CREATE SCHEMA "foo"``. vsql ignores the spaces around the name.

The name can also have a catalog, such as ``SET SCHEMA '"my db".foo'``. Then
the statement also sets the current catalog.

The schema can also be a temporary schema (see
:ref:`create-schema:Temporary Schemas`).

The default schema is ``PUBLIC``. vsql creates it when it creates the database
file.

``CURRENT_SCHEMA`` in an expression gives the current schema.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``3D000``
    - The catalog does not exist.

  * - ``3F000``
    - The schema does not exist, or the value is not an identifier (invalid
      schema name).

  * - ``42804``
    - The value is not a character string.

Examples
--------

.. code-block:: sql

   CREATE SCHEMA foo;
   VALUES CURRENT_SCHEMA;
   SET SCHEMA 'foo';
   VALUES CURRENT_SCHEMA;
   -- msg: CREATE SCHEMA 1
   -- COL1: PUBLIC
   -- msg: SET SCHEMA 1
   -- COL1: FOO

See Also
--------

- :doc:`catalogs-and-schemas`
- :doc:`create-schema`
- :doc:`drop-schema`
