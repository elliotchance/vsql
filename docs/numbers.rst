Numbers
=======

.. contents::

There are two categories of numbers in vsql: **approximate** and **exact**. Each
category has its own distinct SQL types, literals, functions and pros/cons.

Arithmetic between the two categories (such as ``1.5 * 2e0``) gives an
approximate number (see Arithmetic_). Comparisons (such as ``1.5 < 2e0``)
between categories are also allowed.

Approximate Numbers
-------------------

Approximate (inexact) numbers are by definition approximations and are stored in
a 32 or 64bit native floating-point type. While it's possible that these
representations can give very close approximations for most numbers we use
day-to-day the accuracy cannot be guaranteed in storage or string
representation.

Advantages and Disadvantages of Approximate Numbers
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Advantages** over exact numbers:

1. Generally, they are very space efficient (4 or 8 bytes) regardless of
magnitude.

2. Can represent extremely large and extremely tiny values while maintaining a
certain amount of significant figures.

3. Operations (arithmetic, etc) are extremely fast because floating-point values
are implemented directly in the CPU.

**Disadvantages** over exact numbers:

1. They are not reliable to compare equality to exact values. For example,
``0.1 + 0.2 = 0.3`` is an operation that might return ``FALSE`` on some systems
where the left hand side is computed as ``0.30000000000000004``. **This point
cannot be stressed enough, especially since floating-point values are rendered
with a maximum of 12 places after the decimal.** See formatting notes below.

2. They are subject to rounding errors when values cannot be represented closely
enough, or the result of operations between approximate numbers. For the same
reason described in the previous point, but this can occur for individual
numbers that are converted from base 10 (decimal).

3. The string representation may truncate part of the value. For example,
``0.1e0 + 0.2e0`` is shown as ``0.3e0`` which is very close but not exactly
equal to the value.

Literals and Formatting of Approximate Numbers
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

Literals for approximate numbers will always be ``DOUBLE PRECISION`` and must be
provided in scientific notation, in the form:

.. code-block:: text

   [ + | - ] digit... { e | E } [ + | - ] digit...

Examples:

.. code-block:: sql

   VALUES 1e2, 1.23456e4, 7E-5;
   -- COL1: 100e0
   -- COL1: 12345.6e0
   -- COL1: 0.00007e0

Since scientific notation isn't a very friendly format to use, you can append
``e0`` to any number to have it represented as scientific notation:

.. code-block:: sql

   VALUES 1e0, -1.23456e0, 0.000123e0;
   -- COL1: 1e0
   -- COL1: -1.23456e0
   -- COL1: 0.000123e0

When approximate numbers are displayed (formatted as strings) they are always
represented as scientific notation **with a maximum of 12 places after the
decimal.** This means that the displayed value may not be the fully
approximated value. This is partially to combat encoding and rounding errors
(such as ``0.30000000000000004``) but also to reduce the string length as 12
places after the decimal is more than enough for general use.

Approximate numbers that are whole numbers will have the ``.0`` trimmed for
readability and if the number isn't large or small enough to have an exponent,
``e0`` will be appended to ensure the formatted value is guaranteed to always be
scientific notation:

.. code-block:: sql

   VALUES 100.0e0;
   -- COL1: 100e0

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

Exact numbers retain all precision of a number. The ``DECIMAL`` and ``NUMERIC``
types have a *precision* (the total number of digits) and a *scale* (the number
of digits after the decimal point), written as ``NUMERIC(precision, scale)``.
For example, ``NUMERIC(5, 2)`` can hold numbers from ``-999.99`` to
``999.99``.

Advantages and Disadvantages of Exact Numbers
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Advantages** over approximate numbers:

1. The value is always guaranteed to have the precision and scale specified.

2. They can be any arbitrary size of precision desired.

3. Values can be bound to a maximum and minimum size (based on the precision).
Literals and operations that would result in an overflow will raise an error,
rather than implicitly truncating.

