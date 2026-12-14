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

The data type is any predefined type (see :doc:`data-types`), or another
domain. If it is another domain, the new domain has its base type and its
constraints too.

A domain constraint is ``CHECK (<search condition>)`` or ``NOT NULL``, with an
optional ``CONSTRAINT <name>`` before it (see :doc:`create-table`). The
``<search condition>`` of a domain CHECK uses ``VALUE`` for the value of the
domain. The default value must be valid for the data type.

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
  column. The constraint has the name of the domain constraint.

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

Domains are flagged with ``F251`` (see :doc:`sql-flagging`).

Limitations
-----------

``ALTER DOMAIN`` is not supported (feature ``F711``). A domain is not a distinct
type: a value of its base type can be used where a domain is expected, and a
column that uses a domain does not check the constraints of the domain when a
value is assigned to it outside of its column constraints (such as a ``CAST``
to the base type). ``DROP DOMAIN`` tracks the columns that use a domain, not the
views whose query text uses one.

See Also
--------

- :doc:`data-types`
- :doc:`create-table`
- :doc:`information-schema`
