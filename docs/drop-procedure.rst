DROP PROCEDURE
==============

``DROP PROCEDURE`` deletes an SQL procedure (see :doc:`create-procedure`).

.. contents::

Syntax
------

.. code-block:: text

  DROP PROCEDURE <procedure_name> [ ( <type> , ... ) ] { CASCADE | RESTRICT }
  DROP SPECIFIC PROCEDURE <specific_name> { CASCADE | RESTRICT }

``DROP SPECIFIC PROCEDURE`` uses the specific name of the procedure (see
:doc:`create-procedure`).

If the statement has the types of the parameters, the procedure must have
parameters of those types. vsql does not compare the lengths and precisions of
the types.

The statement must have ``CASCADE`` or ``RESTRICT``. If a different procedure calls
the procedure, ``RESTRICT`` is an error, and ``CASCADE`` also drops the different
procedure. The SQL flagger flags ``CASCADE`` with ``F032`` (see
:doc:`sql-flagging`).

``DROP SCHEMA ... CASCADE`` (see :doc:`drop-schema`) also drops the procedures in
the schema.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - The statement has ``RESTRICT``, and a different procedure calls the procedure.

  * - ``42883``
    - The procedure does not exist, or it does not have parameters of the types.

Examples
--------

.. code-block:: sql

  CREATE TABLE items (id INTEGER);
  CREATE PROCEDURE add_item(id INTEGER) MODIFIES SQL DATA
    INSERT INTO items (id) VALUES (id);
  DROP PROCEDURE add_item (INTEGER) RESTRICT;
  -- msg: CREATE TABLE 1
  -- msg: CREATE PROCEDURE 1
  -- msg: DROP PROCEDURE 1

See Also
--------

- :doc:`call`
- :doc:`create-procedure`
