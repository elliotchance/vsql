CREATE FUNCTION
===============

``CREATE FUNCTION`` creates an SQL function, which is an expression with a
name and parameters.

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ OR REPLACE ] [ TEMPORARY ] FUNCTION <function_name> ( [ <parameter_name> <type> , ... ] )
    RETURNS <type>
    [ LANGUAGE SQL ]
    [ DETERMINISTIC | NOT DETERMINISTIC ]
    CONTAINS SQL
    [ CALLED ON NULL INPUT | RETURNS NULL ON NULL INPUT ]
    [ SQL SECURITY { INVOKER | DEFINER } ]
    RETURN <expression>

The characteristics (the lines from ``LANGUAGE SQL`` to ``RETURNS NULL ON NULL
INPUT``) can be in any order, but ``CONTAINS SQL`` is necessary. ``SQL SECURITY``
must be after all of them.

.. code-block:: sql

  CREATE FUNCTION add_tax(amount NUMERIC(10, 2)) RETURNS NUMERIC(10, 2)
    CONTAINS SQL RETURN amount * 1.1;
  VALUES add_tax(10);
  -- msg: CREATE FUNCTION 1
  -- COL1: 11.00

vsql creates the function in the current schema, unless its name has a schema.
Each function in a schema must have its own name: there is no overloading.

A call to the function (such as ``add_tax(10)`` or ``public.add_tax(10)``)
assigns each argument to the type of its parameter. This is the same as when
you store the argument in a column of that type. Then vsql assigns the value of
the expression to the type of the result. An argument must have the type of its
parameter, or a type that vsql can cast to it implicitly. A type can also be a
distinct type (see :doc:`distinct-types`).

The expression can use a parameter with its name, or with the name of the
function before it (such as ``add_tax.amount``). It can call other functions.
A function can only be ``CONTAINS SQL``: it does not read or change tables.
Thus, the expression cannot have a subquery, an aggregate function,
``NEXT VALUE FOR`` or a dynamic parameter (``?``). ``RETURN NULL`` returns a
``NULL`` of the type of the result.

vsql finds the names in the expression in the schema of the function. It does
this when it creates the function and when you call the function. Thus, the
current schema does not change the result of a function. The expression must be
valid when vsql creates the function. Thus, a function can call only functions
that exist (and it cannot call itself). vsql keeps the expression exactly as you
wrote it.

A function with ``RETURN`` is always ``LANGUAGE SQL``. Thus, the language is
optional. An explicit ``LANGUAGE SQL`` is Feature B128 for the SQL flagger.

.. list-table::
  :header-rows: 1

  * - Characteristic
    - What it does

  * - ``CALLED ON NULL INPUT`` (the default)
    - vsql always calculates the expression.

  * - ``RETURNS NULL ON NULL INPUT``
    - If an argument is ``NULL``, the function returns ``NULL``, and vsql does
      not calculate the expression.

  * - ``NOT DETERMINISTIC`` (the default)
    - The function can return a different result for the same arguments. Thus,
      you cannot use it in a ``CHECK`` constraint, a generated column, or the
      query of a view with ``CHECK OPTION``.

  * - ``DETERMINISTIC``
    - The function always returns the same result for the same arguments. The
      expression cannot have an item that can give a different result, such as
      ``CURRENT_TIMESTAMP`` or a ``NOT DETERMINISTIC`` function (see
      `Deterministic Functions`_).

``SPECIFIC``, ``READS SQL DATA`` and ``MODIFIES SQL DATA`` are not supported.

``SQL SECURITY INVOKER`` or ``SQL SECURITY DEFINER`` (Feature T324) is the
security of the function, and ``DEFINER`` is implicit without it. vsql does not
have users yet, so both run the same way.

Deterministic Functions
-----------------------

A ``CHECK`` constraint and a generated column can call a ``DETERMINISTIC``
function:

.. code-block:: sql

  CREATE FUNCTION is_even(x INTEGER) RETURNS BOOLEAN
    CONTAINS SQL DETERMINISTIC RETURN MOD(x, 2) = 0;
  CREATE TABLE pairs (total INTEGER CHECK (is_even(total)));
  INSERT INTO pairs (total) VALUES (3);
  -- msg: CREATE FUNCTION 1
  -- msg: CREATE TABLE 1
  -- error 23514: violates check constraint: CHECK (IS_EVEN(TOTAL)) on ":memory:".PUBLIC.PAIRS

If the name of the function has no schema, vsql finds the function in the schema
of the table. The current schema does not change this.

You cannot drop or replace a function while a table calls it (``2BP01``),
because the rows of the table agree with the function. This is also true for
a function that calls it, and for ``DROP FUNCTION ... CASCADE``. Drop the
constraint or the column first.

If all of the arguments of a ``DETERMINISTIC`` function are constants, such as
``is_even(4)``, vsql does not calculate the function for each row. It
calculates the result when it compiles the statement (see Q101 in
:doc:`query-optimizations-q1xx`).

Two calls of a ``DETERMINISTIC`` function with the same arguments are the same
expression, such as ``is_even(total)`` and ``is_even(pairs.total)``. Thus, a
sort key of ``SELECT DISTINCT`` can be a call that is in the select list. If a
query has ``COUNT(is_even(total))`` two times, vsql calculates it only one
time.

vsql keeps the results of a ``DETERMINISTIC`` function while a statement runs.
If a row has the same values of the arguments as an earlier row, vsql uses the
result of that row (see Q104 in :doc:`query-optimizations-q1xx`).

