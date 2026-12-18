Distinct Types
==============

.. contents::

A distinct type is a data type with a name. It has a source type, which is a
predefined type. A value of the distinct type is not a value of the source type:
it needs an explicit ``CAST``. Thus, a distinct type makes sure that a value is
of the right kind, such as an amount of money rather than a number.

.. code-block:: sql

  CREATE TYPE euros AS NUMERIC(10, 2);

  CREATE TABLE prices (amount euros);

  INSERT INTO prices VALUES (CAST(10 AS euros));
  INSERT INTO prices VALUES (10);

  SELECT * FROM prices;
  -- msg: CREATE TYPE 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- error 42846: cannot coerce INTEGER to "PUBLIC"."EUROS"
  -- AMOUNT: 10.00

CREATE TYPE
-----------

.. code-block:: text

  CREATE TYPE <user-defined type name> AS <predefined type> [ FINAL ]

The source type is any predefined type (see :doc:`data-types`). It is not a
domain or another distinct type. ``FINAL`` is implied for a distinct type, so
it can be written but changes nothing.

Each type has a name in a schema, like a table. A type in a schema that does not
exist is an error (``3F000``), and a type with the name of another type or a
domain in the same schema is an error (``42P07``).

DROP TYPE
---------

.. code-block:: text

  DROP TYPE <user-defined type name> [ CASCADE | RESTRICT ]

Without ``CASCADE`` or ``RESTRICT``, the behavior is ``RESTRICT``. ``RESTRICT``
fails with ``2BP01`` if a column uses the type. ``CASCADE`` drops the type
anyway: it drops each column that uses the type (see ``DROP COLUMN`` in
:doc:`alter-table`).

Using a distinct type
---------------------

A distinct type can be the data type of a column (in ``CREATE TABLE`` or
``ALTER TABLE ... ADD COLUMN``) and of a ``CAST``. A value of the distinct type
has only the operations that compare two values of the same type (``=``, ``<>``,
``<`` and so on), and ``ORDER BY`` and ``GROUP BY``. For any other operation,
such as arithmetic or a function, cast the value to its source type. A
``CAST`` to a distinct type is only from its source type, and a ``CAST`` from
it is only to its source type (a type with the source type in its type
precedence list, such as ``SMALLINT`` for ``INTEGER``, is also fine).

.. code-block:: text

  CAST(amount AS NUMERIC(10, 2))  -- from a distinct type to its source type
  CAST(10 AS euros)              -- to the distinct type

A value of the source type is not assignable to a column of the distinct type,
and the two cannot be compared: ``42846`` or ``42883`` is an error.

The ``COLUMNS`` view of the ``INFORMATION_SCHEMA`` has ``USER-DEFINED`` as the
``DATA_TYPE`` of a distinct column, and its ``UDT_CATALOG``, ``UDT_SCHEMA`` and
``UDT_NAME`` columns are the type. The ``USER_DEFINED_TYPES`` view has a row for
each distinct type (see :doc:`information-schema`).

Distinct types are schema objects, so ``vsql out`` writes them (before the
tables that use them) and ``vsql in`` reads them (see :doc:`cli-out`).

Distinct types are flagged with ``S011`` (see :doc:`sql-flagging`).

Limitations
-----------

A structured type, with its attributes, methods and ``ALTER TYPE``, is not
supported (feature ``S023``). There are no user-defined casts (``S211``) or
orderings (``F854``), so a distinct type has only the operations of the same
type.

See Also
--------

- :doc:`data-types`
- :doc:`domains`
- :doc:`create-table`
- :doc:`information-schema`
