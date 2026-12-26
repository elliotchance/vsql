.. vernacular: checked

V2XX: Queries
=============

.. contents::
   :local:
   :depth: 1

A query, by its clause, such as ``ORDER BY``. See :doc:`sql-flagging` for how
the language is flagged.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V201``
     - ``FROM``.

   * - ``V201-01``
     - ``SELECT`` without a ``FROM`` clause (see :doc:`select`).

   * - ``V201-02``
     - A derived table without a correlation name, such as
       ``SELECT * FROM (VALUES 1)``.

   * - ``V202``
     - ``ORDER BY``.

   * - ``V202-01``
     - A sort key that does not contain a column reference, such as
       ``ORDER BY 1``.

   * - ``V202-02``
     - A sort key that contains a subquery.

   * - ``V202-03``
     - A sort key that contains an aggregate function.

   * - ``V203``
     - ``LIMIT`` (see :doc:`select`).

   * - ``V203-01``
     - ``LIMIT`` instead of ``FETCH FIRST``.

   * - ``V203-02``
     - ``OFFSET`` without ``ROW`` or ``ROWS``.

   * - ``V203-03``
     - ``LIMIT <offset>, <count>``.

   * - ``V204``
     - Select list (see :doc:`select`).

   * - ``V204-01``
     - ``*`` with other items in the select list, such as
       ``SELECT *, price * 2 FROM t``.

V201: FROM
----------

A query of the standard always has a ``FROM`` clause, and a derived table in it
always has a name.

**Conformance Rules**

1. Without Feature V201-01, "``SELECT`` without a ``FROM`` clause", conforming
   SQL language shall not contain a ``<query specification>`` that does not
   contain a ``<table expression>``.

   .. code-block:: sql

      SELECT CURRENT_DATE;

   ``VALUES CURRENT_DATE`` is the same in standard SQL.

2. Without Feature V201-02, "A derived table without a correlation name",
   conforming SQL language shall not contain a ``<derived table>`` in a
   ``<table primary>`` that does not contain a ``<correlation name>``.

   .. code-block:: sql

      SELECT * FROM (VALUES 1);

   ``SELECT * FROM (VALUES 1) AS t`` is the same in standard SQL.

V202: ORDER BY
--------------

vsql flags what each ``<sort key>`` of the ``ORDER BY`` of a query contains, on
its own. The ``ORDER BY`` of an aggregate function (such as ``ARRAY_AGG``) and
the value in ``WITHIN GROUP`` are not flagged with V202.

**Conformance Rules**

1. Without Feature V202-01, "A sort key that does not contain a column
   reference", conforming SQL language shall not contain a ``<sort key>`` that
   does not contain a ``<column reference>``.

   .. code-block:: sql

      SELECT name FROM people ORDER BY 1;

   A ``<column reference>`` in a subquery or an aggregate function of the
   ``<sort key>`` is still contained in it.

2. Without Feature V202-02, "A sort key that contains a subquery", conforming
   SQL language shall not contain a ``<sort key>`` that contains a ``<query
   expression>``.

   .. code-block:: sql

      SELECT name FROM people p
      ORDER BY (SELECT COUNT(*) FROM orders o WHERE o.person = p.id);

3. Without Feature V202-03, "A sort key that contains an aggregate function",
   conforming SQL language shall not contain a ``<sort key>`` that contains a
   ``<set function specification>``.

   .. code-block:: sql

      SELECT city FROM people GROUP BY city ORDER BY COUNT(*);

V203: LIMIT
-----------

``LIMIT`` and ``OFFSET`` without ``ROW`` or ``ROWS`` are the same as the
``<fetch first clause>`` and ``<result offset clause>`` of the standard. Their
counts still need the same features as in the standard. When a count is not an
``<unsigned integer>`` literal, it needs F860 (the count of ``LIMIT``) or F865
(the offset).

**Conformance Rules**

1. Without Feature V203-01, "``LIMIT`` instead of ``FETCH FIRST``", conforming
   SQL language shall not contain ``LIMIT <count>``.

   .. code-block:: sql

      SELECT * FROM people LIMIT 10;

   ``FETCH FIRST 10 ROWS ONLY`` is the same in standard SQL.

2. Without Feature V203-02, "``OFFSET`` without ``ROW`` or ``ROWS``",
   conforming SQL language shall not contain an ``OFFSET <offset>`` that is not
   followed by ``ROW`` or ``ROWS``.

   .. code-block:: sql

      SELECT * FROM people LIMIT 10 OFFSET 20;

   ``OFFSET 20 ROWS`` is the same in standard SQL.

3. Without Feature V203-03, "``LIMIT <offset>, <count>``", conforming SQL
   language shall not contain ``LIMIT <offset>, <count>``. It is also flagged
   with V203-01.

   .. code-block:: sql

      SELECT * FROM people LIMIT 20, 10;

   ``OFFSET 20 ROWS FETCH FIRST 10 ROWS ONLY`` is the same in standard SQL.

V204: Select List
-----------------

The ``*`` of the standard is the whole ``<select list>``, and cannot be with
other items.

**Conformance Rules**

1. Without Feature V204-01, "``*`` with other items in the select list",
   conforming SQL language shall not contain a ``<select list>`` that contains
   ``*`` (without a qualifier) and another ``<select sublist>``.

   .. code-block:: sql

      SELECT *, price * 2 FROM t;

   ``SELECT t.*, price * 2 FROM t`` is the same in standard SQL.
