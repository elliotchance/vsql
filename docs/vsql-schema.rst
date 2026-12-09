VSQL Schema
===========

.. contents::

Every catalog has a ``VSQL`` schema, for everything that's built into vsql
that isn't in the SQL standard. Like the ``INFORMATION_SCHEMA`` (see
:doc:`information-schema`), it's always there, and it isn't stored in the
database file or part of a dump. Only the weights that ``COSTS`` shows are in
the file.

The ``VSQL`` schema is read-only. Creating, changing or dropping anything in
it (or the schema itself) is a ``42501`` error, and a schema can't be created
with its name:

.. code-block:: sql

  CREATE TABLE vsql.t (x INT);
  -- error 42501: insufficient privilege: VSQL is read-only

  CREATE SCHEMA vsql;
  -- error 42P06: duplicate schema: VSQL

Views
-----

``LAST_VACUUM`` is what the last ``VACUUM`` of the connection did, and
``LAST_VACUUM_ANALYZE`` is how much space each table and index takes, from the
last ``VACUUM ANALYZE``, see :doc:`vacuum`. Their columns are named and typed
like the views of the ``INFORMATION_SCHEMA``.

``LAST_EXPLAIN`` is the plan of the last statement of the connection that
planned a query, with what happened when each step ran, see
:ref:`explain:After a Statement Runs`.

``FUNCTIONS`` and ``FUNCTION_PARAMETERS`` are every function that can be
called, see `The FUNCTIONS View`_.

``OPTIMIZATIONS`` is the code and description of each query optimization that
the ``OPTIMIZATIONS`` column of :doc:`explain` can show, see
:doc:`query-optimizations`. ``IS_ENABLED`` is ``YES`` or ``NO`` for a code,
and ``NULL`` for a group (see :doc:`set-optimizations`).

``COSTS`` is the weights of the costs of the catalog, which ``SET COSTS``
changes, and ``LAST_CALIBRATION`` is the steps of the last ``SET COSTS ... TO
CALIBRATED`` of the connection, see :doc:`set-costs`. ``COSTS`` is the only view
that's different in each catalog.

``EXTENSIONS`` is the extensions that the program registered and the ones that
are installed, with the version of each, see :ref:`language-v:Extensions`.

Functions
---------

The functions that vsql has beyond the SQL standard, such as ``GCD``, ``NOW``
and ``SPLIT_PART``, are the routines of the ``VSQL`` schema. So are the
functions that are registered with ``create_function`` (see
:ref:`language-v:Custom Functions`), and the PostgreSQL functions that a PostgreSQL
client gets (see :doc:`compatibility-postgresql`). Only the functions that are
registered with ``create_function`` are routines, so only they are in the
``ROUTINES`` and ``PARAMETERS`` views of the ``INFORMATION_SCHEMA``.

A function can be qualified by the ``VSQL`` schema (and the catalog), or not:

.. code-block:: sql

  VALUES VSQL.GCD(12, 18);
  -- COL1: 6

  VALUES GCD(12, 18);
  -- COL1: 6

A function that isn't qualified is found by the SQL path, which always ends with
the ``VSQL`` schema. That can't be changed, so ``VSQL`` is the last place that
a function is looked for. If another schema has a function with the same name
(when vsql has ``CREATE FUNCTION``), that one is used, and ``VSQL.GCD`` is
always the built-in ``GCD``.

A function of the SQL standard, such as ``ABS`` or ``UPPER``, isn't a routine.
It's part of the SQL grammar, so it isn't in the ``VSQL`` schema (or any other
schema), and it can't be qualified. Neither can an aggregate function, such as
``PRODUCT``.

The FUNCTIONS View
^^^^^^^^^^^^^^^^^^

One row for each function that can be called: each overload of a function that
vsql has (including the functions of the SQL standard, aggregate functions and
the PostgreSQL functions), and each function that's registered with
``create_function``. It has the same columns as
``INFORMATION_SCHEMA.ROUTINES`` (see :doc:`information-schema`), as if each
built-in function was created as an external function, and:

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

They're ``NULL`` for a function that's registered with ``create_function``.

.. code-block:: sql

  SELECT specific_name, data_type, is_deterministic, category, short_description
  FROM vsql.functions
  WHERE specific_name IN ('NOW_1', 'SIGN_2');
  -- SPECIFIC_NAME: NOW_1 DATA_TYPE: TIMESTAMP WITH TIME ZONE IS_DETERMINISTIC: NO CATEGORY: Date and Time SHORT_DESCRIPTION: Wall clock time when it's called
  -- SPECIFIC_NAME: SIGN_2 DATA_TYPE: NUMERIC IS_DETERMINISTIC: YES CATEGORY: Arithmetic SHORT_DESCRIPTION: Sign of a number: -1, 0 or 1

The specific name is the name of the function and the number of the overload,
such as ``SIGN_2``. The ``ROUTINE_CATALOG`` and ``ROUTINE_SCHEMA`` are the
``VSQL`` schema for a function that can be called as ``VSQL.<name>``, and
``NULL`` for a function that isn't in a schema, such as ``ABS``.

A function that's part of the SQL grammar, such as ``SUBSTRING``, ``TRIM`` or
``RANK``, has one row without a data type, external name or parameters.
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
named ``VARIADIC`` for the rest of them. The SQL standard doesn't have variadic
functions, so it's an ``ARRAY`` without any other type information:

.. code-block:: sql

  SELECT ordinal_position, parameter_name, data_type
  FROM vsql.function_parameters
  WHERE specific_name = 'CONCAT_WS_1';
  -- ORDINAL_POSITION: 1 PARAMETER_NAME: SEPARATOR DATA_TYPE: CHARACTER VARYING
  -- ORDINAL_POSITION: 2 PARAMETER_NAME: VARIADIC DATA_TYPE: ARRAY

The EXTENSIONS View
^^^^^^^^^^^^^^^^^^^

One row for each extension that the program registered or that is installed in
the catalog (see :ref:`language-v:Extensions`), with the version of the
extension, the version that is installed (``NULL`` if it is not installed), the
schema that it is installed in (also ``NULL`` if it is not installed) and the
extensions that it requires, separated by a comma and a space.

.. code-block:: sql

  SELECT name, version, installed_version, schema FROM vsql.extensions;
  -- NAME: UUID VERSION: 1.0.0 INSTALLED_VERSION: 1.0.0 SCHEMA: PUBLIC