**Disadvantages** over approximate numbers:

1. Storage costs are higher, based on the number of digits.

2. Operations (arithmetic, etc) are significantly slower than approximate
numbers because the operations are not natively supported by the CPU.

3. Can only represent numbers in the given precision, any extra precision will
be truncated by operations.

Literals and Formatting of Exact Numbers
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The SQL type of an exact number depends on its form and size:

.. code-block:: text

   [ + | - ] [ . ] digit...
   [ + | - ] digit... [ . [ digit... ] ]

Any number that contains a ``.`` will be treated as a ``NUMERIC``, even in the
case of whole numbers such as ``123.``. Otherwise, it's an ``INTEGER``, or a
``BIGINT`` if it doesn't fit in an ``INTEGER``. So ``100`` and ``-1000000``
are ``INTEGER``, and ``3000000000`` is a ``BIGINT``. If the integer does not fit
into the range of ``BIGINT`` then it is treated as a ``NUMERIC`` with a scale of
0. A literal is never a ``SMALLINT``, so that arithmetic on small literals, such
as ``9000 * 8``, isn't out of range.

The precision and scale of a ``NUMERIC`` literal are taken directly from the
literal, so ``1.0`` (a ``NUMERIC(2, 1)``) and ``1.00`` (a ``NUMERIC(3, 2)``)
are equal in value but have different types. ``TYPEOF`` shows the type of a
literal: ``TYPEOF(1.0)`` is ``NUMERIC(2, 1)`` and ``TYPEOF(1.00)`` is
``NUMERIC(3, 2)``.

An integer can also be hexadecimal (``0x``), octal (``0o``) or binary (``0b``),
in either case, such as ``0xFF``, ``0o17`` and ``0b1010``. It has the same type
as the decimal integer with the same value, and can't have a ``.`` or an
exponent.

An underscore can be put between the digits of any number to make it easier to
read, such as ``1_000_000``, ``3.141_592`` or ``0xFFFF_FFFF``. It can't be at
the end, or next to another underscore.

Formatting integers (representing as a string) are always shown as integers (of
any size) and a ``NUMERIC`` will always be shown with the number of digits
after the decimal point given by its scale, even if that requires padding more
zeros.

Exact Types
^^^^^^^^^^^

Exact numeric types will contain any value as long as it's within the permitted
range. If a value or an expression that produced a value is beyond the possible
range a ``SQLSTATE 22003 numeric value out of range`` is raised.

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
precision (``p``) and scale (``s``). The precision can be up to 1000. If the
scale is omitted it is 0. If the precision is also omitted it is 1000, so
``NUMERIC`` can hold an integer of up to 1000 digits. The result of an
arithmetic operation also can't have more than 1000 digits, otherwise it's a
``22003`` (numeric value out of range) error.

The scale can also be up to 1000. The scale of a result is worked out from the
scales of the operands (for example, a multiplication adds them together), and
if that's more than 1000 the statement is a ``42601`` (syntax
error) when it's prepared. Unlike the precision, the scale is never reduced to
fit, because that would change the result:

.. code-block:: sql

   VALUES CAST(0.5 AS NUMERIC(1000, 500)) * CAST(0.5 AS NUMERIC(1000, 501));
   -- error 42601: syntax error: NUMERIC scale 1001 is greater than the maximum of 1000

A value always has exactly the scale of its type, so any digits beyond it are
dropped (rounded towards zero) after each operation. In the SQL standard, the
only difference is that a ``DECIMAL`` may have a larger precision than the one
that's declared. vsql uses the declared precision for both, so ``DECIMAL`` and
``NUMERIC`` give the same values, and only the name of the type is different:

.. code-block:: sql

   VALUES CAST(2.00 AS DECIMAL(3,2)) / 3 * 3;
   -- COL1: 1.9999999999999998

Because:

1. ``CAST(2.00 AS DECIMAL(3,2))`` is ``2.00``.
2. Dividing by ``3`` (an ``INTEGER``) gives a ``DECIMAL(17, 16)`` (see below),
   so ``0.666...`` becomes ``0.6666666666666666``.
3. Multiplying by ``3`` gives ``1.9999999999999998``.

Casting to a larger scale doesn't bring back the digits that were dropped:

.. code-block:: sql

   VALUES CAST(CAST(2 AS NUMERIC(3,2)) / 3 AS NUMERIC(20,18));
   -- COL1: 0.666666666666666600

Operations Between Exact Types
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

Arithmetic can be performed on any two exact numbers, and they do not need to
share the same precision or scale. The result is a ``DECIMAL`` if either operand
is a ``DECIMAL``, otherwise it's a ``NUMERIC``. An integer is treated as a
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
scale of the two operands, if that's more), so that dividing small numbers
doesn't lose most of the result, like PostgreSQL, which keeps at least 16
significant digits. The result is truncated, not rounded. The integer part has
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
is about ``9.999999999999999E+384``. There's no ``DECFLOAT`` literal. Any number
can be stored in a ``DECFLOAT`` column, and a character string can be cast to a
``DECFLOAT`` (such as ``CAST('1.5E+20' AS DECFLOAT)``). A value with more
significant digits than the type is rounded (half to even), and a value with an
exponent outside of the range is an error (``22003``). Trailing zeros are kept,
so ``1.50`` is shown as ``1.50``, but it's equal to ``1.5``. A very large or
very small value is shown with an exponent, such as ``1.5E+20``.

Arithmetic with a ``DECFLOAT`` and any other number is a ``DECFLOAT``, with the
larger precision of the ``DECFLOAT`` operands. The result is exact and then
rounded to the precision (half to even), and like IEEE 754, an addition keeps
the smaller exponent of the two, a multiplication adds them, and an exact
division has the difference of the two if it can:

.. code-block:: sql

   VALUES CAST(1.50 AS DECFLOAT) + 1;
   -- COL1: 2.50

   VALUES CAST(1 AS DECFLOAT(16)) / 3;
   -- COL1: 0.3333333333333333

   VALUES CAST(6 AS DECFLOAT) / 2;
   -- COL1: 3

A ``DECFLOAT`` is compared by value with any other number, without losing any
digits, so it can be used anywhere a number can (``ORDER BY``, ``GROUP BY``,
``DISTINCT``, ``UNION`` and so on). Values that only differ by trailing zeros,
such as ``1.5`` and ``1.50``, are equal. When the types are combined (such as
in a ``CASE`` or a ``UNION``), the result is a ``DECFLOAT`` if any of them is.

The numeric functions (see :doc:`functions`) of a ``DECFLOAT`` are a
``DECFLOAT``. ``ABS``, ``MOD``, ``FLOOR``, ``CEIL``, ``SQRT``, ``POWER`` with a
whole number (or ``0.5``) exponent, ``ROUND``, ``TRUNC``, ``SIGN`` and
``TRIM_SCALE`` are exact. The other functions (such as ``LN`` and ``SIN``) are calculated with a
``DOUBLE PRECISION``, so the result only has about 16 significant digits, and
an argument or result outside of the range of a ``DOUBLE PRECISION`` is a
``22003`` error. ``SUM``, ``AVG``, ``STDDEV_POP``, ``STDDEV_SAMP``, ``VAR_POP``
and ``VAR_SAMP`` of a ``DECFLOAT`` are a ``DECFLOAT`` with the same precision.
They're calculated exactly, and only the result is rounded.

A ``DECFLOAT`` can be cast to and from any number or character string. Cast to
a character string, it has the same form as it's shown, such as ``1.5E+20``.

Casting
-------

Implicit Casting
^^^^^^^^^^^^^^^^

Implicit casting is when the value can be safely converted from one type to
another to satisfy an expression. Consider the example:

.. code-block:: sql

   VALUES 123 + 3000000000;
   -- COL1: 3000000123

