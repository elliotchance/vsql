CREATE PROCEDURE
================

.. contents::

Syntax
------

.. code-block:: text

  CREATE PROCEDURE <procedure_name> ( [ [ IN ] <parameter_name> <type> , ... ] )
    [ LANGUAGE SQL ]
    [ NOT DETERMINISTIC ]
    MODIFIES SQL DATA
    <insert statement>

  CALL <procedure_name> ( [ <argument> , ... ] )

  DROP PROCEDURE <procedure_name> [ ( <type> , ... ) ] { CASCADE | RESTRICT }

Create an SQL procedure, which is an ``INSERT`` with a name and parameters. The
characteristics (the lines between the parameter list and the INSERT) can be in
any order, but ``MODIFIES SQL DATA`` must be given.

.. code-block:: sql

  CREATE TABLE items (id INTEGER, name VARCHAR(20));
  CREATE PROCEDURE add_item(id INTEGER, name VARCHAR(20)) MODIFIES SQL DATA
    INSERT INTO items (id, name) VALUES (id, UPPER(name));
  CALL add_item(1, 'apple');
  -- msg: CREATE TABLE 1
  -- msg: CREATE PROCEDURE 1
  -- msg: CALL

The body of a procedure of the standard is an ``<SQL procedure statement>``.
vsql supports one ``INSERT`` (13.4), which changes SQL-data and returns no
result set. ``CALL`` returns no rows, only a message. ``UPDATE``, ``DELETE``,
``OUT`` parameters and result sets with cursors are not supported yet.

The procedure is created in the current schema, unless its name is qualified
with a schema. Each procedure in a schema must have its own name, and a
procedure and a function cannot have the same name: there is no overloading.

A parameter is ``IN`` (the mode may be given or omitted). ``OUT`` and ``INOUT``
parameters are not supported yet.

The body can use a parameter by its name, or qualified by the name of the
procedure (such as ``add_item.id``). A column of a query in the body hides a
parameter with the same name. A parameter is not visible in a ``CHECK``
constraint, a default or a view that the body uses. The names in the body are
resolved in the schema of the procedure, both when the procedure is created and
when it is called, so a procedure means the same thing whatever the current
schema is. The body is kept exactly as it was written.

``CALL`` assigns each argument to the type of its parameter, the same as
storing it in a column of that type, and then runs the body. Because the body
changes SQL-data, ``CALL`` fails in a ``READ ONLY`` transaction, and a ``CALL``
that fails leaves no rows behind.

``CREATE PROCEDURE`` checks the target table, its columns and the types of the
values without inserting anything. The target table and columns are
dependencies of the procedure, so ``DROP TABLE ... RESTRICT`` and ``ALTER TABLE
... DROP COLUMN ... RESTRICT`` see it, and ``CASCADE`` drops it.
