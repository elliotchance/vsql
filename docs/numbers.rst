.. vernacular: checked

Numbers
=======

.. contents::

There are two categories of numbers in vsql: **approximate** and **exact**. Each
category has its own SQL types, literals and functions, and its own advantages
and disadvantages.

Arithmetic between the two categories (such as ``1.5 * 2e0``) gives an
approximate number (see Arithmetic_). You can also compare numbers of the two
categories (such as ``1.5 < 2e0``).

Approximate Numbers
-------------------

An approximate (inexact) number is stored in a 32-bit or 64-bit floating-point
type of the CPU. These values are very near to most of the numbers that we use
each day. But the value that is stored, and the value that is shown, are not
always exactly the same as the number.

Advantages and Disadvantages of Approximate Numbers
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

.. list-table::
  :header-rows: 1

  * - Advantages over exact numbers
    - Disadvantages over exact numbers

  * - They use little space (4 or 8 bytes), for a value of any size.
    - Do not compare them for equality with exact values. For example,
      ``0.1e0 + 0.2e0 = 0.3e0`` is ``FALSE``, because the sum is
      ``0.30000000000000004``. But the sum is shown as ``0.3e0`` (see
      `Literals and Formatting of Approximate Numbers`_).

  * - They can hold very large and very small values, with a fixed number of
      significant digits.
    - Many decimal numbers (such as ``0.1``) do not have an exact value, so
      they and the results of operations on them can have rounding errors.

  * - Operations (such as arithmetic) are very fast, because the CPU does them.
    - The value that is shown can be shorter than the value that is stored.

Literals and Formatting of Approximate Numbers
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A literal for an approximate number is always a ``DOUBLE PRECISION``, in
scientific notation:

.. code-block:: text

   [ + | - ] digit... { e | E } [ + | - ] digit...

Examples:

.. code-block:: sql

   VALUES 1e2, 1.23456e4, 7E-5;
   -- COL1: 100e0
   -- COL1: 12345.6e0
   -- COL1: 0.00007e0

To write a number as an approximate number, add ``e0`` to it:

.. code-block:: sql

   VALUES 1e0, -1.23456e0, 0.000123e0;
   -- COL1: 1e0
   -- COL1: -1.23456e0
   -- COL1: 0.000123e0

An approximate number is shown with **about 12 significant digits** (6 for a
``REAL``). Thus, the value that is shown is not always the full value. This
removes most rounding errors (such as ``0.30000000000000004``) from the value
that is shown, and keeps it short.

A whole number is shown without ``.0``. A very large or very small number is
shown with an exponent (such as ``1.23456789e+08``). Other numbers are shown
with ``e0`` at the end, so that the value is always in scientific notation:

.. code-block:: sql

   VALUES 100.0e0;
   -- COL1: 100e0

   VALUES 123456789e0;
   -- COL1: 1.23456789e+08

Approximate Types
^^^^^^^^^^^^^^^^^

.. list-table::
  :header-rows: 1

  * - Type
    - Range
    - Size

  * - ``REAL``
    - -3.4e+38 to 3.4e+38
    - 4 or 5 bytes [2]_

  * - ``DOUBLE PRECISION`` or ``FLOAT`` [3]_
    - -1.7e+308 to +1.7e+308
    - 8 or 9 bytes [2]_

Exact Numbers
-------------

Exact numbers keep all of the digits of a number. The ``DECIMAL`` and ``NUMERIC``
types have a *precision* (the total number of digits) and a *scale* (the number
of digits after the decimal point), written as ``NUMERIC(precision, scale)``.
For example, ``NUMERIC(5, 2)`` can hold numbers from ``-999.99`` to
``999.99``.

Advantages and Disadvantages of Exact Numbers
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

.. list-table::
  :header-rows: 1

  * - Advantages over approximate numbers
    - Disadvantages over approximate numbers

  * - The value always has the precision and scale of its type.
    - They use more space, for each digit.

  * - The precision can be any size (up to 1000 digits).
    - Operations (such as arithmetic) are much slower, because the CPU does not
      do them.

  * - The precision sets a maximum and a minimum value. A literal or an
      operation that is outside of this range is an error. The value is not
      truncated.
    - They hold only the digits of the scale. An operation removes the digits
      after them.

