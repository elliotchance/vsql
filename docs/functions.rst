.. vernacular: checked

Functions by Category
=====================

Each function is in one category. The code block below the name of each
function shows each combination of argument types that it accepts, and the
type of the result.

These rules apply to each function, unless its description gives a different
rule:

- If an argument is ``NULL``, the result is ``NULL``. A bare ``NULL`` cannot be
  an argument because it has no type (``ABS(NULL)`` is a syntax error). Use a
  ``CAST``, such as ``ABS(CAST(NULL AS INTEGER))``.

- An argument of the wrong type, such as ``UPPER(123)``, causes a ``42883``
  error (function does not exist). vsql does not change numbers to strings, or
  strings to numbers.

To add a function that is not in these pages, see
:ref:`language-v:Custom Functions`.

Each function also has a **Compatibility** section:

- **SQL standard** is the feature of ISO/IEC 9075-2:2023 (SQL:2023) that has
  the function. Core SQL is the part of the standard that each conforming
  database must support. The other features are optional. See
  :doc:`sql-compliance-9075-2` for all of the features, and
  :doc:`sql-flagging` to find SQL that is not standard.

- **Other databases** shows how to get the same result in PostgreSQL, MySQL,
  SQLite, SQL Server and Oracle, with the same name or a different name. The
  mathematical functions of SQLite (other than ``ABS``) need
  ``SQLITE_ENABLE_MATH_FUNCTIONS``, which is on by default since SQLite 3.35.

The functions are in these categories:

.. toctree::
   :maxdepth: 1

   functions-aggregate.rst
   functions-arithmetic.rst
   functions-build.rst
   functions-compression.rst
   functions-conditional.rst
   functions-date-and-time.rst
   functions-diagnostics.rst
   functions-encryption.rst
   functions-error-and-gamma.rst
   functions-exponent-and-logarithm.rst
   functions-encoding.rst
   functions-file.rst
   functions-fuzzy-matching.rst
   functions-hash.rst
   functions-ip.rst
   functions-json.rst
   functions-number-base.rst
   functions-quoting-and-escaping.rst
   functions-random.rst
   functions-rounding.rst
   functions-sequences.rst
   functions-series.rst
   functions-session.rst
   functions-statistical.rst
   functions-string.rst
   functions-trigonometric.rst
   functions-units.rst
   functions-utility.rst
   functions-uuid.rst
