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

In the SQL standard (Feature S211), one of the two types must be a user-defined
type, such as a distinct type (see :doc:`distinct-types`). vsql can also have a cast
between two predefined types. This is an extension (``V121-01``, see
:doc:`sql-flagging`).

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
- An SQL function (see :doc:`create-function`), if it has ``DETERMINISTIC``.
- A function that a program registers with ``CREATE FUNCTION ... EXTERNAL`` (see
  :doc:`language-v`), if it has ``DETERMINISTIC``. Each connection that uses the
  cast must register the function.

The function cannot use the cast itself, because it would never end (``0A000``).

``WITH FUNCTION`` can have the data type of the parameter, which must be the source
data type. It is optional, because vsql finds the function with the source data type
if more than one function has the name. ``WITH SPECIFIC FUNCTION`` uses the specific
name of the function (see :doc:`information-schema`).

vsql ignores the length and precision of the two data types, but not the qualifier
of an interval. Thus, a cast from ``CHARACTER VARYING`` is also for a
``CHARACTER(3)``. vsql converts the result of the function to the target of the
``CAST``, such as a ``CHARACTER VARYING(10)``. A string that is too long is truncated
with a warning.

vsql does not call the function for ``NULL``. The result is ``NULL``.

Distinct Types
--------------

A cast can be from or to a distinct type, or between two of them. The function must
be an SQL function, because other functions cannot use a distinct type:

.. code-block:: sql

  CREATE TYPE euros AS NUMERIC(10, 2);
  CREATE TYPE cents AS INTEGER;
  CREATE FUNCTION to_cents(e euros) RETURNS cents
    CONTAINS SQL DETERMINISTIC
    RETURN CAST(CAST(e AS NUMERIC(10, 2)) * 100 AS INTEGER);
  CREATE CAST (euros AS cents) WITH FUNCTION to_cents;

  VALUES CAST(CAST(1.5 AS euros) AS cents);
  -- COL1: 150

- ``CREATE TYPE`` already creates the casts between the type and its source type. You
  cannot create them again (``42710``) or drop them.
- For a cast to a distinct type, the value can have a smaller type of the same kind
  than the source type of the cast. For example, a cast from ``BIGINT`` is also for an
  ``INTEGER``. If more than one cast is possible, vsql uses the one with the smallest
  source type. This includes the cast that ``CREATE TYPE`` creates.
- The type and the function must be in the same catalog as the cast. A temporary cast
  cannot use a distinct type.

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

These also use the cast: the ``RETURN`` of a function, a generated column, and an
argument of a ``CALL``.

An assignment between predefined types that is possible without the cast does not
change. For example, a cast from ``INTEGER`` to ``BIGINT`` does not change the
``INSERT`` of an ``INTEGER`` into a ``BIGINT`` column.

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
- :doc:`distinct-types`
- :doc:`data-types`
- :doc:`create-function`
- :doc:`language-v`
