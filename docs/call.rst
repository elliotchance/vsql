CALL
====

``CALL`` runs an SQL procedure (see :doc:`create-procedure`).

.. contents::

Syntax
------

.. code-block:: text

  CALL <procedure_name> ( [ <argument> , ... ] )

vsql assigns each argument to the type of its parameter. This is the same as when
you store the argument in a column of that type. Then vsql runs the body of the
procedure.

An argument can be an expression or a dynamic parameter (``?``). There must be an
argument for each parameter.

``CALL`` returns no rows. If the body of the procedure changes no rows, there is a
``02000`` warning. If a ``CALL`` fails, it changes no rows.

``CALL`` changes data, so you cannot use it in a ``READ ONLY`` transaction.

Errors
------

``CALL`` can also return each error that the body of the procedure can return (see
:doc:`insert`, :doc:`update` and :doc:`delete`).

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``25006``
    - The transaction is ``READ ONLY``.

  * - ``42846``
    - vsql cannot assign the argument to the type of its parameter.

  * - ``42883``
    - The procedure does not exist, or the number of arguments is not the number of
      parameters.

Examples
--------

.. code-block:: sql

  CREATE TABLE items (id INTEGER, name VARCHAR(20));
  CREATE PROCEDURE add_item(id INTEGER, name VARCHAR(20)) MODIFIES SQL DATA
    INSERT INTO items (id, name) VALUES (id, UPPER(name));
  CALL add_item(1, 'apple');
  CALL add_item(2);
  SELECT * FROM items;
  -- msg: CREATE TABLE 1
  -- msg: CREATE PROCEDURE 1
  -- msg: CALL
  -- error 42883: ":memory:".PUBLIC.ADD_ITEM has 1 argument but needs 2 parameters
  -- ID: 1 NAME: APPLE

See Also
--------

- :doc:`create-procedure`
- :doc:`drop-procedure`
