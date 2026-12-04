Diagnostics Functions
=====================

.. contents::
   :local:
   :depth: 1

Diagnostics functions return information about statements. ``EXPLAIN``
returns the plan of a statement, without running it. The others return
information about the previous statement of the connection: how many rows it
changed, and the errors and warnings (the conditions) that it raised. They're
the same as ``GET DIAGNOSTICS`` in an SQL-client module (see
:doc:`sql-client-modules`), which isn't a statement of its own outside of a
module.

Every statement replaces the diagnostics area when it finishes, including a
statement that fails, even when it can't be parsed. So while a statement runs,
these functions still return the diagnostics of the statement before it, and
after a statement that calls them they return the diagnostics of that
statement:

.. code-block:: sql

  VALUES 1 / 0;
  VALUES RETURNED_SQLSTATE();
  VALUES RETURNED_SQLSTATE();
  -- error 22012: division by zero
  -- COL1: 22012
  -- COL1: NULL

The conditions are numbered from 1. The exception condition (the error) of a
statement that failed is condition 1, followed by the warnings, with no data
(``02000``) first. When there are more conditions than the ``DIAGNOSTICS SIZE``
of the transaction (see :doc:`set-transaction`), the most recent warnings are
kept.

They depend on the connection, so they're ``NOT DETERMINISTIC`` and can't be in
a ``CHECK`` constraint or a generated column. They're vsql extensions.

DIAGNOSTICS
^^^^^^^^^^^