If a function has no ``DETERMINISTIC`` and no ``NOT DETERMINISTIC``, vsql
examines its expression. If the expression always gives the same result, these
optimizations also apply to the function (see Q104-02 in
:doc:`query-optimizations-q1xx`). The function stays ``NOT DETERMINISTIC`` for
a ``CHECK`` constraint and a generated column. Write ``NOT DETERMINISTIC`` to
stop this.

Replacing a Function
--------------------

``CREATE OR REPLACE FUNCTION`` replaces the function if the schema already has
one with the same name, or creates it if not. Without ``OR REPLACE``, a function
that already exists is an error (``42723``). ``OR REPLACE`` is a vsql extension,
like PostgreSQL (``V122-01``, see :doc:`sql-flagging`).

.. code-block:: sql

  CREATE FUNCTION greet(name VARCHAR(20)) RETURNS VARCHAR(30)
    CONTAINS SQL RETURN 'Hello ' || name;
  CREATE OR REPLACE FUNCTION greet(name VARCHAR(20)) RETURNS VARCHAR(30)
    CONTAINS SQL RETURN 'Hi ' || name;
  VALUES greet('Ada');
  -- msg: CREATE FUNCTION 1
  -- msg: CREATE FUNCTION 1
  -- COL1: Hi Ada

The views and functions that call the function are not dropped. They call the
new function instead. Thus its parameters must have the same types as the
function that it replaces, and its result must have the same type
(``2BP01``). A ``DETERMINISTIC`` function must also stay ``DETERMINISTIC``.
Anything else can change, such as the names of the parameters, the body and
``RETURNS NULL ON NULL INPUT``. If nothing calls the function, the
types can change too.

The new body cannot call the function itself, or a function that calls it,
because the function would then call itself (``0A000``).

You can replace only a function with ``RETURN``. A function that is written in
another language is registered with the V API, not created by a statement.

Temporary Functions
-------------------

``CREATE TEMPORARY FUNCTION`` creates a function that only this connection can
use. vsql drops the function when the connection closes, and does not write it to
a file.

.. code-block:: sql

  CREATE TEMPORARY FUNCTION twice(x INTEGER) RETURNS INTEGER
    CONTAINS SQL RETURN x * 2;
  VALUES twice(4);
  -- msg: CREATE FUNCTION 1
  -- COL1: 8

- The function is in a schema, the same as a different function. The schema cannot
  have a permanent function with the same name (``42723``). No connection can
  create one while the temporary function exists (see
  :ref:`catalogs-and-schemas:Temporary Objects`).
- The expression can call temporary functions and permanent functions.
- Temporary views, temporary functions and temporary tables can call the
  function. A permanent view, function or table cannot.
- A ``DROP FUNCTION`` of a permanent function does not look for
  temporary objects. What calls the function is then an error.

``CREATE TEMPORARY FUNCTION`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V122-02`` (see :doc:`sql-flagging`).

Finding a Function
------------------

vsql finds a function without a schema with the SQL path:

#. A function of the SQL standard (such as ``ABS``) always comes first. To call
   a function that has the same name, put its schema before its name.
#. Then a function of the current schema, which can be a temporary function.
#. Then a routine of the ``VSQL`` schema (see :doc:`vsql-schema`).

A view or a different function that calls a function depends on it. Thus, you
cannot drop the function with ``RESTRICT`` (see :doc:`drop-function`). The
routines and their parameters are in the ``ROUTINES`` and ``PARAMETERS``
views. The views that call them are in ``VIEW_ROUTINE_USAGE`` (see
:doc:`information-schema`).

``CREATE FUNCTION`` with ``LANGUAGE C`` and ``EXTERNAL`` registers a function
in the ``VSQL`` schema. The function is written in a different language (see
:doc:`v-api`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``0A000``
    - The function has a subquery, or a characteristic that is not supported.

  * - ``2BP01``
    - The function that ``OR REPLACE`` replaces has something that depends on it.

  * - ``42601``
    - The function has no ``CONTAINS SQL``, or the expression has an item that
      a function cannot have.

  * - ``42723``
    - A function with the same name is in the schema.

  * - ``42883``
    - The expression calls a function that does not exist.

Locators
--------

A ``BLOB`` or ``CLOB`` parameter of a ``LANGUAGE C`` function can be
``AS LOCATOR``. The function then gets a locator (an ``INTEGER``) that
identifies the value, not the value. The result can also be ``AS LOCATOR``.
Then the function returns a locator, and the result is the value that the
locator identifies:

.. code-block:: text

  CREATE FUNCTION pick(a CLOB AS LOCATOR, b CLOB AS LOCATOR, first BOOLEAN)
    RETURNS CLOB AS LOCATOR LANGUAGE C NO SQL EXTERNAL

A locator is valid until the transaction ends. A ``ROLLBACK TO SAVEPOINT`` also
makes each locator after the savepoint invalid. A locator that is not valid is
an error ``0F001``. Only a large object can be ``AS LOCATOR``, and a function
with ``RETURN`` cannot have a locator (``42601``). A ``BLOB`` locator is Feature
``T049``, and a ``CLOB`` locator is Feature ``T039``.

Examples
--------

.. code-block:: sql

   CREATE FUNCTION full_name(first VARCHAR(20), last VARCHAR(20))
     RETURNS VARCHAR(41) CONTAINS SQL RETURNS NULL ON NULL INPUT
     RETURN first || ' ' || last;
   VALUES full_name('Ada', 'Lovelace');
   -- msg: CREATE FUNCTION 1
   -- COL1: Ada Lovelace

See Also
--------

- :doc:`drop-function`
- :doc:`create-view`