Literals and Formatting of Exact Numbers
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The SQL type of an exact number depends on its form and size:

.. code-block:: text

   [ + | - ] [ . ] digit...
   [ + | - ] digit... [ . [ digit... ] ]

A number that has a ``.`` is a ``NUMERIC``, also when it is a whole number,
such as ``123.``. Otherwise, it is an ``INTEGER``, or a ``BIGINT`` if it does
not fit in an ``INTEGER``. So ``100`` and ``-1000000`` are ``INTEGER``, and
``3000000000`` is a ``BIGINT``. An integer that does not fit in a ``BIGINT`` is
a ``NUMERIC`` with a scale of 0. A literal is never a ``SMALLINT``, so that
arithmetic on small literals (such as ``9000 * 8``) is not out of range.

The precision and scale of a ``NUMERIC`` literal come from the literal. Thus,
``1.0`` (a ``NUMERIC(2, 1)``) and ``1.00`` (a ``NUMERIC(3, 2)``) have the same
value but different types. ``TYPEOF``
shows the type of a literal: ``TYPEOF(1.0)`` is ``NUMERIC(2, 1)`` and
``TYPEOF(1.00)`` is ``NUMERIC(3, 2)``.

An integer can also be hexadecimal (``0x``), octal (``0o``) or binary (``0b``),
in upper or lower case, such as ``0xFF``, ``0o17`` and ``0b1010``. It has the
same type as the decimal integer with the same value. It cannot have a ``.`` or
an exponent.

You can put an underscore between the digits of a number to make it easier to
read, such as ``1_000_000``, ``3.141_592`` or ``0xFFFF_FFFF``. It cannot be at
the end, or next to another underscore.

An integer is always shown as an integer (of any size). A ``NUMERIC`` always
shows the number of digits after the decimal point that its scale gives, with
more zeros at the end if necessary.

Exact Types
^^^^^^^^^^^

An exact numeric type can hold any value in its range. A value (or the result
of an expression) that is outside of the range is a ``22003`` (numeric value
out of range) error.

.. list-table::
  :header-rows: 1

  * - Type
    - Range (inclusive)
    - Size

  * - ``SMALLINT``
    - -32768 to 32767
    - 2 or 3 bytes [2]_

  * - ``INTEGER`` or ``INT`` [1]_
    - -2147483648 to 2147483647
    - 4 or 5 bytes [2]_

  * - ``BIGINT``
    - -9223372036854775808 to 9223372036854775807
    - 8 or 9 bytes [2]_

  * - ``DECIMAL(p, s)`` or ``DEC(p, s)`` [4]_
    - Variable, described below.
    - Variable, based on the number of digits

  * - ``NUMERIC(p, s)``
    - Variable, described below.
    - Variable, based on the number of digits

DECIMAL vs NUMERIC
^^^^^^^^^^^^^^^^^^

``DECIMAL(p, s)`` and ``NUMERIC(p, s)`` are both exact numeric types with a
precision (``p``) and scale (``s``). The precision can be up to 1000. If there
is no scale, it is 0. If there is also no precision, it is 1000, so ``NUMERIC``
can hold an integer of up to 1000 digits. The result of an arithmetic operation
also cannot have more than 1000 digits. If it has more, it is a ``22003``
(numeric value out of range) error.

The scale can also be up to 1000. The scale of a result comes from the scales of
the operands (for example, a multiplication adds them together). If that scale
is more than 1000, the statement is a ``42601`` (syntax error) when it is
prepared. Unlike the precision, vsql never makes the scale smaller to fit,
because that would change the result:

.. code-block:: sql

   VALUES CAST(0.5 AS NUMERIC(1000, 500)) * CAST(0.5 AS NUMERIC(1000, 501));
   -- error 42601: syntax error: NUMERIC scale 1001 is greater than the maximum of 1000