.. code-block:: sql

   DIAGNOSTICS(COMMAND_FUNCTION) CHARACTER VARYING
   DIAGNOSTICS(COMMAND_FUNCTION_CODE) BIGINT
   DIAGNOSTICS(DYNAMIC_FUNCTION) CHARACTER VARYING
   DIAGNOSTICS(DYNAMIC_FUNCTION_CODE) BIGINT
   DIAGNOSTICS(MORE) CHARACTER VARYING
   DIAGNOSTICS(NUMBER) BIGINT
   DIAGNOSTICS(ROW_COUNT) BIGINT
   DIAGNOSTICS(TRANSACTION_ACTIVE) BIGINT
   DIAGNOSTICS(TRANSACTIONS_COMMITTED) BIGINT
   DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK) BIGINT

   DIAGNOSTICS(CATALOG_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(CLASS_ORIGIN, n) CHARACTER VARYING
   DIAGNOSTICS(COLUMN_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(CONDITION_NUMBER, n) BIGINT
   DIAGNOSTICS(CONNECTION_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(CONSTRAINT_CATALOG, n) CHARACTER VARYING
   DIAGNOSTICS(CONSTRAINT_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(CONSTRAINT_SCHEMA, n) CHARACTER VARYING
   DIAGNOSTICS(CURSOR_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(MESSAGE_LENGTH, n) BIGINT
   DIAGNOSTICS(MESSAGE_OCTET_LENGTH, n) BIGINT
   DIAGNOSTICS(MESSAGE_TEXT, n) CHARACTER VARYING
   DIAGNOSTICS(PARAMETER_MODE, n) CHARACTER VARYING
   DIAGNOSTICS(PARAMETER_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(PARAMETER_ORDINAL_POSITION, n) BIGINT
   DIAGNOSTICS(RETURNED_SQLSTATE, n) CHARACTER VARYING
   DIAGNOSTICS(ROUTINE_CATALOG, n) CHARACTER VARYING
   DIAGNOSTICS(ROUTINE_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(ROUTINE_SCHEMA, n) CHARACTER VARYING
   DIAGNOSTICS(SCHEMA_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(SERVER_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(SPECIFIC_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(SUBCLASS_ORIGIN, n) CHARACTER VARYING
   DIAGNOSTICS(TABLE_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(TRIGGER_CATALOG, n) CHARACTER VARYING
   DIAGNOSTICS(TRIGGER_NAME, n) CHARACTER VARYING
   DIAGNOSTICS(TRIGGER_SCHEMA, n) CHARACTER VARYING

``DIAGNOSTICS`` returns an item of the diagnostics area. The item is its name in
``GET DIAGNOSTICS`` (described in :doc:`sql-client-modules`), such as
``DIAGNOSTICS(ROW_COUNT)``. It's a name rather than an expression (so a column
with the same name isn't used), and an item that doesn't exist is a syntax
error.

A statement information item doesn't have a condition number, and a condition
information item must have one: it's of condition ``n``, which can be any
exact numeric expression. It's ``NULL`` when the previous statement doesn't
have that condition (or ``n`` is ``NULL``), and a number less than 1 is an
error (``35000`` invalid condition number). Either one written the other way
is a syntax error.

The first group is the statement information items, and the second is the
condition information items. The values are the same as in an SQL-client
module, except that:

- ``COMMAND_FUNCTION`` is the statement that was run (such as ``INSERT`` or
  ``SELECT CURSOR``), and ``DYNAMIC_FUNCTION`` is always empty (and
  ``DYNAMIC_FUNCTION_CODE`` is ``0``).
- ``TRANSACTIONS_COMMITTED`` is ``1`` after a ``COMMIT``, and
  ``TRANSACTIONS_ROLLED_BACK`` is ``1`` after a ``ROLLBACK`` (without ``TO
  SAVEPOINT``) or an error that ended the transaction. A statement that runs
  in a transaction of its own (without ``START TRANSACTION``) isn't counted.
- ``CONNECTION_NAME`` and ``SERVER_NAME`` are always empty.
- The routine, trigger and parameter items are always empty (or ``0``), since
  vsql doesn't raise conditions for them.

**Examples**

.. code-block:: sql

  INSERT INTO t VALUES (1), (2);
  VALUES ROW(DIAGNOSTICS(COMMAND_FUNCTION), DIAGNOSTICS(ROW_COUNT));
  -- msg: INSERT 2
  -- COL1: INSERT COL2: 2

  SELECT * FROM missing;
  VALUES ROW(DIAGNOSTICS(RETURNED_SQLSTATE, 1), DIAGNOSTICS(TABLE_NAME, 1));
  -- error 42P01: no such table: ":memory:".PUBLIC.MISSING
  -- COL1: 42P01 COL2: MISSING

**Compatibility**

- **SQL standard:** not standard. ``GET DIAGNOSTICS`` gets the same items in an
  SQL-client module (F120 and F121).
- **Other databases:**

  - PostgreSQL: ``GET DIAGNOSTICS`` and ``GET STACKED DIAGNOSTICS`` in PL/pgSQL.
  - MySQL: ``GET DIAGNOSTICS`` (in a stored program or after a statement).
  - SQL Server: ``ERROR_NUMBER()``, ``ERROR_STATE()`` and the other ``ERROR_``
    functions in a ``CATCH`` block.
  - SQLite and Oracle don't have one.

EXPLAIN
^^^^^^^

.. code-block:: sql

   EXPLAIN(statement VARCHAR) TABLE (STEP INTEGER, OPERATOR VARCHAR, INPUT_1 INTEGER, INPUT_2 INTEGER, JOIN_TYPE VARCHAR, OBJECT_NAME VARCHAR, PREDICATE VARCHAR, BLOCKING BOOLEAN, DESCRIPTION VARCHAR)

The plan of ``statement`` (a query, ``UPDATE`` or ``DELETE``), with a row for
each step. See :doc:`explain` for what each column means.

MESSAGE_TEXT
^^^^^^^^^^^^

.. code-block:: sql

   MESSAGE_TEXT() CHARACTER VARYING
   MESSAGE_TEXT(n BIGINT) CHARACTER VARYING

The message of condition ``n`` (1 by default) of the previous statement, or
``NULL`` when there isn't that condition, such as after a statement that
succeeded without a warning. A number less than 1 is an error (``35000``
invalid condition number). It's the same as ``DIAGNOSTICS(MESSAGE_TEXT, n)``.

**Examples**

.. code-block:: sql

  VALUES 1 / 0;
  VALUES MESSAGE_TEXT();
  -- error 22012: division by zero
  -- COL1: division by zero

**Compatibility**

- **SQL standard:** not standard. ``GET DIAGNOSTICS CONDITION n ... =
  MESSAGE_TEXT`` gets the same value in an SQL-client module.
- **Other databases:**

  - PostgreSQL: ``GET STACKED DIAGNOSTICS ... = MESSAGE_TEXT`` or ``SQLERRM``
    in PL/pgSQL.
  - MySQL: ``GET DIAGNOSTICS CONDITION n ... = MESSAGE_TEXT``.
  - SQL Server: ``ERROR_MESSAGE()`` in a ``CATCH`` block.
  - Oracle: ``SQLERRM`` in PL/SQL.
  - SQLite doesn't have one.

RETURNED_SQLSTATE
^^^^^^^^^^^^^^^^^

.. code-block:: sql

   RETURNED_SQLSTATE() CHARACTER VARYING
   RETURNED_SQLSTATE(n BIGINT) CHARACTER VARYING

The SQLSTATE (see :doc:`sqlstate`) of condition ``n`` (1 by default) of the
previous statement, or ``NULL`` when there isn't that condition, such as after
a statement that succeeded without a warning. A number less than 1 is an error
(``35000`` invalid condition number). It's the same as
``DIAGNOSTICS(RETURNED_SQLSTATE, n)``.

**Examples**

.. code-block:: sql

  UPDATE t SET x = 1 WHERE x > 100;
  VALUES RETURNED_SQLSTATE();
  -- warning 02000: no data
  -- msg: UPDATE 0
  -- COL1: 02000

**Compatibility**

- **SQL standard:** not standard. ``GET DIAGNOSTICS CONDITION n ... =
  RETURNED_SQLSTATE`` gets the same value in an SQL-client module.
- **Other databases:**

  - PostgreSQL: ``GET STACKED DIAGNOSTICS ... = RETURNED_SQLSTATE`` or
    ``SQLSTATE`` in PL/pgSQL.
  - MySQL: ``GET DIAGNOSTICS CONDITION n ... = RETURNED_SQLSTATE``.
  - SQL Server: ``ERROR_STATE()`` is a number in a ``CATCH`` block, rather than
    an SQLSTATE.
  - SQLite and Oracle don't have one.

ROW_COUNT
^^^^^^^^^

.. code-block:: sql

   ROW_COUNT() BIGINT

The number of rows that the previous statement inserted, updated or deleted.
It's the same value as :c:func:`SQLRowCount` in libvsql and
``DIAGNOSTICS(ROW_COUNT)``, so it's ``0`` before the first statement and after
any other statement, such as DDL, a query (including one that calls
``ROW_COUNT()``) or a statement that fails.

**Examples**

.. code-block:: sql

  UPDATE t SET x = 1 WHERE x IS NULL;
  VALUES ROW_COUNT();
  -- msg: UPDATE 3
  -- COL1: 3

**Compatibility**

- **SQL standard:** not standard. ``GET DIAGNOSTICS ... = ROW_COUNT`` gets the
  same value in an SQL-client module.
- **Other databases:**

  - MySQL: ``ROW_COUNT()``, which is -1 after a query.
  - SQLite: ``changes()``, which isn't changed by a query or DDL.
  - SQL Server: ``@@ROWCOUNT``, which is also the number of rows a query
    returned.
  - PostgreSQL: only ``GET DIAGNOSTICS ... = ROW_COUNT`` in PL/pgSQL.
  - Oracle: only ``SQL%ROWCOUNT`` in PL/SQL.

TRANSACTION_ACTIVE
^^^^^^^^^^^^^^^^^^

.. code-block:: sql

   TRANSACTION_ACTIVE() BIGINT

``1`` if there's an active transaction after the previous statement, otherwise
``0``. A statement without ``START TRANSACTION`` is a transaction of its own,
which has ended by the time the next statement runs. It's the same as
``DIAGNOSTICS(TRANSACTION_ACTIVE)``.

**Examples**

.. code-block:: sql

  START TRANSACTION;
  VALUES TRANSACTION_ACTIVE();
  -- msg: START TRANSACTION
  -- COL1: 1

**Compatibility**

- **SQL standard:** not standard. ``GET DIAGNOSTICS ... = TRANSACTION_ACTIVE``
  gets the same value in an SQL-client module.
- **Other databases:**

  - SQL Server: ``XACT_STATE()``, which is -1 for a transaction that can only
    be rolled back, or ``@@TRANCOUNT``.
  - PostgreSQL, MySQL, SQLite and Oracle don't have one.
