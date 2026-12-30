DROP DOMAIN
===========

``DROP DOMAIN`` deletes a domain (see :doc:`create-domain`).

.. contents::

Syntax
------

.. code-block:: text

  DROP DOMAIN <domain name> [ CASCADE | RESTRICT ]

.. list-table::
  :header-rows: 1

  * - Option
    - When a column uses the domain

  * - ``RESTRICT`` (the default)
    - The error is ``2BP01``, and nothing changes.

  * - ``CASCADE``
    - The column keeps the data type, the default and the constraints that it got
      from the domain.

You cannot drop a domain that a ``CAST`` in a table, a view, a function, a
procedure or a different domain uses, also with ``CASCADE``. Drop that object
first.

``DROP SCHEMA ... CASCADE`` drops the domains of the schema in the same way (see
:doc:`drop-schema`).

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - A column uses the domain, and the statement does not have ``CASCADE``. Or, a
      ``CAST`` in a table, a view, a function, a procedure or a different domain
      uses the domain.

  * - ``42704``
    - The domain does not exist.

Examples
--------

.. code-block:: sql

  CREATE DOMAIN email AS VARCHAR(100);
  CREATE TABLE customers (id INTEGER, address email);
  DROP DOMAIN email;
  DROP DOMAIN email CASCADE;
  -- msg: CREATE DOMAIN 1
  -- msg: CREATE TABLE 1
  -- error 2BP01: dependent objects still exist on domain ":memory:".PUBLIC.EMAIL: table ":memory:".PUBLIC.CUSTOMERS
  -- msg: DROP DOMAIN 1

See Also
--------

- :doc:`create-domain`
- :doc:`alter-domain`
- :doc:`domains`
