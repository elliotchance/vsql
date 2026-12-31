.. vernacular: checked

Distinct Types
==============

.. contents::

A distinct type is a data type that you create from a predefined type, which is
its source type. vsql stores the values in the same way, but the two types are
different. Thus, you cannot use a value of one type as the other type by
accident.

.. code-block:: sql

  CREATE TYPE euros AS NUMERIC(10, 2);
  CREATE TYPE dollars AS NUMERIC(10, 2);

  CREATE TABLE prices (id INTEGER, eur euros, usd dollars);

  INSERT INTO prices VALUES (1, 10, 12);

  SELECT id FROM prices WHERE eur < usd;
  -- error 42883: cannot compare "PUBLIC"."EUROS" and "PUBLIC"."DOLLARS"

  SELECT id FROM prices WHERE eur = CAST(10 AS euros);
  -- ID: 1

A domain (see :doc:`domains`) is only a name for a data type, and you can mix its
values with the values of the data type.

Use :doc:`create-type` to create a distinct type, and :doc:`drop-type` to delete
it.

Use a Distinct Type
-------------------

A distinct type can be the data type of:

- A column, in :doc:`create-table` or ``ALTER TABLE ... ADD COLUMN``.
- A ``CAST``, such as ``CAST(10 AS euros)``.
- A parameter or the result of a function with ``RETURN`` (see
  :doc:`create-function`).
- A parameter of a procedure (see :doc:`create-procedure`). ``CALL`` puts the
  argument in the parameter with the rules in `Cast and Assign`_.

A type without a schema is in the current schema. In the definition of a view, a
function or a procedure, it is in the schema of that object. In a ``CHECK``
constraint or a generated column, it is in the schema of the table.

If there is no type or domain with that name, the error is ``42704``.

Cast and Assign
---------------

You can cast a value of the source type to the distinct type, and a value of the
distinct type to its source type. A value that you put in a column has the same
rules, and does not need a ``CAST``.

The value can also have a smaller type of the same kind than the source type. For
example, a ``SMALLINT`` or an ``INTEGER`` can become a distinct type of
``BIGINT``. All other casts are errors (``42846``), unless you create a cast (see
:doc:`create-cast`).

.. code-block:: sql

  VALUES CAST(CAST(10 AS euros) AS NUMERIC(10, 2)) + 1;
  -- COL1: 11.00

  VALUES CAST(CAST(10 AS euros) AS INTEGER);
  -- error 42846: cannot coerce "PUBLIC"."EUROS" to INTEGER

  VALUES CAST('10' AS euros);
  -- error 42846: cannot coerce CHARACTER(2) to "PUBLIC"."EUROS"

A number such as ``10`` is an ``INTEGER``. Thus, a distinct type of ``SMALLINT``
needs two casts, such as ``CAST(CAST(10 AS SMALLINT) AS tiny)``. A number such as
``1.5e0`` is a ``DOUBLE PRECISION``, so the same applies to ``REAL``.

Compare and Calculate
---------------------

You can compare two values of the same distinct type, and use them in
``ORDER BY``, ``GROUP BY``, ``DISTINCT``, a key or an index. The order is the
order of the source type.

The aggregate functions ``MIN``, ``MAX``, ``COUNT``, ``ANY_VALUE`` and ``MODE``
can use a distinct type. There are no operators and no other functions for it.
Cast the value to its source type first, or create a function:

.. code-block:: sql

  CREATE FUNCTION add_euros(a euros, b euros) RETURNS euros
    CONTAINS SQL
    RETURN CAST(CAST(a AS NUMERIC(10, 2)) + CAST(b AS NUMERIC(10, 2)) AS NUMERIC(10, 2));

  VALUES add_euros(CAST(1 AS euros), CAST(2 AS euros));
  -- COL1: 3.00

In a ``CASE``, a ``COALESCE``, a ``UNION`` or a ``VALUES``, all of the values must
have the same distinct type.

Information Schema
------------------

The ``USER_DEFINED_TYPES`` view has all of the distinct types. The ``COLUMNS``,
``ROUTINES`` and ``PARAMETERS`` views have the distinct type of each column,
result and parameter (see :doc:`information-schema`). ``vsql out`` also writes the
types (see :doc:`cli-out`).

Limitations
-----------

- The ``DEFAULT`` of a column can only be ``NULL``. This is the rule of the
  standard.
- ``ALTER TABLE ... ALTER COLUMN ... SET DATA TYPE`` cannot change the type of the
  column, or change a column to a distinct type.
- A temporary table or function cannot use a distinct type, and there are no
  temporary types.
- A table, function or procedure cannot use a distinct type of a different
  catalog.
- A client library reports the source type as the type of a result column.
- The standard also creates two functions that do the same as the casts. vsql does
  not have these functions.
- There are no structured types (Feature S023) or user-defined orderings (Feature
  S251).

See Also
--------

- :doc:`create-type`
- :doc:`drop-type`
- :doc:`create-cast`
- :doc:`domains`
- :doc:`data-types`
- :doc:`information-schema`
