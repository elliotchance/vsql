.. vernacular: checked

SET TRANSACTION
===============

``SET TRANSACTION`` sets the characteristics of the next transaction that a
statement starts on its own.

.. contents::

Syntax
------

.. code-block:: text

  SET [ LOCAL ] TRANSACTION [ <transaction_mode> [ , <transaction_mode> ] ... ]

  <transaction_mode> ::=
      READ ONLY
    | READ WRITE
    | ISOLATION LEVEL <level_of_isolation>
    | DIAGNOSTICS SIZE <number>

  <level_of_isolation> ::=
      READ UNCOMMITTED
    | READ COMMITTED
    | REPEATABLE READ
    | SERIALIZABLE

``SET TRANSACTION`` is for the next statement that is not in a transaction. That
statement runs in its own transaction, which gets these characteristics. After
that transaction, the next transactions get the characteristics of the
connection again (see :doc:`set-session-characteristics`). If you use
``SET TRANSACTION`` more than one time, the last one sets the characteristics.
You can use each kind of mode only one time.

The next :doc:`start-transaction` also discards the characteristics of
``SET TRANSACTION``, but it does not use them. It has its own characteristics,
or those of the connection.

``SET TRANSACTION`` does not start a transaction, and you cannot use it in a
transaction. Some other statements also do not start a transaction, so they do
not use or discard the characteristics. These statements are ``EXPLAIN``,
``SET CATALOG``, ``SET SCHEMA``, ``SET NAMES``, ``SET TIME ZONE``,
``SET COLLATION``, ``SET CONSTRAINTS``, ``SET SESSION CHARACTERISTICS``,
``SET OPTIMIZATIONS``, ``SET EXTENSIONS``, ``RELEASE SAVEPOINT``,
``ROLLBACK TO SAVEPOINT``, ``CONNECT``, ``SET CONNECTION`` and ``DISCONNECT``.

``SET LOCAL TRANSACTION`` is for a transaction that is active on a different
connection (see :doc:`connect`). It sets the access mode and the isolation
level of the part of the transaction on the current connection. You must use it
before that part starts. Each mode that it does not have is the same as the
mode of the transaction. The modes cannot be less strict than those of the
transaction. ``SET LOCAL TRANSACTION`` cannot have ``DIAGNOSTICS SIZE``.

Access Mode
-----------

A ``READ ONLY`` transaction can query the database. Each statement that changes
the database causes ``25006``. This includes ``INSERT``, ``UPDATE``,
``DELETE``, and all of the ``CREATE``, ``ALTER`` and ``DROP`` statements. You
can use ``NEXT VALUE FOR``, because changes to sequences are not part of a
transaction (``ROLLBACK`` does not undo them).

``READ WRITE`` is the default, but ``READ UNCOMMITTED`` is always
``READ ONLY``.

Isolation Level
---------------

``SERIALIZABLE`` is the default. Other connections cannot commit until the
transaction ends. ``REPEATABLE READ`` sees a snapshot from the start
of the transaction. ``READ UNCOMMITTED`` operates the same as
``READ COMMITTED``. See :ref:`transactions:Isolation Levels`.

A statement that runs on its own with ``READ COMMITTED`` or ``REPEATABLE READ``
does not wait for the ``SERIALIZABLE`` transactions of other connections. But
it fails if it must commit changes while one of these transactions is active.

If a holdable cursor of the previous transaction is open, you cannot change the
isolation level.

Diagnostics Size
----------------

``DIAGNOSTICS SIZE`` is the maximum number of warnings that vsql keeps for a
statement. It is from 1 to 100, and the default is 100.

Errors
------

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``01012`` (warning)
    - ``DIAGNOSTICS SIZE`` is more than 100. vsql uses 100.

  * - ``25001``
    - ``SET TRANSACTION`` is in a transaction.

  * - ``25002``
    - ``SET LOCAL TRANSACTION`` is after its part of the transaction started.

  * - ``25003``
    - ``SET LOCAL TRANSACTION`` has ``READ WRITE`` for a ``READ ONLY``
      transaction.

  * - ``25004``
    - ``SET LOCAL TRANSACTION`` has an isolation level that is less strict than
      that of the transaction (but all levels are permitted for a
      ``READ UNCOMMITTED`` transaction).

  * - ``25005``
    - ``SET LOCAL TRANSACTION`` is not for a transaction on a different
      connection.

  * - ``25008``
    - The isolation level changes while a holdable cursor is open.

  * - ``35000``
    - ``DIAGNOSTICS SIZE`` is less than 1.

  * - ``42601``
    - The statement has a kind of mode two times, or ``SET LOCAL TRANSACTION``
      has ``DIAGNOSTICS SIZE``.

  * - ``42804``
    - ``DIAGNOSTICS SIZE`` is not an integer.

Examples
--------

.. code-block:: sql

  SET TRANSACTION DIAGNOSTICS SIZE 1;
  VALUES CAST('abcde' AS CHARACTER(3)) || CAST('abcde' AS CHARACTER(3));
  -- msg: SET TRANSACTION
  -- warning 01004: string data, right truncation
  -- COL1: abcabc

  CREATE TABLE products (name VARCHAR(50));
  INSERT INTO products (name) VALUES ('Coffee');
  SET TRANSACTION READ ONLY;
  DELETE FROM products;
  DELETE FROM products;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: SET TRANSACTION
  -- error 25006: read-only sql transaction: cannot execute DELETE
  -- msg: DELETE 1

  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  DELETE FROM products;
  -- msg: SET TRANSACTION
  -- warning 02000: no data
  -- msg: DELETE 0

See Also
--------

- :doc:`set-session-characteristics`
- :doc:`start-transaction`
- :doc:`transactions`
