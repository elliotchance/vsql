SET COLLATION
=============

.. contents::

Syntax
------

.. code-block:: text

  SET COLLATION <expr> [ FOR <character set> [, ...] ]

  SET NO COLLATION [ FOR <character set> [, ...] ]

``SET COLLATION`` sets the collation of the connection (the SQL-session
collation). A comparison of character strings uses it instead of the
collations of the columns, but not instead of a ``COLLATE`` (see
:ref:`text:Collations`). This includes ``ORDER BY``, ``GROUP BY``,
``DISTINCT``, ``UNION``, ``MIN``, ``MAX``, ``LIKE`` and joins. A comparison
with a column that has a different collation can't use its key, so it reads
all of the rows (see :doc:`explain`).

``SET NO COLLATION`` removes it, so each comparison uses the collations of its
values again. At the start of a connection, there's no collation.

The value is a character string (otherwise it's ``42804``) that contains the
name of the collation, without the spaces around it. A name without a schema
is in ``INFORMATION_SCHEMA``, so ``'ucs_basic_ci'`` and
``'"INFORMATION_SCHEMA"."UCS_BASIC_CI"'`` are the same collation. A collation
from :doc:`create-collation` needs its schema, such as ``'public.ci'``. A name
that isn't a collation (or ``NULL``) is ``2H000``.

``FOR`` can name ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` or
``SQL_IDENTIFIER``. Each collation is a collation of every character set.
Anything else is ``2C000``.

The collation isn't a part of the transaction, so a ``ROLLBACK`` doesn't
change it. It's used by each statement of the connection, also by a ``CHECK``
constraint, a view and a generated column.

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
