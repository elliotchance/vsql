CREATE CAST
===========

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ TEMPORARY ] CAST ( <source data type> AS <target data type> )
    WITH FUNCTION <routine name> [ ( <source data type> ) ]
    [ AS ASSIGNMENT ]

  CREATE [ TEMPORARY ] CAST ( <source data type> AS <target data type> )
    WITH SPECIFIC FUNCTION <specific name>
    [ AS ASSIGNMENT ]

A user-defined cast is a function that converts a value of one data type to a
different data type. An explicit ``CAST`` between the two types uses the function,
not the built-in conversion. The cast can also be between two types that ``CAST``
cannot convert without it.

The source and target data type identify the cast. It has no name. Thus, it is in
the catalog, not in a schema, and a catalog can have only one cast between two
types.

In the SQL standard (Feature S211), one of the two types must have a user-defined
type. vsql does not have user-defined types, so its casts are between predefined
types. This is an extension (``V121-01``, see :doc:`sql-flagging`), and S211 is
not supported.

The Cast Function
-----------------

The function must have one parameter with the source data type, and its result must
have the target data type. It must also be deterministic:

.. code-block:: sql

  CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
  VALUES CAST('abcd' AS INTEGER);
  -- msg: CREATE CAST 1
  -- COL1: 4

  CREATE CAST (CHARACTER VARYING AS BOOLEAN) WITH FUNCTION "CHAR_LENGTH";
  -- error 42804: data type mismatch for the result of cast function "CHAR_LENGTH": expected BOOLEAN but got INTEGER

The function can be one of these:

- A built-in function.
- A function that a program registers with ``CREATE FUNCTION ... EXTERNAL`` (see
  :doc:`language-v`), if it has ``DETERMINISTIC``. Each connection that uses the
  cast must register the function.

An SQL function (see :doc:`create-function`) cannot be a cast function (``0A000``).

``WITH FUNCTION`` can have the data type of the parameter, which must be the source
data type. It is optional, because vsql finds the function with the source data type
if more than one function has the name. ``WITH SPECIFIC FUNCTION`` uses the specific
name of the function (see :doc:`information-schema`).

vsql ignores the length and precision of the two data types, but not the qualifier
of an interval. Thus, a cast from ``CHARACTER VARYING`` is also for a
``CHARACTER(3)``. vsql converts the result of the function to the target of the
``CAST``, such as a ``CHARACTER VARYING(10)``.

vsql does not call the function for ``NULL``. The result is ``NULL``.

AS ASSIGNMENT
-------------

Without ``AS ASSIGNMENT``, only an explicit ``CAST`` uses the cast. An ``INSERT``
or ``UPDATE`` does not use it:

.. code-block:: sql

  CREATE TABLE t (x INTEGER);
  INSERT INTO t (x) VALUES ('1234');
  -- msg: CREATE TABLE 1
  -- error 42846: cannot coerce CHARACTER(4) to INTEGER

With ``AS ASSIGNMENT``, an ``INSERT`` or ``UPDATE`` uses the cast if vsql cannot
assign the value without it:

.. code-block:: sql

  CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
  CREATE TABLE t (x INTEGER);
  INSERT INTO t (x) VALUES ('1234');
  SELECT x FROM t;
  -- msg: CREATE CAST 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- X: 4

An assignment that is possible without the cast does not change. For example, a cast
from ``INTEGER`` to ``BIGINT`` does not change the ``INSERT`` of an ``INTEGER`` into
a ``BIGINT`` column.

Temporary Casts
---------------

``CREATE TEMPORARY CAST`` creates a cast that only this connection can use. vsql
drops the cast when the connection closes, and does not write it to a file.

.. code-block:: sql

  CREATE TEMPORARY CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
  VALUES CAST('abcd' AS INTEGER);
  -- msg: CREATE CAST 1
  -- COL1: 4

- The catalog cannot have a permanent and a temporary cast between the same two
  types (``42710``). No connection can create a permanent one while the temporary
  cast exists (see :ref:`catalogs-and-schemas:Temporary Objects`).
- Each statement of the connection can use the cast, and so can the definition of a
  temporary object. With ``AS ASSIGNMENT``, an ``INSERT`` or ``UPDATE`` of a
  permanent table also uses it.
- The definition of a permanent object, such as a view or a ``CHECK`` constraint, does
  not use the cast. It uses the built-in conversion.

``CREATE TEMPORARY CAST`` is a vsql extension, not standard SQL. The SQL flagger
flags it with ``V121-02`` (see :doc:`sql-flagging`).

See Also
--------

- :doc:`drop-cast`
- :doc:`type-conversion`
- :doc:`data-types`
- :doc:`create-function`
- :doc:`language-v`
