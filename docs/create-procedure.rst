CREATE PROCEDURE
================

``CREATE PROCEDURE`` creates an SQL procedure, which is a statement with a name and
parameters.

.. contents::

Syntax
------

.. code-block:: text

  CREATE PROCEDURE <procedure_name> (
      [ [ IN | OUT | INOUT ] <parameter_name> <type> , ... ] )
    [ LANGUAGE SQL ]
    [ SPECIFIC <specific_name> ]
    [ [ NOT ] DETERMINISTIC ]
    { READS SQL DATA | MODIFIES SQL DATA }
    [ SQL SECURITY { INVOKER | DEFINER } ]
    { <insert statement> | <update statement> | <delete statement>
      | <merge statement> | <call statement> | <select into statement> }

  <select into statement> ::=
    SELECT [ DISTINCT ] <select_list> INTO <parameter_name> , ...
      FROM ... [ WHERE ... ] [ GROUP BY ... ] [ HAVING ... ]

The characteristics (the lines from ``LANGUAGE SQL`` to ``MODIFIES SQL DATA``) can
be in any order. ``READS SQL DATA`` or ``MODIFIES SQL DATA`` is necessary.
``SQL SECURITY`` must be after all of them.

.. code-block:: sql

  CREATE TABLE items (id INTEGER, name VARCHAR(20));
  CREATE PROCEDURE add_item(id INTEGER, name VARCHAR(20)) MODIFIES SQL DATA
    INSERT INTO items (id, name) VALUES (id, UPPER(name));
  CALL add_item(1, 'apple');
  -- msg: CREATE TABLE 1
  -- msg: CREATE PROCEDURE 1
  -- msg: CALL

Use :doc:`call` to run the procedure, and :doc:`drop-procedure` to delete it.

vsql creates the procedure in the current schema, unless its name has a schema.
There is no overloading. Thus, a schema cannot have two procedures, or a
procedure and a function, with the same name.

The body of the procedure is one :doc:`insert`, :doc:`update`, :doc:`delete`,
:doc:`merge`, :doc:`call` or ``SELECT ... INTO``. These items are not supported:

- A different statement, or more than one statement.
- ``WHERE CURRENT OF`` in an ``UPDATE`` or ``DELETE``.
- ``NEXT VALUE FOR`` and dynamic parameters (``?``) in the body.

``READS SQL DATA`` is for a procedure that does not change data. Its body must be a
``SELECT ... INTO``, or a ``CALL`` of a different ``READS SQL DATA`` procedure. You
can call it in a ``READ ONLY`` transaction.

``SPECIFIC`` gives the procedure a specific name, which must be different from the
specific name of each other routine in the schema. ``DROP SPECIFIC PROCEDURE`` uses
it (see :doc:`drop-procedure`). Without ``SPECIFIC``, the specific name is the name
of the procedure and ``_1``, such as ``ADD_ITEM_1``.

The body of a ``DETERMINISTIC`` procedure cannot use a value that can be different
each time, such as ``CURRENT_TIMESTAMP``. It also cannot call a procedure that is
not ``DETERMINISTIC``. ``NOT DETERMINISTIC`` is implicit.

``SQL SECURITY INVOKER`` or ``SQL SECURITY DEFINER`` (Feature T324) is the
security of the procedure, and ``DEFINER`` is implicit without it. vsql does not
have users yet, so both run the same way.

Parameters
----------

The mode of a parameter is one of these:

- ``IN``: the ``CALL`` gives the value. This is the mode without a keyword.
- ``OUT``: the procedure gives the value to the caller. It is ``NULL`` until the body
  sets it.
- ``INOUT``: the ``CALL`` gives the value, and the procedure can change it for the
  caller.

A body can set ``OUT`` and ``INOUT`` parameters in two ways:

- ``SELECT ... INTO`` puts the columns of one row into the parameters. The select
  list must have one column for each parameter after ``INTO``. If there is no row,
  the parameters do not change and there is a ``02000`` warning. More than one row
  is an error (``21000``).
- ``CALL`` with the parameter as the argument of an ``OUT`` or ``INOUT`` parameter.

The body can use a parameter with its name, or with the name of the procedure
before it (such as ``add_item.id``). If a query in the body has a column with the
same name, the name without the procedure is the column.

A ``CHECK`` constraint, a default or a view that the body uses cannot see the
parameters.

