CREATE CAST
===========

.. contents::

Syntax
------

.. code-block:: text

  CREATE CAST ( <source data type> AS <target data type> )
    WITH FUNCTION <routine name> [ ( <data type> [ , ... ] ) ]
    [ AS ASSIGNMENT | AS IMPLICIT ]
  CREATE CAST ( <source data type> AS <target data type> )
    WITH SPECIFIC FUNCTION <specific name>
    [ AS ASSIGNMENT | AS IMPLICIT ]

  DROP CAST ( <source data type> AS <target data type> ) [ CASCADE | RESTRICT ]

A user-defined cast (Feature S211 of the SQL standard) is a function that
converts a value of one data type to another. An explicit ``CAST`` uses it in
place of the built-in conversion, also between types that ``CAST`` cannot
convert by itself.

The standard requires a user-defined type for a cast (11.63 SR 4), but vsql has
none, so each cast is between predefined types. That is a vsql extension
(``V121``, see :doc:`sql-flagging`), and Feature S211 is not fully supported.

A cast is named by its source and target data type, so it isn't in a schema:
it's in the catalog, like in PostgreSQL. ``DROP CAST`` removes it.

The Cast Function
-----------------

The function must be deterministic (11.63 SR 10.d), have exactly one parameter
of the source data type, and its result must be the target data type:

.. code-block:: sql

  CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH";
  VALUES CAST('abcd' AS INTEGER);
  -- msg: CREATE CAST 1
  -- COL1: 4

  CREATE CAST (CHARACTER VARYING AS BOOLEAN) WITH FUNCTION "CHAR_LENGTH";
  -- error 42804: data type mismatch for the result of cast function "CHAR_LENGTH": expected BOOLEAN but got INTEGER

The function can be a built-in function. A function that a program registered
with ``CREATE FUNCTION ... EXTERNAL`` (see :doc:`language-v`) is not
deterministic, so it cannot be a cast function.

``WITH FUNCTION`` can have the parameter list of the function, and ``WITH
SPECIFIC FUNCTION`` names the function by its specific name (see
:doc:`information-schema`). Without a parameter list, ``WITH
FUNCTION`` is a vsql extension (``V121-03``), and so is ``AS IMPLICIT``
(``V121-02``), which the standard does not have.

The data types of the cast do not have a length or a precision: a cast from
``CHARACTER VARYING`` also casts a ``CHARACTER(3)``, and a cast to ``INTEGER``
is also a cast to ``INTEGER`` of a dynamic parameter. The result of the function
is converted to the target type of the ``CAST``.

AS ASSIGNMENT and AS IMPLICIT
-----------------------------

Without a cast option, the cast is only for an explicit ``CAST``:

.. code-block:: sql

  CREATE TABLE t (v VARCHAR(10));
  INSERT INTO t (v) VALUES (7);
  -- error 42846: cannot coerce INTEGER to CHARACTER VARYING(10)

``AS ASSIGNMENT`` also lets a store assignment use the cast, such as a value
that is inserted into a column or updated. ``AS IMPLICIT`` also lets each
implicit conversion use it, which includes a store assignment:

.. code-block:: sql

  CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH" AS ASSIGNMENT;
  CREATE TABLE t (x INTEGER);
  INSERT INTO t (x) VALUES ('1234');
  SELECT x FROM t;
  -- msg: CREATE CAST 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- X: 4

DROP CAST
---------

``DROP CAST`` removes a cast. Without ``CASCADE`` or ``RESTRICT``, the behavior
is ``RESTRICT``, which is a vsql extension (``V120-01``, see
:doc:`sql-flagging`). A view that uses the cast is an error with ``RESTRICT``
(``2BP01``), and ``CASCADE`` drops it. A ``CHECK`` constraint that uses the cast
is an error with both behaviors, because vsql does not implement the ``CASCADE``
of 11.64 GR 3, which drops the table.

.. code-block:: sql

  DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
  -- msg: DROP CAST 1

  DROP CAST (CHARACTER VARYING AS INTEGER) RESTRICT;
  -- error 42P01: no such cast: CHARACTER VARYING AS INTEGER

See Also
--------

- :doc:`type-conversion`
- :doc:`data-types`
- :doc:`language-v`
