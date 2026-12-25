.. vernacular: checked

Utility Functions
=================

.. contents::
   :local:
   :depth: 1

Utility functions do not have a different category. They are vsql extensions,
flagged by ``V414``. But ``FORMAT_SIZE`` and ``PARSE_SIZE`` are ``V410`` (see
:doc:`sql-flagging`).

ERROR
^^^^^

.. code-block:: sql

   ERROR(CHARACTER VARYING) ANY

``ERROR(message)`` stops the statement with the message, as a ``45000`` error
(unhandled user-defined exception, see :doc:`sqlstate`). A ``NULL`` message also
stops it, with the message ``unhandled user-defined exception``.

It is an error only when vsql calculates it. Thus, it can stop a query when a
value is not correct:

.. code-block:: sql

  SELECT CASE WHEN qty >= 0 THEN qty ELSE ERROR('negative qty') END FROM t;

``CASE WHEN FALSE THEN ERROR('x') END`` is ``NULL``. In a query that has no
rows, vsql never calculates ``ERROR``. When the left side of an ``OR`` is
``TRUE``, vsql does not calculate the right side. When the left side of an
``AND`` is ``FALSE``, vsql does not calculate the right side. Thus, a ``CHECK``
constraint can use it to tell what is wrong:

.. code-block:: sql

  CREATE TABLE t (x INT CHECK (x > 0 OR ERROR('x must be positive') IS NULL));

Like ``NULL``, its type comes from where you use it. It is the type of the
other results of a ``CASE``, ``IF`` or ``COALESCE``, or the type of the column
in an ``INSERT`` or ``UPDATE``. In all other places, it is a
``CHARACTER VARYING``.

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
  procedure gives the same condition.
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

Writes a number of bytes as a size, such as ``24 MB``. ``bytes`` can be an
exact number of any type, and vsql rounds it to whole bytes.

.. list-table::
  :header-rows: 1

  * - Argument
    - Default
    - What it does

  * - ``significant_figures``
    - ``0``
    - The maximum number of digits. ``0`` rounds to a whole number. It must be
      from 0 to 20.

  * - ``unit``
    - None
    - The unit of the result. Without it, vsql selects the unit.

  * - ``base``
    - ``0``
    - ``2`` for binary units (1024), or ``10`` for decimal units (1000). ``0``
      uses the unit as it is.

A ``NULL`` argument (but not ``bytes``) is the same as its default. A
``significant_figures`` or a ``base`` that is not correct is a ``22023`` error.

Without a ``unit``, the size is in the largest decimal unit that is not more
than the bytes. Thus, the number is at least 1 and less than 1000. The units
are ``B``, ``kB``, ``MB``, ``GB``, ``TB``, ``PB``, ``EB``, ``ZB`` and ``YB``
(each is 1000 of the unit before it). With a ``base`` of ``2``, it is the
largest binary unit, and the number is less than 1024: ``B``, ``KiB``, ``MiB``
to ``YiB``.

With a ``unit``, the result is in that unit, also when it is very large or very
small. The unit can be in each form that ``PARSE_SIZE`` reads. This includes a
binary unit (``KiB``, ``MiB`` to ``YiB``, each 1024 of the unit before it). The
result
shows the standard name, such as ``MiB`` for ``'mebibytes'`` or ``kB`` for
``'KB'``. An unknown unit is a ``22023`` error.

A ``base`` of ``2`` or ``10``
sets the value of the unit, the same as in ``PARSE_SIZE``. Thus,
``FORMAT_SIZE(24117248, 0, 'MB', 2)`` is ``23 MB``, and ``PARSE_SIZE`` with the
same ``base`` reads it back.

The result does not show the zeros at the end of a fraction. Thus, it is
``1.5 kB``, not ``1.50 kB``, and ``1 MB``, not ``1.00 MB``. vsql never removes
the digits before the decimal point. Thus, 999 kB is ``999 kB`` with 2
significant figures. Bytes never have a fraction. A number less than 1 (only
with a ``unit``) has the significant figures after its zeros, such as
``0.000488 MiB``.

vsql rounds to the nearest number, and it rounds a half away from zero. Without
a ``unit``, if this gives 1000 (or 1024 for a ``base`` of ``2``), the result is
1 of the next unit.

If ``bytes`` is ``NULL``, the result is ``NULL``. ``PARSE_SIZE`` changes a size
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

  - PostgreSQL: ``pg_size_pretty``, which uses ``kB``, ``MB`` and the other
    units for 1024. It changes to the next unit only at 10 of it. It does not
    have the significant figures or the unit. ``FORMAT_SIZE(x, 0, NULL, 2)`` is
    almost the same, with the ``KiB`` names.
  - MySQL: ``FORMAT_BYTES`` (8.0.16), in ``KiB``, ``MiB`` and the other binary
    units, with two decimal places, like a ``base`` of ``2``.
  - SQLite, SQL Server and Oracle: none.

