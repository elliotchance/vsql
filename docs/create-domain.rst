CREATE DOMAIN
=============

``CREATE DOMAIN`` creates a domain, which is a name for a data type. A domain can
also have a default and constraints (see :doc:`domains`).

.. contents::

Syntax
------

.. code-block:: text

  CREATE [ TEMPORARY ] DOMAIN <domain name> [ AS ] <predefined type>
    [ DEFAULT <default option> ]
    [ <domain constraint> ... ]

  <domain constraint> ::=
    [ CONSTRAINT <constraint name> ]
    { CHECK ( <search condition> ) | NOT NULL }
    [ <constraint characteristics> ]

The data type is one of the types in :doc:`data-types`. It cannot be a different
domain.

A domain is in a schema, like a table. If the name has no schema, the domain is in
the current schema.

Default and Constraints
-----------------------

.. code-block:: sql

  CREATE DOMAIN positive AS INTEGER DEFAULT 1 CHECK (VALUE > 0);

  CREATE TABLE products (id positive, price positive DEFAULT 5);

  INSERT INTO products (id) VALUES (2);

  SELECT * FROM products;
  -- ID: 2 PRICE: 5

  INSERT INTO products (price) VALUES (0);
  -- error 23514: violates check constraint: CHECK (PRICE > 0) on ":memory:".PUBLIC.PRODUCTS

A ``CHECK`` uses ``VALUE`` for the value of the domain. It has the same rules as
the ``CHECK`` of a table (see :doc:`create-table`).

``NOT NULL`` is not in the standard, which has ``CHECK (VALUE IS NOT NULL)``. It
is flagged with ``V124-02`` (see :doc:`sql-flagging-v1xx`).

Each column that uses the domain gets its own copy:

- The column has the default of the domain, unless it has its own ``DEFAULT``.
  An identity column or a generated column does not have the default.
- The table has each ``CHECK`` of the domain, with the column as ``VALUE``. These
  constraints do not have the name of the constraint in the domain.
- The column can also have its own constraints.

The name of a constraint must be different from the names of the other
constraints in the schema.

In a ``CHECK``, a function or a domain without a schema is in the schema of the
table that uses the domain. Thus, write the schema in the name if a table in a
different schema uses the domain.

A ``CAST`` to the domain also checks each ``CHECK``:

.. code-block:: sql

  VALUES CAST(0 AS positive);
  -- error 23514: violates check constraint: CHECK ("VALUE" > 0) on domain ":memory:".PUBLIC.POSITIVE

The ``CAST`` of ``NULL`` is always ``NULL``, also if the domain has ``NOT NULL``
or ``CHECK (VALUE IS NOT NULL)``. This is the rule of the standard. A column that
uses the domain does not accept the ``NULL``.

Temporary Domains
-----------------

``CREATE TEMPORARY DOMAIN`` creates a domain that only this connection can use.
vsql drops the domain when the connection closes, and does not write it to a
file.

.. code-block:: sql

  CREATE TEMPORARY DOMAIN price AS NUMERIC(10, 2);
  VALUES CAST('1.5' AS price);
  -- COL1: 1.50

- The domain is in a schema, the same as a different domain. The schema cannot
  have a permanent domain with the same name (``42710``). No connection can create
  one while the temporary domain exists (see
  :ref:`catalogs-and-schemas:Temporary Objects`).
- A query and the definition of a temporary table, view or function can use the
  domain. The definition of a permanent view or function, and a ``CHECK`` or a
  generated column of a permanent table, does not find it.
- A column of a permanent table can use a temporary domain, and a column of a
  temporary table can use a permanent domain. The column then has the data type, the
  default and the constraints, and does not keep the name of the domain. Thus,
  :doc:`alter-domain` does not change it.

``CREATE TEMPORARY DOMAIN`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V124-01`` (see :doc:`sql-flagging`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``42601``
    - The ``DEFAULT`` is not valid for the data type, or a constraint has
      ``ENFORCED`` or ``NOT ENFORCED``.

  * - ``42710``
    - A domain or a constraint with the same name is in the schema.

Examples
--------

.. code-block:: sql

  CREATE DOMAIN email AS VARCHAR(100);
  CREATE TABLE customers (id INTEGER, address email);
  INSERT INTO customers VALUES (1, 'bob@example.com');
  SELECT * FROM customers;
  -- msg: CREATE DOMAIN 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- ID: 1 ADDRESS: bob@example.com

See Also
--------

- :doc:`alter-domain`
- :doc:`drop-domain`
- :doc:`domains`
- :doc:`data-types`