Checking the Body
-----------------

``CREATE PROCEDURE`` examines the table, the columns and the types of the values,
but it does not run the body. Thus, an error that depends on a value, such
as a division by zero, occurs only in the ``CALL``.

vsql finds the names in the body in the schema of the procedure. It does this
when it creates the procedure and when you call the procedure. Thus, the
current schema does not change what a procedure does. vsql keeps the body
exactly as you wrote it.

If the body is a ``CALL``, the other procedure must exist first. Thus, a procedure
cannot call itself.

Dependencies
------------

A procedure depends on the tables, columns, views, functions and procedures that its
body uses. ``DROP ... RESTRICT`` of one of them is an error (``2BP01``), and
``DROP ... CASCADE`` also drops the procedure. This also applies to the
distinct types of its parameters and of a ``CAST`` in its body (see
:doc:`distinct-types`).

You cannot change the data type of a column that the body uses. You cannot
drop a domain that a ``CAST`` in the body uses, also with ``CASCADE``. Drop the
procedure first.

The procedures and their parameters are in the ``ROUTINES`` and ``PARAMETERS``
views (see :doc:`information-schema`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``0A000``
    - The body has ``WHERE CURRENT OF``.

  * - ``42601``
    - The procedure has no ``READS SQL DATA`` or ``MODIFIES SQL DATA``, or it is
      ``READS SQL DATA`` and the body changes data. Or, the body is a statement that
      is not supported, or it has an item that a procedure cannot have. Or, the body
      sets an ``IN`` parameter.

  * - ``42703``
    - The table does not have a column that the body uses.

  * - ``42723``
    - A procedure or function with the same name, or the same specific name, is in
      the schema.

  * - ``42883``
    - The procedure that the body calls does not exist, or the ``CALL`` has the wrong
      number of arguments.

  * - ``42846``
    - vsql cannot store a value of the body in its column or parameter, because of
      its type.

  * - ``42P01``
    - A table that the body uses does not exist.

Examples
--------

A procedure can change rows, and a different procedure can call it:

.. code-block:: sql

  CREATE TABLE products (id INTEGER, price INTEGER);
  INSERT INTO products VALUES (1, 100), (2, 200);
  CREATE PROCEDURE set_price(product INTEGER, new_price INTEGER) MODIFIES SQL DATA
    UPDATE products SET price = new_price WHERE id = product;
  CREATE PROCEDURE make_free(product INTEGER) MODIFIES SQL DATA
    CALL set_price(product, 0);
  CALL set_price(1, 150);
  CALL make_free(2);
  SELECT * FROM products ORDER BY id;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: CREATE PROCEDURE 1
  -- msg: CREATE PROCEDURE 1
  -- msg: CALL
  -- msg: CALL
  -- ID: 1 PRICE: 150
  -- ID: 2 PRICE: 0

A procedure can return values in its ``OUT`` parameters:

.. code-block:: sql

  CREATE TABLE sales (region VARCHAR(10), amount INTEGER);
  INSERT INTO sales VALUES ('EU', 10), ('EU', 20), ('US', 5);
  CREATE PROCEDURE region_total(r VARCHAR(10), OUT total INTEGER, OUT orders INTEGER)
    READS SQL DATA
    SELECT SUM(amount), COUNT(*) INTO total, orders FROM sales WHERE region = r;
  CALL region_total('EU', ?, ?);
  -- msg: CREATE TABLE 1
  -- msg: INSERT 3
  -- msg: CREATE PROCEDURE 1
  -- msg: CALL
  -- TOTAL: 30 ORDERS: 2

A procedure can insert the rows of a query:

.. code-block:: sql

  CREATE TABLE orders (id INTEGER, total INTEGER);
  CREATE TABLE large_orders (id INTEGER);
  INSERT INTO orders VALUES (1, 50), (2, 500);
  CREATE PROCEDURE copy_orders(minimum INTEGER) MODIFIES SQL DATA
    INSERT INTO large_orders (id) SELECT id FROM orders WHERE total >= minimum;
  CALL copy_orders(100);
  SELECT * FROM large_orders;
  -- msg: CREATE TABLE 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- msg: CREATE PROCEDURE 1
  -- msg: CALL
  -- ID: 2

See Also
--------

- :doc:`call`
- :doc:`create-function`
- :doc:`drop-procedure`
