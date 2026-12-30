DROP COLLATION
==============

``DROP COLLATION`` deletes a collation from :doc:`create-collation`.

.. contents::

Syntax
------

.. code-block:: text

  DROP COLLATION <collation_name> { CASCADE | RESTRICT }

You cannot drop the collations of ``INFORMATION_SCHEMA``.

Each column of the collation gets the default collation (``UCS_BASIC``). vsql
writes the keys of its ``PRIMARY KEY``, ``UNIQUE`` constraints and indexes
again. Thus, two values that were different can become the same (``23505``).

.. list-table::
  :header-rows: 1

  * - Option
    - When a view, an SQL function, a procedure or a ``CHECK`` constraint uses the
      collation

  * - ``RESTRICT``
    - The error is ``2BP01``, and nothing changes.

  * - ``CASCADE``
    - vsql drops the views, the functions, the procedures and the ``CHECK``
      constraints. It also drops the ones that use a dropped view or function.

:doc:`drop-schema` with ``CASCADE`` also drops the collations of the schema.

You cannot use ``DROP COLLATION`` with :doc:`explain`.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``23505``
    - Two values of a key become the same with the default collation.

  * - ``2BP01``
    - A view, an SQL function, a procedure or a ``CHECK`` constraint uses the
      collation, and the statement has ``RESTRICT``. It is also the error if a
      table or a domain calls one of the functions, with ``RESTRICT`` or
      ``CASCADE``.

  * - ``42501``
    - The collation is in ``INFORMATION_SCHEMA``.

  * - ``42704``
    - The collation does not exist.

Examples
--------

.. code-block:: sql

  CREATE COLLATION ci FOR utf8 FROM ucs_basic_ci;
  CREATE TABLE t (x VARCHAR(10) COLLATE public.ci);
  INSERT INTO t (x) VALUES ('a');
  DROP COLLATION ci RESTRICT;
  SELECT * FROM t WHERE x = 'A';
  -- msg: CREATE COLLATION 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: DROP COLLATION 1

See Also
--------

- :doc:`create-collation`
- :ref:`text:Collations`
