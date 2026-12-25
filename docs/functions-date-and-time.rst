.. vernacular: checked

Date and Time Functions
=======================

.. contents::
   :local:
   :depth: 1

These functions work with dates, times and timestamps (see :doc:`dates-times`
for the types):

.. list-table::
  :header-rows: 1

  * - Function
    - What it does

  * - ``CURRENT_DATE``, ``CURRENT_TIME``, ``CURRENT_TIMESTAMP``,
      ``LOCALTIME``, ``LOCALTIMESTAMP`` and ``NOW``
    - Return the current date or time.

  * - ``MAKE_DATE``, ``MAKE_TIME``, ``MAKE_TIMESTAMP`` and
      ``MAKE_TIMESTAMPTZ``
    - Make a value from its fields.

  * - ``MAKE_INTERVAL``
    - Makes an interval from its fields.

  * - ``EXTRACT``
    - Returns one field of a value.

  * - ``DATE_TRUNC``
    - Rounds a value down to the start of a unit.

  * - ``LAST_DAY``
    - Returns the last day of the month.

  * - ``TO_TIMESTAMP``
    - Changes a Unix epoch to a timestamp.

  * - ``AGE``
    - Counts the years and months between two values.

vsql reads the current time one time for each statement. Thus, each use in
the same statement has the same value, also when the statement takes a long
time. ``NOW()`` is different. Each execution of a prepared statement reads a
new time.

The time zone is the time zone of the session.

AGE
^^^

.. code-block:: sql

   AGE(a TIMESTAMP(p), b TIMESTAMP(p)) INTERVAL YEAR(8) TO MONTH
   AGE(a TIMESTAMP(p)) INTERVAL YEAR(8) TO MONTH

Returns the whole years and months from ``b`` to ``a``, such as the age of a
person from their date of birth. A month counts only when the day and time of
``b`` occur in the month of ``a``. Thus, from ``2024-01-31`` to ``2024-02-29``
is 0 months. The result is negative when ``a`` is before ``b``. ``AGE(a)`` is
``AGE(CURRENT_DATE, a)``, from midnight today. Thus, it is not deterministic,
and a ``CHECK`` cannot use it.

The arguments can be a ``DATE`` or a ``TIMESTAMP`` (both with or both without
a time zone). vsql compares values ``WITH TIME ZONE`` in the time zone of the
session. A NULL argument gives NULL.

**Examples**

.. code-block:: sql

  VALUES AGE(DATE '2024-03-15', DATE '1990-01-20');
  -- COL1: 34-01

  VALUES AGE(DATE '1990-01-20', DATE '2024-03-15');
  -- COL1: -34-01

  VALUES AGE(DATE '2024-02-29', DATE '2024-01-31');
  -- COL1: 0-00

The subtraction of two timestamps (``a - b``) gives a day-time interval, which
cannot have months.

**Compatibility**

- **SQL standard:** not standard.
- **vsql:** ``AGE`` is ``V402-23`` (see :doc:`sql-flagging`).
- **Other databases:**

  - PostgreSQL: ``age``, which also has the days (``34 years 1 mon 24
    days``), because a PostgreSQL ``interval`` can have both months and days.
    In the SQL standard (and in vsql), you cannot mix year-month and day-time
    intervals. Thus, ``AGE`` does not give the days. The years and months are
    the same.
  - MySQL and MariaDB: ``TIMESTAMPDIFF(MONTH, b, a)``, as a number.
  - Spreadsheets: ``DATEDIF(b, a, "M")``, as a number.

CURRENT_DATE
^^^^^^^^^^^^

.. code-block:: sql

   CURRENT_DATE DATE

Gives the current date (such as ``2022-03-24``) in the time zone of the
session. There are no parentheses (``CURRENT_DATE()`` is a syntax error).

**Compatibility**

- **SQL standard:** Core SQL (F051-06).
- **Other databases:**

  - PostgreSQL, MySQL (also ``CURDATE()``) and SQLite: ``CURRENT_DATE``. The
    SQLite date is a string in UTC.
  - SQL Server: ``CAST(GETDATE() AS DATE)``.
  - Oracle: ``CURRENT_DATE``, but it also has the time. Use
    ``TRUNC(CURRENT_DATE)``.

CURRENT_TIME
^^^^^^^^^^^^

.. code-block:: sql

   CURRENT_TIME TIME(0) WITH TIME ZONE
   CURRENT_TIME(p) TIME(p) WITH TIME ZONE

Gives the time with the time zone (such as ``15:45:55+05:00``) in the time
zone of the session.

The precision is optional, and the default is ``0``. It must be an integer
from ``0`` to ``6`` (otherwise, a ``42601`` error). It sets the fraction of a
second and the type of the result.

``CURRENT_TIME`` is different from ``LOCALTIME``, which gives the same time,
but without the time zone.

**Compatibility**

- **SQL standard:** F411 (time zone specification).
- **Other databases:**

  - PostgreSQL: ``CURRENT_TIME``.
  - MySQL (also ``CURTIME()``) and SQLite: ``CURRENT_TIME``, but without a time
    zone. The SQLite time is a string in UTC.
  - SQL Server: ``CAST(SYSDATETIMEOFFSET() AS TIME)``, but without a time
    zone.
  - Oracle has no ``TIME`` type.

