ALTER DOMAIN
============

``ALTER DOMAIN`` changes the default or the constraints of a domain (see
:doc:`create-domain`), and the columns that use the domain. If the statement
fails, it changes nothing.

.. contents::

Syntax
------

.. code-block:: text

  ALTER DOMAIN <domain name> <action>

  <action> ::=
    SET DEFAULT <default option>
    | DROP DEFAULT
    | ADD <domain constraint>
    | DROP CONSTRAINT <constraint name>
    | { SET | DROP } NOT NULL

  <domain constraint> ::=
    [ CONSTRAINT <constraint name> ]
    { CHECK ( <search condition> ) | NOT NULL }
    [ <constraint characteristics> ]

.. list-table::
  :header-rows: 1

  * - Action
    - What it does

  * - ``SET DEFAULT``
    - Sets the default of the domain, and of each column that does not have its
      own ``DEFAULT``.

  * - ``DROP DEFAULT``
    - Removes the default of the domain. A column that already uses the domain
      keeps the default.

  * - ``ADD``
    - Adds a constraint to the domain, and to each column that uses it. Every row
      must satisfy the constraint.

  * - ``DROP CONSTRAINT``
    - Removes a constraint from the domain, and from each column that uses it. A
      ``CHECK`` without a name cannot be removed.

  * - ``SET NOT NULL``
    - The same as ``ADD NOT NULL``. It does nothing if the domain already has a
      ``NOT NULL``.

  * - ``DROP NOT NULL``
    - Removes the ``NOT NULL``, which does not need a name. It does nothing if the
      domain has no ``NOT NULL``.

``SET NOT NULL`` and ``DROP NOT NULL`` are not in the standard. They are flagged
with ``V127-01`` and ``V127-02`` (see :doc:`sql-flagging-v1xx`).

The ``CHECK`` of a domain cannot use the same domain in a ``CAST``, also not
through a function or a different domain.

Columns with the Same Default or NOT NULL
-----------------------------------------

vsql does not record if a column got its default or its ``NOT NULL`` from the
domain. Thus:

- If the ``DEFAULT`` of a column is the same as the default of the domain, ``SET
  DEFAULT`` also changes the column.
- If you remove the ``NOT NULL`` of a domain, each column that uses the domain
  loses its ``NOT NULL``. This includes a ``NOT NULL`` in the definition of the
  column. A column of the ``PRIMARY KEY`` and an identity column stay ``NOT
  NULL``.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``23502``
    - A row has ``NULL`` in a column that gets the ``NOT NULL``.

  * - ``23514``
    - A row does not satisfy the new ``CHECK``.

  * - ``40001``
    - A different transaction changed the domain, or a table that uses it, and is
      still active.

  * - ``42601``
    - The ``DEFAULT`` is not valid for the data type, or ``DROP DEFAULT`` is for a
      domain without a default. Or, the ``CHECK`` uses the same domain, or the
      domain already has a ``NOT NULL``.

  * - ``42704``
    - The domain does not exist, or it has no constraint with that name.

  * - ``42710``
    - A constraint with the same name is in the schema.

Examples
--------

.. code-block:: sql

  CREATE DOMAIN quantity AS INTEGER;
  CREATE TABLE orders (id INTEGER, amount quantity);
  INSERT INTO orders VALUES (1, 5);
  ALTER DOMAIN quantity SET DEFAULT 1;
  ALTER DOMAIN quantity ADD CONSTRAINT max_quantity CHECK (VALUE < 100);
  INSERT INTO orders (id) VALUES (2);
  SELECT * FROM orders;
  INSERT INTO orders VALUES (3, 100);
  ALTER DOMAIN quantity DROP CONSTRAINT max_quantity;
  -- msg: CREATE DOMAIN 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: ALTER DOMAIN 1
  -- msg: ALTER DOMAIN 1
  -- msg: INSERT 1
  -- ID: 1 AMOUNT: 5
  -- ID: 2 AMOUNT: 1
  -- error 23514: violates check constraint: CHECK (AMOUNT < 100) on ":memory:".PUBLIC.ORDERS
  -- msg: ALTER DOMAIN 1

See Also
--------

- :doc:`create-domain`
- :doc:`drop-domain`
- :doc:`domains`
