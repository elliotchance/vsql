DROP COLLATION
==============

.. contents::

Syntax
------

.. code-block:: text

  DROP COLLATION <collation_name> { CASCADE | RESTRICT }

Delete a collation that was made with :doc:`create-collation`. A collation
that doesn't exist is an error ``42704``. The collations of
``INFORMATION_SCHEMA`` can't be dropped.

Each column of the collation gets the default collation (``UCS_BASIC``). This
rewrites the keys of its ``PRIMARY KEY``, ``UNIQUE`` constraints and indexes,
so two values that were different can be duplicates (an error ``23505``).

``RESTRICT`` returns an error ``2BP01`` (and takes no action) if a view or a
``CHECK`` constraint uses the collation. ``CASCADE`` drops them, and the views
that use a dropped view.

:doc:`drop-schema` with ``CASCADE`` also drops the collations of the schema.

``DROP COLLATION`` can't be explained, see :doc:`explain`.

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
