.. vernacular: checked

VSQL Schema
===========

.. contents::

Every catalog has a ``VSQL`` schema, for everything that is built into vsql
that is not in the SQL standard. Like the ``INFORMATION_SCHEMA`` (see
:doc:`information-schema`), it is always there, and it is not stored in the
database file or part of a dump. Only the weights that ``COSTS`` shows, and
the properties that ``OBJECT_PROPERTIES`` shows, are in the file.

The ``VSQL`` schema is read-only. It is a ``42501`` error to create, change or
drop anything in it (or the schema itself). You cannot create a schema with its
name:

.. code-block:: sql

  CREATE TABLE vsql.t (x INT);
  -- error 42501: insufficient privilege: VSQL is read-only

  CREATE SCHEMA vsql;
  -- error 42P06: duplicate schema: VSQL

Views
-----

``LAST_VACUUM`` is what the last ``VACUUM`` of the connection did.
``LAST_VACUUM_ANALYZE`` is how much space each table and index uses, from the
last ``VACUUM ANALYZE``. See :doc:`vacuum`. Their columns are named and typed
like the views of the ``INFORMATION_SCHEMA``.

``LAST_EXPLAIN`` is the plan of the last statement of the connection that
planned a query, with what happened when each step ran, see
:ref:`explain:After a Statement Runs`.

``FUNCTIONS`` and ``FUNCTION_PARAMETERS`` are every function that you can
call, see `The FUNCTIONS View`_.

``OPTIMIZATIONS`` is the code and description of each query optimization that
the ``OPTIMIZATIONS`` column of :doc:`explain` can show, see
:doc:`query-optimizations`. ``IS_ENABLED`` is ``YES`` or ``NO`` for a code,
and ``NULL`` for a group (see :doc:`set-optimizations`).

``OBJECT_PROPERTIES`` is the properties of the objects of the catalog, and
``OBJECT_PROPERTY_TYPES`` describes each property. See `Object Properties`_.

``COSTS`` is the weights of the costs of the catalog, which ``SET COSTS``
changes. ``LAST_CALIBRATION`` is the steps of the last
``SET COSTS ... TO CALIBRATED`` of the connection. See :doc:`set-costs`. ``COSTS`` and
``OBJECT_PROPERTIES`` are the only views that are different in each catalog.

Object Properties
-----------------

A property is a value of an object that is not in the definition of the
object, such as its comment. The file keeps the
properties (see :doc:`file-format`). ``IS_DUMPED`` shows if a dump also has the
property. A dump has the comments as ``COMMENT`` statements (see
:doc:`comment`).

``OBJECT_PROPERTY_TYPES`` describes each property that this version of vsql
has:

.. code-block:: sql

  SELECT * FROM vsql.object_property_types;

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``OBJECT_TYPE``
    - The type of the object that has the property, such as ``FUNCTION``.

  * - ``PROPERTY_NAME``
    - The name of the property.

  * - ``DATA_TYPE``
    - The data type of the property.

  * - ``VALUE_COLUMN``
    - The column of ``OBJECT_PROPERTIES`` that has the value.

  * - ``IS_DUMPED``
    - ``YES`` if a dump has the property. Thus, the object has the same value
      after you load the dump. ``NO`` if a dump does not have it. The object
      then gets a new value, such as when the load creates it.

  * - ``DESCRIPTION``
    - What the value is.

``OBJECT_PROPERTIES`` has the properties of each object. There is one column for
each data type, the same as in ``INFORMATION_SCHEMA.SQL_IMPLEMENTATION_INFO``.
Only the column with the data type of the property has a value. The other
columns are ``NULL``:

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``OBJECT_TYPE``
    - The type of the object: ``TABLE``, ``COLUMN``, ``VIEW``, ``INDEX``,
      ``SCHEMA``, ``SEQUENCE``, ``FUNCTION``, ``CHARACTER SET``, ``COLLATION`` or
      ``TRANSLATION``.

  * - ``OBJECT_NAME``
    - The name of the object without the catalog. Each part is in double
      quotes, such as ``"PUBLIC"."ADD_TWO"``.

  * - ``PROPERTY_NAME``
    - The name of the property.

  * - ``CHARACTER_VALUE``
    - The value of a property that is a character string.

  * - ``TIMESTAMP_VALUE``
    - The value of a property that is a ``TIMESTAMP(6) WITH TIME ZONE``.

