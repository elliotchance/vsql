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

The argument of an ``OUT`` or ``INOUT`` parameter must be a ``?``. vsql does not use
the value of the ``?`` for an ``OUT`` parameter, so it can have no value. If the
procedure has such parameters, the result has one row with their values after the
``CALL``. The columns have the names of the parameters. If the ``CALL`` is the body of
a different procedure, the argument must be an ``OUT`` or ``INOUT`` parameter of
that procedure.

If the body of the procedure changes no rows, there is a
``02000`` warning. If a ``CALL`` fails, it changes no rows.

You cannot call a ``MODIFIES SQL DATA`` procedure in a ``READ ONLY`` transaction.

Errors
------

``CALL`` can also return each error that the body of the procedure can return (see
:doc:`insert`, :doc:`update` and :doc:`delete`).

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``25006``
    - The transaction is ``READ ONLY`` and the procedure is ``MODIFIES SQL DATA``.

  * - ``42601``
    - The argument of an ``OUT`` or ``INOUT`` parameter is not a ``?``.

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

The result has the values of the ``OUT`` parameters:

.. code-block:: sql

  CREATE TABLE stock (name VARCHAR(20), amount INTEGER);
  INSERT INTO stock VALUES ('apple', 3), ('pear', 7);
  CREATE PROCEDURE stock_of(n VARCHAR(20), OUT amount INTEGER) READS SQL DATA
    SELECT stock.amount INTO amount FROM stock WHERE name = n;
  CALL stock_of('pear', ?);
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: CREATE PROCEDURE 1
  -- msg: CALL
  -- AMOUNT: 7

See Also
--------

- :doc:`create-procedure`
- :doc:`drop-procedure`
