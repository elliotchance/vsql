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
column that uses a domain to any value of the same data type. A distinct type is a
different type (see :doc:`distinct-types`).

Use :doc:`create-domain` to create a domain, :doc:`alter-domain` to change it, and
:doc:`drop-domain` to delete it.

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

The ``DOMAINS`` view has all of the domains, and ``DOMAIN_CONSTRAINTS`` has their
constraints. ``COLUMN_DOMAIN_USAGE`` has the columns that use each domain (see
:doc:`information-schema`). ``vsql out`` also writes the domains (see
:doc:`cli-out`).

Limitations
-----------

- A constraint of a domain cannot be ``NOT ENFORCED``.
- ``ALTER DOMAIN ... DROP CONSTRAINT`` needs a name. Thus, you cannot remove a
  ``CHECK`` that was created without a name.
- ``ALTER DOMAIN ... ADD`` checks the columns that use the domain. It does not
  check a ``CAST`` to the domain in a constraint or a generated column again for
  the rows that exist.
- ``ALTER TABLE ... ALTER COLUMN ... SET DATA TYPE`` cannot use a domain.
- The parameters and the result of a function cannot use a domain.

See Also
--------

- :doc:`create-domain`
- :doc:`alter-domain`
- :doc:`drop-domain`
- :doc:`data-types`
- :doc:`distinct-types`
- :doc:`create-table`
- :doc:`information-schema`