.. code-block:: sql

  CREATE FUNCTION add_two(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x + 2;
  SELECT object_name, property_name, timestamp_value FROM vsql.object_properties;
  -- msg: CREATE FUNCTION 1
  -- OBJECT_NAME: "PUBLIC"."ADD_TWO" PROPERTY_NAME: CREATED TIMESTAMP_VALUE: 2022-07-04T14:05:03.120056+0500
  -- OBJECT_NAME: "PUBLIC"."ADD_TWO" PROPERTY_NAME: LAST_ALTERED TIMESTAMP_VALUE: 2022-07-04T14:05:03.120056+0500

A function that ``create_function`` registers has no properties. An object from
a version of vsql that did not keep the properties also has none. The flags of
the views are ``V606-01`` and ``V606-02`` (see :doc:`sql-flagging-v6xx`).

``EXTENSIONS`` is the extensions that are active on the connection, see
:doc:`show-extensions`.

Functions
---------

The functions that vsql has beyond the SQL standard, such as ``GCD``, ``NOW``
and ``SPLIT_PART``, are the routines of the ``VSQL`` schema. So are the
functions that are registered with ``create_function`` (see
:ref:`language-v:Custom Functions`), and the PostgreSQL functions that a PostgreSQL
client gets (see :doc:`compatibility-postgresql`). Of these functions, only
the functions that are registered with ``create_function`` are in the
``ROUTINES`` and ``PARAMETERS`` views of the ``INFORMATION_SCHEMA``. (A
function from :doc:`create-function` is also in these views, in its own
schema.)

You can qualify a function with the ``VSQL`` schema (and the catalog), but it
is not necessary:

.. code-block:: sql

  VALUES VSQL.GCD(12, 18);
  -- COL1: 6

  VALUES GCD(12, 18);
  -- COL1: 6

vsql uses the SQL path to find a function that is not qualified. The SQL path
always ends with the ``VSQL`` schema, and you cannot change this. Thus, ``VSQL``
is the last place where vsql looks for a function. If the current schema has an SQL function with the
same name (see :doc:`create-function`), that one is used, and ``VSQL.GCD`` is
always the built-in ``GCD``.

A function of the SQL standard, such as ``ABS`` or ``UPPER``, is not a routine.
It is part of the SQL grammar, so it is not in the ``VSQL`` schema (or any other
schema), and you cannot qualify it. You also cannot qualify an aggregate
function, such as ``PRODUCT``.

The FUNCTIONS View
^^^^^^^^^^^^^^^^^^

One row for each function that you can call:

- each overload of a function that vsql has (also the functions of the SQL
  standard, aggregate functions and the PostgreSQL functions)
- each function that is registered with ``create_function``

It has the same columns as ``INFORMATION_SCHEMA.ROUTINES`` (see
:doc:`information-schema`), as if each built-in function was created as an
external function, and:

.. list-table::
  :header-rows: 1

  * - Column
    - Description

  * - ``CATEGORY``
    - The category of the function in :doc:`functions`, such as ``Rounding``.

  * - ``SHORT_DESCRIPTION``
    - What the function does, in a few words, as it is in the
      :doc:`functions-index`.

  * - ``LONG_DESCRIPTION``
    - What the function does, as it is in its page of :doc:`functions` (without
      the examples), as plain text.

They are ``NULL`` for a function that is registered with ``create_function``.

.. code-block:: sql

  SELECT specific_name, data_type, is_deterministic, category, short_description
  FROM vsql.functions
  WHERE specific_name IN ('NOW_1', 'SIGN_2');
  -- SPECIFIC_NAME: NOW_1 DATA_TYPE: TIMESTAMP WITH TIME ZONE IS_DETERMINISTIC: NO CATEGORY: Date and Time SHORT_DESCRIPTION: Wall clock time when it's called
  -- SPECIFIC_NAME: SIGN_2 DATA_TYPE: NUMERIC IS_DETERMINISTIC: YES CATEGORY: Arithmetic SHORT_DESCRIPTION: Sign of a number: -1, 0 or 1

The specific name is the name of the function and the number of the overload,
such as ``SIGN_2``. The ``ROUTINE_CATALOG`` and ``ROUTINE_SCHEMA`` are the
``VSQL`` schema for a function that you can call as ``VSQL.<name>``. They are
``NULL`` for a function that is not in a schema, such as ``ABS``.

A function that is part of the SQL grammar (such as ``SUBSTRING``, ``TRIM`` or
``RANK``) has one row without a data type, external name or parameters.
``IS_DETERMINISTIC`` is ``NO`` for one that can return a different result for
the same arguments, such as ``CURRENT_DATE``.

The FUNCTION_PARAMETERS View
^^^^^^^^^^^^^^^^^^^^^^^^^^^^

One row for each parameter of each function in ``FUNCTIONS``, with the same
columns as ``INFORMATION_SCHEMA.PARAMETERS``. The parameters of a function that
vsql has beyond the SQL standard have the names in the documentation of the
function.

.. code-block:: sql

  SELECT specific_name, ordinal_position, parameter_name, data_type
  FROM vsql.function_parameters
  WHERE specific_name = 'SPLIT_PART_1';
  -- SPECIFIC_NAME: SPLIT_PART_1 ORDINAL_POSITION: 1 PARAMETER_NAME: STRING DATA_TYPE: CHARACTER VARYING
  -- SPECIFIC_NAME: SPLIT_PART_1 ORDINAL_POSITION: 2 PARAMETER_NAME: DELIMITER DATA_TYPE: CHARACTER VARYING
  -- SPECIFIC_NAME: SPLIT_PART_1 ORDINAL_POSITION: 3 PARAMETER_NAME: N DATA_TYPE: BIGINT

A variadic function, which takes any number of arguments, has a last parameter
named ``VARIADIC`` for the rest of them. The SQL standard does not have variadic
functions, so it is an ``ARRAY`` without any other type information:

.. code-block:: sql

  SELECT ordinal_position, parameter_name, data_type
  FROM vsql.function_parameters
  WHERE specific_name = 'CONCAT_WS_1';
  -- ORDINAL_POSITION: 1 PARAMETER_NAME: SEPARATOR DATA_TYPE: CHARACTER VARYING
  -- ORDINAL_POSITION: 2 PARAMETER_NAME: VARIADIC DATA_TYPE: ARRAY
