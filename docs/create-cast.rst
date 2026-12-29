CREATE CAST
===========

.. contents::

Syntax
------

.. code-block:: text

  CREATE CAST ( <source data type> AS <target data type> )
    WITH FUNCTION <routine name> [ ( <source data type> ) ]
    [ AS ASSIGNMENT | AS IMPLICIT ]

  CREATE CAST ( <source data type> AS <target data type> )
    WITH SPECIFIC FUNCTION <specific name>
    [ AS ASSIGNMENT | AS IMPLICIT ]

  DROP CAST ( <source data type> AS <target data type> ) [ CASCADE | RESTRICT ]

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

``WITH FUNCTION`` can have the data type of the parameter. Without it, ``WITH
FUNCTION`` is an extension (``V121-03``). ``WITH SPECIFIC FUNCTION`` uses the
specific name of the function (see :doc:`information-schema`).

vsql ignores the length and precision of the two data types, but not the qualifier
of an interval. Thus, a cast from ``CHARACTER VARYING`` is also for a
``CHARACTER(3)``. vsql converts the result of the function to the target of the
``CAST``, such as a ``CHARACTER VARYING(10)``.

vsql does not call the function for ``NULL``. The result is ``NULL``.

AS ASSIGNMENT and AS IMPLICIT
-----------------------------

Without ``AS ASSIGNMENT`` or ``AS IMPLICIT``, only an explicit ``CAST`` uses the
cast. An ``INSERT`` or ``UPDATE`` does not use it:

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

``AS IMPLICIT`` is an extension (``V121-02``), which is the same as ``AS
ASSIGNMENT``.

DROP CAST
---------

``DROP CAST`` removes a cast. Without ``CASCADE`` or ``RESTRICT``, the behavior is
``RESTRICT``. This is an extension (``V120-01``, see :doc:`sql-flagging`).

.. code-block:: sql

  DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
  -- msg: DROP CAST 1

  DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
  -- error 42704: no such cast: CHARACTER VARYING AS INTEGER

With ``RESTRICT``, a view, an SQL function or a table that uses the cast is an error
(``2BP01``). ``CASCADE`` drops the views and SQL functions that use the cast.

A table uses the cast if the cast is in a ``CHECK`` constraint or a generated
column. This is also an error with ``CASCADE``. In the standard, ``CASCADE`` drops
the table.

See Also
--------

- :doc:`type-conversion`
- :doc:`data-types`
- :doc:`create-function`
- :doc:`language-v`
