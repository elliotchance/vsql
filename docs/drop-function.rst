DROP FUNCTION
=============

``DROP FUNCTION`` deletes an SQL function (see :doc:`create-function`).

.. contents::

Syntax
------

.. code-block:: text

  DROP FUNCTION <function_name> [ ( <type> , ... ) ] { CASCADE | RESTRICT }

If the statement has the types of the parameters, the function must have
parameters of those types. vsql does not compare the lengths and precisions of
the types.

The statement must have ``CASCADE`` or ``RESTRICT``:

.. list-table::
  :header-rows: 1

  * - Option
    - When a view, a procedure or a different function calls the function, or a
      user-defined cast uses it

  * - ``RESTRICT``
    - The error is ``2BP01``, and nothing changes.

  * - ``CASCADE``
    - vsql also drops those views, procedures, functions and casts, and the
      ones that use them. The SQL flagger flags ``CASCADE`` with ``F032`` (see
      :doc:`sql-flagging`).

You cannot drop a function that a ``CHECK`` constraint or a generated column of
a table calls, also with ``CASCADE``. This also applies if it uses a cast that uses
the function (see :doc:`create-cast`). Drop the constraint or the column first.

You cannot drop the routines of the ``VSQL`` schema. ``DROP SCHEMA ... CASCADE``
(see :doc:`drop-schema`) also drops the functions in the schema.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - A view, a procedure, a different function or a cast uses the function, and the
      statement has ``RESTRICT``. Or, a table uses the function.

  * - ``42501``
    - The function is in the ``VSQL`` schema.

  * - ``42883``
    - The function does not exist, or it does not have parameters of the types.

Examples
--------

.. code-block:: sql

   CREATE FUNCTION twice(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 2;
   DROP FUNCTION twice (INTEGER) RESTRICT;
   -- msg: CREATE FUNCTION 1
   -- msg: DROP FUNCTION 1

See Also
--------

- :doc:`create-function`
