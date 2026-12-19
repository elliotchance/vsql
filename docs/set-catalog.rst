.. vernacular: checked

SET CATALOG
===========

``SET CATALOG`` changes the current catalog.

.. contents::

Syntax
------

.. code-block:: text

  SET CATALOG <expr>

A catalog is a database file. Its name is the name of the file, up to the first
``.``. See :doc:`catalogs-and-schemas` for how to attach more files as
catalogs, and use them together.

``CURRENT_CATALOG`` in an expression gives the current catalog.

The value is a character string. vsql ignores the spaces around it.

The SQL standard uses the value as an identifier, so ``'mydb'`` is always
``MYDB``. But the name of a catalog comes from a file path. Thus, frequently
it is not an identifier, such as ``:memory:`` or a lower case name. So vsql
first looks for a catalog with exactly that name. Then it uses the value as an
identifier:

.. list-table::
  :header-rows: 1

  * - Value
    - Catalog

  * - ``'mydb'``
    - ``mydb`` if it exists, otherwise ``MYDB``

  * - ``'MYDB'`` or ``'"MYDB"'``
    - ``MYDB``

  * - ``'"mydb"'``
    - ``mydb``

This is different from the standard only when ``mydb`` and ``MYDB`` are both
attached. Then, the standard selects ``MYDB`` for ``'mydb'``.

You can also use a table, schema or sequence in a different catalog, and keep
the current catalog. Put the catalog name before its name, such as
``foo.public.products``.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``3D000``
    - The catalog does not exist.

  * - ``42804``
    - The value is not a character string.

Examples
--------

With ``mydb.vsql`` open, and ``foo.vsql`` attached:

.. code-block:: text

   VALUES CURRENT_CATALOG;
   SET CATALOG 'foo';
   VALUES CURRENT_CATALOG;
   -- COL1: mydb
   -- msg: SET CATALOG 1
   -- COL1: foo

See Also
--------

- :doc:`catalogs-and-schemas`
- :doc:`set-schema`
- :doc:`start-transaction` (for transactions across catalogs)
