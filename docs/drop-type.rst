DROP TYPE
=========

``DROP TYPE`` deletes a distinct type (see :doc:`create-type`).

.. contents::

Syntax
------

.. code-block:: text

  DROP TYPE <type name> [ CASCADE | RESTRICT ]

.. list-table::
  :header-rows: 1

  * - Option
    - When a different object uses the type

  * - ``RESTRICT`` (the default)
    - The error is ``2BP01``, and nothing changes.

  * - ``CASCADE``
    - vsql also deletes the objects that use the type.

``CASCADE`` deletes these objects:

- Each column that has the type, like ``DROP COLUMN`` with ``CASCADE`` (see
  :doc:`alter-table`). A table must have a different column, or the error is
  ``42601``.
- Each view that has a ``CAST`` to the type.
- Each function that has the type as a parameter or its result, or that has a
  ``CAST`` to the type.
- Each procedure that has the type as a parameter, or that has a ``CAST`` to the
  type.
- Each user-defined cast from or to the type (see :doc:`create-cast`).
- Each view, function, procedure and cast that uses one of these objects.

You cannot delete a type that a ``CAST`` in a different ``CHECK`` constraint, a
different generated column or a domain uses, also with ``CASCADE``. This also
applies to a ``CHECK`` or a generated column that uses one of the functions or casts.
Delete that constraint, column or domain first.

``DROP SCHEMA ... CASCADE`` deletes the types of the schema in the same way (see
:doc:`drop-schema`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - A different object uses the type, and the statement does not have
      ``CASCADE``. Or, ``CASCADE`` cannot delete the object.

  * - ``42601``
    - ``CASCADE`` cannot delete the only column of a table.

  * - ``42704``
    - The type does not exist.

Examples
--------

.. code-block:: sql

  CREATE TYPE euros AS NUMERIC(10, 2);
  CREATE TABLE prices (id INTEGER, amount euros);
  INSERT INTO prices VALUES (1, 9.5);
  DROP TYPE euros;
  DROP TYPE euros CASCADE;
  SELECT * FROM prices;
  -- msg: CREATE TYPE 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- error 2BP01: dependent objects still exist on type ":memory:".PUBLIC.EUROS: column ":memory:".PUBLIC.PRICES.AMOUNT
  -- msg: DROP TYPE 1
  -- ID: 1

See Also
--------

- :doc:`create-type`
- :doc:`distinct-types`
