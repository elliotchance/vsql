CREATE PROCEDURE
================

``CREATE PROCEDURE`` creates an SQL procedure, which is an ``INSERT`` with a name
and parameters.

.. contents::

Syntax
------

.. code-block:: text

  CREATE PROCEDURE <procedure_name> ( [ [ IN ] <parameter_name> <type> , ... ] )
    [ LANGUAGE SQL ]
    [ NOT DETERMINISTIC ]
    MODIFIES SQL DATA
    [ SQL SECURITY { INVOKER | DEFINER } ]
    <insert statement>

The characteristics (the lines from ``LANGUAGE SQL`` to ``MODIFIES SQL DATA``) can
be in any order, but ``MODIFIES SQL DATA`` is necessary. ``SQL SECURITY`` must be
after all of them.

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

The body of the procedure is one :doc:`insert`. These items are not supported:

- A different statement, such as an ``UPDATE``, a ``DELETE`` or a ``CALL``.
- ``OUT`` and ``INOUT`` parameters. A parameter is always ``IN``.
- ``NEXT VALUE FOR`` and dynamic parameters (``?``) in the body.
- ``DETERMINISTIC`` and ``SPECIFIC``.

``SQL SECURITY INVOKER`` or ``SQL SECURITY DEFINER`` (Feature T324) is the
security of the procedure, and ``DEFINER`` is implicit without it. vsql does not
have users yet, so both run the same way.

Parameters
----------

The body can use a parameter with its name, or with the name of the procedure
before it (such as ``add_item.id``). If a query in the body has a column with the
same name, the name without the procedure is the column.

A ``CHECK`` constraint, a default or a view that the body uses cannot see the
parameters.

Checking the Body
-----------------

``CREATE PROCEDURE`` examines the table, the columns and the types of the values,
but it does not run the ``INSERT``. Thus, an error that depends on a value, such
as a division by zero, occurs only in the ``CALL``.

vsql finds the names in the body in the schema of the procedure. It does this
when it creates the procedure and when you call the procedure. Thus, the
current schema does not change what a procedure does. vsql keeps the body
exactly as you wrote it.

Dependencies
------------

A procedure depends on the tables, columns, views and functions that its body
uses. ``DROP ... RESTRICT`` of one of them is an error (``2BP01``), and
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
    - The procedure has an ``OUT`` or ``INOUT`` parameter, or a characteristic that
      is not supported.

  * - ``42601``
    - The procedure has no ``MODIFIES SQL DATA``, or the body is not an
      ``INSERT``. Or, the body has an item that a procedure cannot have.

  * - ``42703``
    - The table does not have a column that the body uses.

  * - ``42723``
    - A procedure or function with the same name is in the schema.

  * - ``42846``
    - vsql cannot store a value of the body in its column, because of its type.

  * - ``42P01``
    - A table that the body uses does not exist.

Examples
--------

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