This operation seems very straightforward, but the parser will read this as
``INTEGER + BIGINT`` due to the size of the literals. However, arithmetic
operations must take in and produce the same type. Rather than forcing the user
to explicitly cast one type to another we can always safely convert an
``INTEGER`` to a ``BIGINT`` (this is called a supertype in SQL terms). The
implicit cast results in an actual expression of ``BIGINT + BIGINT`` that also
produces a ``BIGINT``.

It's important to know that the actual result is not taken into consideration,
so it's still possible to overflow:

.. code-block:: sql

   VALUES 2147483647 + 1;
   -- error 22003: numeric value out of range

Because ``INTEGER + INTEGER`` results in an ``INTEGER``. If you think it will
be possible for the value to overflow you should explicitly cast any of the
values to a larger type:

.. code-block:: sql

   VALUES CAST(2147483647 AS BIGINT) + 1;
   -- COL1: 2147483648

Implicit casting goes to the supertype in the same category:

* Approximate: ``REAL`` -> ``DOUBLE PRECISION``

* Exact: ``SMALLINT`` -> ``INTEGER`` -> ``BIGINT``

An exact and an approximate number are both cast to ``DOUBLE PRECISION`` (see
Arithmetic_).

The conversions between all types, such as when a value is stored in a column
or the values of a ``UNION`` are combined, are explained in
:doc:`type-conversion`.

Explicit Casting
^^^^^^^^^^^^^^^^

Explicit casting is when you want to convert a value to a specific type. This is
done with the ``CAST`` function. The ``CAST`` function works for a variety of
types outside of numeric types but if a cast happens between numeric types the
value must be valid for the result or an error is returned:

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

Casting an exact number between -1 and 1 to a string keeps the ``0`` before the
period, unless the string only fits in the ``CHARACTER`` or ``CHARACTER
VARYING`` without it. The SQL standard always leaves it out, as the shortest
literal for the number:

.. code-block:: sql

   VALUES CAST(-0.5 AS VARCHAR(10));
   -- COL1: -0.5

   VALUES CAST(-0.5 AS VARCHAR(3));
   -- COL1: -.5

   VALUES CAST(-0.5 AS VARCHAR(2));
   -- error 22001: string data right truncation for CHARACTER VARYING(2)

Casting an approximate number to a string gives the shortest form that has a
single non-zero digit before the period and an exponent. This isn't the same as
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

Arithmetic operations (sometimes called binary operations) require the same type
for both operands and return this same type. For example ``INTEGER + INTEGER``
will result in an ``INTEGER``.

When the type of the operands are different it will implicitly cast to the
supertype of both (see `Implicit Casting`_).

If either operand is approximate, the result is approximate: both operands are
cast to ``DOUBLE PRECISION`` (or stay ``REAL`` if they're both ``REAL``). This
is the same type as mixing them in ``VALUES``, ``CASE`` or ``COALESCE``. An exact
number that's too big for a ``DOUBLE PRECISION`` is a ``22003`` (numeric value
out of range) error. To get an exact result instead, cast the approximate
operand:

.. code-block:: sql

   VALUES 12 * 10.5e0;
   -- COL1: 126e0

   VALUES 12 * CAST(10.5e0 AS INTEGER);
   -- COL1: 120

Notes
-----

.. [1] ``INT`` is an alias for ``INTEGER``. If you use ``INT`` the type will
   show as ``INTEGER``.

.. [2] A type that allows for ``NULL`` will consume 1 extra byte of storage.

.. [3] ``FLOAT`` and ``FLOAT(p)`` are aliases for ``DOUBLE PRECISION``. If you
   use ``FLOAT`` the type will show as ``DOUBLE PRECISION``. The precision
   ``p`` can be up to 53.

.. [4] ``DEC`` is an alias for ``DECIMAL``. If you use ``DEC`` the type will
   show as ``DECIMAL``.
