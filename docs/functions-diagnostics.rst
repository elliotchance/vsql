.. vernacular: checked

Diagnostics Functions
=====================

.. contents::
   :local:
   :depth: 1

Diagnostics functions return data about statements. ``EXPLAIN`` returns the
plan of a statement, but does not run it. The other functions return data about
the previous statement of the connection. This is the number of rows that it
changed, and the errors and warnings (the conditions) that it gave. They are
the same as ``GET DIAGNOSTICS`` in an SQL-client module (see
:doc:`sql-client-modules`). Out of a module, ``GET DIAGNOSTICS`` is not a
statement.

Each statement replaces the diagnostics area when it stops. This is also true
for a statement that fails, and for a statement that vsql cannot parse. Thus,
while a statement runs, these functions return the diagnostics of the
statement before it. After a statement that calls them, they return the
diagnostics of that statement:

.. code-block:: sql

  VALUES 1 / 0;
  VALUES RETURNED_SQLSTATE();
  VALUES RETURNED_SQLSTATE();
  -- error 22012: division by zero
  -- COL1: 22012
  -- COL1: NULL

The numbers of the conditions start at 1. If a statement failed, its exception
condition (the error) is condition 1. The warnings come after it, and no data
(``02000``) is the first warning. When there are more conditions than the
``DIAGNOSTICS SIZE`` of the transaction (see :doc:`set-transaction`), vsql
keeps the most recent warnings.

They depend on the connection. Thus, they are ``NOT DETERMINISTIC``, and a
``CHECK`` constraint or a generated column cannot use them. They are vsql
extensions.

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
``GET DIAGNOSTICS`` (see :doc:`sql-client-modules`), such as
``DIAGNOSTICS(ROW_COUNT)``. It is a name, not an expression (thus, vsql does not
use a column with the same name). An item that does not exist is a syntax
error.

A statement information item does not have a condition number. A condition
information item must have one: it is of condition ``n``, which can be an
integer expression. It is ``NULL`` when the previous statement does not have
that condition (or ``n`` is ``NULL``). A number less than 1 is an error
(``35000`` invalid condition number). An item with the incorrect form (with or
without ``n``) is a syntax error.

The first group is the statement information items. The second group is the
condition information items. The values are the same as in an SQL-client
module, but these items are different:

.. list-table::
  :header-rows: 1

  * - Item
    - Value in vsql

  * - ``COMMAND_FUNCTION``
    - The statement that ran (such as ``INSERT`` or ``SELECT CURSOR``).

  * - ``DYNAMIC_FUNCTION`` and ``DYNAMIC_FUNCTION_CODE``
    - Always empty, and ``0``.

  * - ``TRANSACTIONS_COMMITTED``
    - ``1`` after a ``COMMIT``.

  * - ``TRANSACTIONS_ROLLED_BACK``
    - ``1`` after a ``ROLLBACK`` (without ``TO SAVEPOINT``), or after an error
      that stopped the transaction.

  * - ``CONNECTION_NAME`` and ``SERVER_NAME``
    - Always empty.

  * - The routine, trigger and parameter items
    - Always empty (or ``0``), because vsql does not give conditions for them.

The transaction counts do not include a statement that is a transaction alone
(without ``START TRANSACTION``).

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
  - SQLite and Oracle do not have one.

EXPLAIN
^^^^^^^

.. code-block:: sql

   EXPLAIN(statement VARCHAR) TABLE (STEP INTEGER, OPERATOR VARCHAR,
     INPUT_1 INTEGER, INPUT_2 INTEGER, JOIN_TYPE VARCHAR, OBJECT_NAME VARCHAR,
     PREDICATE VARCHAR, BLOCKING BOOLEAN, DESCRIPTION VARCHAR,
     ESTIMATED_ROWS BIGINT, OPTIMIZATIONS VARCHAR, ACTUAL_ROWS BIGINT,
     ACTUAL_LOOPS BIGINT, ACTUAL_TIME DOUBLE PRECISION,
     ACTUAL_WAIT_TIME DOUBLE PRECISION, ACTUAL_ROWS_READ BIGINT,
     ACTUAL_PAGES_READ BIGINT, ACTUAL_EVALUATIONS BIGINT,
     ACTUAL_HASH_PROBES BIGINT, ACTUAL_ALLOCATED_BYTES BIGINT,
     ACTUAL_COST DOUBLE PRECISION, STATEMENT_TIME DOUBLE PRECISION,
     PLAN_TIME DOUBLE PRECISION, LOCK_WAIT_TIME DOUBLE PRECISION,
     IO_WAIT_TIME DOUBLE PRECISION, SLEEP_TIME DOUBLE PRECISION,
     ERROR_CODE VARCHAR, ERROR_MESSAGE VARCHAR)

The plan of ``statement`` (a query, ``UPDATE`` or ``DELETE``), with a row for
each step. See :doc:`explain` for the meaning of each column.

MESSAGE_TEXT
^^^^^^^^^^^^

.. code-block:: sql

   MESSAGE_TEXT() CHARACTER VARYING
   MESSAGE_TEXT(n BIGINT) CHARACTER VARYING

The message of condition ``n`` (1 by default) of the previous statement. If
there is no condition ``n``, it is ``NULL``, such as after a statement that
was successful without a warning. A number less than 1 is an error (``35000``
invalid condition number). It is the same as ``DIAGNOSTICS(MESSAGE_TEXT, n)``.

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
  - SQLite does not have one.

RETURNED_SQLSTATE
^^^^^^^^^^^^^^^^^

.. code-block:: sql

   RETURNED_SQLSTATE() CHARACTER VARYING
   RETURNED_SQLSTATE(n BIGINT) CHARACTER VARYING

The SQLSTATE (see :doc:`sqlstate`) of condition ``n`` (1 by default) of the
previous statement. If there is no condition ``n``, it is ``NULL``, such as
after a statement that was successful without a warning. A number less than 1
is an error (``35000`` invalid condition number). It is the same as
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
  - SQL Server: ``ERROR_STATE()`` is a number in a ``CATCH`` block, not an
    SQLSTATE.
  - SQLite and Oracle do not have one.

ROW_COUNT
^^^^^^^^^

.. code-block:: sql

   ROW_COUNT() BIGINT

The number of rows that the previous statement inserted, updated or deleted.
It is the same value as :c:func:`SQLRowCount` in libvsql and
``DIAGNOSTICS(ROW_COUNT)``. Thus, it is ``0`` before the first statement. It is
also ``0`` after all other statements, such as DDL, a query (also a query that
calls ``ROW_COUNT()``), or a statement that fails.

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
  - SQLite: ``changes()``. A query or DDL does not change it.
  - SQL Server: ``@@ROWCOUNT``, which is also the number of rows that a query
    returned.
  - PostgreSQL: only ``GET DIAGNOSTICS ... = ROW_COUNT`` in PL/pgSQL.
  - Oracle: only ``SQL%ROWCOUNT`` in PL/SQL.

TRANSACTION_ACTIVE
^^^^^^^^^^^^^^^^^^

.. code-block:: sql

   TRANSACTION_ACTIVE() BIGINT

``1`` if there is an active transaction after the previous statement.
Otherwise, ``0``. A statement without ``START TRANSACTION`` is a transaction
alone, which stops before the next statement starts. It is the same as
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

  - SQL Server: ``XACT_STATE()``, which is -1 for a transaction that you can
    only roll back, or ``@@TRANCOUNT``.
  - PostgreSQL, MySQL, SQLite and Oracle do not have one.
