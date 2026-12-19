.. vernacular: checked

DROP VIEW
=========

``DROP VIEW`` deletes a view. The tables that the view reads do not change.

.. contents::

Syntax
------

.. code-block:: text

  DROP VIEW <view_name> [ CASCADE | RESTRICT ]

Only views can depend on a view: the views that read it (see
``VIEW_TABLE_USAGE`` in :doc:`information-schema`).

.. list-table::
  :header-rows: 1

  * - Option
    - When other views depend on the view

  * - ``RESTRICT`` (the default)
    - The error is ``2BP01``, and nothing changes.

  * - ``CASCADE``
    - vsql also drops those views, and the views that read them.

The SQL standard must have ``CASCADE`` or ``RESTRICT``. vsql also accepts a
statement without them, which is the same as ``RESTRICT``. The SQL flagger
flags this with ``V119-01`` (see :doc:`sql-flagging`).

Use :doc:`drop-table` for a table. ``DROP SCHEMA ... CASCADE`` (see
:doc:`drop-schema`) also drops the views in the schema.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``2BP01``
    - A different view depends on the view, and the statement does not have
      ``CASCADE``.

  * - ``42P01``
    - The view does not exist.

Examples
--------

.. code-block:: sql

   CREATE TABLE products (name VARCHAR(20));
   CREATE VIEW names AS SELECT name FROM products;
   DROP VIEW names RESTRICT;
   -- msg: CREATE TABLE 1
   -- msg: CREATE VIEW 1
   -- msg: DROP VIEW 1

See Also
--------

- :doc:`create-view`
