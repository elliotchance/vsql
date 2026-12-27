.. vernacular: checked

Domains
=======

.. contents::

A domain is a name for a data type. When a column uses a domain as its data
type, the column has the data type of the domain.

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

  CREATE DOMAIN <domain name> [ AS ] <predefined type>

The data type is one of the types in :doc:`data-types`. It cannot be a different
domain.

A domain is in a schema, like a table. If a domain with the same name exists in
the schema, the error is ``42710``.

DROP DOMAIN
-----------

.. code-block:: text

  DROP DOMAIN <domain name> [ CASCADE | RESTRICT ]

``RESTRICT`` is the default. The error is ``2BP01`` if a column uses the domain.

With ``CASCADE``, each column that uses the domain keeps the data type of the
domain.

If a ``CAST`` in a table, a view or a function uses the domain, the error is
``2BP01`` with ``RESTRICT`` and with ``CASCADE``. Drop that table, view or
function first.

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

Limitations
-----------

- A domain cannot have a ``DEFAULT``, a ``CHECK`` or a ``NOT NULL``. Put them on
  the column.
- There is no ``ALTER DOMAIN``.
- ``ALTER TABLE ... ALTER COLUMN ... SET DATA TYPE`` cannot use a domain.
- The parameters and the result of a function cannot use a domain.

See Also
--------

- :doc:`data-types`
- :doc:`create-table`
- :doc:`information-schema`