CURRENT_TIMESTAMP
^^^^^^^^^^^^^^^^^

.. code-block:: sql

   CURRENT_TIMESTAMP TIMESTAMP(6) WITH TIME ZONE
   CURRENT_TIMESTAMP(p) TIMESTAMP(p) WITH TIME ZONE

Gives the date and time with the time zone (such as
``2022-03-24 15:45:55.123456+05:00``) in the time zone of the session.

The precision is optional, and the default is ``6``. It must be an integer
from ``0`` to ``6`` (otherwise, a ``42601`` error). It sets the fraction of a
second and the type of the result.

``CURRENT_TIMESTAMP`` can be the ``DEFAULT`` of a column (see
:doc:`create-table`).

``CURRENT_TIMESTAMP`` is different from ``LOCALTIMESTAMP``, which gives the
same date and time, but without the time zone.

**Compatibility**

- **SQL standard:** F411 (time zone specification).
- **Other databases:**

  - PostgreSQL and Oracle: ``CURRENT_TIMESTAMP``. In PostgreSQL, it is the
    time that the transaction started, not the statement.
  - MySQL, SQL Server and SQLite: ``CURRENT_TIMESTAMP``, but without a time
    zone. The SQLite timestamp is a string in UTC. SQL Server has
    ``SYSDATETIMEOFFSET()`` for the time zone.

DATE_TRUNC
^^^^^^^^^^

.. code-block:: sql

   DATE_TRUNC(field CHARACTER VARYING, source DATE) DATE
   DATE_TRUNC(field CHARACTER VARYING, source TIME(p)) TIME(p)
   DATE_TRUNC(field CHARACTER VARYING, source TIMESTAMP(p)) TIMESTAMP(p)

Rounds a date, time or timestamp (with or without a time zone) down to the
start of a unit. Each smaller field gets its lowest value. The result has the
same type as the source, with its precision and time zone.

The field is a character string, in uppercase or lowercase. It must be a
constant (usually a literal), so that vsql can examine it when it compiles the
statement. The fields are:

.. list-table::
  :header-rows: 1

  * - Field
    - Source
    - Start of the unit

  * - ``'microseconds'``, ``'milliseconds'``, ``'second'``, ``'minute'``,
      ``'hour'``
    - ``TIME`` or ``TIMESTAMP``
    - The start of the second, minute or hour.

  * - ``'day'``
    - ``DATE`` or ``TIMESTAMP``
    - Midnight.

  * - ``'week'``
    - ``DATE`` or ``TIMESTAMP``
    - The Monday of the ISO 8601 week (the same as ``EXTRACT(WEEK ...)``). It
      can be in the month or year before.

  * - ``'month'``, ``'quarter'``, ``'year'``
    - ``DATE`` or ``TIMESTAMP``
    - The first day. A quarter starts on January 1, April 1, July 1 or
      October 1.

  * - ``'decade'``
    - ``DATE`` or ``TIMESTAMP``
    - The start of the year that 10 divides (``2020-01-01`` for 2026). There
      is no year 0. Thus, the years 1 to 9 have no decade (a ``22008``
      error, datetime field overflow).

  * - ``'century'``, ``'millennium'``
    - ``DATE`` or ``TIMESTAMP``
    - A year that ends in 1, the same as ``EXTRACT(CENTURY ...)``. Thus,
      ``2000`` is in the century that starts in ``1901``.

A field that the source does not have (such as ``'hour'`` of a ``DATE``) is a
``42804`` error. A field that is not in the table is a ``42601`` error. If the
field is smaller than the precision of the source, the result is the source. A
NULL source gives NULL, and a NULL field is an error.

**Examples**

.. code-block:: sql

  VALUES DATE_TRUNC('month', TIMESTAMP '2026-11-17 14:35:21.5');
  -- COL1: 2026-11-01T00:00:00.0

  VALUES DATE_TRUNC('hour', TIMESTAMP '2026-11-17 14:35:21.5');
  -- COL1: 2026-11-17T14:00:00.0

  VALUES DATE_TRUNC('week', DATE '2026-11-17');
  -- COL1: 2026-11-16

  VALUES DATE_TRUNC('quarter', DATE '2026-11-17');
  -- COL1: 2026-10-01

It is the usual function to put rows into groups by a period, or to filter a
range:

.. code-block:: sql

  SELECT first_day, COUNT(*)
  FROM (SELECT DATE_TRUNC('month', created_at) AS first_day FROM orders) AS t
  GROUP BY first_day
  ORDER BY first_day;

  SELECT * FROM orders
  WHERE created_at >= DATE_TRUNC('month', CURRENT_TIMESTAMP);

**Pitfalls**

Many databases have ``DATE_TRUNC``, but the details are different:

- **The first day of the week** is always a Monday (ISO 8601), as in
  PostgreSQL. Snowflake (``WEEK_START``), BigQuery (``WEEK(SUNDAY)``) and SQL
  Server (``DATEFIRST``) can start a week on a different day. Thus,
  ``'week'`` can be a different date there. This gives a week that starts on a
  Sunday:

  .. code-block:: sql

    VALUES DATE_TRUNC('week', DATE '2026-11-17' + INTERVAL '1' DAY) - INTERVAL '1' DAY;
    -- COL1: 2026-11-15

