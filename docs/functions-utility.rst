Utility Functions
=================

.. contents::
   :local:
   :depth: 1

Utility functions don't fit in another category. They're vsql extensions,
flagged by ``V414``, except for ``FORMAT_SIZE`` and ``PARSE_SIZE`` (``V410``, see
:doc:`sql-flagging`).

ERROR
^^^^^

.. code-block:: sql

   ERROR(CHARACTER VARYING) ANY

``ERROR(message)`` fails the statement with the message, as a ``45000`` error
(unhandled user-defined exception, see :doc:`sqlstate`). ``ERROR(NULL)`` still
fails, with the message ``unhandled user-defined exception``.

It's only an error when it's evaluated, so it can stop a query when a value
isn't what's expected:

.. code-block:: sql

  SELECT CASE WHEN qty >= 0 THEN qty ELSE ERROR('negative qty') END FROM t;

``CASE WHEN FALSE THEN ERROR('x') END`` is ``NULL``, and ``ERROR`` in a query
that has no rows is never evaluated. The right side of an ``OR`` isn't
evaluated when the left side is ``TRUE`` (and the right side of an ``AND``
isn't evaluated when the left side is ``FALSE``), so it can be used in a
``CHECK`` constraint to explain what's wrong:

.. code-block:: sql

  CREATE TABLE t (x INT CHECK (x > 0 OR ERROR('x must be positive') IS NULL));

Like ``NULL``, it has the type of where it's used: the type of the other
results of a ``CASE``, ``IF`` or ``COALESCE``, or the type of the column in an
``INSERT`` or ``UPDATE``. Anywhere else, it's a ``CHARACTER VARYING``.

``ERROR`` is a vsql extension flagged by ``V414-01`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES ERROR('something went wrong');
  -- error 45000: something went wrong

  VALUES CASE WHEN 1 > 2 THEN ERROR('never') ELSE 'ok' END;
  -- COL1: ok

  VALUES COALESCE(CAST(NULL AS INTEGER), ERROR('no value'));
  -- error 45000: no value

**Compatibility**

- **SQL standard:** not standard. ``SIGNAL SQLSTATE '45000'`` in a stored
  procedure raises the same condition.
- **Other databases:** ``error`` in DuckDB, ``RAISE`` in an SQLite trigger,
  ``RAISE EXCEPTION`` in PostgreSQL (only in PL/pgSQL) and ``SIGNAL`` in MySQL
  (only in a stored program).

FORMAT_SIZE
^^^^^^^^^^^

.. code-block:: sql

   FORMAT_SIZE(bytes NUMERIC) CHARACTER VARYING
   FORMAT_SIZE(bytes NUMERIC, significant_figures BIGINT) CHARACTER VARYING
   FORMAT_SIZE(bytes NUMERIC, significant_figures BIGINT, unit CHARACTER VARYING) CHARACTER VARYING
   FORMAT_SIZE(bytes NUMERIC, significant_figures BIGINT, unit CHARACTER VARYING, base BIGINT) CHARACTER VARYING

Formats a number of bytes as a size, such as ``24 MB``. Any exact number can be
used, and it's rounded to whole bytes.

Without a ``unit`` (or a ``NULL`` one), the size is in the largest decimal unit
that isn't more than the bytes, so the number is at least 1 and less than 1000:
``B``, ``kB``, ``MB``, ``GB``, ``TB``, ``PB``, ``EB``, ``ZB`` or ``YB`` (each
is 1000 of the one before it). A ``unit`` gives the result in that unit,
however big or small it is. It can be written in any way that ``PARSE_SIZE``
reads, including a binary unit (``KiB``, ``MiB`` to ``YiB``, each 1024 of the
one before it), and it's shown the standard way, such as ``MiB`` for
``'mebibytes'`` or ``kB`` for ``'KB'``. An unknown unit is a ``22023`` error.

``base`` (``0`` or ``NULL`` by default) is ``2`` for the largest binary unit
instead when there isn't a ``unit``, so the number is at least 1 and less than
1024: ``B``, ``KiB``, ``MiB`` to ``YiB``. ``10`` is the same as the default.
With a ``unit``, a ``base`` of ``2`` or ``10`` is used for it, the same as
``PARSE_SIZE``, so ``FORMAT_SIZE(24117248, 0, 'MB', 2)`` is ``23 MB`` (and
``PARSE_SIZE`` with the same ``base`` reads it back). It's a ``22023`` error if
the ``base`` isn't ``0``, ``2`` or ``10``.

``significant_figures`` (``0`` or ``NULL`` by default) is the most digits that
the number can have. The zeros at the end of a fraction aren't shown, so it's
``1.5 kB`` rather than ``1.50 kB``, and ``1 MB`` rather than ``1.00 MB``.
``0`` rounds to a whole number. The digits before the decimal point are never
rounded off, so 999 kB is ``999 kB`` with 2 significant figures, and bytes
never have a fraction. A number that's less than 1 (only with a ``unit``) is
rounded to the significant figures after its zeros, such as ``0.000488 MiB``. A
number is rounded to the nearest, with a half rounded away from zero. When that
makes it 1000 (or 1024 for a ``base`` of ``2``) without a ``unit``, it's 1 of
the next unit. It's a ``22023`` error
if ``significant_figures`` isn't from 0 to 20.

The result is ``NULL`` if ``bytes`` is ``NULL``. ``PARSE_SIZE`` converts a size
back to bytes.

``FORMAT_SIZE`` is a vsql extension flagged by ``V410-01`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES FORMAT_SIZE(24117248);
  -- COL1: 24 MB

  VALUES FORMAT_SIZE(1500);
  -- COL1: 2 kB

  VALUES FORMAT_SIZE(1500, 3);
  -- COL1: 1.5 kB

  VALUES FORMAT_SIZE(24117248, 3);
  -- COL1: 24.1 MB

  VALUES FORMAT_SIZE(999999);
  -- COL1: 1 MB

  VALUES FORMAT_SIZE(24117248, 3, CAST(NULL AS VARCHAR(3)), 2);
  -- COL1: 23 MiB

  VALUES FORMAT_SIZE(1048575, 0, CAST(NULL AS VARCHAR(3)), 2);
  -- COL1: 1 MiB

  VALUES FORMAT_SIZE(1073741824, 0, 'MiB');
  -- COL1: 1024 MiB

  VALUES FORMAT_SIZE(24117248, 0, 'MB', 2);
  -- COL1: 23 MB

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``pg_size_pretty``, which uses ``kB``, ``MB`` and so on for
    1024, only changes to the next unit at 10 of it, and doesn't have the
    significant figures or the unit. ``FORMAT_SIZE(x, 0, NULL, 2)`` is the
    closest, with the ``KiB`` names.
  - MySQL: ``FORMAT_BYTES`` (8.0.16), in ``KiB``, ``MiB`` and so on, with two
    decimal places, like a ``base`` of ``2``.
  - SQLite, SQL Server and Oracle: none.

PARSE_SIZE
^^^^^^^^^^

.. code-block:: sql

   PARSE_SIZE(size CHARACTER VARYING) BIGINT
   PARSE_SIZE(size CHARACTER VARYING, base BIGINT) BIGINT

Converts a size, such as ``'23 MiB'``, to a number of bytes, rounded to a whole
number (with a half rounded away from zero).

The number can have a sign, a fraction and an exponent, such as ``-1.5e3``. Its
digits can be grouped by an underscore anywhere between two of them
(``1_048_576``), or by commas in groups of three (``1,048,576``), so ``1,5`` is
an error rather than ``15``.

The unit is in upper or lower case, and can be nothing (bytes), ``B``,
``BYTE`` or ``BYTES``, or for each of kilo, mega, giga, tera, peta, exa, zetta
and yotta (``K``, ``M``, ``G``, ``T``, ``P``, ``E``, ``Z`` and ``Y``):

- A decimal unit: ``K``, ``KB`` or ``KILOBYTE(S)``, which is 1000 (and 1000 to
  the power of each one after it).
- A binary unit: ``KI``, ``KIB`` or ``KIBIBYTE(S)``, which is 1024 (and 1024 to
  the power of each one after it).

There can be any white space before, between and after the number and the
unit. An ``E`` that's followed by a digit is an exponent, otherwise it's the
unit (``1EB`` is 1 exabyte).

``base`` (``0`` or ``NULL`` by default) decides the unit from its name, as above.
``2`` or ``10`` is used for every unit instead (1024 or 1000), whatever it's
called, for a system that's known to name its units wrongly (such as ``MB`` for
1024 KiB). Bytes are always bytes. It's a ``22023`` error if the ``base`` isn't
``0``, ``2`` or ``10``.

