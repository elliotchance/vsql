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

  CREATE [ TEMPORARY ] DOMAIN <domain name> [ AS ] <predefined type>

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
  has the data type, and does not keep the name of the domain.

``CREATE TEMPORARY DOMAIN`` is a vsql extension, not standard SQL. The SQL
flagger flags it with ``V124-01`` (see :doc:`sql-flagging`).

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
