.. vernacular: checked

Dates and Times
===============

.. contents::

SQL Types
---------

DATE
^^^^

A ``DATE`` holds a year-month-day value, such as ``2010-10-25``.

The literal ``DATE '2010-10-25'`` makes a ``DATE`` value.

A date must be from ``0001-01-01`` to ``9999-12-31``. The year must have four
digits, and the month and day must have two digits. The date must be valid
in the Gregorian calendar, so ``DATE '2022-02-30'`` is a syntax error.

A ``DATE`` is stored as 8 bytes.

TIME(n) WITH TIME ZONE
^^^^^^^^^^^^^^^^^^^^^^

Holds a time as hour-minute-second-time zone (without a date), for example:
``15:12:47+05:30``.

The hours, minutes and seconds must have two digits each. The seconds can be
``60`` or ``61`` for leap seconds, but these go into the next minute (thus,
``TIME '23:59:60'`` is ``00:00:00``). The time zone must be from ``-14:00`` to
``+14:00``. (The SQL standard lets each database choose the range, if it
includes ``-12:00`` to ``+14:00``.)

The ``(n)`` is the number of digits of the fractions of a second. It must be
from 0 (whole seconds) to 6 (microseconds). If there is no ``(n)``, it is 0.

The literal ``TIME 'VALUE'`` makes a ``TIME(n) WITH TIME ZONE`` value. The
``VALUE`` sets the precision, and if the time has a time zone. For example:

.. list-table::
  :header-rows: 1

  * - Expr
    - Type

  * - ``TIME '15:12:47'``
    - ``TIME(0) WITHOUT TIME ZONE``

  * - ``TIME '15:12:47.123'``
    - ``TIME(3) WITHOUT TIME ZONE``

  * - ``TIME '15:12:47+05:30'``
    - ``TIME(0) WITH TIME ZONE``

  * - ``TIME '15:12:47.000000+05:30'``
    - ``TIME(6) WITH TIME ZONE``

A ``TIME WITH TIME ZONE`` (with any precision) is stored as 10 bytes.

``TIMETZ(n)`` is an alias for ``TIME(n) WITH TIME ZONE``, as in PostgreSQL. It is
a vsql extension (see :doc:`sql-flagging-v7xx`).

TIME(n) WITHOUT TIME ZONE
^^^^^^^^^^^^^^^^^^^^^^^^^

This is the same as ``TIME(n) WITH TIME ZONE``, but there is no time zone.

A ``TIME WITHOUT TIME ZONE`` (with any precision) is stored as 8 bytes.

TIMESTAMP(n) WITH TIME ZONE
^^^^^^^^^^^^^^^^^^^^^^^^^^^

Holds a timestamp as year-month-day-hour-minute-second-timezone, for example:
``2010-10-25 15:12:47+05:30``.

The ``(n)`` is the number of digits of the fractions of a second. It must be
from 0 (whole seconds) to 6 (microseconds). If there is no ``(n)``, it is 6.
This is different from ``TIME``, which is 0 by default.

The literal ``TIMESTAMP 'VALUE'`` makes a ``TIMESTAMP(n) WITH TIME ZONE``
value. The ``VALUE`` sets the precision, and if the timestamp has a time zone.
For example:

.. list-table::
  :header-rows: 1

  * - Expr
    - Type

  * - ``TIMESTAMP '2010-10-25 15:12:47'``
    - ``TIMESTAMP(0) WITHOUT TIME ZONE``

  * - ``TIMESTAMP '2010-10-25 15:12:47.123'``
    - ``TIMESTAMP(3) WITHOUT TIME ZONE``

  * - ``TIMESTAMP '2010-10-25 15:12:47+05:30'``
    - ``TIMESTAMP(0) WITH TIME ZONE``

  * - ``TIMESTAMP '2010-10-25 15:12:47.000000+05:30'``
    - ``TIMESTAMP(6) WITH TIME ZONE``

A ``TIMESTAMP WITH TIME ZONE`` (with any precision) is stored as 10 bytes.

