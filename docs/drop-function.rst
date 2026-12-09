DROP FUNCTION
=============

.. contents::

Syntax
------

.. code-block:: text

  DROP FUNCTION <function_name> [ ( <type> , ... ) ] { CASCADE | RESTRICT }

Delete an SQL function (see :doc:`create-function`). If the types of the
parameters are given, the function must have parameters of those types (the
lengths and precisions of the types aren't compared).

``RESTRICT`` returns an error ``2BP01`` (and takes no action) if a view or
another function calls the function. ``CASCADE`` also drops those views and
functions, and the views and functions that use them.

One of ``CASCADE`` or ``RESTRICT`` must be given. ``CASCADE`` is flagged as
``F032`` (see :doc:`sql-flagging`).

The routines of the ``VSQL`` schema can't be dropped. ``DROP SCHEMA ... CASCADE``
(see :doc:`drop-schema`) also drops the functions in the schema.

Examples
--------

.. code-block:: sql

   CREATE FUNCTION twice(x INTEGER) RETURNS INTEGER CONTAINS SQL RETURN x * 2;
   DROP FUNCTION twice (INTEGER) RESTRICT;
   -- msg: CREATE FUNCTION 1
   -- msg: DROP FUNCTION 1

See Also
--------

- :doc:`create-function`