- **Time zones.** vsql truncates a value ``WITH TIME ZONE`` in its own time
  zone, and the result keeps that time zone. Thus,
  ``DATE_TRUNC('day', TIMESTAMP '2026-11-17 01:30:00+11:00')`` is
  ``2026-11-17T00:00:00+1100``. PostgreSQL truncates in the time zone of the
  session. Thus, the same query can put rows into different groups in different
  sessions. In vsql, two values for the same instant with different time zones
  can truncate to different days. To put them into groups, first change them
  to one time zone (with ``AT TIME ZONE``).
- **Daylight saving time.** vsql time zones are fixed offsets. Thus, a
  truncated value always exists and has only one meaning. With named time
  zones, local midnight can be in an hour that the clock skips or repeats.
- **The result type.** In PostgreSQL, ``date_trunc('month', d)`` of a ``date``
  is a timestamp. Thus, code from PostgreSQL that needs that type can need a
  ``CAST``. In vsql, it stays a ``DATE``.
- **Century and millennium boundaries** are in a year that ends in 1. Thus,
  ``DATE_TRUNC('century', DATE '2000-06-01')`` is ``1901-01-01``, not
  ``2000-01-01``.
- **It rounds down,** never to the nearest unit. Thus, ``14:59`` truncated to
  the hour is ``14:00``.

**Compatibility**

- **SQL standard:** not standard. You can make it from the fields, such as
  ``MAKE_DATE(EXTRACT(YEAR FROM d), EXTRACT(MONTH FROM d), 1)``.
- **vsql:** ``DATE_TRUNC`` is ``V402-20`` (see :doc:`sql-flagging`).
- **Other databases:**

  - PostgreSQL, Snowflake, DuckDB and Redshift: ``date_trunc``, which changes
    a ``date`` into a timestamp. PostgreSQL has no ``time`` version.
  - SQL Server 2022: ``DATETRUNC(month, d)``.
  - BigQuery: ``DATE_TRUNC`` and ``TIMESTAMP_TRUNC``.
  - Oracle: ``TRUNC(d, 'MM')``.
  - MySQL: ``DATE_FORMAT(d, '%Y-%m-01')``, as a string.
  - SQLite: ``date(d, 'start of month')``, as a string.
  - ClickHouse: ``toStartOfMonth`` and the related functions.

EXTRACT
^^^^^^^