A value always has exactly the scale of its type. Thus, after each operation,
the digits after the scale are removed (rounded towards zero). In the SQL
standard, the only difference is that a ``DECIMAL`` can have a larger precision
than its declared precision. vsql uses the declared precision for both. Thus,
``DECIMAL`` and ``NUMERIC`` give the same values, and only the name of the type
is different:

.. code-block:: sql

   VALUES CAST(2.00 AS DECIMAL(3,2)) / 3 * 3;
   -- COL1: 1.9999999999999998

Because:

1. ``CAST(2.00 AS DECIMAL(3,2))`` is ``2.00``.
2. The division by ``3`` (an ``INTEGER``) gives a ``DECIMAL(17, 16)`` (see
   below), so ``0.666...`` becomes ``0.6666666666666666``.
3. The multiplication by ``3`` gives ``1.9999999999999998``.

A cast to a larger scale does not bring back the digits that were removed:

.. code-block:: sql

   VALUES CAST(CAST(2 AS NUMERIC(3,2)) / 3 AS NUMERIC(20,18));
   -- COL1: 0.666666666666666600

Operations Between Exact Types
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

You can do arithmetic on any two exact numbers. They do not need to have the
same precision or scale. The result is a ``DECIMAL`` if either operand
is a ``DECIMAL``, otherwise it is a ``NUMERIC``. An integer is treated as a
``NUMERIC`` with a scale of 0 (``SMALLINT`` is ``NUMERIC(5)``, ``INTEGER`` is
``NUMERIC(10)`` and ``BIGINT`` is ``NUMERIC(19)``).

.. list-table::
  :header-rows: 1

  * - Operation
    - Result Type

  * - ``T(p1, s1) + T(p2, s2)``
    - ``T(MAX(p1 - s1, p2 - s2) + MAX(s1, s2) + 1, MAX(s1, s2))``

  * - ``T(p1, s1) - T(p2, s2)``
    - ``T(MAX(p1 - s1, p2 - s2) + MAX(s1, s2) + 1, MAX(s1, s2))``

  * - ``T(p1, s1) * T(p2, s2)``
    - ``T(p1 + p2, s1 + s2)``

  * - ``T(p1, s1) / T(p2, s2)``
    - ``T(p1 - s1 + s2 + s, s)``, where ``s`` is ``MAX(s1, s2, 16)``

Examples:

.. code-block:: sql

   VALUES CAST(10.24 AS DECIMAL(4,2)) + CAST(12.123 AS DECIMAL(8,3));
   -- COL1: 22.363

   VALUES CAST(10.24 AS DECIMAL(4,2)) * CAST(12.123 AS DECIMAL(8,3));
   -- COL1: 124.13952

   VALUES CAST(1 AS DECIMAL(4,2)) / CAST(3 AS DECIMAL(8,3));
   -- COL1: 0.3333333333333333

These are a ``DECIMAL(9, 3)``, a ``DECIMAL(12, 5)`` and a ``DECIMAL(21, 16)``.

The precision and scale of a division are implementation-defined in the SQL
standard. vsql keeps at least 16 digits after the decimal point (or the larger
scale of the two operands, if that is more). Thus, a division of small numbers
keeps most of the result. PostgreSQL is almost the same: it keeps at least 16
significant digits.

The result is truncated, not rounded. The integer part has
room for the largest possible quotient, which is when the divisor is
``10^-s2``. Two integers are divided as integers, so ``7 / 2`` is ``3``, and
``TYPEOF(7 / 2)`` is ``INTEGER``.

Decimal Floating-Point Numbers
------------------------------

A ``DECFLOAT(p)`` is a decimal number with *p* significant digits and an
exponent, like an IEEE 754 decimal floating-point number. Unlike an approximate
number, it holds decimal fractions such as 0.1 exactly. Unlike an exact number,
it has a fixed number of significant digits rather than a fixed scale:

.. list-table::
  :header-rows: 1

  * - Type
    - Significant Digits
    - Exponent

  * - ``DECFLOAT(16)``
    - 16
    - -383 to 384

  * - ``DECFLOAT(34)``, ``DECFLOAT``
    - 34
    - -6143 to 6144

The exponent is of the first significant digit, so the largest ``DECFLOAT(16)``
is about ``9.999999999999999E+384``.

There is no ``DECFLOAT`` literal. You can
store any number in a ``DECFLOAT`` column, and cast a character string to a
``DECFLOAT`` (such as ``CAST('1.5E+20' AS DECFLOAT)``). A value with more
significant digits than the type is rounded (half to even). A value with an
exponent outside of the range is an error (``22003``). The zeros at the end are
kept, so ``1.50`` is shown as ``1.50``, but it is equal to ``1.5``. A very large or
very small value is shown with an exponent, such as ``1.5E+20``.

Arithmetic with a ``DECFLOAT`` and any other number is a ``DECFLOAT``, with the
larger precision of the ``DECFLOAT`` operands. The result is exact, and then
it is rounded to the precision (half to even). The exponent of the result is
the same as in IEEE 754:

- An addition keeps the smaller exponent of the two.
- A multiplication adds the two exponents.
- An exact division has the difference of the two exponents, if possible.

.. code-block:: sql


.. code-block:: sql

   VALUES CAST(1.50 AS DECFLOAT) + 1;
   -- COL1: 2.50

   VALUES CAST(1 AS DECFLOAT(16)) / 3;
   -- COL1: 0.3333333333333333

   VALUES CAST(6 AS DECFLOAT) / 2;
   -- COL1: 3

vsql compares a ``DECFLOAT`` by value with any other number, and uses all of
its digits. Thus, you can use it anywhere that you can use a number (such as
``ORDER BY``, ``GROUP BY``, ``DISTINCT`` and ``UNION``). Values that are
different only in their zeros at the end, such as ``1.5`` and ``1.50``, are
equal. When the types are combined (such as
in a ``CASE`` or a ``UNION``), the result is a ``DECFLOAT`` if any of them is.

The numeric functions (see :doc:`functions`) of a ``DECFLOAT`` are a
``DECFLOAT``. ``ABS``, ``MOD``, ``FLOOR``, ``CEIL``, ``SQRT``, ``POWER`` with a
whole number (or ``0.5``) exponent, ``ROUND``, ``TRUNC``, ``SIGN`` and
``TRIM_SCALE`` are exact. The other functions (such as ``LN`` and ``SIN``) use
a ``DOUBLE PRECISION``, so the result has only about 16 significant digits. An
argument or result outside of the range of a ``DOUBLE PRECISION`` is a
``22003`` error. ``SUM``, ``AVG``, ``STDDEV_POP``, ``STDDEV_SAMP``, ``VAR_POP``
and ``VAR_SAMP`` of a ``DECFLOAT`` are a ``DECFLOAT`` with the same precision.
They are calculated exactly, and only the result is rounded.

A ``DECFLOAT`` can be cast to and from any number or character string. Cast to
a character string, it has the same form as it is shown, such as ``1.5E+20``.

Casting
-------

Implicit Casting
^^^^^^^^^^^^^^^^

An implicit cast changes a value to a different type when an expression needs
it, and when the change is safe. For example:

.. code-block:: sql

   VALUES 123 + 3000000000;
   -- COL1: 3000000123

This operation looks simple, but the parser reads it as ``INTEGER + BIGINT``
because of the size of the literals. But an arithmetic operation must have the
same type for its operands and its result. You do not have to cast one type to
the other, because an ``INTEGER`` can always change to a ``BIGINT`` safely (the
SQL term is a supertype). The implicit cast makes the expression
``BIGINT + BIGINT``, which gives a ``BIGINT``.

The type does not come from the value of the result, so the result can still be
out of range:

.. code-block:: sql

   VALUES 2147483647 + 1;
   -- error 22003: numeric value out of range

This is because ``INTEGER + INTEGER`` gives an ``INTEGER``. If the value can
be out of range, cast one of the values to a larger type:

.. code-block:: sql

   VALUES CAST(2147483647 AS BIGINT) + 1;
   -- COL1: 2147483648

Implicit casting goes to the supertype in the same category:

* Approximate: ``REAL`` -> ``DOUBLE PRECISION``

* Exact: ``SMALLINT`` -> ``INTEGER`` -> ``BIGINT``

An exact and an approximate number are both cast to ``DOUBLE PRECISION`` (see
Arithmetic_).

:doc:`type-conversion` explains the conversions between all types, such as
when a column stores a value, or when a ``UNION`` combines values.

Explicit Casting
^^^^^^^^^^^^^^^^

An explicit cast changes a value to a type that you specify, with ``CAST``.
``CAST`` works for many types, not only numeric types. When you cast a number,
the value must fit in the result type. If it does not fit, it is an error:

.. code-block:: sql

   VALUES CAST(30000 AS INTEGER);
   -- COL1: 30000

   VALUES CAST(60000 AS SMALLINT);
   -- error 22003: numeric value out of range

   VALUES CAST(12345 AS VARCHAR(10));
   -- COL1: 12345

   VALUES CAST(12345 AS VARCHAR(3));
   -- error 22001: string data right truncation for CHARACTER VARYING(3)

   VALUES CAST(123456789 AS DOUBLE PRECISION);
   -- COL1: 1.23456789e+08

When you cast an exact number between -1 and 1 to a string, the ``0`` before
the period stays. But if the string fits in the ``CHARACTER`` or
``CHARACTER VARYING`` only without the ``0``, it is removed. The SQL standard
always removes it, because that is the shortest literal for the number:

.. code-block:: sql

   VALUES CAST(-0.5 AS VARCHAR(10));
   -- COL1: -0.5

   VALUES CAST(-0.5 AS VARCHAR(3));
   -- COL1: -.5

   VALUES CAST(-0.5 AS VARCHAR(2));
   -- error 22001: string data right truncation for CHARACTER VARYING(2)

A cast of an approximate number to a string gives the shortest form that has
one non-zero digit before the period, and an exponent. This is not the same as
how the number is shown:

.. code-block:: sql

   VALUES CAST(-123e0 AS VARCHAR(10));
   -- COL1: -1.23E2

   VALUES CAST(1e0 AS VARCHAR(10));
   -- COL1: 1.0E0

   VALUES CAST(0e0 AS VARCHAR(10));
   -- COL1: 0E0

Arithmetic
----------

An arithmetic operation (also called a binary operation) must have the same
type for its two operands, and gives that type. For example,
``INTEGER + INTEGER`` gives an ``INTEGER``.

When the types of the operands are different, they are cast to the supertype of
the two (see `Implicit Casting`_).

If either operand is approximate, the result is approximate: both operands are
cast to ``DOUBLE PRECISION`` (or stay ``REAL`` if they are both ``REAL``). This
is the same type that you get when you put them together in ``VALUES``,
``CASE`` or ``COALESCE``. An exact
number that is too big for a ``DOUBLE PRECISION`` is a ``22003`` (numeric value
out of range) error. To get an exact result instead, cast the approximate
operand:

.. code-block:: sql

   VALUES 12 * 10.5e0;
   -- COL1: 126e0

   VALUES 12 * CAST(10.5e0 AS INTEGER);
   -- COL1: 120

Notes
-----

.. [1] ``INT`` is an alias for ``INTEGER``. If you use ``INT``, the type shows
   as ``INTEGER``.

.. [2] A type that can be ``NULL`` uses 1 extra byte of storage.

.. [3] ``FLOAT`` and ``FLOAT(p)`` are aliases for ``DOUBLE PRECISION``. If you
   use ``FLOAT``, the type shows as ``DOUBLE PRECISION``. The precision
   ``p`` can be up to 53.

.. [4] ``DEC`` is an alias for ``DECIMAL``. If you use ``DEC``, the type shows
   as ``DECIMAL``.
