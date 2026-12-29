.. vernacular: checked

Domains
=======

.. contents::

A domain is a name for a data type. It can also have a default and constraints.
When a column uses a domain as its data type, the column has the data type, the
default and the constraints of the domain.

.. code-block:: sql

  CREATE DOMAIN email AS VARCHAR(100);

  CREATE TABLE customers (id INTEGER, address email);

  INSERT INTO customers VALUES (1, 'bob@example.com');

  SELECT * FROM customers;
  -- ID: 1 ADDRESS: bob@example.com

A domain is not a different type. Thus, you can compare or assign the value of a
column that uses a domain to any value of the same data type.

CREATE DOMAIN
-------------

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

A domain is in a schema, like a table. If a domain with the same name exists in
the schema, the error is ``42710``.

Default and Constraints
^^^^^^^^^^^^^^^^^^^^^^^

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

DROP DOMAIN
-----------

.. code-block:: text

  DROP DOMAIN <domain name> [ CASCADE | RESTRICT ]

``RESTRICT`` is the default. The error is ``2BP01`` if a column uses the domain.

With ``CASCADE``, each column that uses the domain keeps the data type, the
default and the constraints that it got from the domain.

A ``CAST`` in a table, a view, a function or a different domain can also use the
domain. The error is then ``2BP01`` with ``RESTRICT`` and with ``CASCADE``. Drop
that table, view, function or domain first.

Use a Domain
------------

A domain can be the data type of:

- A column, in :doc:`create-table` or ``ALTER TABLE ... ADD COLUMN``. The column
  cannot also have a ``COLLATE``.
- A ``CAST``, such as ``CAST(x AS email)`` or ``x::email``.

A domain without a schema is in the current schema. In a view, a function, a
``CHECK`` constraint or a generated column, it is in the schema of that view,
function or table.

If there is no domain with that name, the error is ``42704``.

The ``DOMAINS`` view has all of the domains, and the ``COLUMNS`` view has the
domain of each column (see :doc:`information-schema`). ``vsql out`` also writes
the domains (see :doc:`cli-out`).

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
  domain. The definition of a permanent table, view or function does not find it.
- A column of a temporary table can also use a permanent domain. The column then
  has the data type, the default and the constraints, and does not keep the name
  of the domain.

``CREATE TEMPORARY DOMAIN`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V124-01`` (see :doc:`sql-flagging`).

Limitations
-----------

- A constraint of a domain cannot be ``NOT ENFORCED``.
- There is no ``ALTER DOMAIN``.
- ``ALTER TABLE ... ALTER COLUMN ... SET DATA TYPE`` cannot use a domain.
- The parameters and the result of a function cannot use a domain.

See Also
--------

- :doc:`data-types`
- :doc:`create-table`
- :doc:`information-schema`
