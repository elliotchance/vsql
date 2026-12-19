.. vernacular: checked

SET COLLATION
=============

``SET COLLATION`` sets the collation of the connection (the SQL-session
collation).

.. contents::

Syntax
------

.. code-block:: text

  SET COLLATION <expr> [ FOR <character set> [, ...] ]

  SET NO COLLATION [ FOR <character set> [, ...] ]

A comparison of character strings uses the collation of the connection, and
not the collations of the columns. This includes ``ORDER BY``, ``GROUP BY``,
``DISTINCT``, ``UNION``, ``MIN``, ``MAX``, ``LIKE`` and joins. But a
``COLLATE`` comes before the collation of the connection (see
:ref:`text:Collations`). A comparison with a column that has a different
collation cannot use the key of the column. Thus, it reads all of the rows (see
:doc:`explain`).

``SET NO COLLATION`` removes the collation of the connection. Then each
comparison uses the collations of its values again. At the start of a
connection, there is no collation.

The value is a character string with the name of the collation. vsql ignores
the spaces around the name. A name without a schema is in
``INFORMATION_SCHEMA``. Thus, ``'ucs_basic_ci'`` and
``'"INFORMATION_SCHEMA"."UCS_BASIC_CI"'`` are the same collation. A collation
from :doc:`create-collation` must have its schema, such as ``'public.ci'``.

``FOR`` can have ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` or
``SQL_IDENTIFIER``. Each collation is a collation of all of these character
sets.

The collation is not a part of the transaction, so a ``ROLLBACK`` does not
change it. Each statement of the connection uses it. This includes a ``CHECK``
constraint, a view and a generated column.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2C000``
    - ``FOR`` has a different character set.

  * - ``2H000``
    - The value is not the name of a collation, or it is ``NULL``.

  * - ``42804``
    - The value is not a character string.

Examples
--------

.. code-block:: sql

  SET COLLATION 'ucs_basic_ci';
  VALUES 'a' = 'A';
  -- msg: SET COLLATION
  -- COL1: TRUE

  VALUES 'a' COLLATE ucs_basic = 'A';
  -- COL1: FALSE

  SET NO COLLATION;
  VALUES 'a' = 'A';
  -- msg: SET COLLATION
  -- COL1: FALSE

  SET COLLATION 'foo';
  -- error 2H000: invalid collation name: foo

See Also
--------

- :doc:`create-collation`
- :ref:`text:Collations`