It's a ``22018`` error if the size can't be read, and a ``22003`` error if it's
more than a ``BIGINT``. The result is ``NULL`` if ``size`` is ``NULL``.
``FORMAT_SIZE`` formats a number of bytes as a size.

``PARSE_SIZE`` is a vsql extension flagged by ``V410-02`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES PARSE_SIZE('23 MiB');
  -- COL1: 24117248

  VALUES PARSE_SIZE('  23mib ');
  -- COL1: 24117248

  VALUES PARSE_SIZE('23 MB');
  -- COL1: 23000000

  VALUES PARSE_SIZE('23 MiB', 10);
  -- COL1: 23000000

  VALUES PARSE_SIZE('23 MB', 2);
  -- COL1: 24117248

  VALUES PARSE_SIZE('1,024 KiB');
  -- COL1: 1048576

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``pg_size_bytes``, where ``kB``, ``MB`` and so on are 1024.
  - MySQL, SQLite, SQL Server and Oracle: none.

SLEEP
^^^^^

.. code-block:: sql

   SLEEP(seconds DOUBLE PRECISION) INTEGER

Waits for ``seconds`` and returns ``NULL``. The seconds can have a fraction,
such as ``SLEEP(0.25)``. A negative number or ``NULL`` doesn't wait.

It's mostly for testing locks, timeouts and concurrent transactions without
relying on timing in the client:

- The statement (and its SQL-transaction) keeps any locks while it sleeps, so
  another connection that needs them waits for up to its ``lock_timeout`` (see
  :doc:`locking`). ``SLEEP`` itself doesn't wait for a lock, so it isn't
  limited by ``lock_timeout``.
- It's called each time it's evaluated, so ``SELECT SLEEP(1) FROM t`` waits one
  second for each row.
- A statement that's sleeping stops soon after it's canceled (with
  ``cancel()`` in V, see :ref:`language-v:Canceling a Statement`, or
  ``SQLCancel`` in libvsql), with a ``57014`` error. The server (see
  :doc:`server`) doesn't support canceling a query, and the CLI has no way to
  cancel a statement, so ``SLEEP`` waits for all of its seconds there (or until
  the process is stopped).

It does something other than return a value, so it can't be in a ``CHECK``
constraint or a generated column.

``SLEEP`` is a vsql extension flagged by ``V414-02`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES SLEEP(0.01);
  -- COL1: NULL

  START TRANSACTION;
  UPDATE t SET x = 1;
  VALUES SLEEP(2);
  COMMIT;

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``pg_sleep``, which returns ``void``. ``pg_sleep_for`` takes an
    interval.
  - MySQL: ``SLEEP``, which returns 0 (or 1 when it's interrupted).
  - SQL Server: the ``WAITFOR DELAY`` statement.
  - Oracle: the ``DBMS_SESSION.SLEEP`` procedure.
  - SQLite doesn't have one.

TYPEOF
^^^^^^

.. code-block:: sql

   TYPEOF(ANY) CHARACTER VARYING

Returns the declared type of ``expression`` as a character string, such as ``INTEGER``, ``DECIMAL(10, 2)`` or ``CHARACTER VARYING(10)``. It is ``Type.str``, the form that ``CAST`` and error messages use, so it has the modifiers of the type: ``TYPEOF(CAST(x AS VARCHAR(10)))`` is ``CHARACTER VARYING(10)``. (The ``DATA_TYPE`` column of ``INFORMATION_SCHEMA.COLUMNS`` has no modifiers.)

The type of an expression is static, so the result is the same for every row and the argument is not evaluated: ``TYPEOF(1 / 0)`` is ``INTEGER``, not a division by zero error. A ``NULL`` still has its type (``TYPEOF(CAST(NULL AS INTEGER))`` is ``INTEGER``), but a bare ``NULL`` has no type, and the argument list needs a cast after it.

``TYPEOF`` is a vsql extension flagged by ``V414-03`` (see :doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES TYPEOF(1);
  -- COL1: INTEGER

  VALUES TYPEOF(CAST(NULL AS INTEGER));
  -- COL1: INTEGER

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL: ``pg_typeof``, which returns a ``regtype`` without the modifiers.
  - DuckDB: ``typeof``, which has the modifiers.
  - SQLite: ``typeof``, which is the storage class of the value (such as
    ``'integer'``), not the declared type.
  - MySQL, SQL Server and Oracle: none.