``TIMESTAMPTZ(n)`` is an alias for ``TIMESTAMP(n) WITH TIME ZONE``, as in
PostgreSQL. It is a vsql extension (see :doc:`sql-flagging-v7xx`).

TIMESTAMP(n) WITHOUT TIME ZONE
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

This is the same as ``TIMESTAMP(n) WITH TIME ZONE``, but there is no time
zone.

A ``TIMESTAMP WITHOUT TIME ZONE`` (with any precision) is stored as 8 bytes.

INTERVAL
^^^^^^^^

An interval is a length of time. It has one or more fields, from the start
field to the end field, in this order: ``YEAR``, ``MONTH``, ``DAY``, ``HOUR``,
``MINUTE`` and ``SECOND``. An interval of ``YEAR`` and ``MONTH`` fields is a
year-month interval, and any other interval is a day-time interval:

.. list-table::
  :header-rows: 1

  * - Type
    - Example Literal

  * - ``INTERVAL YEAR(p)``
    - ``INTERVAL '3' YEAR``

  * - ``INTERVAL YEAR(p) TO MONTH``
    - ``INTERVAL '1-2' YEAR TO MONTH``

  * - ``INTERVAL MONTH(p)``
    - ``INTERVAL '15' MONTH``

  * - ``INTERVAL DAY(p)``
    - ``INTERVAL '3' DAY``

  * - ``INTERVAL DAY(p) TO HOUR``
    - ``INTERVAL '3 04' DAY TO HOUR``

  * - ``INTERVAL DAY(p) TO MINUTE``
    - ``INTERVAL '3 04:05' DAY TO MINUTE``

  * - ``INTERVAL DAY(p) TO SECOND(f)``
    - ``INTERVAL '3 04:05:06.5' DAY TO SECOND``

  * - ``INTERVAL HOUR(p)``
    - ``INTERVAL '4' HOUR``

  * - ``INTERVAL HOUR(p) TO MINUTE``
    - ``INTERVAL '4:05' HOUR TO MINUTE``

  * - ``INTERVAL HOUR(p) TO SECOND(f)``
    - ``INTERVAL '4:05:06' HOUR TO SECOND``

  * - ``INTERVAL MINUTE(p)``
    - ``INTERVAL '5' MINUTE``

  * - ``INTERVAL MINUTE(p) TO SECOND(f)``
    - ``INTERVAL '5:06.123' MINUTE TO SECOND``

  * - ``INTERVAL SECOND(p, f)``
    - ``INTERVAL '6.25' SECOND``

*p* is the number of digits of the start field, from 1 to 8 (2 if it is not
specified). Every other field has 2 digits. *f* is the number of digits after
the decimal point of the seconds, from 0 to 6 (6 if it is not specified). A
literal must have every field of its type, and nothing else. Extra digits after
the decimal point are truncated. An interval is negative with a ``-`` before or
inside the string, such as ``INTERVAL -'1-2' YEAR TO MONTH``.

An interval is stored as 8 bytes: the number of months of a year-month
interval, or the number of microseconds of a day-time interval. When a column
stores an interval, the fields after the end field of the column are removed.
If the start field has more digits than the column, it is an error
(``22015``). A column of an interval can store only an interval of the same
kind (year-month or day-time).

You can compare intervals of the same kind. ``SUM``, ``AVG``, ``MIN``,
``MAX`` and ``ABS`` accept an interval. ``EXTRACT`` returns one field of an
interval, such as ``EXTRACT(HOUR FROM INTERVAL '25' HOUR)`` (25).

You can cast an interval:

- to a different interval of the same kind
- to and from a character string (the string is the interval literal, or only
  the part in quotes)
- to and from an exact number, when the interval has one field (the number is
  the value of that field)

.. code-block:: sql

  VALUES CAST(INTERVAL '-1-02' YEAR TO MONTH AS VARCHAR(50));
  -- COL1: INTERVAL '-1-02' YEAR(2) TO MONTH

  VALUES CAST('3 04' AS INTERVAL DAY TO HOUR);
  -- COL1: 3 04

  VALUES CAST(90 AS INTERVAL MINUTE);
  -- COL1: 90