.. code-block:: sql

   EXTRACT(YEAR FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(MONTH FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(DAY FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(HOUR FROM TIME or TIMESTAMP) INTEGER
   EXTRACT(MINUTE FROM TIME or TIMESTAMP) INTEGER
   EXTRACT(SECOND FROM TIME(p) or TIMESTAMP(p)) NUMERIC(p + 2, p)
   EXTRACT(TIMEZONE_HOUR FROM TIME or TIMESTAMP WITH TIME ZONE) INTEGER
   EXTRACT(TIMEZONE_MINUTE FROM TIME or TIMESTAMP WITH TIME ZONE) INTEGER
   EXTRACT(DOW FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(ISODOW FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(DOY FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(WEEK FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(ISOYEAR FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(QUARTER FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(EPOCH FROM DATE or TIMESTAMP(p)) NUMERIC(p + 12, p)
   EXTRACT(JULIAN FROM DATE) NUMERIC(7)
   EXTRACT(JULIAN FROM TIMESTAMP) NUMERIC(19, 12)
   EXTRACT(CENTURY FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(DECADE FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(MILLENNIUM FROM DATE or TIMESTAMP) INTEGER
   EXTRACT(MILLISECONDS FROM TIME(p) or TIMESTAMP(p)) NUMERIC(5 + s, s)
   EXTRACT(MICROSECONDS FROM TIME or TIMESTAMP) INTEGER
   EXTRACT(TIMEZONE FROM TIME or TIMESTAMP WITH TIME ZONE) INTEGER

Returns one field of a date, time or timestamp, with or without a time zone.
The type must have the field: a ``DATE`` has no ``HOUR``, and only a value
``WITH TIME ZONE`` has ``TIMEZONE_HOUR`` and ``TIMEZONE_MINUTE``. Otherwise, it
is a ``42804`` error. The fields of a value with a time zone are its local date
and time, not UTC.

``SECOND`` keeps the fraction of a second. Thus, its scale is the precision of
the value. The time zone fields have the sign of the time zone. Thus,
``-05:30`` is ``-5`` hours and ``-30`` minutes.

.. code-block:: sql

  VALUES EXTRACT(YEAR FROM DATE '2022-03-24');
  -- COL1: 2022

  VALUES EXTRACT(SECOND FROM TIMESTAMP '2022-03-24 15:45:55.120');
  -- COL1: 55.120

  VALUES EXTRACT(TIMEZONE_HOUR FROM TIME '15:45:55-05:30');
  -- COL1: -5

The SQL standard does not have these fields. They have the same meaning as in
PostgreSQL:

.. list-table::
  :header-rows: 1

  * - Field
    - Value

  * - ``DOW``
    - The day of the week, from ``0`` (Sunday) to ``6`` (Saturday).

  * - ``ISODOW``
    - The ISO 8601 day of the week, from ``1`` (Monday) to ``7`` (Sunday).

  * - ``DOY``
    - The day of the year, from ``1`` to ``366``.

  * - ``WEEK``
    - The ISO 8601 week, from ``1`` to ``53``. A week starts on a Monday. It
      is in the year of its Thursday. Thus, ``2027-01-01`` is in week 53 of
      2026.

  * - ``ISOYEAR``
    - The ISO 8601 year of ``WEEK``. For some days at the start or end of a
      year, it is the year before or after.

  * - ``QUARTER``
    - The quarter of the year, from ``1`` to ``4``.

  * - ``EPOCH``
    - The seconds since ``1970-01-01 00:00:00`` UTC, with the fraction of a
      second. vsql uses UTC for a ``DATE``, or for a ``TIMESTAMP`` without a
      time zone.

  * - ``JULIAN``
    - The Julian Day Number. For a ``TIMESTAMP``, it adds the fraction of the
      day after local midnight (cut to 12 decimal places). Thus,
      ``2026-11-17 00:00:00`` is ``2461362`` and noon is ``2461362.5``. This
      is not the astronomical Julian date, which starts at noon UTC. That
      value is 0.5 less, like ``julianday`` of SQLite.

  * - ``CENTURY``
    - The century. The years 1 to 100 are the first century. Thus, ``2000`` is
      in the 20th century and ``2001`` starts the 21st.

  * - ``DECADE``
    - The year divided by 10. Thus, ``2026`` is ``202``.

  * - ``MILLENNIUM``
    - The millennium. The years 1 to 1000 are the first. Thus, ``2001`` starts
      the 3rd.

  * - ``MILLISECONDS``
    - The **whole** ``SECOND`` field (not only its fraction) times 1000. Thus,
      ``12:30:12.5`` is ``12500``. It is a ``NUMERIC``. Its scale ``s`` is
      ``p - 3`` (or ``0``), for the digits of the precision after the first 3.
      Thus, ``12:30:12.123456`` is ``12123.456``.

  * - ``MICROSECONDS``
    - The whole ``SECOND`` field times 1000000. Thus, ``12:30:12.5`` is
      ``12500000``.

  * - ``TIMEZONE``
    - The time zone in seconds, with its sign. Thus, ``+10:30`` is ``37800``.
      Like ``TIMEZONE_HOUR``, it is only for a value ``WITH TIME ZONE``.

These fields are not keywords. When vsql compiles the statement, a different
name is a ``42601`` error.

.. code-block:: sql

  VALUES EXTRACT(DOW FROM DATE '2026-11-15');
  -- COL1: 0

  VALUES EXTRACT(WEEK FROM DATE '2027-01-01');
  -- COL1: 53

  VALUES EXTRACT(JULIAN FROM TIMESTAMP '2026-11-17 12:00:00');
  -- COL1: 2461362.500000000000

  VALUES EXTRACT(CENTURY FROM DATE '2000-06-01');
  -- COL1: 20

  VALUES EXTRACT(MILLISECONDS FROM TIME '12:30:12.5');
  -- COL1: 12500

  VALUES EXTRACT(TIMEZONE FROM TIME '12:00:00+10:30');
  -- COL1: 37800

The source can also be an ``INTERVAL`` with that field (only ``YEAR``,
``MONTH``, ``DAY``, ``HOUR``, ``MINUTE`` and ``SECOND``). The first field of the
interval is its whole number (``EXTRACT(HOUR FROM INTERVAL '25' HOUR)`` is 25).
The result has the sign of the interval.

**Compatibility**

- **SQL standard:** F052 (intervals and datetime arithmetic), and F411 (time
  zone specification) for ``TIMEZONE_HOUR``, ``TIMEZONE_MINUTE`` and
  ``TIMEZONE``.
- **vsql:** ``DOW``, ``ISODOW``, ``DOY``, ``WEEK``, ``ISOYEAR``, ``QUARTER``
  and ``EPOCH`` are ``V402-02`` to ``V402-08``. ``JULIAN``, ``CENTURY``,
  ``DECADE``, ``MILLENNIUM``, ``MILLISECONDS``, ``MICROSECONDS`` and
  ``TIMEZONE`` are ``V402-13`` to ``V402-19`` (see :doc:`sql-flagging`).
- **Other databases:**

  - PostgreSQL, MySQL and Oracle: ``EXTRACT``. PostgreSQL returns a
    ``NUMERIC`` for each field. MySQL does not keep the fraction of
    ``SECOND``.
  - SQL Server: ``DATEPART(year, d)``.
  - SQLite: ``STRFTIME('%Y', d)``, as a string.

LAST_DAY
^^^^^^^^

.. code-block:: sql

   LAST_DAY(source DATE) DATE
   LAST_DAY(source TIMESTAMP(p)) DATE

Returns the last day of the month of a date or timestamp (with or without a time
zone), as a ``DATE``. A value ``WITH TIME ZONE`` uses the date in its own time
zone, the same as a ``CAST`` to ``DATE``. A NULL source gives NULL.

``LAST_DAY`` is a vsql extension flagged by ``V402-22`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES LAST_DAY(DATE '2024-02-10');
  -- COL1: 2024-02-29

  VALUES LAST_DAY(TIMESTAMP '2026-11-17 14:35:21');
  -- COL1: 2026-11-30

For the last day of the month before, or of a month after, start from the
first day of the month. A day that is not in each month (such as the 31st)
plus a month is an error:

.. code-block:: sql

  VALUES LAST_DAY(DATE_TRUNC('month', DATE '2026-01-31') + INTERVAL '1' MONTH);
  -- COL1: 2026-02-28

  VALUES DATE_TRUNC('month', DATE '2026-11-17') - INTERVAL '1' DAY;
  -- COL1: 2026-10-31

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - MySQL, MariaDB, DuckDB and Snowflake: ``LAST_DAY``.
  - Oracle: ``LAST_DAY``, which keeps the time of a ``DATE`` (an Oracle
    ``DATE`` has a time).
  - SQL Server and spreadsheets: ``EOMONTH(d)``, which can also add a number of
    months.
  - PostgreSQL: ``(date_trunc('month', d) + interval '1 month' - interval '1
    day')::date``.

LOCALTIME
^^^^^^^^^

.. code-block:: sql

   LOCALTIME TIME(0) WITHOUT TIME ZONE
   LOCALTIME(p) TIME(p) WITHOUT TIME ZONE

Gives the time without the time zone (such as ``15:45:55``) in the time zone
of the session.

The precision is optional, and the default is ``0``. It must be an integer
from ``0`` to ``6`` (otherwise, a ``42601`` error). It sets the fraction of a
second and the type of the result.

``LOCALTIME`` is different from ``CURRENT_TIME``, which gives the same time,
but with the time zone.

**Compatibility**

- **SQL standard:** Core SQL (F051-07).
- **Other databases:**

  - PostgreSQL: ``LOCALTIME``.
  - MySQL: ``CURRENT_TIME`` (``LOCALTIME`` is the date and time).
  - SQL Server: ``CAST(SYSDATETIME() AS TIME)``.
  - SQLite: ``TIME('now', 'localtime')``.
  - Oracle has no ``TIME`` type.

LOCALTIMESTAMP
^^^^^^^^^^^^^^

.. code-block:: sql

   LOCALTIMESTAMP TIMESTAMP(6) WITHOUT TIME ZONE
   LOCALTIMESTAMP(p) TIMESTAMP(p) WITHOUT TIME ZONE

Gives the date and time without the time zone (such as
``2022-03-24 15:45:55.123456``) in the time zone of the session.

The precision is optional, and the default is ``6``. It must be an integer
from ``0`` to ``6`` (otherwise, a ``42601`` error). It sets the fraction of a
second and the type of the result.

``LOCALTIMESTAMP`` is different from ``CURRENT_TIMESTAMP``, which gives the
same date and time, but with the time zone.

**Compatibility**

- **SQL standard:** Core SQL (F051-08).
- **Other databases:**

  - PostgreSQL, MySQL and Oracle: ``LOCALTIMESTAMP``.
  - SQL Server: ``SYSDATETIME()``.
  - SQLite: ``DATETIME('now', 'localtime')``.

MAKE_DATE
^^^^^^^^^

.. code-block:: sql

   MAKE_DATE(years BIGINT, months BIGINT, days BIGINT) DATE

Makes a ``DATE`` from its year, month and day. Each one is an integer
(``SMALLINT``, ``INTEGER`` or ``BIGINT``). A different number is a ``42883``
error.

Each field must be correct alone: the year from 1 to 9999, the month from 1
to 12, and a day of that month (February 29 only in a leap year). Otherwise, it
is a ``22007`` error (invalid datetime format), the same as a ``CAST`` of a
string that is not a correct date. A field out of range never goes into the
next unit, as in the ``DATE`` function of a spreadsheet. Thus,
``MAKE_DATE(2024, 13, 1)`` is an error, not January 2025.

``MAKE_DATE`` is a vsql extension flagged by ``V402-09`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES MAKE_DATE(2024, 2, 29);
  -- COL1: 2024-02-29

  VALUES MAKE_DATE(2023, 2, 29);
  -- error 22007: invalid datetime format

**Compatibility**

- **SQL standard:** not standard. ``CAST`` a string, such as
  ``CAST('2024-02-29' AS DATE)``.
- **Other databases:**

  - PostgreSQL: ``MAKE_DATE``. A negative year is BC.
  - MySQL: ``STR_TO_DATE(CONCAT_WS('-', y, m, d), '%Y-%m-%d')``
    (``MAKEDATE`` takes the day of the year).
  - SQL Server: ``DATEFROMPARTS``.
  - SQLite: ``DATE(PRINTF('%04d-%02d-%02d', y, m, d))``.
  - Oracle: ``TO_DATE``, which also has a time.

MAKE_INTERVAL
^^^^^^^^^^^^^

.. code-block:: sql

   MAKE_INTERVAL([years BIGINT [, months BIGINT [, weeks BIGINT [, days BIGINT
                 [, hours BIGINT [, mins BIGINT [, secs NUMERIC]]]]]]]) INTERVAL

Makes an interval from numbers (usually columns), without a string literal or
a multiplication. An argument that is not there is ``0``. Thus, you can
leave out the arguments at the end.

The arguments are integers (``SMALLINT``,
``INTEGER`` or ``BIGINT``), but ``secs`` can have a fraction. It is an exact
number or a ``DOUBLE PRECISION``, and vsql truncates the digits after
microseconds. ``weeks`` is 7 days. The values can be negative, and you can mix
negative and positive values. If an argument is NULL, the result is NULL.

The SQL standard (and vsql) has two types of interval that you cannot mix: a
year-month interval and a day-time interval (see :doc:`dates-times`). The type
of the result depends on the arguments that you give. An argument that is a
constant ``0`` is not given:

.. list-table::
  :header-rows: 1

  * - Arguments
    - Type of the result

  * - Only ``years`` or ``months``
    - ``INTERVAL YEAR(8) TO MONTH``

  * - ``weeks`` or ``days``, but not a smaller unit
    - ``INTERVAL DAY(8)`` (you can add it to a ``DATE``)

  * - ``hours``, but not a smaller unit
    - ``INTERVAL DAY(8) TO HOUR``

  * - ``mins``, but not ``secs``
    - ``INTERVAL DAY(8) TO MINUTE``

  * - ``secs``, or no arguments (a zero interval)
    - ``INTERVAL DAY(8) TO SECOND(6)``

  * - ``years`` or ``months``, and a smaller unit
    - A ``42601`` error when vsql compiles the statement.

For a smaller unit, such as ``MAKE_INTERVAL(1, 0, 0, 3)``, or columns for
``months`` and ``days``, add two intervals to the date or timestamp:
``MAKE_INTERVAL(1) + MAKE_INTERVAL(0, 0, 0, 3)``.

The leading field (years or days) can have up to 8 digits. Otherwise, it is a
``22015`` error (interval field overflow). vsql shows an interval in its
normal form. Thus, ``MAKE_INTERVAL(0, 0, 0, 0, 25)`` (25 hours) shows as ``1
01`` (1 day and 1 hour), and ``MAKE_INTERVAL(0, 14)`` is ``1-02``. In vsql, a
day is always 24 hours (time zones are fixed offsets). Thus, these values are
the same.

**Examples**

.. code-block:: sql

  VALUES MAKE_INTERVAL(1, 6);
  -- COL1: 1-06

  VALUES MAKE_INTERVAL(0, 0, 2);
  -- COL1: 14

  VALUES MAKE_INTERVAL(0, 0, 0, 3, 4, 5, 6.5);
  -- COL1: 3 04:05:06.500000

  VALUES DATE '2026-11-17' + MAKE_INTERVAL(0, 0, 0, 3);
  -- COL1: 2026-11-20

  VALUES MAKE_INTERVAL(1, 0, 0, 3);
  -- error 42601: syntax error: MAKE_INTERVAL can't have both years or months and a smaller unit, add two intervals instead

It is the same as an interval times a number, such as ``n * INTERVAL '1' DAY``
for ``MAKE_INTERVAL(0, 0, 0, n)``, which is standard SQL. ``MAKE_INTERVAL`` is
shorter when there are many units, such as
``MAKE_INTERVAL(0, 0, 0, d, h, m)`` for
``d * INTERVAL '1' DAY + h * INTERVAL '1' HOUR + m * INTERVAL '1' MINUTE``.

**Compatibility**

- **SQL standard:** not standard. Multiply an interval literal, such as
  ``n * INTERVAL '1' DAY``, or ``CAST`` a number to an interval with one
  field, such as ``CAST(n AS INTERVAL DAY)``.
- **vsql:** ``MAKE_INTERVAL`` is ``V402-21`` (see :doc:`sql-flagging`).
- **Other databases:**

  - PostgreSQL: ``make_interval``, which returns its one ``interval`` type.
    Thus, it can have years and days together. It keeps the hours and days
    separate (25 hours is not a day there, because of daylight saving time).
    Usually, you call it with named arguments (``make_interval(days => 3)``).
    vsql does not have named arguments.
  - MySQL: ``INTERVAL n DAY``, only in date arithmetic.
  - SQL Server: ``DATEADD(day, n, d)``.
  - SQLite: ``date(d, '+' || n || ' days')``.

MAKE_TIME
^^^^^^^^^

.. code-block:: sql

   MAKE_TIME(hours BIGINT, minutes BIGINT, seconds NUMERIC) TIME(6) WITHOUT TIME ZONE
   MAKE_TIME(hours BIGINT, minutes BIGINT, seconds DOUBLE PRECISION) TIME(6) WITHOUT TIME ZONE

Makes a ``TIME(6) WITHOUT TIME ZONE`` from its hour, minute and second. The
hour and minute are integers. The second is a number, and it can have a
fraction. vsql truncates the digits of the fraction after 6 digits (it does not
round them), the same as a ``CAST`` to ``TIME(6)``. Thus,
``MAKE_TIME(1, 2, 3.0000009)`` is ``01:02:03.000000``.

The hour must be from 0 to 23, and the minute from 0 to 59. The second must be
at least 0 and less than 60. Otherwise, it is a ``22007`` error. A field never
goes into the next unit.

But, like a ``TIME`` literal, vsql accepts a leap
second (from 60 to less than 62). vsql cannot keep a leap second. Thus, it
becomes the next minute, the same as ``TIME '23:59:60'`` (``00:00:00``).

``MAKE_TIME`` is a vsql extension flagged by ``V402-10`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES MAKE_TIME(12, 34, 56.789);
  -- COL1: 12:34:56.789000

  VALUES MAKE_TIME(24, 0, 0);
  -- error 22007: invalid datetime format

**Compatibility**

- **SQL standard:** not standard. ``CAST`` a string, such as
  ``CAST('12:34:56.789' AS TIME(6))``.
- **Other databases:**

  - PostgreSQL: ``MAKE_TIME``. PostgreSQL accepts ``24:00:00``.
  - MySQL: ``MAKETIME``, which accepts hours after 23.
  - SQL Server: ``TIMEFROMPARTS``.
  - SQLite: ``TIME(PRINTF('%02d:%02d:%02d', h, m, s))``.
  - Oracle has no ``TIME`` type.

MAKE_TIMESTAMP
^^^^^^^^^^^^^^

.. code-block:: sql

   MAKE_TIMESTAMP(years BIGINT, months BIGINT, days BIGINT, hours BIGINT, minutes BIGINT, seconds NUMERIC) TIMESTAMP(6) WITHOUT TIME ZONE
   MAKE_TIMESTAMP(years BIGINT, months BIGINT, days BIGINT, hours BIGINT, minutes BIGINT, seconds DOUBLE PRECISION) TIMESTAMP(6) WITHOUT TIME ZONE

Makes a ``TIMESTAMP(6) WITHOUT TIME ZONE`` from its fields. The date fields
are the same as in ``MAKE_DATE``. The time fields are the same as in
``MAKE_TIME``, with the leap second. A leap second can go into the next day,
but not after 9999-12-31 (a ``22007`` error).

``MAKE_TIMESTAMP`` is a vsql extension flagged by ``V402-11`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES MAKE_TIMESTAMP(2024, 2, 29, 12, 34, 56.5e0);
  -- COL1: 2024-02-29T12:34:56.500000

  VALUES MAKE_TIMESTAMP(2016, 12, 31, 23, 59, 60);
  -- COL1: 2017-01-01T00:00:00.000000

**Compatibility**

- **SQL standard:** not standard. ``CAST`` a string, such as
  ``CAST('2024-02-29 12:34:56.5' AS TIMESTAMP(6))``.
- **Other databases:**

  - PostgreSQL: ``MAKE_TIMESTAMP``.
  - MySQL: ``TIMESTAMP(MAKEDATE(y, 1) + INTERVAL m - 1 MONTH + INTERVAL d - 1
    DAY, MAKETIME(h, mi, s))``.
  - SQL Server: ``DATETIME2FROMPARTS``.
  - SQLite: ``DATETIME(PRINTF('%04d-%02d-%02d %02d:%02d:%02d', y, m, d, h, mi, s))``.
  - Oracle: ``TO_TIMESTAMP``.

MAKE_TIMESTAMPTZ
^^^^^^^^^^^^^^^^

.. code-block:: sql

   MAKE_TIMESTAMPTZ(years BIGINT, months BIGINT, days BIGINT, hours BIGINT, minutes BIGINT, seconds NUMERIC) TIMESTAMP(6) WITH TIME ZONE
   MAKE_TIMESTAMPTZ(years BIGINT, months BIGINT, days BIGINT, hours BIGINT, minutes BIGINT, seconds NUMERIC, time_zone VARCHAR) TIMESTAMP(6) WITH TIME ZONE

(and the same with a ``DOUBLE PRECISION`` second).

Makes a ``TIMESTAMP(6) WITH TIME ZONE`` from its fields, with the same rules
as ``MAKE_TIMESTAMP``. The fields are the local time in the time zone. The
time zone is the time zone of the session, or the ``time_zone`` string.

The ``time_zone`` string is an offset from UTC, as in a ``TIMESTAMP`` literal. It is a sign, the
hours (two digits), a colon and the minutes (two digits), from ``-14:00`` to
``+14:00`` (such as ``'+05:30'``). A different string is a ``22007`` error.
vsql does not have named time zones (such as ``'America/New_York'`` in
PostgreSQL).

Without a time zone, the result depends on the time zone of the session. Thus,
it is not deterministic, and a ``CHECK`` constraint cannot use it (a ``42601``
error).

``MAKE_TIMESTAMPTZ`` is a vsql extension flagged by ``V402-12`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES MAKE_TIMESTAMPTZ(2024, 6, 30, 12, 34, 56, '-08:00');
  -- COL1: 2024-06-30T12:34:56.000000-0800

  VALUES MAKE_TIMESTAMPTZ(2024, 6, 30, 12, 34, 56, '+14:01');
  -- error 22007: invalid datetime format

**Compatibility**

- **SQL standard:** not standard. ``CAST`` a string, such as
  ``CAST('2024-06-30 12:34:56-08:00' AS TIMESTAMP(6) WITH TIME ZONE)``.
- **Other databases:**

  - PostgreSQL: ``MAKE_TIMESTAMPTZ``, which also accepts a named time zone.
  - SQL Server: ``DATETIMEOFFSETFROMPARTS``.
  - Oracle: ``TO_TIMESTAMP_TZ``.
  - MySQL and SQLite have no type with a time zone.

NOW
^^^

.. code-block:: sql

   NOW() TIMESTAMP(6) WITH TIME ZONE

Returns the time now. It reads the clock each time that you call it. It does
not have a precision (``NOW(3)`` is a ``42883`` error). Use
``CAST(NOW() AS TIMESTAMP(3) WITH TIME ZONE)``.

This is different from ``CURRENT_TIMESTAMP``, which is the time that the
statement started. ``CURRENT_TIMESTAMP`` is the same in all of the statement,
also when the statement takes a long time. ``NOW()`` can be different each
time that you call it, also in the same statement:

.. code-block:: sql

   SELECT CURRENT_TIMESTAMP AS started, NOW() AS now FROM big_table;
   -- STARTED is the same for every row, NOW moves as the rows are read.

To get the real time, use ``NOW()``. For example, use it to measure the
duration of an operation, or to record when vsql processed each row. If the
statement needs one time, use ``CURRENT_TIMESTAMP``.

``NOW()`` can return a different value each time. Thus, it is not
deterministic, and a ``CHECK`` constraint cannot use it (a ``42601`` error).
Also, it is a function, not a datetime value function like
``CURRENT_TIMESTAMP``. Thus, it cannot be a ``DEFAULT`` (a syntax error). Use
``CURRENT_TIMESTAMP`` for the two.

``NOW`` is a vsql extension flagged by ``V402-01`` (see :doc:`sql-flagging`).
It is not a reserved word. Thus, it can be the name of a table or a column. You
cannot register a custom function (see :ref:`language-v:Custom Functions`) as
``now()``, because that function exists.

**Compatibility**

- **SQL standard:** not standard. The standard has no function that reads the
  clock each time that you call it. ``CURRENT_TIMESTAMP`` is portable, but it
  is the time that the statement started.
- **Other databases:**

  - PostgreSQL: ``CLOCK_TIMESTAMP()``. In PostgreSQL, ``NOW()`` is the time
    that the transaction started.
  - MySQL: ``SYSDATE(6)``, without a time zone. In MySQL, ``NOW()`` is the time
    that the statement started.
  - SQL Server: ``SYSDATETIMEOFFSET()``.
  - SQLite: ``DATETIME('now')``, a string in UTC.
  - Oracle: ``SYSTIMESTAMP``.

TO_TIMESTAMP
^^^^^^^^^^^^

.. code-block:: sql

   TO_TIMESTAMP(epoch NUMERIC) TIMESTAMP(6) WITH TIME ZONE
   TO_TIMESTAMP(epoch DOUBLE PRECISION) TIMESTAMP(6) WITH TIME ZONE

Returns the timestamp that is a number of seconds after 1970-01-01 00:00:00
UTC (a Unix epoch). The result is a ``TIMESTAMP(6) WITH TIME ZONE`` at UTC
(``+00:00``). It is the opposite of ``EXTRACT(EPOCH FROM ...)``. 

An integer of any size is an exact number of seconds. The seconds can have a fraction. vsql
keeps microseconds, and rounds down the digits after them. Thus,
``-0.0000001`` is ``1969-12-31 23:59:59.999999``. A negative number is before
1970. A NULL epoch gives NULL.

The result must be from 0001-01-01 00:00:00 to 9999-12-31 23:59:59.999999 (the
range of a ``TIMESTAMP``). Otherwise, it is a ``22008`` error. The time zone is
always UTC, not the time zone of the session. Thus, ``TO_TIMESTAMP`` is
deterministic, and a ``CHECK`` constraint can use it. For the UTC time without
a time zone, ``CAST`` the result to a ``TIMESTAMP WITHOUT TIME ZONE``. For the
time in the time zone of the session, use ``AT LOCAL``.

``TO_TIMESTAMP`` is a vsql extension flagged by ``V402-24`` (see
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES TO_TIMESTAMP(1700000000);
  -- COL1: 2023-11-14T22:13:20.000000+0000

  VALUES TO_TIMESTAMP(1700000000.25);
  -- COL1: 2023-11-14T22:13:20.250000+0000

  VALUES TO_TIMESTAMP(-86400);
  -- COL1: 1969-12-31T00:00:00.000000+0000

  VALUES TO_TIMESTAMP(1700000000123 / 1000.0);
  -- COL1: 2023-11-14T22:13:20.123000+0000

**Compatibility**

- **SQL standard:** not standard. ``TIMESTAMP '1970-01-01 00:00:00+00:00' +
  epoch * INTERVAL '1' SECOND`` works only for approximately 3 years, because
  the leading field of an interval has a maximum of 8 digits (a ``22015``
  error).
- **Other databases:**

  - PostgreSQL: ``TO_TIMESTAMP``, which also accepts infinity.
  - DuckDB: ``TO_TIMESTAMP``.
  - MySQL and MariaDB: ``FROM_UNIXTIME``, without a time zone, in the time zone
    of the session.
  - SQLite: ``DATETIME(epoch, 'unixepoch')``, a string in UTC.
  - SQL Server: ``DATEADD(second, epoch, '1970-01-01')``, for an ``int``.
  - Google Sheets: ``EPOCHTODATE``.
