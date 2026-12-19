SQL Routines
============

.. contents::

An SQL function is a routine that ``CREATE FUNCTION`` defines in SQL. Its body
is an expression, which can use the parameters of the function. It can be
called like a built-in function, and ``DROP FUNCTION`` drops it.

.. code-block:: sql

  CREATE FUNCTION add_one(x INTEGER) RETURNS INTEGER
    LANGUAGE SQL NO SQL RETURN x + 1;

  VALUES add_one(1);
  -- COL1: 2

A routine is a schema object, like a table, so ``vsql out`` writes it and
``vsql in`` reads it. The ``ROUTINES`` and ``PARAMETERS`` views of the
``INFORMATION_SCHEMA`` describe it (see :doc:`information-schema`).

CREATE FUNCTION
---------------

.. code-block:: text

  CREATE FUNCTION <routine name> ( [ <SQL parameter declaration> [ , ... ] ] )
    RETURNS <data type> [ LANGUAGE SQL ] [ NO SQL ]
    RETURN <value expression>

The parameters and the return type are predefined types (see
:doc:`data-types`). A parameter is named or only typed, and its name must be
different from the other parameters. The body uses a parameter by its name.

The body is one ``RETURN`` expression, and its type must be assignable to the
return type. It cannot read a table, because only ``NO SQL`` is supported (the
default is ``CONTAINS SQL``, which is an error). It can call other functions,
including other SQL functions.

A function is in a schema, like a table: a name without a schema is in the
default schema, and a name that is not in a schema that exists is an error
(``3F000``). A function with the name of another function in the same schema is
an error (``42723``).

DROP FUNCTION
-------------

.. code-block:: text

  DROP FUNCTION <routine name> [ ( <data type> [ , ... ] ) ] [ CASCADE | RESTRICT ]

Without ``CASCADE`` or ``RESTRICT``, the behavior is ``RESTRICT``. ``RESTRICT``
fails with ``2BP01`` if a view uses the function. ``CASCADE`` drops the function
anyway: it drops each view that uses it.

The parameter types identify the function if the statement has them, and a
function that does not exist is an error (``42704``).

Limitations
-----------

- There are no procedures, ``CALL`` or ``OUT`` parameters (feature ``T321-02``
  and ``T321-04``).
- The body is a single ``RETURN`` expression. A compound statement with local
  variables, control flow and a ``RETURN`` statement is not supported (feature
  ``T321-05``).
- There is no overloading: a function name is unique in its schema.
- A function cannot call itself.
- There are no user-defined casts or orderings (feature ``S211`` and
  ``S251``), and no privileges (``E081``).

See Also
--------

- :doc:`functions`
- :doc:`data-types`
- :doc:`sql-reference`