A string that is not a valid interval is a ``22006`` error.

Datetime Arithmetic
-------------------

You can add an interval to a datetime, or subtract it from a datetime. The
result has the type of the datetime. The interval can have only the fields of
the datetime. Thus, you cannot add an ``INTERVAL HOUR`` to a ``DATE`` (cast it
to a ``TIMESTAMP`` first).

A year-month interval keeps the day of the month. It is a ``22008`` error if that day does not exist (such as
``DATE '2021-01-31' + INTERVAL '1' MONTH``), or if the year is not from 1 to
9999. The hours of a ``TIME`` go back to 0 after midnight.

A datetime with a time zone keeps its time zone, and the interval is added to
its UTC time.

.. code-block:: sql

  VALUES DATE '2020-01-31' + INTERVAL '1' DAY;
  -- COL1: 2020-02-01

  VALUES TIMESTAMP '2020-01-31 10:00:00' - INTERVAL '1 02:30' DAY TO MINUTE;
  -- COL1: 2020-01-30T07:30:00

  VALUES TIME '23:00:00' + INTERVAL '2' HOUR;
  -- COL1: 01:00:00

You can add and subtract intervals of the same kind. You can multiply or
divide an interval by a number, or negate it. The result is truncated to the
last field of the interval, and it has a leading field precision of 8:

.. code-block:: sql

  VALUES INTERVAL '1' DAY + INTERVAL '2' HOUR;
  -- COL1: 1 02

  VALUES INTERVAL '1-06' YEAR TO MONTH * 3;
  -- COL1: 4-06

  VALUES INTERVAL '1' DAY / 3;
  -- COL1: 0

  VALUES -INTERVAL '1' DAY;
  -- COL1: -1

The difference of two datetimes is an interval with the fields that follow it.
The subtraction must be in parentheses. Each datetime is first changed to a
number of the last field. Thus, the difference in days between
``2020-01-01 23:00`` and ``2020-01-02 01:00`` is 1 day. A datetime with a time
zone is in the time zone of the connection first. The difference of two
``TIME`` values is less than 24 hours.

.. code-block:: sql

  VALUES (DATE '2020-03-01' - DATE '2020-02-01') DAY;
  -- COL1: 29

  VALUES (TIMESTAMP '2020-03-01 10:30:00' - TIMESTAMP '2020-02-01 00:00:00') DAY TO MINUTE;
  -- COL1: 29 10:30

  VALUES (DATE '2020-03-01' - DATE '2019-02-15') YEAR TO MONTH;
  -- COL1: 1-01

Any of the results is a ``22015`` error if it does not fit in the interval
type.

Subtracting Without Interval Fields
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

You can also write the difference of two datetimes without the interval
fields (and without the parentheses), like PostgreSQL, Oracle and DuckDB. The
types of the datetimes give the fields:

.. list-table::
  :header-rows: 1

  * - Operands
    - Result type

  * - ``DATE - DATE``
    - ``INTERVAL DAY(8)``

  * - ``TIME - TIME`` (with or without a time zone)
    - ``INTERVAL HOUR(2) TO SECOND(f)``

  * - ``TIMESTAMP - TIMESTAMP`` (with or without a time zone)
    - ``INTERVAL DAY(8) TO SECOND(f)``

*f* is the larger fractional seconds precision of the two datetimes.
``DAY(8)`` is sufficient for any two dates, and ``HOUR(2)`` for any two times.
Only the type is different from a subtraction with the fields. Thus, the result
is a usual interval. You can cast it, compare it, use it in ``EXTRACT`` and use
it in interval arithmetic:

.. code-block:: sql

  VALUES DATE '2026-11-17' - DATE '2026-01-01';
  -- COL1: 320

  VALUES TIME '08:00:00' - TIME '09:15:30';
  -- COL1: -1:15:30

  VALUES TIMESTAMP '2026-11-17 14:30:00' - TIMESTAMP '2026-11-16 12:00:00';
  -- COL1: 1 02:30:00

  VALUES CAST(DATE '2026-11-17' - DATE '2026-01-01' AS INTEGER);
  -- COL1: 320

The result is never a year-month interval, because it counts calendar months,
which is a different calculation. ``(a - b) YEAR TO MONTH`` still needs its fields.

A subtraction without the interval fields is not in the SQL standard. Thus,
the SQL flagger shows ``V305-01`` (``DATE``), ``V305-02`` (``TIME``) or
``V305-03`` (``TIMESTAMP``) for it (see :doc:`sql-flagging`). PostgreSQL returns an
``INTEGER`` number of days for ``DATE - DATE``, and vsql returns an
``INTERVAL DAY`` (cast it to an ``INTEGER`` for the number of days).

Days, Leap Days and Time Zones
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A day-time interval does not have a calendar. Thus, these can be different
from what you expect:

- **A day is always exactly 24 hours.** ``INTERVAL '1' DAY`` is 86400 seconds,
  not "one calendar day". Leap seconds are not supported, so a minute is always
  60 seconds.

- **A subtraction counts the leap days**, because it uses the real dates:

  .. code-block:: sql

    VALUES DATE '2028-03-01' - DATE '2028-02-28';
    -- COL1: 2

    VALUES DATE '2027-03-01' - DATE '2027-02-28';
    -- COL1: 1

- **Leap days and the ends of months are a problem for year-month arithmetic,
  not subtraction.** ``DATE '2028-02-29' + INTERVAL '1' YEAR`` and
  ``DATE '2026-01-31' + INTERVAL '1' MONTH`` are a ``22008`` error (datetime
  field overflow), as in the SQL standard. PostgreSQL and MySQL use the last
  day of the month instead. To do that, add the months to the first of the
  month, and then the days, up to the last day of the month:

  .. code-block:: sql

    VALUES CASE
      WHEN EXTRACT(DAY FROM DATE '2026-01-31') > EXTRACT(DAY FROM DATE '2026-01-01' + INTERVAL '2' MONTH - INTERVAL '1' DAY)
      THEN DATE '2026-01-01' + INTERVAL '2' MONTH - INTERVAL '1' DAY
      ELSE DATE '2026-01-01' + INTERVAL '1' MONTH + INTERVAL '1' DAY * (EXTRACT(DAY FROM DATE '2026-01-31') - 1)
    END;
    -- COL1: 2026-02-28

- **A TIMESTAMP WITHOUT TIME ZONE is a wall clock time.** It has no time zone.
  Thus, the difference is the difference of the wall clock times, as if every
  day has 24 hours. Across a daylight saving change, ``02:00`` to ``02:00`` the
  next day is ``1 00:00:00``, but 23 or 25 hours really went by. For the time
  that really went by, use values ``WITH TIME ZONE``.

- **The subtraction of a TIMESTAMP WITH TIME ZONE is in UTC.** Thus, the
  difference is the exact time that went by. The same instant with different
  time zones has a difference of zero:

  .. code-block:: sql

    VALUES TIMESTAMP '2026-11-17 14:30:00+05:00' - TIMESTAMP '2026-11-17 09:30:00+00:00';
    -- COL1: 0 00:00:00

- **A day added to a value WITH TIME ZONE adds exactly 24 hours and keeps its
  time zone.** A vsql time zone is a fixed offset from UTC (like the SQL
  standard), with no daylight saving rules. Thus, across a daylight saving
  change, the result still has the old offset. Its local time can be one hour
  different from "the same time tomorrow". PostgreSQL uses named time zones. It
  keeps the wall clock time for ``+ INTERVAL '1 day'``, but not for
  ``+ INTERVAL '24 hours'``.

Other databases count the difference in other ways:

.. list-table::
  :header-rows: 1

  * - Function
    - Result

  * - ``TIMEDIFF`` of MySQL
    - A ``TIME`` (up to ``838:59:59``).

  * - ``TIMESTAMPDIFF`` of MySQL, ``DATEDIFF`` of SQL Server
    - A number of units (or unit boundaries), with the arguments in the order
      ``b, a``.

  * - ``age()`` of PostgreSQL
    - Years, months and days.

A dynamic parameter that is added to a datetime is an interval:

.. list-table::
  :header-rows: 1

  * - Added to
    - Type of the parameter

  * - ``DATE``
    - ``INTERVAL YEAR TO MONTH``

  * - ``TIME``
    - ``INTERVAL HOUR TO SECOND``

  * - ``TIMESTAMP``
    - ``INTERVAL DAY TO SECOND``

A dynamic parameter with interval fields after it (such as ``? DAY``) is an
interval of that type.

Comparisons
-----------

Values with a time zone are changed to UTC, and then compared. Thus,
``TIMESTAMP '2020-01-01 10:00:00+05:00'`` is equal to
``TIMESTAMP '2020-01-01 05:00:00+00:00'``. A ``TIME`` has no date, so the
comparison uses its time of day in UTC, which can go across midnight
(``TIME '00:30:00+01:00'`` is equal to ``TIME '23:30:00+00:00'``).

A value without a time zone uses the time zone of the connection when you
compare it to a value with a time zone.

Time Zones
----------

Each connection has a time zone. At the start, it is the time zone of its
clock (the local time zone of the computer, or the one that ``Connection.now``
returns). It is the time zone of ``CURRENT_TIME`` and ``CURRENT_TIMESTAMP``.
A value without a time zone uses this time zone when you compare or cast it to
a value with a time zone. :doc:`set-time-zone` changes it, or sets it
back to the time zone of the clock.

``<expr> AT LOCAL`` puts a ``TIME`` or ``TIMESTAMP`` into the time zone of the
connection. A value with a time zone becomes the same instant in the time zone
of the connection. A value without a time zone is already in that time zone.
The result is always ``WITH TIME ZONE``, with the same precision:

.. code-block:: sql

  SET TIME ZONE INTERVAL '+05:00' HOUR TO MINUTE;
  -- msg: SET TIME ZONE

  VALUES TIMESTAMP '2022-07-04 12:00:00-03:30' AT LOCAL;
  -- COL1: 2022-07-04T20:30:00+0500

  VALUES TIME '22:30:00-03:00' AT LOCAL;
  -- COL1: 06:30:00+0500

  VALUES TIMESTAMP '2022-07-04 12:00:00' AT LOCAL;
  -- COL1: 2022-07-04T12:00:00+0500

``<expr> AT TIME ZONE <interval>`` puts a ``TIME`` or ``TIMESTAMP`` into the
time zone of an ``INTERVAL HOUR TO MINUTE`` in the same way. The interval must
be from ``-14:00`` to ``+14:00`` (otherwise it is a ``22009`` error). A value
without a time zone is taken to be in the time zone of the connection first:

.. code-block:: sql

  VALUES TIMESTAMP '2022-07-04 12:00:00+00:00' AT TIME ZONE INTERVAL '05:30' HOUR TO MINUTE;
  -- COL1: 2022-07-04T17:30:00+0530

``AT LOCAL`` or ``AT TIME ZONE`` on a ``DATE`` (or any other type) is a
``42804`` error.

Casting From Strings
--------------------

You can cast a character string to any of the date and time types. Spaces at
the start and end are ignored.

The rest must be in the same format as the
literal for that type, with or without its keyword and quotes. Otherwise, it is
a ``22007`` error (invalid datetime format). A time zone that is out of range
is a ``22009`` error (invalid time zone displacement value) instead. The
keyword must be the one for the target type. Thus, you cannot cast a ``DATE``
literal to a ``TIMESTAMP``:

.. code-block:: sql

  VALUES CAST(' 2022-06-30 ' AS DATE);
  -- COL1: 2022-06-30

  VALUES CAST('DATE ''2022-06-30''' AS DATE);
  -- COL1: 2022-06-30

  VALUES CAST('2022-06-30 12:34:56+03:00' AS TIMESTAMP(0) WITH TIME ZONE);
  -- COL1: 2022-06-30T12:34:56+0300

  VALUES CAST('2022-06-30' AS TIMESTAMP(0));
  -- error 22007: invalid datetime format

If the string has a time zone and the target type does not, the time zone is
removed (and the local time stays the same). If the target type has a time zone and the
string does not, the time zone of the connection is used.

Formatting and Parsing
----------------------

A ``CAST`` between a date or time and a character string can have a
``FORMAT``, which is a template of fields and delimiters (SQL feature T839):

.. code-block:: sql

  VALUES CAST(TIMESTAMP '2024-03-05 14:07:09' AS VARCHAR(16) FORMAT 'YYYY-MM-DD HH24:MI');
  -- COL1: 2024-03-05 14:07

  VALUES CAST('05/03/2024 2:07 P.M.' AS TIMESTAMP(0) FORMAT 'DD/MM/YYYY HH12:MI A.M.');
  -- COL1: 2024-03-05T14:07:00

.. list-table::
  :header-rows: 1

  * - Field
    - Meaning
  * - ``YYYY``, ``YYY``, ``YY``, ``Y``
    - The year, or its last 3, 2 or 1 digits.
  * - ``RRRR``, ``RR``
    - A rounded year. ``RR`` is read as the nearest year that ends with those
      digits, from 50 years before the current year to 49 after it.
  * - ``MM``
    - The month (01 to 12).
  * - ``DD``
    - The day of the month (01 to 31).
  * - ``DDD``
    - The day of the year (001 to 366).
  * - ``HH24``
    - The hour (00 to 23).
  * - ``HH``, ``HH12``
    - The hour on a 12-hour clock (01 to 12). The template must also have
      ``A.M.`` or ``P.M.``.
  * - ``A.M.``, ``P.M.``
    - ``A.M.`` before noon, or ``P.M.`` from noon (the template can have
      either one).
  * - ``MI``
    - The minute (00 to 59).
  * - ``SS``
    - The second (00 to 59).
  * - ``SSSSS``
    - The second of the day (00000 to 86399).
  * - ``FF1`` to ``FF9``
    - The fraction of a second, with 1 to 9 digits.
  * - ``TZH``
    - The hour of the time zone, with a sign (such as ``+05``).
  * - ``TZM``
    - The minute of the time zone (00 to 59).

The delimiters are ``-``, ``.``, ``/``, ``,``, ``'``, ``;``, ``:`` and a
space. Two delimiters cannot be next to each other. The fields are upper
case, and each field can be in the template only one time. There are no names
of months or days.

When a date or time is formatted, each field has its full length, with zeros
at the start. The seconds are truncated (not rounded) to the digits of ``FF1`` to
``FF9``. A ``CHAR`` is padded with spaces, and a string that is too long for
the type is a ``22001`` error.

When a string is parsed, each delimiter must match exactly. A field between
delimiters (or at the start or end) can have fewer digits, such as
``2024-3-5`` for ``YYYY-MM-DD``. A field next to a different field must have
all of its digits, such as ``20240305`` for ``YYYYMMDD``. A string that does
not match is a ``22007`` error (invalid datetime format). Spaces are not
ignored. The fields that are missing come from the current date:

- A year without all 4 digits, or no year, gets the rest from the current
  year.
- No month is the current month.
- No day is the first day of the month.
- No time is ``00:00:00``.
- No time zone is ``+00:00``.

The type sets which fields the template can have. A ``DATE`` can have only the
date fields, and a ``TIME`` only the time fields. Only a type with a time zone
can have ``TZH`` and ``TZM``. The character string type must be at least as
long as the shortest string that the template can match. Otherwise, it is a
``42601`` error.

