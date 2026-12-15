Domains
=======

.. contents::

A domain is a data type with a name. It has a base data type, and can have a
default value and constraints. A column can use a domain as its data type, and
then it has the base type of the domain, with the default and constraints of
the domain.

.. code-block:: sql

  CREATE DOMAIN positive AS INTEGER DEFAULT 1 NOT NULL CHECK (VALUE > 0);

  CREATE TABLE products (id positive, price positive);

  INSERT INTO products (price) VALUES (5);

  SELECT * FROM products;
  -- msg: CREATE DOMAIN 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- ID: 1 PRICE: 5

CREATE DOMAIN
-------------

.. code-block:: text

  CREATE DOMAIN <domain name> [ AS ] <data type>
    [ DEFAULT <default option> ]
    [ <domain constraint> ... ]

The data type is any predefined type (see :doc:`data-types`).

A domain constraint is ``CHECK (<search condition>)`` or ``NOT NULL``, with an
optional ``CONSTRAINT <name>`` before it (see :doc:`create-table`). The
``<search condition>`` of a domain CHECK uses ``VALUE`` for the value of the
domain. The default value must be valid for the data type. In the standard, a
domain constraint is only a CHECK, so ``NOT NULL`` is an extension, flagged
with ``V605-01`` (see :doc:`sql-flagging-v6xx`).

Each domain has a name in a schema, like a table. A domain in a schema that
does not exist is an error (``3F000``), and a domain with the name of another
domain in the same schema is an error (``42P07``).

DROP DOMAIN
-----------

.. code-block:: text

  DROP DOMAIN <domain name> [ CASCADE | RESTRICT ]

Without ``CASCADE`` or ``RESTRICT``, the behavior is ``RESTRICT``. ``RESTRICT``
fails with ``2BP01`` if a column uses the domain. ``CASCADE`` drops the domain
anyway: each column keeps the base type of the domain, and the default and
CHECK constraints that it got from the domain.

ALTER DOMAIN
------------

.. code-block:: text

  ALTER DOMAIN <domain name> <alter domain action>

  <alter domain action> ::=
      SET DEFAULT <default option>
    | DROP DEFAULT
    | ADD [ CONSTRAINT <name> ] CHECK ( <search condition> )
    | ADD [ CONSTRAINT <name> ] NOT NULL
    | DROP CONSTRAINT <name> [ CASCADE | RESTRICT ]
    | SET NOT NULL
    | DROP NOT NULL

``SET DEFAULT`` sets the default of the domain, and ``DROP DEFAULT`` removes it
(the domain must have one, which can be ``DEFAULT NULL``). ``ADD`` adds a CHECK
or NOT NULL constraint, with an optional name, and ``DROP CONSTRAINT`` removes
the constraint with that name. Without ``CASCADE`` or ``RESTRICT``, the
behavior of ``DROP CONSTRAINT`` is ``RESTRICT``, which fails with ``2BP01``
when a column uses the domain. ``CASCADE`` removes the constraint from those
columns too.

``SET NOT NULL`` and ``DROP NOT NULL`` are a vsql extension (the syntax of
PostgreSQL): they are like ``ADD NOT NULL`` and ``DROP CONSTRAINT`` of the NOT
NULL with ``CASCADE``, without a name.

The tables that have a column that uses the domain change too, because the
column has the constraints of the domain:

- ``SET DEFAULT`` and ``DROP DEFAULT`` change the default of the column,
  unless it has its own.
- ``ADD CHECK`` and ``ADD NOT NULL`` check every row of the table, and fail if
  a row does not satisfy the new constraint (``23514`` and ``23502``). New
  rows are checked too.
- ``DROP CONSTRAINT ... CASCADE`` and ``DROP NOT NULL`` remove the constraint
  from the column, so it can have a value that it did not allow before.

.. code-block:: sql

  CREATE DOMAIN d AS INTEGER;
  CREATE TABLE t (x d);
  ALTER DOMAIN d ADD CONSTRAINT pos CHECK (VALUE > 0);
  INSERT INTO t VALUES (-1);
  ALTER DOMAIN d DROP CONSTRAINT pos CASCADE;
  INSERT INTO t VALUES (-1);
  -- msg: CREATE DOMAIN 1
  -- msg: CREATE TABLE 1
  -- msg: ALTER DOMAIN 1
  -- error 23514: violates check constraint: CHECK (X > 0) on ":memory:".PUBLIC.T
  -- msg: ALTER DOMAIN 1
  -- msg: INSERT 1

Using a domain
--------------

A domain can be the data type of a column (in ``CREATE TABLE`` or ``ALTER
TABLE ... ADD COLUMN``) and of a ``CAST``. The column has the base type of the
domain, so it is shown as that type in the ``INFORMATION_SCHEMA``. The
``DOMAIN_NAME`` of the column is the domain.

When a column uses a domain:

- The default of the domain is the default of the column, unless the column has
  its own ``DEFAULT``.
- ``NOT NULL`` of the domain applies to the column, also if the column does not
  have it.
- Each ``CHECK`` of the domain applies to the column, with ``VALUE`` as the
  column. The table gives the constraint its own name.

A column can have its own constraints too. They are in addition to the
constraints of the domain.

.. code-block:: sql

  CREATE DOMAIN d AS INTEGER DEFAULT 1;
  CREATE TABLE t (x d DEFAULT 2, y d);
  INSERT INTO t (y) VALUES (3);
  SELECT * FROM t;
  -- msg: CREATE DOMAIN 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- X: 2 Y: 3

The ``DOMAINS`` view of the ``INFORMATION_SCHEMA`` has a row for each domain
(see :doc:`information-schema`), and the domain of a column is in the
``DOMAIN_CATALOG``, ``DOMAIN_SCHEMA`` and ``DOMAIN_NAME`` columns of the
``COLUMNS`` view.

Domains are schema objects, so ``vsql out`` writes them (before the tables that
use them) and ``vsql in`` reads them (see :doc:`cli-out`).

Domains are flagged with ``F251``, and ``ALTER DOMAIN`` with ``F711`` (see
:doc:`sql-flagging`).

Limitations
-----------

A domain is not a distinct type: a value of its base type can be used where a
domain is expected, and ``CAST`` to a domain does not check its constraints
(6.13, General Rules, 23). ``DROP DOMAIN`` tracks the columns that use a
domain, not the views whose query text uses one.

A column cannot tell if its NOT NULL came from the domain or from its own
definition. Thus, ``DROP NOT NULL`` of a domain (or ``DROP CONSTRAINT`` of its
NOT NULL) also drops the NOT NULL of a column that was written with its own NOT
NULL. The ``<constraint characteristics>`` of a domain constraint stay in the
domain, but a CHECK that the domain adds to a column does not get them.

See Also
--------

- :doc:`data-types`
- :doc:`create-table`
- :doc:`information-schema`
