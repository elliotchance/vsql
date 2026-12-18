V3XX: Operators and Predicates
==============================

.. contents::
   :local:
   :depth: 1

An operator or predicate. See :doc:`sql-flagging` for how the language is
flagged.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V301``
     - Comparison operators (see :doc:`operators`).

   * - ``V301-01``
     - ``!=`` as an alias for ``<>``.

   * - ``V302``
     - ``ILIKE`` (see :doc:`expressions`).

   * - ``V302-01``
     - ``ILIKE`` and ``NOT ILIKE`` (a case-insensitive ``LIKE``).

   * - ``V303``
     - ``CAST`` (see :doc:`expressions`).

   * - ``V303-01``
     - ``x::type`` instead of ``CAST(x AS type)``.

   * - ``V303-02``
     - A ``COLLATE`` in the data type of a ``CAST``.

   * - ``V304``
     - Dynamic parameters (see :doc:`prepared-statements`).

   * - ``V304-01``
     - ``$1``, ``$2``, etc. (numbered parameters) instead of ``?``.

   * - ``V305``
     - Datetime subtraction (see :doc:`dates-times`).

   * - ``V305-01``
     - ``DATE - DATE`` without an interval qualifier, such as
       ``DATE '2026-11-17' - DATE '2026-01-01'``.

   * - ``V305-02``
     - ``TIME - TIME`` without an interval qualifier, such as
       ``TIME '08:00:00' - TIME '09:15:30'``.

   * - ``V305-03``
     - ``TIMESTAMP - TIMESTAMP`` without an interval qualifier, such as
       ``TIMESTAMP '2026-11-17 14:30:00' - TIMESTAMP '2026-11-16 12:00:00'``.

V301: Comparison Operators
--------------------------

``!=`` is the same as the ``<>`` of the standard. Only ``!=`` is flagged, and
``<>`` stays Core SQL.

**Conformance Rules**

1. Without Feature V301-01, "``!=`` as an alias for ``<>``", conforming SQL
   language shall not contain a ``<comp op>`` that is ``!=``.

   .. code-block:: sql

      SELECT name FROM people WHERE city != 'Sydney';

   ``city <> 'Sydney'`` is the same in standard SQL.

V302: ILIKE
-----------

``ILIKE`` is a ``<like predicate>`` that ignores the case of letters. It's
flagged when it's an operator. ``ilike`` that is a name (such as a column or a
correlation name) isn't flagged.

**Conformance Rules**

1. Without Feature V302-01, "``ILIKE`` and ``NOT ILIKE``", conforming SQL
   language shall not contain a ``<like predicate>`` that contains ``ILIKE``
   instead of ``LIKE``.

   .. code-block:: sql

      SELECT name FROM people WHERE name NOT ILIKE 'a%';

   ``UPPER(name) NOT LIKE UPPER('a%')`` is similar in standard SQL, but it can
   be different for some characters.

V303: CAST
----------

``x::type`` is the PostgreSQL form of a ``<cast specification>``. It applies
to the ``<value expression primary>`` before it, so it can be repeated, such as
``x::INT::VARCHAR(10)``. Each ``::`` is flagged.

**Conformance Rules**

1. Without Feature V303-01, "``x::type`` instead of ``CAST(x AS type)``",
   conforming SQL language shall not contain a ``<value expression primary>``
   followed by ``::`` and a ``<data type>``.

   .. code-block:: sql

      SELECT price::INTEGER, NULL::BIGINT FROM products;

   ``CAST(price AS INTEGER)`` and ``CAST(NULL AS BIGINT)`` are the same in
   standard SQL. The ``<cast specification>`` itself needs the same features
   as a ``CAST``. A ``COLLATE`` after the data type is a ``COLLATE`` of the
   ``CAST`` (see :ref:`text:Collations`).

2. Without Feature V303-02, "A ``COLLATE`` in the data type of a ``CAST``",
   conforming SQL language shall not contain a ``<cast specification>`` whose
   ``<cast target>`` contains a ``<collate clause>``.

   .. code-block:: sql

      SELECT CAST(name AS VARCHAR(50) COLLATE ucs_basic_ci) FROM people;

   The collation of the ``CAST`` is implicit, like the collation of a column.
   ``CAST(name AS VARCHAR(50)) COLLATE ucs_basic_ci`` is similar in standard
   SQL, but its collation is explicit.

V304: Dynamic Parameters
------------------------

A numbered parameter, such as ``$1``, is the PostgreSQL form of a
``<dynamic parameter specification>``. ``$n`` is the n-th parameter value, so a
statement can use the same ``$n`` more than one time for the same value. A
statement can't use both ``?`` and ``$n``.

**Conformance Rules**

1. Without Feature V304-01, "``$1``, ``$2``, etc. (numbered parameters) instead
   of ``?``", conforming SQL language shall not contain a
   ``<dynamic parameter specification>`` that is ``$`` followed by digits.

   .. code-block:: sql

      SELECT name FROM people WHERE id = $1 OR manager = $1;

   ``id = ? OR manager = ?`` (with the same value two times) is the same in
   standard SQL.

V305: Datetime Subtraction
--------------------------

In the standard, the difference of two datetimes always has an
``<interval qualifier>``, such as ``(a - b) DAY TO SECOND``. vsql lets you
leave it out, and implies one from the type of the operands. vsql flags it when
it compiles the expression, from the declared types of the operands. Thus, a
dynamic parameter gets the type of the other datetime. The subtraction also
needs F052, the same as in the standard. A difference with an
``<interval qualifier>`` isn't flagged with V305.

**Conformance Rules**

1. Without Feature V305-01, "``DATE - DATE`` without an interval qualifier",
   conforming SQL language shall not contain a ``<datetime value expression>``
   ``-`` ``<datetime term>`` of two ``DATE`` values that isn't in an
   ``<interval value expression>`` with an ``<interval qualifier>``.

   .. code-block:: sql

      VALUES DATE '2026-11-17' - DATE '2026-01-01';

   ``(DATE '2026-11-17' - DATE '2026-01-01') DAY`` is the same in standard
   SQL.

2. Without Feature V305-02, "``TIME - TIME`` without an interval qualifier",
   conforming SQL language shall not contain a ``<datetime value expression>``
   ``-`` ``<datetime term>`` of two ``TIME`` values that isn't in an
   ``<interval value expression>`` with an ``<interval qualifier>``.

   .. code-block:: sql

      VALUES TIME '08:00:00' - TIME '09:15:30';

   ``(TIME '08:00:00' - TIME '09:15:30') HOUR TO SECOND`` is the same in
   standard SQL. A ``TIME`` with or without a time zone is a ``TIME``.

3. Without Feature V305-03, "``TIMESTAMP - TIMESTAMP`` without an interval
   qualifier", conforming SQL language shall not contain a
   ``<datetime value expression>`` ``-`` ``<datetime term>`` of two
   ``TIMESTAMP`` values that isn't in an ``<interval value expression>`` with
   an ``<interval qualifier>``.

   .. code-block:: sql

      VALUES TIMESTAMP '2026-11-17 14:30:00' - TIMESTAMP '2026-11-16 12:00:00';

   ``(TIMESTAMP '2026-11-17 14:30:00' - TIMESTAMP '2026-11-16 12:00:00') DAY
   TO SECOND`` is the same in standard SQL. A ``TIMESTAMP`` with or without a
   time zone is a ``TIMESTAMP``.