PARSE_SIZE
^^^^^^^^^^

.. code-block:: sql

   PARSE_SIZE(size CHARACTER VARYING) BIGINT
   PARSE_SIZE(size CHARACTER VARYING, base BIGINT) BIGINT

Changes a size, such as ``'23 MiB'``, to a number of bytes. vsql rounds it to
a whole number, and it rounds a half away from zero.

The number can have a sign, a fraction and an exponent, such as ``-1.5e3``. An
underscore can be between two of its digits (``1_048_576``). Commas can
separate groups of three digits (``1,048,576``). Thus, ``1,5`` is an error, not
``15``.

The unit is in uppercase or lowercase. It can be nothing (bytes), ``B``,
``BYTE`` or ``BYTES``. The other units have a letter for kilo, mega, giga, tera,
peta, exa, zetta and yotta (``K``, ``M``, ``G``, ``T``, ``P``, ``E``, ``Z`` and
``Y``):

.. list-table::
  :header-rows: 1

  * - Type
    - Names (for kilo)
    - Value

  * - Decimal
    - ``K``, ``KB`` or ``KILOBYTE(S)``
    - 1000, and 1000 to the power of each unit after it.

  * - Binary
    - ``KI``, ``KIB`` or ``KIBIBYTE(S)``
    - 1024, and 1024 to the power of each unit after it.

There can be white space before, between and after the number and the unit. An
``E`` before a digit is an exponent. Otherwise, it is the unit (``1EB`` is 1
exabyte).

``base`` (the default is ``0`` or ``NULL``) uses the name of the unit, as in
the table. ``2`` or ``10`` gives each unit the value 1024 or 1000, for all
names. Use it for a system that gives incorrect names to its units (such as
``MB`` for 1024 KiB). Bytes are always bytes. If the ``base`` is not ``0``,
``2`` or ``10``, it is a ``22023`` error.

If vsql cannot read the size, it is a ``22018`` error. If the size is more than
a ``BIGINT``, it is a ``22003`` error. If ``size`` is ``NULL``, the result is
``NULL``. ``FORMAT_SIZE`` writes a number of bytes as a size.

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

  - PostgreSQL: ``pg_size_bytes``, where ``kB``, ``MB`` and the other units are
    1024.
  - MySQL, SQLite, SQL Server and Oracle: none.

SLEEP
^^^^^

.. code-block:: sql

   SLEEP(seconds DOUBLE PRECISION) INTEGER

Waits for ``seconds`` and returns ``NULL``. The seconds can have a fraction,
such as ``SLEEP(0.25)``. A negative number or ``NULL`` does not wait.

Usually, you use it to test locks, timeouts and concurrent transactions,
without a timer in the client:

- The statement (and its SQL-transaction) keeps its locks while it waits. Thus,
  a different connection that needs them waits for a maximum of its
  ``lock_timeout`` (see :doc:`locking`). ``SLEEP`` does not wait for a lock.
  Thus, ``lock_timeout`` does not limit it.
- vsql calls it each time that it calculates it. Thus, ``SELECT SLEEP(1) FROM
  t`` waits one second for each row.
- When you cancel a statement that waits, it stops soon after, with a
  ``57014`` error. To cancel, use ``cancel()`` in V (see
  :ref:`language-v:Canceling a Statement`), or ``SQLCancel`` in libvsql. The
  server (see :doc:`server`) cannot cancel a query, and the CLI cannot cancel a
  statement. Thus, there, ``SLEEP`` waits for all of its seconds (or until the
  process stops).

It does more than return a value. Thus, a ``CHECK`` constraint or a generated
column cannot use it.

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
  - MySQL: ``SLEEP``, which returns 0 (or 1 when something interrupts it).
  - SQL Server: the ``WAITFOR DELAY`` statement.
  - Oracle: the ``DBMS_SESSION.SLEEP`` procedure.
  - SQLite does not have one.

TYPEOF
^^^^^^

.. code-block:: sql

   TYPEOF(ANY) CHARACTER VARYING

Returns the declared type of ``expression`` as a character string, such as
``INTEGER``, ``DECIMAL(10, 2)`` or ``CHARACTER VARYING(10)``. It is the same
text that ``CAST`` and error messages use. Thus, it has the modifiers of the
type: ``TYPEOF(CAST(x AS VARCHAR(10)))`` is ``CHARACTER VARYING(10)``. The
``DATA_TYPE`` column of ``INFORMATION_SCHEMA.COLUMNS`` does not have the
modifiers.

The type of an expression does not change. Thus, the result is the same for all
rows, and vsql does not calculate the argument. ``TYPEOF(1 / 0)`` is
``INTEGER``, not a division by zero error. A ``NULL`` value has the type of its
expression (``TYPEOF(CAST(NULL AS INTEGER))`` is ``INTEGER``). But ``NULL``
alone has no type, thus it needs a ``CAST``.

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
