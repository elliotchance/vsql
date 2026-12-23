.. vernacular: checked

Operators
=========

.. contents::

For the tables below:

- ``number`` is any of the number types, such as ``INTEGER`` and
  ``DOUBLE PRECISION`` (see :doc:`numbers`).
- ``text`` is any of the character types, such as ``CHARACTER VARYING`` and
  ``CHARACTER`` (see :doc:`text`).
- ``any`` is any data type.

If any operand is ``NULL`` the result is also ``NULL`` (or ``UNKNOWN`` for
comparisons), except for ``IS [ NOT ] NULL``, ``IS [ NOT ] DISTINCT FROM`` and
the logical operators (see :doc:`null`).

``IS DISTINCT FROM`` is like ``<>`` and ``IS NOT DISTINCT FROM`` is like ``=``.
But two ``NULL`` values are not distinct, and a ``NULL`` is distinct from any
other value. Thus, the result is always ``TRUE`` or ``FALSE``. The two sides
can be rows, such as ``(x, y) IS NOT DISTINCT FROM (1, 2)``. Then, the rows are
distinct if any of their fields are distinct.

``!=`` is the same as ``<>`` everywhere that a comparison operator is
permitted. It is a vsql extension and not standard SQL, so the SQL flagger
shows ``V301-01`` for it (see :doc:`sql-flagging`). A ``CHECK`` constraint
with ``!=`` is stored, shown in ``INFORMATION_SCHEMA`` and dumped with ``<>``.
But the expression of a generated column is kept as it was written.

Binary Operations
-----------------

.. list-table::
   :header-rows: 1

   * - Operator
     - Precedence
     - Name

   * - ``number * number``
     - 2
     - Multiplication

   * - ``number / number``
     - 2
     - Division

   * - ``number + number``
     - 3
     - Addition

   * - ``number - number``
     - 3
     - Subtraction

   * - ``text || text``
     - 3
     - Concatenation

   * - ``binary || binary``
     - 3
     - Concatenation (see :doc:`binary`)

   * - ``any = any``
     - 4
     - Equal

   * - ``any <> any``
     - 4
     - Not equal

   * - ``any != any``
     - 4
     - Not equal (a vsql extension, the same as ``<>``)

   * - ``number > number``
     - 4
     - Greater than

   * - ``text > text``
     - 4
     - Greater than

   * - ``number < number``
     - 4
     - Less than

   * - ``text < text``
     - 4
     - Less than

   * - ``number >= number``
     - 4
     - Greater than or equal

   * - ``text >= text``
     - 4
     - Greater than or equal

   * - ``number <= number``
     - 4
     - Less than or equal

   * - ``text <= text``
     - 4
     - Less than or equal

   * - ``any IS DISTINCT FROM any``
     - 4
     - Not equal, where ``NULL`` is a value

   * - ``any IS NOT DISTINCT FROM any``
     - 4
     - Equal, where ``NULL`` is a value

   * - ``boolean AND boolean``
     - 6
     - Logical and

   * - ``boolean OR boolean``
     - 7
     - Logical or

You can also compare dates and times with each other (see
:doc:`dates-times`), and ``BOOLEAN`` values with each other.

The *Precedence* sets the order of operations. An operator with a lower number
occurs first. For example, ``2 + 3 * 5`` is ``2 + (3 * 5)``, because ``*`` has
a lower number. Use parentheses to change the order, such as
``(2 + 3) * 5``.

A division by zero is a ``22012`` error.

Unary Operations
----------------

.. list-table::
   :header-rows: 1

   * - Operator
     - Name

   * - ``+number``
     - Noop

   * - ``-number``
     - Unary negate

   * - ``NOT boolean``
     - Logical negate

   * - ``any IS NULL``
     - NULL check

   * - ``any IS NOT NULL``
     - Not NULL check
