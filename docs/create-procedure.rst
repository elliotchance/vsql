CREATE PROCEDURE
================

.. contents::

Syntax
------

.. code-block:: text

  CREATE PROCEDURE <procedure_name> ( [ [ IN ] <parameter_name> <type> , ... ] )
    [ LANGUAGE SQL ]
    [ NOT DETERMINISTIC ]
    CONTAINS SQL
    [ DYNAMIC RESULT SETS 1 ]
    <query>

  CALL <procedure_name> ( [ <argument> , ... ] )

  DROP PROCEDURE <procedure_name> [ ( <type> , ... ) ] { CASCADE | RESTRICT }

Create an SQL procedure, which is a query with a name and parameters. The
characteristics (the lines between the parameter list and the query) can be in
any order, but ``CONTAINS SQL`` must be given.

The body of a procedure of the standard is an ``<SQL procedure statement>``,
which returns result sets with a cursor and ``DYNAMIC RESULT SETS``. The query
body is a vsql extension (``V123-01``, see :doc:`sql-flagging`): vsql runs the
query and ``CALL`` returns its result.

.. code-block:: sql

  CREATE PROCEDURE add_one(x INTEGER) CONTAINS SQL SELECT x + 1;
  CALL add_one(10);
  -- msg: CREATE PROCEDURE 1
  -- COL1: 11

The procedure is created in the current schema, unless its name is qualified
with a schema. Each procedure in a schema must have its own name, and a
procedure and a function cannot have the same name: there is no overloading.

A parameter is ``IN`` (the mode may be given or omitted). ``OUT`` and ``INOUT``
parameters are not supported yet (#2413).

The body can use a parameter by its name, or qualified by the name of the
procedure (such as ``add_one.x``), and it can read tables and views and call
functions. A column of the query hides a parameter with the same name. The
names in the body are resolved in the schema of the procedure, both when the
procedure is created and when it is called, so a procedure means the same thing
whatever the current schema is. The body is kept exactly as it was written.

``CALL`` assigns each argument to the type of its parameter, the same as
storing it in a column of that type, and then runs the body. The result of
``CALL`` is the result of the body.

``DYNAMIC RESULT SETS 1`` (Feature T471) says that the procedure can return one
result set. Without it, ``DYNAMIC RESULT SETS 0`` is implicit. vsql returns the
result of the query body either way (the extension), and
``INFORMATION_SCHEMA.ROUTINES.MAX_DYNAMIC_RESULT_SETS`` shows the value that was
written. More than one result set is not supported.

``DROP PROCEDURE`` deletes a procedure. One of ``CASCADE`` or ``RESTRICT`` must
be given. ``RESTRICT`` returns an error ``2BP01`` (and takes no action) if a
view or a routine depends on the procedure. ``CASCADE`` also drops those
objects. ``DROP SCHEMA ... CASCADE`` (see :doc:`drop-schema`) also drops the
procedures in the schema.

``LANGUAGE SQL`` is the default. ``DETERMINISTIC``, ``SPECIFIC``, ``READS SQL
DATA``, ``MODIFIES SQL DATA`` and a parameter style are not supported.

Examples
--------

.. code-block:: sql

   CREATE TABLE t (x INTEGER);
   INSERT INTO t VALUES 5;
   CREATE PROCEDURE p(x INTEGER) CONTAINS SQL SELECT x FROM t;
   CALL p(99);
   -- msg: CREATE TABLE 1
   -- msg: INSERT 1
   -- msg: CREATE PROCEDURE 1
   -- X: 5

See Also
--------

- :doc:`create-function`
- :doc:`drop-schema`