A ``CHECK`` constraint cannot have a ``FORMAT`` that can use the current date.
This is a ``DATE`` or ``TIMESTAMP`` template without a month and day (or
``DDD``), or with a year that can have fewer than 4 digits. A ``YYYY`` between
delimiters can have fewer digits, because ``YYYY-MM-DD`` also reads
``24-03-05``. But ``YYYYMMDD`` cannot.

Current Date and Time
---------------------

``CURRENT_DATE``, ``CURRENT_TIME``, ``CURRENT_TIMESTAMP``, ``LOCALTIME``,
``LOCALTIMESTAMP`` and ``NOW()`` give the current date and time. See
:doc:`functions-date-and-time`.

Fields
------

``EXTRACT`` returns one field (``YEAR``, ``MONTH``, ``DAY``, ``HOUR``,
``MINUTE``, ``SECOND``, ``TIMEZONE_HOUR`` or ``TIMEZONE_MINUTE``) of a date,
time or timestamp, such as ``EXTRACT(YEAR FROM d)``. It also has fields that
are not in the standard: ``DOW``, ``ISODOW``, ``DOY``, ``WEEK``, ``ISOYEAR``,
``QUARTER``, ``EPOCH``, ``JULIAN``, ``CENTURY``, ``DECADE``, ``MILLENNIUM``,
``MILLISECONDS``, ``MICROSECONDS`` and ``TIMEZONE``. See :ref:`EXTRACT <functions-date-and-time:EXTRACT>`.

Building a Date or Time
-----------------------

``MAKE_DATE``, ``MAKE_TIME``, ``MAKE_TIMESTAMP`` and ``MAKE_TIMESTAMPTZ``
build a value from numbers, such as ``MAKE_DATE(2024, 2, 29)``. Each field
must be in range (a ``22007`` error otherwise). Unlike the ``DATE`` function
of a spreadsheet, they do not roll over, so ``MAKE_DATE(2024, 1, 32)`` is an
error rather than February 1. See :doc:`functions-date-and-time`.

Casting
-------

.. list-table::

  * - ↓ From / To →
    - ``DATE``
    - ``TIME(n) WITHOUT TIME ZONE``
    - ``TIME(n) WITH TIME ZONE``
    - ``TIMESTAMP(n) WITHOUT TIME ZONE``
    - ``TIMESTAMP(n) WITH TIME ZONE``

  * - ``DATE``
    - ✅
    - ❌
    - ❌
    - ✅
    - ✅

  * - ``TIME(n) WITHOUT TIME ZONE``
    - ❌
    - ✅
    - ✅
    - ✅
    - ✅

  * - ``TIME(n) WITH TIME ZONE``
    - ❌
    - ✅
    - ✅
    - ✅
    - ✅

  * - ``TIMESTAMP(n) WITHOUT TIME ZONE``
    - ✅
    - ✅
    - ✅
    - ✅
    - ✅

  * - ``TIMESTAMP(n) WITH TIME ZONE``
    - ✅
    - ✅
    - ✅
    - ✅
    - ✅

When you cast a ``TIME`` to a ``TIMESTAMP``, the date is the same as
``CURRENT_DATE``.

When you cast a ``TIME`` or ``TIMESTAMP`` to a type with fewer fractional
seconds, the value is truncated, not rounded. The same occurs when a column
(or a host parameter) with a smaller precision stores the value:

.. code-block:: sql

  VALUES CAST(TIMESTAMP '2020-01-02 23:30:00.999' AS TIMESTAMP(1));
  -- COL1: 2020-01-02T23:30:00.9

  VALUES CAST(TIME '12:34:56.789' AS TIME(2));
  -- COL1: 12:34:56.78

  CREATE TABLE events (happened TIMESTAMP(2));
  INSERT INTO events (happened) VALUES (TIMESTAMP '2020-01-02 03:04:05.129');
  SELECT * FROM events;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- HAPPENED: 2020-01-02T03:04:05.12

Because the value is truncated, it never moves into the next second (or day).
If ``23:59:59.999`` was rounded up, it would.
