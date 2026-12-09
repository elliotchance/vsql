CREATE FUNCTION
===============

.. contents::

Syntax
------

.. code-block:: text

  CREATE FUNCTION <function_name> ( [ <parameter_name> <type> , ... ] )
    RETURNS <type>
    [ LANGUAGE SQL ]
    [ NOT DETERMINISTIC ]
    CONTAINS SQL
    [ CALLED ON NULL INPUT | RETURNS NULL ON NULL INPUT ]
    RETURN <expression>

Create an SQL function, which is an expression with a name and parameters. The
characteristics (the lines between ``RETURNS`` and ``RETURN``) can be in any
order, but ``CONTAINS SQL`` must be given.

.. code-block:: sql

  CREATE FUNCTION add_tax(amount NUMERIC(10, 2)) RETURNS NUMERIC(10, 2)
    CONTAINS SQL RETURN amount * 1.1;
  VALUES add_tax(10);
  -- msg: CREATE FUNCTION 1
  -- COL1: 11.00

The function is created in the current schema, unless its name is qualified
with a schema. Each function in a schema must have its own name: there is no
overloading.

A call to the function (such as ``add_tax(10)`` or ``public.add_tax(10)``)
assigns each argument to the type of its parameter, the same as storing it in a
column of that type, and then the value of the expression is assigned to the
type of the result. An argument must be the type of its parameter, or a type
that can be cast to it implicitly.

The expression can use a parameter by its name, or qualified by the name of the
function (such as ``add_tax.amount``), and it can call other functions. It
can't have a subquery, an aggregate function, ``NEXT VALUE FOR`` or a dynamic
parameter (``?``), because a function can only be ``CONTAINS SQL``: it doesn't
read or change any table. ``RETURN NULL`` returns a ``NULL`` of the type of the
result.

The names in the expression are resolved in the schema of the function, both
when the function is created and when it's called, so a function means the same
thing whatever the current schema is. The expression must be valid when the
function is created, so a function can only call functions that already exist
(and it can't call itself). The expression is kept exactly as it was written.

``RETURNS NULL ON NULL INPUT`` returns ``NULL`` without evaluating the
expression when any argument is ``NULL``. ``CALLED ON NULL INPUT`` (the default)
always evaluates it.

A function is ``NOT DETERMINISTIC``, so it can't be used in a ``CHECK``
constraint or a generated column. ``DETERMINISTIC``, ``SPECIFIC``,
``READS SQL DATA`` and ``MODIFIES SQL DATA`` aren't supported.

Finding a Function
------------------

A function that isn't qualified is found by the SQL path:

1. A function of the SQL standard (such as ``ABS``) always comes first. To call
   a function that has the same name, qualify it with its schema.
2. Then a function of the current schema.
3. Then a routine of the ``VSQL`` schema (see :doc:`vsql-schema`).

A view or another function that calls a function depends on it, so the function
can't be dropped with ``RESTRICT`` (see :doc:`drop-function`). The routines and
their parameters are in the ``ROUTINES`` and ``PARAMETERS`` views, and the views
that call them are in ``VIEW_ROUTINE_USAGE`` (see :doc:`information-schema`).

``CREATE FUNCTION`` with ``LANGUAGE C`` and ``EXTERNAL`` registers a function
that's written in another language in the ``VSQL`` schema (see :doc:`v-api`).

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
