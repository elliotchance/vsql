module vsql

// builtin_function_docs are the descriptions of all of the built-in functions,
// by name. They are the functions that vsql registers (see
// register_builtin_funcs), and the functions that are part of the grammar
// (such as SUBSTRING and RANK). The VSQL.FUNCTIONS view shows them (see
// register_functions_views). scripts/generate-function-docs.vsh writes them
// into the docs:
//
// - The short_description and category into docs/functions-index.rst.
// - The long_description (reStructuredText) after the types of the function
//   in its page, docs/functions-<category>.rst.
const builtin_function_docs = [
	FunctionDoc{
		name:              'ABS'
		category:          'Arithmetic'
		short_description: 'Absolute value'
		long_description:  'Absolute value. The result has the same type as the argument. This includes the
precision and scale of a ``DECIMAL`` or ``NUMERIC``, and the fields of an
``INTERVAL`` (see :doc:`dates-times`).

The smallest value of each integer type has no positive value in the same
type. Thus, it is a ``22003`` error, such as ``ABS(CAST(-32768 AS SMALLINT))``.
The literal ``-2147483648`` is an ``INTEGER``, thus ``ABS(-2147483648)`` is also
an error. Use ``ABS(CAST(-2147483648 AS BIGINT))``.'
	},
	FunctionDoc{
		name:              'ACOS'
		category:          'Trigonometric'
		short_description: 'Inverse (arc) cosine'
		long_description:  'Inverse (arc) cosine. The result is between 0 and π. The argument must be
between -1 and 1, otherwise it is a ``22003`` error.'
	},
	FunctionDoc{
		name:              'ACOSH'
		category:          'Trigonometric'
		short_description: 'Inverse hyperbolic cosine'
		long_description:  'Inverse hyperbolic cosine. The result is at least 0. The argument must be at
least 1, otherwise it is a ``22003`` error, like ``ACOS``.

``ACOSH`` is a vsql extension flagged by ``V403-28`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'AGE'
		category:          'Date and Time'
		short_description: 'Years and months between two timestamps'
		long_description:  'Returns the whole years and months from ``b`` to ``a``, such as the age of a
person from their date of birth. A month counts only when the day and time of
``b`` occur in the month of ``a``. Thus, from ``2024-01-31`` to ``2024-02-29``
is 0 months. The result is negative when ``a`` is before ``b``. ``AGE(a)`` is
``AGE(CURRENT_DATE, a)``, from midnight today. Thus, it is not deterministic,
and a ``CHECK`` cannot use it.

The arguments can be a ``DATE`` or a ``TIMESTAMP`` (both with or both without
a time zone). vsql compares values ``WITH TIME ZONE`` in the time zone of the
session. A NULL argument gives NULL.'
	},
	FunctionDoc{
		name:              'ANY'
		category:          'Aggregate'
		short_description: '``TRUE`` if any value is ``TRUE``'
		long_description:  '``ANY(CONDITION)`` returns ``TRUE`` if any of the values is ``TRUE``, otherwise
``FALSE``.
``UNKNOWN`` values are ``NULL``, so they are ignored like any other ``NULL``. If
there are no values (or they are all ``UNKNOWN``) the result is ``UNKNOWN``.

``CONDITION`` must be a ``BOOLEAN``, such as a column or a condition like
``price > 10``, otherwise it is a ``42883`` error.

``ANY`` and ``SOME`` are the same function. They are also the quantifiers of a
comparison with a subquery, such as ``x = ANY (SELECT ...)`` (see
:doc:`expressions`). When the parentheses contain a subquery it is the
comparison, otherwise it is this aggregate function, so ``x = ANY (y)`` compares
``x`` with ``ANY(y)``.'
	},
	FunctionDoc{
		name:              'ANY_VALUE'
		category:          'Aggregate'
		short_description: 'Any one value of the group'
		long_description:  'Returns any one of the values that is not ``NULL``, or ``NULL`` if they all are
(or there are no rows). Which value it returns is not defined. Use it for a
column that has the same value in every row of a group, when that column is
not in the ``GROUP BY``. The result has the same type as the values.'
	},
	FunctionDoc{
		name:              'APPEND_FILE'
		category:          'File'
		short_description: 'Add text to the end of a file'
		long_description:  'Adds ``content`` to the end of the file at ``path`` (or makes the file). It
returns the number of octets that it wrote. Like ``WRITE_FILE``, you must be
able to change the path, and the directory of a new file must exist.

``APPEND_FILE`` is a vsql extension flagged by ``V416-03`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ARG_MAX'
		category:          'Aggregate'
		short_description: 'Value of the row with the highest key'
		long_description:  '``ARG_MAX(VALUE, KEY)`` returns the ``VALUE`` of the row with the highest
``KEY`` in the group. It is useful to get another column of the row that has the
maximum, which ``MAX(KEY)`` alone cannot do.

``VALUE`` can be any type, and the result has the same type. ``KEY`` can be any
type except a large object (``CLOB`` or ``BLOB``, a ``42601`` error), and keys
are compared like ``MAX``.

A row with a ``NULL`` key is ignored, with a ``01003`` warning. A ``NULL``
value is not ignored: if it is the value of the row with the highest key, the
result is ``NULL``. If there are no rows with a key, the result is ``NULL``.

If several rows have the highest key, the value of any one of them is returned,
like ``ANY_VALUE``. Which one is not defined, so the result may not be the same
each time.

``DISTINCT`` and ``ALL`` cannot be used (a ``42601`` error), because there are
two arguments. See also ``ARG_MIN``.

``ARG_MAX`` is a vsql extension flagged by ``V405-08`` (see
:doc:`sql-flagging`). It is not a reserved word.'
	},
	FunctionDoc{
		name:              'ARG_MIN'
		category:          'Aggregate'
		short_description: 'Value of the row with the lowest key'
		long_description:  '``ARG_MIN(VALUE, KEY)`` returns the ``VALUE`` of the row with the lowest
``KEY`` in the group. It is useful to get another column of the row that has the
minimum, which ``MIN(KEY)`` alone cannot do.

``VALUE`` can be any type, and the result has the same type. ``KEY`` can be any
type except a large object (``CLOB`` or ``BLOB``, a ``42601`` error), and keys
are compared like ``MIN``.

A row with a ``NULL`` key is ignored, with a ``01003`` warning. A ``NULL``
value is not ignored: if it is the value of the row with the lowest key, the
result is ``NULL``. If there are no rows with a key, the result is ``NULL``.

If several rows have the lowest key, the value of any one of them is returned,
like ``ANY_VALUE``. Which one is not defined, so the result may not be the same
each time.

``DISTINCT`` and ``ALL`` cannot be used (a ``42601`` error), because there are
two arguments. See also ``ARG_MAX``.

``ARG_MIN`` is a vsql extension flagged by ``V405-07`` (see
:doc:`sql-flagging`). It is not a reserved word.'
	},
	FunctionDoc{
		name:              'ASIN'
		category:          'Trigonometric'
		short_description: 'Inverse (arc) sine'
		long_description:  'Inverse (arc) sine. The result is between -π/2 and π/2. The argument must be
between -1 and 1, otherwise it is a ``22003`` error.'
	},
	FunctionDoc{
		name:              'ASINH'
		category:          'Trigonometric'
		short_description: 'Inverse hyperbolic sine'
		long_description:  'Inverse hyperbolic sine, for any argument.

``ASINH`` is a vsql extension flagged by ``V403-27`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ATAN'
		category:          'Trigonometric'
		short_description: 'Inverse (arc) tangent'
		long_description:  'Inverse (arc) tangent. The result is between -π/2 and π/2, for any argument.'
	},
	FunctionDoc{
		name:              'ATAN2'
		category:          'Trigonometric'
		short_description: 'Angle of the point (X, Y) from the x axis'
		long_description:  '``ATAN2(Y, X)`` is the angle of the point (``X``, ``Y``) from the positive x
axis. It is the inverse tangent of ``Y / X``, but the result is between -π and
π because the signs of both arguments are used. ``ATAN2(0, 0)`` is 0.

``ATAN2`` is a vsql extension flagged by ``V403-07`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ATANH'
		category:          'Trigonometric'
		short_description: 'Inverse hyperbolic tangent'
		long_description:  'Inverse hyperbolic tangent. The argument must be between -1 and 1, but not -1
or 1 (where the result would be infinite), otherwise it is a ``22003`` error.

``ATANH`` is a vsql extension flagged by ``V403-29`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'AVG'
		category:          'Aggregate'
		short_description: 'Average value'
		long_description:  'Returns the average value. The average of exact numbers (including integers)
has the scale of a division (see :doc:`numbers`): at least 16 digits after the
decimal point, truncated. For example, the average of the ``INTEGER`` values 1,
2 and 4 is 2.3333333333333333, and ``TYPEOF(AVG(x))`` for an ``INTEGER`` column
is ``NUMERIC(26, 16)``. The average of approximate numbers and ``DECFLOAT`` has
the same type as the values. The average of intervals is truncated to the last
field of their type.

A value that is not a number or an interval (such as a ``VARCHAR``) is a
``42883`` error.'
	},
	FunctionDoc{
		name:              'BASE64_TO_BINARY'
		category:          'Encoding'
		short_description: 'Convert base64 text to a binary string'
		long_description:  'Converts base64 (RFC 4648, with ``+`` and ``/``) to a binary string (see
:doc:`binary`). The ``=`` padding at the end is optional, and whitespace (such
as the line breaks that some other databases add) is ignored. Anything else,
including the URL-safe ``-`` and ``_``, is a ``22018`` error. It is the opposite
of ``BINARY_TO_BASE64``.

``BASE64_TO_BINARY`` is a vsql extension flagged by ``V406-04`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'BASE_TO_INTEGER'
		category:          'Number Base'
		short_description: 'Read an integer in a radix from 2 to 36'
		long_description:  'Reads the digits of a number in the radix (in upper or lower case), with an
optional ``-`` in front. A digit that is not in the radix (including spaces or a
prefix such as ``0x``), or no digits, is a ``22018`` error. A number that
does not fit in a ``BIGINT`` is a ``22003`` error.

``BASE_TO_INTEGER`` is a vsql extension flagged by ``V403-19`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'BINARY_TO_BASE64'
		category:          'Encoding'
		short_description: 'Convert a binary string to base64 text'
		long_description:  "Converts a binary string (see :doc:`binary`) to base64 (RFC 4648, with ``+``
and ``/``), 4 characters for every 3 octets, with ``=`` padding at the end and
no line breaks. A ``BINARY(n)`` includes its padding ``X'00'`` octets. A result
that is longer than 10485760 characters (the longest ``CHARACTER VARYING``) is a
``22001`` error. ``BASE64_TO_BINARY`` converts it back.

``BINARY_TO_BASE64`` is a vsql extension flagged by ``V406-03`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'BINARY_TO_HEX'
		category:          'Encoding'
		short_description: 'Convert a binary string to hexadecimal digits'
		long_description:  "Converts a binary string (see :doc:`binary`) to two upper case hexadecimal
digits for each octet, the same way that it is shown. A ``BINARY(n)`` includes
its padding ``X'00'`` octets. A result that is longer than 10485760 characters
(the longest ``CHARACTER VARYING``) is a ``22001`` error. ``HEX_TO_BINARY``
converts it back.

``BINARY_TO_HEX`` is a vsql extension flagged by ``V406-01`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'BINARY_TO_IP'
		category:          'IP Address'
		short_description: 'Convert 4 or 16 octets to an IP address string'
		long_description:  'Changes the octets of an IP address to its text. 4 octets are an IPv4
address, such as ``192.168.1.10``. 16 octets are an IPv6 address, in the
canonical form of RFC 5952. This form has lowercase digits without leading
zeros. The longest series of two or more groups of zeros is ``::``.

An IPv4-mapped address (``::ffff:0:0/96``) ends with its IPv4 address, such as
``::ffff:1.2.3.4``. A binary string of a different length is a ``22018``
error. It is the opposite of ``IP_TO_BINARY``.

``BINARY_TO_IP`` is a vsql extension flagged by ``V417-02`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'BINARY_TO_TEXT'
		category:          'Encoding'
		short_description: 'Convert UTF-8 octets to text'
		long_description:  "Converts a binary string (see :doc:`binary`) of UTF-8 octets to text. Octets
that are not UTF-8 are a ``22021`` error. A ``BINARY(n)`` includes its padding
``X'00'`` octets. It is the opposite of ``TEXT_TO_BINARY``, so it can read the
text back from a function of binary strings, such as ``DECOMPRESS``.

``BINARY_TO_TEXT`` is a vsql extension flagged by ``V406-08`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'BINARY_TO_UUID'
		category:          'UUID'
		short_description: 'Convert 16 octets to a UUID string'
		long_description:  'Changes the 16 octets of a UUID to its text, in lowercase. A binary string
that is not 16 octets is a ``22018`` error. It is the opposite of
``UUID_TO_BINARY``.

``BINARY_TO_UUID`` is a vsql extension flagged by ``V407-04`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'BIT_AND'
		category:          'Aggregate'
		short_description: 'Bitwise AND of the values'
		long_description:  "Returns the bitwise AND of all values: the bits that are set in every value.

The value must be a ``SMALLINT``, ``INTEGER`` or ``BIGINT`` (otherwise it is a
``42883`` error, so a ``DECIMAL`` or a ``DOUBLE PRECISION`` cannot be used), and
the result has the same type. A negative value is in two's complement, so -1
has every bit set.

``NULL`` values are ignored, with a ``01003`` warning, and if there are no
values the result is ``NULL``, like ``SUM``. MySQL returns a value with every
bit set instead, use ``COALESCE(BIT_AND(x), -1)`` to get the same.

``DISTINCT`` does not change the result.

``BIT_AND`` is a vsql extension flagged by ``V405-04`` (see
:doc:`sql-flagging`). It is not a reserved word."
	},
	FunctionDoc{
		name:              'BIT_OR'
		category:          'Aggregate'
		short_description: 'Bitwise OR of the values'
		long_description:  "Returns the bitwise OR of all values: the bits that are set in any value.

The value must be a ``SMALLINT``, ``INTEGER`` or ``BIGINT`` (otherwise it is a
``42883`` error, so a ``DECIMAL`` or a ``DOUBLE PRECISION`` cannot be used), and
the result has the same type. A negative value is in two's complement, so -1
has every bit set.

``NULL`` values are ignored, with a ``01003`` warning, and if there are no
values the result is ``NULL``, like ``SUM``. MySQL returns 0 instead,
use ``COALESCE(BIT_OR(x), 0)`` to get the same.

``DISTINCT`` does not change the result.

``BIT_OR`` is a vsql extension flagged by ``V405-05`` (see
:doc:`sql-flagging`). It is not a reserved word."
	},
	FunctionDoc{
		name:              'BIT_XOR'
		category:          'Aggregate'
		short_description: 'Bitwise exclusive OR of the values'
		long_description:  "Returns the bitwise exclusive OR of all values: the bits that are set in an
odd number of values. The order of the values does not matter, so it can be
used as a checksum.

The value must be a ``SMALLINT``, ``INTEGER`` or ``BIGINT`` (otherwise it is a
``42883`` error, so a ``DECIMAL`` or a ``DOUBLE PRECISION`` cannot be used), and
the result has the same type. A negative value is in two's complement, so -1
has every bit set.

``NULL`` values are ignored, with a ``01003`` warning, and if there are no
values the result is ``NULL``, like ``SUM``. MySQL returns 0 instead,
use ``COALESCE(BIT_XOR(x), 0)`` to get the same.

With ``DISTINCT`` each value is only used once, which changes the result when
a value is repeated.

``BIT_XOR`` is a vsql extension flagged by ``V405-06`` (see
:doc:`sql-flagging`). It is not a reserved word."
	},
	FunctionDoc{
		name:              'BTRIM'
		category:          'String'
		short_description: 'Remove characters from both ends of a string'
		long_description:  'Removes any of the ``CHARACTERS`` from both ends of ``STRING``. Unlike ``TRIM``,
``CHARACTERS`` can be any number of characters, and each one is removed
wherever it is in that part of the string. If it is not provided, it is a space.
The result is a ``CHARACTER VARYING`` with the maximum length of ``STRING``.

`LTRIM`_ and `RTRIM`_ work the same way, but only remove characters from the
start or the end.'
	},
	FunctionDoc{
		name:              'BUILD_COMMIT'
		category:          'Build'
		short_description: 'Git commit of the vsql release'
		long_description:  'The git commit of the release of vsql, or of the build (with ``make`` in a git
checkout). For a different build, it is ``NULL``. It is the same as the
``BUILD COMMIT`` item of ``SQL_IMPLEMENTATION_INFO`` and
``vsql.build_commit()`` in V.

``BUILD_COMMIT`` is a vsql extension flagged by ``V411-02`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'BUILD_C_COMPILER'
		category:          'Build'
		short_description: 'C compiler that compiled vsql'
		long_description:  'The C compiler that compiled vsql, such as ``clang``. It is the same as the
``BUILD C COMPILER`` item of ``SQL_IMPLEMENTATION_INFO`` and
``vsql.build_c_compiler()`` in V.

``BUILD_C_COMPILER`` is a vsql extension flagged by ``V411-06`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'BUILD_DATE'
		category:          'Build'
		short_description: 'Date that vsql was compiled'
		long_description:  'The date (in UTC) of the build of vsql, such as ``2026-11-12``, as
``YYYY-MM-DD``. Each build has one. For a release, it is the date of the
release. You can cast it to a ``DATE``. It is the same as the ``BUILD DATE``
item of ``SQL_IMPLEMENTATION_INFO`` and ``vsql.build_date()`` in V.

``BUILD_DATE`` is a vsql extension flagged by ``V411-03`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'BUILD_VERSION'
		category:          'Build'
		short_description: 'Release of vsql'
		long_description:  'The release of vsql, such as ``v1.8.0``. A build with ``make`` in a git
checkout has the version from ``git describe``, such as ``v1.8.5-12-g1a2b3c4``
(12 commits after ``v1.8.5``). It ends in ``-dirty`` when there are changes
that are not committed. For a different build, such as a build with
``v install``, it is ``NULL``. It is the same as the ``BUILD VERSION`` item of
``SQL_IMPLEMENTATION_INFO`` and ``vsql.build_version()`` in V.

``BUILD_VERSION`` is a vsql extension flagged by ``V411-01`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'BUILD_V_COMMIT'
		category:          'Build'
		short_description: 'Commit of the V compiler'
		long_description:  'The commit of the V compiler that compiled vsql, such as ``5634a1f``. It is the
same as the ``BUILD V COMMIT`` item of ``SQL_IMPLEMENTATION_INFO`` and
``vsql.build_v_commit()`` in V.

``BUILD_V_COMMIT`` is a vsql extension flagged by ``V411-05`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'BUILD_V_VERSION'
		category:          'Build'
		short_description: 'Version of the V compiler'
		long_description:  'The version of the V compiler that compiled vsql, such as ``0.5.2``. It is the
same as the ``BUILD V VERSION`` item of ``SQL_IMPLEMENTATION_INFO`` and
``vsql.build_v_version()`` in V.

``BUILD_V_VERSION`` is a vsql extension flagged by ``V411-04`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'CBRT'
		category:          'Exponent and Logarithm'
		short_description: 'Cube root'
		long_description:  'Cube root. Unlike ``SQRT``, the argument can be negative, so ``CBRT(-8)`` is -2.
The result is approximate, even for a perfect cube.

``CBRT`` is a vsql extension flagged by ``V403-10`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'CEIL'
		category:          'Rounding'
		short_description: 'Round up to an integer'
		long_description:  'Round up to the nearest integer (towards positive infinity), so ``CEIL(-3.7)``
is -3.

A ``NUMERIC`` or ``DECIMAL`` argument returns a ``NUMERIC`` with a scale of 0.
It has one more digit than the integer part of the argument, because rounding
up may need one, such as ``CEIL(9.5)`` is 10. A ``SMALLINT``, ``INTEGER`` or
``BIGINT`` argument is already an integer, so it is returned as it is, with the
same type. A ``REAL`` argument returns a ``DOUBLE PRECISION``.'
	},
	FunctionDoc{
		name:              'CEILING'
		category:          'Rounding'
		short_description: 'Same as ``CEIL``'
		long_description:  '``CEILING`` is another name for ``CEIL``, see ``CEIL``.'
	},
	FunctionDoc{
		name:              'CHARACTER_LENGTH'
		category:          'String'
		short_description: 'Same as ``CHAR_LENGTH``'
		long_description:  '``CHARACTER_LENGTH`` is another name for ``CHAR_LENGTH`` (including
``USING``), see ``CHAR_LENGTH``.'
	},
	FunctionDoc{
		name:              'CHAR_LENGTH'
		category:          'String'
		short_description: 'Number of characters in a string'
		long_description:  'Returns the number of characters (a multibyte character is counted as a single
character). The length of an empty string is 0, and the length of a
``CHARACTER(n)`` is ``n``, including the padding.

``USING CHARACTERS`` is the default. ``USING OCTETS`` counts the bytes of the
UTF-8 instead, like ``OCTET_LENGTH``.'
	},
	FunctionDoc{
		name:              'CHR'
		category:          'Encoding'
		short_description: 'Character with a Unicode code point'
		long_description:  'The character with a Unicode code point, the opposite of ``UNICODE``. These
are the errors, the same as in a ``U&`` string:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Code point

  * - ``22023`` (invalid parameter value)
    - 0, a negative number, a surrogate (``0xD800`` to ``0xDFFF``) or a number
      more than ``0x10FFFF``.

  * - ``22029``
    - A Unicode noncharacter, such as ``0xFFFF``.

``CHR`` is a vsql extension flagged by ``V404-05`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'COALESCE'
		category:          'Conditional'
		short_description: 'First value that is not ``NULL``'
		long_description:  '``COALESCE`` returns the first value that is not ``NULL``. If all values are
``NULL``, the result is ``NULL``.

It needs a minimum of two values. Their types must be compatible (all character
strings, all numbers, all ``BOOLEAN``, or the same type of date or time).
Otherwise, it is a ``42804`` error. The type of the result can hold all of the
values. Thus, ``COALESCE(1, 2.5)`` is a ``NUMERIC``.

vsql examines the values in sequence. It does not calculate the values after
the first value that is not ``NULL``. Thus, ``COALESCE(1, 1 / 0)`` is 1, not an
error.

``COALESCE(x, y)`` is the same as:

.. code-block:: sql

  CASE WHEN x IS NOT NULL THEN x ELSE y END'
	},
	FunctionDoc{
		name:              'COMPRESS'
		category:          'Compression'
		short_description: 'Compress a binary string with gzip'
		long_description:  "Compresses a binary string (see :doc:`binary`) with gzip (RFC 1952). Thus,
``DECOMPRESS`` or other programs (such as ``gzip``) can decompress it. The
result is a ``BINARY VARYING``, or a ``BINARY LARGE OBJECT`` for a
``BINARY LARGE OBJECT``. A ``BINARY(n)`` has its padding ``X'00'`` octets.

If the octets do not compress (such as random octets), the result is a little
longer than the argument. A ``BINARY VARYING`` result that is longer than
10485760 octets (the longest ``BINARY VARYING``) is a ``22001`` error.

The compressed octets can be different in a different version of vsql. But
``DECOMPRESS`` always returns the same octets.

``COMPRESS`` is a vsql extension flagged by ``V406-05`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'CONCAT'
		category:          'String'
		short_description: 'Join strings, skipping ``NULL``'
		long_description:  'Joins one or more character strings, in order, leaving out any that are
``NULL``. Unlike ``||``, a ``NULL`` does not make the result ``NULL``. If every
argument is ``NULL`` the result is an empty string.

The result is a ``CHARACTER VARYING`` as long as all of the arguments together,
or a ``CHARACTER LARGE OBJECT`` if any argument is one. A ``CHARACTER``
argument keeps its padding, like it does with ``||``. Every argument must be a
character string. Thus, use a ``CAST`` for a number, and for a ``NULL`` (such
as ``CAST(NULL AS VARCHAR(10))``), the same as for all functions. A
result that is longer than the maximum length of a ``CHARACTER VARYING`` is a
``22001`` error, unless only spaces would be cut from the end.

``CONCAT`` is a vsql extension flagged by ``V404-08`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'CONCAT_WS'
		category:          'String'
		short_description: 'Join strings with a separator, skipping ``NULL``'
		long_description:  'Joins one or more character strings with the separator between them. It
ignores the strings that are ``NULL`` (and their separators), thus two
separators are never next to each other. If every value is ``NULL`` the result is an
empty string. If the separator is ``NULL``, the result is ``NULL``.

The type of the result, and the arguments it accepts, are the same as
``CONCAT``.

``CONCAT_WS`` is a vsql extension flagged by ``V404-09`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'CONVERT'
		category:          'String'
		short_description: 'Convert the encoding of a string'
		long_description:  '``CONVERT(STRING USING TRANSCODING)`` converts the encoding (form of use) of
``STRING``. Every character set has the UTF-8 encoding (see
:doc:`create-character-set`), so ``UTF8`` is the only transcoding, and it
does not change the string. A transcoding is in the ``INFORMATION_SCHEMA``, so
``INFORMATION_SCHEMA.UTF8`` is the same, and any other schema is an error.

The result is a ``CHARACTER VARYING`` of the maximum length (a ``CHARACTER
LARGE OBJECT`` for one) in ``UTF8``. A ``NULL`` is ``NULL``.

``CONVERT`` is flagged by ``F695`` (see :doc:`sql-flagging`). The SQL standard
only permits it in the select list of a query, but vsql permits it in any
expression.'
	},
	FunctionDoc{
		name:              'CONVERT_UNIT'
		category:          'Unit'
		short_description: 'Convert a value between units of measure'
		long_description:  "Converts ``x`` from ``from_unit`` to ``to_unit``, such as kilometers to miles.
The units are the unit identifiers of Unicode CLDR, such as ``kilometer``,
``mile-per-hour`` and ``fahrenheit`` (see the table above). The case of
a unit is not important, so ``'Kilometer'`` is the same as ``'kilometer'``.

``x`` can be any number, and the result is always a ``DOUBLE PRECISION``. It is
``NULL`` if any argument is ``NULL``. A temperature also has an offset, so 100
``celsius`` is 212 ``fahrenheit``.

These are a ``22023`` error (invalid parameter value):

- A unit that is not known, such as ``'km'`` or ``'kilometre'``.
- Units of different quantities, such as ``'meter'`` and ``'second'``.

A result that is too large for a ``DOUBLE PRECISION`` is a ``22003`` error.

``CONVERT_UNIT`` is a vsql extension flagged by ``V418-01`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'CORR'
		category:          'Statistical'
		short_description: 'Correlation coefficient'
		long_description:  "``CORR(Y, X)`` is the correlation coefficient (Pearson's), between -1 and 1. It
is 1 when the points are on a line that goes up, and -1 when they are on a line
that goes down. It is near 0 when ``Y`` does not depend on ``X``. It is
``REGR_SXY / SQRT(REGR_SXX * REGR_SYY)``.

The result is ``NULL`` if there are no rows, or if every ``X`` (or every ``Y``)
is the same."
	},
	FunctionDoc{
		name:              'COS'
		category:          'Trigonometric'
		short_description: 'Cosine'
		long_description:  'Cosine of an angle in radians. The result is between -1 and 1.'
	},
	FunctionDoc{
		name:              'COSH'
		category:          'Trigonometric'
		short_description: 'Hyperbolic cosine'
		long_description:  'Hyperbolic cosine. The result is at least 1.'
	},
	FunctionDoc{
		name:              'COUNT'
		category:          'Aggregate'
		short_description: 'Number of rows or values'
		long_description:  '``COUNT(*)`` counts the rows, including rows that only contain ``NULL`` values.
``DISTINCT`` cannot be used with ``*``.

``COUNT(VALUE)`` counts the values that are not ``NULL``. The value can be any
type.

The result is 0 when there are no rows, or (for ``COUNT(VALUE)``) all of the
values are ``NULL``.'
	},
	FunctionDoc{
		name:              'COVAR_POP'
		category:          'Statistical'
		short_description: 'Population covariance'
		long_description:  '``COVAR_POP(Y, X)`` is the population covariance, ``REGR_SXY / N`` where ``N``
is the number of rows. It is positive when ``Y`` tends to be larger when ``X`` is
larger, and negative when ``Y`` tends to be smaller.'
	},
	FunctionDoc{
		name:              'COVAR_SAMP'
		category:          'Statistical'
		short_description: 'Sample covariance'
		long_description:  '``COVAR_SAMP(Y, X)`` is the sample covariance, ``REGR_SXY / (N - 1)`` where
``N`` is the number of rows. The result is ``NULL`` if there are less than two
rows.'
	},
	FunctionDoc{
		name:              'CUME_DIST'
		category:          'Aggregate'
		short_description: 'Cumulative distribution of a hypothetical row'
		long_description:  'The cumulative distribution of a hypothetical row with the values, if it was
added to the group. It is the number of rows before it or equal to it, divided
by the number of rows. Both numbers include the hypothetical row. It is between
0 and 1.

The hypothetical row has a value for each sort key. Thus, the number of
arguments must be the same as the number of sort keys (otherwise it is a
``42601`` error). Each argument must be comparable with its sort key (otherwise
it is a ``42883`` error). Rows with a ``NULL`` sort key are not ignored.'
	},
	FunctionDoc{
		name:              'CURRENT_CATALOG'
		category:          'Session'
		short_description: 'Name of the current catalog'
		long_description:  '``CURRENT_CATALOG`` is the name of the current catalog, which is the file name
up to the first ``.``. Thus, if the full path of the file is
``/tmp/mydb.cool.vsql``, the ``CURRENT_CATALOG`` is ``mydb``. To change it, use
:doc:`set-catalog`.

For an in-memory database, the ``CURRENT_CATALOG`` is ``:memory:``.'
	},
	FunctionDoc{
		name:              'CURRENT_DATE'
		category:          'Date and Time'
		short_description: 'Current date'
		long_description:  'Gives the current date (such as ``2022-03-24``) in the time zone of the
session. There are no parentheses (``CURRENT_DATE()`` is a syntax error).'
	},
	FunctionDoc{
		name:              'CURRENT_SCHEMA'
		category:          'Session'
		short_description: 'Name of the current schema'
		long_description:  '``CURRENT_SCHEMA`` is the current schema. When the name of an object (such as
a table or a sequence) does not have a schema, the object is in the current
schema. The default schema is ``PUBLIC``. To change the current schema, use
:doc:`set-schema`.'
	},
	FunctionDoc{
		name:              'CURRENT_TIME'
		category:          'Date and Time'
		short_description: 'Current time with the time zone'
		long_description:  'Gives the time with the time zone (such as ``15:45:55+05:00``) in the time
zone of the session.

The precision is optional, and the default is ``0``. It must be an integer
from ``0`` to ``6`` (otherwise, a ``42601`` error). It sets the fraction of a
second and the type of the result.

``CURRENT_TIME`` is different from ``LOCALTIME``, which gives the same time,
but without the time zone.'
	},
	FunctionDoc{
		name:              'CURRENT_TIMESTAMP'
		category:          'Date and Time'
		short_description: 'Current date and time with the time zone'
		long_description:  'Gives the date and time with the time zone (such as
``2022-03-24 15:45:55.123456+05:00``) in the time zone of the session.

The precision is optional, and the default is ``6``. It must be an integer
from ``0`` to ``6`` (otherwise, a ``42601`` error). It sets the fraction of a
second and the type of the result.

``CURRENT_TIMESTAMP`` can be the ``DEFAULT`` of a column (see
:doc:`create-table`).

``CURRENT_TIMESTAMP`` is different from ``LOCALTIMESTAMP``, which gives the
same date and time, but without the time zone.'
	},
	FunctionDoc{
		name:              'CURRVAL'
		category:          'Sequence'
		short_description: 'Last value of a sequence in this session'
		long_description:  '``CURRVAL`` is the value that ``NEXT VALUE FOR`` (see
:ref:`expressions:NEXT VALUE FOR`) last returned for the sequence ``name`` in
this session (connection). Usually, you use it to get a generated key after
an :doc:`insert`.

``name`` is a string, as in PostgreSQL. vsql reads it as an identifier:
``\'seq1\'`` is the sequence ``SEQ1``, and ``\'"seq1"\'`` is ``seq1``. It can have
a schema, such as ``\'myschema.seq1\'``. Otherwise, the sequence is in the
current schema. A sequence that does not exist is a ``42P01`` error.

If this session did not take a value from the sequence, it is a ``55000``
error. When a different session takes values from the same sequence, the value
does not change. A rollback does not change it, the same as the sequence. It is
always a ``BIGINT``, for all types of sequence.

``CURRVAL`` is NOT DETERMINISTIC. Thus, a ``CHECK`` constraint or a generated
column cannot use it.'
	},
	FunctionDoc{
		name:              'DATE_TRUNC'
		category:          'Date and Time'
		short_description: 'Round a datetime down to the start of a unit'
		long_description:  "Rounds a date, time or timestamp (with or without a time zone) down to the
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
NULL source gives NULL, and a NULL field is an error."
	},
	FunctionDoc{
		name:              'DECOMPRESS'
		category:          'Compression'
		short_description: 'Decompress a gzip binary string'
		long_description:  'Decompresses a binary string that is gzip (RFC 1952), such as the result of
``COMPRESS`` or a file that ``gzip`` made. ``DECOMPRESS(COMPRESS(x))`` is
always ``x``. Octets that are not gzip are a ``22023`` error. This includes
gzip that is cut short, or that has an incorrect CRC. gzip with more than one
member (such as two gzip files, one after the other) decompresses to all of
their octets.

The result is a ``BINARY VARYING``, or a ``BINARY LARGE OBJECT`` for a
``BINARY LARGE OBJECT``. A ``BINARY VARYING`` result that is longer than
10485760 octets (the longest ``BINARY VARYING``) is a ``22001`` error. The
error occurs immediately when the result is too long. Thus, a short argument
cannot use a large quantity of memory first.

``DECOMPRESS`` is a vsql extension flagged by ``V406-06`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'DECRYPT'
		category:          'Encryption'
		short_description: 'Decrypt the data of ENCRYPT with a key'
		long_description:  'Decrypts the data of ``ENCRYPT`` with the key in the second argument and the
method in the third argument. They must be the same as for the encryption. The
result is a binary string, also if the original value was a character string.
For ``AES_256_GCM``, ``DECRYPT_AES`` can return the text.

A wrong key or a different method is a ``22V01`` error. The error is the same
for data that changed, or that is too short to have a nonce and a tag. A key
that does not have the length of the method is a ``22023`` error. A method that
does not exist is also a ``22023`` error.

``DECRYPT`` is a vsql extension flagged by ``V409-02`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'DECRYPT_AES'
		category:          'Encryption'
		short_description: 'Decrypt the base64 text of ENCRYPT_AES'
		long_description:  "Decrypts the base64 text of ``ENCRYPT_AES`` with a 32 octet key, and returns
the original text. It is the same as ``DECRYPT(BASE64_TO_BINARY(text), key,
'AES_256_GCM')``, as text.

Text that is not base64 is a ``22018`` error. A value that is not UTF-8
(because a binary string was encrypted) is a ``22021`` error. Otherwise, the
errors are the same as ``DECRYPT``.

``DECRYPT_AES`` is a vsql extension flagged by ``V409-04`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'DEGREES'
		category:          'Trigonometric'
		short_description: 'Radians to degrees'
		long_description:  'Converts an angle in radians to degrees. A result that is too large to be a
``DOUBLE PRECISION`` is a ``22003`` error (numeric value out of range).

``DEGREES`` is a vsql extension flagged by ``V403-08`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'DELETE_FILE'
		category:          'File'
		short_description: 'Delete a file'
		long_description:  'Deletes the file at ``path``. The result is ``TRUE`` if it deleted the file,
and ``FALSE`` if the file does not exist. You must be able to change the path.
A directory is a ``22023`` error (see ``REMOVE_DIR``).

``DELETE_FILE`` is a vsql extension flagged by ``V416-06`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'DENSE_RANK'
		category:          'Aggregate'
		short_description: 'Rank of a hypothetical row, without gaps'
		long_description:  'The rank that a hypothetical row with the values would have if it was added to
the group, without gaps. It is one more than the number of distinct values (of
all of the sort keys) before it. Rows that are equal to it do not change its rank.

The hypothetical row has a value for each sort key. Thus, the number of
arguments must be the same as the number of sort keys (otherwise it is a
``42601`` error). Each argument must be comparable with its sort key (otherwise
it is a ``42883`` error). Rows with a ``NULL`` sort key are not ignored.'
	},
	FunctionDoc{
		name:              'DIAGNOSTICS'
		category:          'Diagnostics'
		short_description: 'Any item of the diagnostics area of the previous statement'
		long_description:  '``DIAGNOSTICS`` returns an item of the diagnostics area. The item is its name in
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
(without ``START TRANSACTION``).'
	},
	FunctionDoc{
		name:              'DIR_EXISTS'
		category:          'File'
		short_description: 'If a directory exists'
		long_description:  '``TRUE`` if ``path`` is a directory (also ``/`` and the directories before a
name). ``FALSE`` if it is a file, does not exist, or is not given.

``DIR_EXISTS`` is a vsql extension flagged by ``V416-10`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ENCRYPT'
		category:          'Encryption'
		short_description: 'Encrypt a value with a key and a method'
		long_description:  'Encrypts the first argument (a character string is encrypted as its UTF-8
octets) with the key in the second argument and the method in the third
argument (in upper or lower case):

.. list-table::
   :header-rows: 1

   * - Method
     - Key length (octets)

   * - ``AES_128_GCM``
     - 16
   * - ``AES_256_GCM``
     - 32
   * - ``CHACHA20_POLY1305``
     - 32

A key that does not have the length of the method is a ``22023`` error. A method
that does not exist is also a ``22023`` error. A result that is longer than 10485760 octets (the longest
``BINARY VARYING``) is a ``22001`` error.

``ENCRYPT`` is a vsql extension flagged by ``V409-01`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ENCRYPT_AES'
		category:          'Encryption'
		short_description: 'Encrypt text with AES_256_GCM as base64'
		long_description:  "Encrypts text with ``AES_256_GCM`` and a 32 octet key, and returns the
encrypted data as base64. It is the same as ``BINARY_TO_BASE64(ENCRYPT(text,
key, 'AES_256_GCM'))``. ``DECRYPT_AES`` decrypts it.

A key that is not 32 octets is a ``22023`` error. A result that is longer than
10485760 characters (the longest ``CHARACTER VARYING``) is a ``22001`` error.

``ENCRYPT_AES`` is a vsql extension flagged by ``V409-03`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'ENDS_WITH'
		category:          'String'
		short_description: 'Whether a string ends with a suffix'
		long_description:  '``TRUE`` if ``STRING`` ends with ``SUFFIX``. It works the same way as
`STARTS_WITH`_, but compares the end of the string.

``ENDS_WITH`` is a vsql extension flagged by ``V404-13`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ERF'
		category:          'Error and Gamma'
		short_description: 'Error function'
		long_description:  'The error function, which is between -1 and 1. The probability that a normally
distributed value is less than ``x`` is ``0.5 * ERFC(-(x - mean) / (sd *
SQRT(2)))``.

``ERF`` is a vsql extension flagged by ``V403-14`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ERFC'
		category:          'Error and Gamma'
		short_description: 'Complementary error function'
		long_description:  'The complementary error function, ``1 - ERF(x)``, which is between 0 and 2.
It is more accurate than ``1 - ERF(x)`` for a large ``x``, where the result is
very small.

``ERFC`` is a vsql extension flagged by ``V403-15`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ERROR'
		category:          'Utility'
		short_description: 'Fail the statement with a message'
		long_description:  "``ERROR(message)`` stops the statement with the message, as a ``45000`` error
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

``ERROR`` is a vsql extension flagged by ``V414-01`` (see :doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'EVERY'
		category:          'Aggregate'
		short_description: '``TRUE`` if every value is ``TRUE``'
		long_description:  '``EVERY(CONDITION)`` returns ``TRUE`` if every value is ``TRUE``, and ``FALSE``
if any value is ``FALSE``. ``UNKNOWN`` values are ``NULL``, so they are ignored like any other
``NULL``. If there are no values (or they are all ``UNKNOWN``) the result is
``UNKNOWN``.

``CONDITION`` must be a ``BOOLEAN``, such as a column or a condition like
``price > 10``, otherwise it is a ``42883`` error.'
	},
	FunctionDoc{
		name:              'EXP'
		category:          'Exponent and Logarithm'
		short_description: '*e* raised to a power'
		long_description:  'Exponential, *e* (2.718281828459...) raised to the power of the argument. The
result is always greater than 0, so an argument greater than about 709.78 (the
result is too large) or less than about -745.13 (the result is too small) is a
``22003`` error.

``EXP(1)`` is *e* itself, there is no separate ``E()`` function.'
	},
	FunctionDoc{
		name:              'EXPLAIN'
		category:          'Diagnostics'
		short_description: 'The plan of a statement'
		long_description:  'The plan of ``statement`` (a query, ``UPDATE`` or ``DELETE``), with a row for
each step. See :doc:`explain` for the meaning of each column.'
	},
	FunctionDoc{
		name:              'EXTRACT'
		category:          'Date and Time'
		short_description: 'One field of a datetime'
		long_description:  "Returns one field of a date, time or timestamp, with or without a time zone.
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
The result has the sign of the interval."
	},
	FunctionDoc{
		name:              'FACTORIAL'
		category:          'Arithmetic'
		short_description: 'Factorial of an integer'
		long_description:  'The factorial of an integer: the product of every integer from 1 to the
argument, and ``FACTORIAL(0)`` is 1. A ``SMALLINT`` or ``INTEGER`` is converted
to a ``BIGINT``. The result is an exact ``NUMERIC``, so a large factorial keeps
every digit.

A negative argument, or one greater than 449 (the result would have more than
1000 digits, the largest ``NUMERIC``), is a ``22003`` error (numeric value out
of range).

``FACTORIAL`` is a vsql extension flagged by ``V403-11`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'FILE_EXISTS'
		category:          'File'
		short_description: 'If a file exists'
		long_description:  '``TRUE`` if ``path`` is a file. ``FALSE`` if it is a directory (see
``DIR_EXISTS``), does not exist, or is not given.

``FILE_EXISTS`` is a vsql extension flagged by ``V416-04`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'FILE_SIZE'
		category:          'File'
		short_description: 'Size of a file in octets'
		long_description:  'The number of octets in the file at ``path``. If the file does not exist, it
is a ``58P01`` error. A directory is a ``22023`` error.

``FILE_SIZE`` is a vsql extension flagged by ``V416-05`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'FLOOR'
		category:          'Rounding'
		short_description: 'Round down to an integer'
		long_description:  'Round down to the nearest integer (towards negative infinity), so
``FLOOR(-3.3)`` is -4.

A ``NUMERIC`` or ``DECIMAL`` argument returns a ``NUMERIC`` with a scale of 0.
It has one more digit than the integer part of the argument, because rounding
down may need one, such as ``FLOOR(-9.5)`` is -10. A ``SMALLINT``, ``INTEGER``
or ``BIGINT`` argument is already an integer, so it is returned as it is, with
the same type. A ``REAL`` argument returns a ``DOUBLE PRECISION``.'
	},
	FunctionDoc{
		name:              'FORMAT'
		category:          'String'
		short_description: 'Build a string from a template'
		long_description:  "Returns ``TEMPLATE`` with each specifier replaced by an argument, like
``format()`` in PostgreSQL. The arguments can be of any type. Each specifier
is:

.. code-block:: text

  % [ position $ ] [ - ] [ width | * | * position $ ] type

The ``type`` is one of:

.. list-table::
  :header-rows: 1

  * - Type
    - Result
    - ``NULL``

  * - ``s``
    - The value as text, the same as vsql shows it. A datetime or interval has
      no keyword (``2026-12-14``, not ``DATE '2026-12-14'``). A binary string
      is its hexadecimal digits, and a ``JSON`` is JSON text.
    - An empty string.

  * - ``I``
    - The text of the value as a delimited identifier, like ``QUOTE_IDENT``.
      An empty string is a ``22023`` error.
    - A ``22004`` error.

  * - ``L``
    - The value as a literal, like ``QUOTE``, such as ``'it''s'``, ``42`` or
      ``DATE '2026-12-14'``.
    - The word ``NULL``.

``%%`` is one ``%``. Each specifier uses the next argument, which is the one
after the last argument that was used. A ``position`` (from 1, followed by
``$``) picks an argument instead, so ``%2$s %1$s`` swaps two arguments, and
``%1$s %s`` uses the first and then the second. An argument that is never used
is not an error.

The ``width`` is the least number of characters. Spaces are added on the left,
or on the right with ``-``. A longer value is not cut. ``*`` takes the width from
the next argument, and ``*n$`` from argument ``n``. A negative width from an
argument is on the right, and a ``NULL`` width is 0. The width argument must be
an integer or a character string that is an integer.

If ``TEMPLATE`` is ``NULL``, the result is ``NULL``. These are the errors:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``22023`` (invalid parameter value)
    - Too few arguments, a type that is not ``s``, ``I`` or ``L``, a template
      that ends in a specifier, position 0, or ``*n`` without a ``$``.

  * - ``22003``
    - A number in a specifier that is more than 2147483647.

  * - ``22001``
    - A result (or width) that is longer than the maximum length of a
      ``CHARACTER VARYING``.

The result is a ``CHARACTER VARYING``. ``TEMPLATE`` must be a character string.

``FORMAT`` is a vsql extension flagged by ``V404-28`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'FORMAT_SIZE'
		category:          'Utility'
		short_description: 'Format a number of bytes as a size'
		long_description:  "Writes a number of bytes as a size, such as ``24 MB``. ``bytes`` can be an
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
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'GAMMA'
		category:          'Error and Gamma'
		short_description: 'Gamma function'
		long_description:  'The gamma function, which extends the factorial to all numbers:
``GAMMA(n)`` is the factorial of ``n - 1`` for a positive integer ``n``.

It is not defined for 0 and the negative integers, thus they are a ``22003``
error (numeric value out of range). A result that is too large, such as
``GAMMA(172)``, is also a ``22003`` error. A result that is too small, such as ``GAMMA(-200.5)``, is 0.

``GAMMA`` is a vsql extension flagged by ``V403-16`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'GCD'
		category:          'Arithmetic'
		short_description: 'Greatest common divisor'
		long_description:  'The greatest common divisor of two integers, the largest integer that divides
both of them. It is never negative, ``GCD(x, 0)`` is the absolute value of
``x`` and ``GCD(0, 0)`` is 0.

The result has the larger of the two types, such as ``GCD(SMALLINT, BIGINT)
BIGINT``. A result that does not fit in it, such as
``GCD(CAST(-32768 AS SMALLINT), CAST(0 AS SMALLINT))``, is a ``22003`` error
(numeric value out of range).

``GCD`` is a vsql extension flagged by ``V403-12`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'GENERATE_SERIES'
		category:          'Series'
		short_description: 'Rows from a start to a stop, by a step'
		long_description:  'A table with one column, ``GENERATE_SERIES``, and a row for each value from
``start`` to ``stop``, adding ``step`` each time. ``stop`` is included if a
step reaches it exactly. It is a quick way to get a run of numbers or dates,
instead of a ``VALUES`` with each one written out.

For numbers, the default ``step`` is ``1``. The arguments must be exact numbers
(``SMALLINT``, ``INTEGER``, ``BIGINT``, ``NUMERIC`` or ``DECIMAL``). The column
has the type of all of the arguments together (see :doc:`numbers`). Thus,
``GENERATE_SERIES(1, 2, 0.5)`` is a ``NUMERIC`` with 1 decimal place. Counting
past the largest (or smallest) value of the type ends the series, since
``stop`` is never past it.

For a ``DATE`` or a ``TIMESTAMP`` (with or without a time zone), ``step`` is
necessary and must be an ``INTERVAL``. The column has the type of the datetime
plus the interval. Each value is ``start`` plus a whole number of
steps, so adding months keeps the day of ``start``. It is a ``22008`` error if
that day is not in a month (such as the 31st), the same as adding the interval
to ``start``. A ``DATE`` cannot have an interval of hours, minutes or seconds.

A negative ``step`` counts down. There are no rows if ``step`` goes away from
``stop`` (such as ``GENERATE_SERIES(5, 1)``), or if any argument is ``NULL``.
A ``step`` of zero is a ``22023`` error. Any other types are a ``42883`` error.

``GENERATE_SERIES`` is a vsql extension flagged by ``V412-01`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'GENERATE_UUID_V4'
		category:          'UUID'
		short_description: 'Generate a random (version 4) UUID'
		long_description:  'A version 4 UUID, which is random (but not the 6 bits of its version and
variant). It is the most usual type of UUID.

``GENERATE_UUID_V4`` is a vsql extension flagged by ``V407-01`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'GENERATE_UUID_V7'
		category:          'UUID'
		short_description: 'Generate a time-ordered (version 7) UUID'
		long_description:  'A version 7 UUID. It starts with the time (in milliseconds after
1970-01-01 00:00:00 UTC, and then a fraction of the millisecond). The remaining
bits are random. They sort in the sequence that vsql made them. Thus, they are
a better primary key than a version 4 UUID. New rows go at the end of the
index, not at a random position in it.

Each UUID that a connection makes is larger than the UUID before it. This is
also true when vsql makes two UUIDs in the same fraction of a millisecond, or
when the clock goes back. UUIDs from different connections at approximately
the same time can be out of sequence.

``GENERATE_UUID_V7`` is a vsql extension flagged by ``V407-02`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'GREATEST'
		category:          'Conditional'
		short_description: 'Greatest of the values'
		long_description:  "``GREATEST`` returns the largest of the values. If a value is ``NULL``, the
result is ``NULL``.

It needs a minimum of two values, and vsql must be able to compare them.
Otherwise, it is a ``42883`` error. Like ``COALESCE``, the type of the result
can hold all of the values. Thus, ``GREATEST(1, 2.5)`` is a ``NUMERIC``.

Strings that are different only in the spaces at their end are equal, such as
``'a'`` and ``'a '``. Thus, the result can be either one. For this reason, a
``CHECK`` constraint or a generated column cannot use ``GREATEST`` of strings
(or of times with a time zone).

See also `LEAST`_."
	},
	FunctionDoc{
		name:              'HASH'
		category:          'Hash'
		short_description: 'Digest of a value with a hash method'
		long_description:  'The digest of the first argument with the method in the second argument (in
upper or lower case). A method that is not one of these is a ``22023`` error:

.. list-table::
   :header-rows: 1

   * - Method
     - Digest length (octets)

   * - ``MD5``
     - 16
   * - ``SHA1``
     - 20
   * - ``SHA224``
     - 28
   * - ``SHA256``
     - 32
   * - ``SHA384``
     - 48
   * - ``SHA512``
     - 64
   * - ``SHA3_224``
     - 28
   * - ``SHA3_256``
     - 32
   * - ``SHA3_384``
     - 48
   * - ``SHA3_512``
     - 64
   * - ``BLAKE2B_256``
     - 32
   * - ``BLAKE2B_512``
     - 64
   * - ``BLAKE2S_256``
     - 32
   * - ``BLAKE3``
     - 32
   * - ``RIPEMD160``
     - 20

``HASH`` is a vsql extension flagged by ``V408-01`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'HEX_TO_BINARY'
		category:          'Encoding'
		short_description: 'Convert hexadecimal digits to a binary string'
		long_description:  'Converts pairs of hexadecimal digits (in upper or lower case) to a binary
string (see :doc:`binary`), one octet for each pair. Anything else, including
an odd number of digits or spaces, is a ``22018`` error. It is the opposite of
``BINARY_TO_HEX``.

``HEX_TO_BINARY`` is a vsql extension flagged by ``V406-02`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'HEX_TO_INTEGER'
		category:          'Number Base'
		short_description: 'Read a hexadecimal integer'
		long_description:  'The same as ``BASE_TO_INTEGER(text, 16)``.

``HEX_TO_INTEGER`` is a vsql extension flagged by ``V403-21`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'IF'
		category:          'Conditional'
		short_description: 'One value if a condition is true, otherwise another'
		long_description:  '``IF(condition, then_value, else_value)`` returns ``then_value`` if the
condition is ``TRUE``. Otherwise, it returns ``else_value``. A condition that is
``FALSE`` or ``UNKNOWN`` (``NULL``) returns ``else_value``.

The condition must be a ``BOOLEAN`` (a search condition, such as
``x > 0 AND y IS NOT NULL``). Otherwise, it is a ``42804`` error. The types of
the two values must be compatible. Like ``COALESCE``, the type of the result
can hold the two values. It needs exactly three arguments.

vsql calculates only the value that it selects. Thus, ``IF(x = 0, 0, 1 / x)``
does not divide by zero.

``IF(c, x, y)`` is the same as:

.. code-block:: sql

  CASE WHEN c THEN x ELSE y END

``IF`` is a vsql extension flagged by ``V401-01`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'INITCAP'
		category:          'String'
		short_description: 'Capitalize the first letter of each word'
		long_description:  "Returns the string with the first letter of each word in upper case and the
rest in lower case. A word is a sequence of letters and digits. All other
characters (such as a space, ``'`` or ``-``) start a new word. The result has
the same type as the input, like ``UPPER`` and ``LOWER``. It uses the same full
Unicode case mappings, thus it can also be truncated with a ``01004`` warning.

``INITCAP`` is a vsql extension flagged by ``V404-04`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'INTEGER_TO_BASE'
		category:          'Number Base'
		short_description: 'Write an integer in a radix from 2 to 36'
		long_description:  'Writes the number with the upper case digits of the radix, without leading
zeros.

``INTEGER_TO_BASE`` is a vsql extension flagged by ``V403-18`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'INTEGER_TO_HEX'
		category:          'Number Base'
		short_description: 'Write an integer in hexadecimal'
		long_description:  'The same as ``INTEGER_TO_BASE(number, 16)``.

``INTEGER_TO_HEX`` is a vsql extension flagged by ``V403-20`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'IP_IN_RANGE'
		category:          'IP Address'
		short_description: 'Whether an IP address is in a CIDR range'
		long_description:  "``TRUE`` if the address is in the CIDR range, such as ``'10.0.0.0/8'`` or
``'2001:db8::/32'``. This is when the first bits of the address are the same as
the range. The prefix length after the ``/`` is the number of these bits. The
other bits of the range can be different from zero.

The address can be its text or its octets (see ``IP_TO_BINARY``). An address
of the other family (IPv4 or IPv6) gives ``FALSE``. An IPv4-mapped IPv6 address
in an IPv4 range also gives ``FALSE``.

An address that is not correct is a ``22018`` error. The range must be an
address, a ``/`` and a prefix length (a maximum of 32 for IPv4, and 128 for
IPv6). Otherwise, it is a ``22023`` error.

``IP_IN_RANGE`` is a vsql extension flagged by ``V417-03`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'IP_TO_BINARY'
		category:          'IP Address'
		short_description: 'Convert an IP address string to 4 or 16 octets'
		long_description:  'Changes the text of an IPv4 address to 4 octets, or an IPv6 address to 16
octets. The digits of an IPv6 address can be uppercase or lowercase. It can
use ``::``, and it can end with an IPv4 address. Text that is not an address
is a ``22018`` error. This includes an IPv4 octet with a leading zero (such as
``010.0.0.1``), and an IPv6 zone ID (such as ``fe80::1%eth0``).

An IPv4-mapped IPv6 address (such as ``::ffff:1.2.3.4``) stays 16 octets. vsql
does not change it to IPv4.

``IP_TO_BINARY`` is a vsql extension flagged by ``V417-01`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'IS_IPV4'
		category:          'IP Address'
		short_description: 'Whether a string is an IPv4 address'
		long_description:  '``TRUE`` if the text is an IPv4 address that ``IP_TO_BINARY`` accepts.
Otherwise, ``FALSE`` (never an error). An IPv4-mapped IPv6 address (such as
``::ffff:1.2.3.4``) is ``FALSE``.

``IS_IPV4`` is a vsql extension flagged by ``V417-04`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'IS_IPV6'
		category:          'IP Address'
		short_description: 'Whether a string is an IPv6 address'
		long_description:  '``TRUE`` if the text is an IPv6 address that ``IP_TO_BINARY`` accepts.
Otherwise, ``FALSE`` (never an error).

``IS_IPV6`` is a vsql extension flagged by ``V417-05`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'JSON'
		category:          'JSON'
		short_description: 'Parse JSON text'
		long_description:  "Parses JSON text (RFC 8259) into a ``JSON`` value. The text must be one JSON
value, with only white space around it. Otherwise, it is a ``22032`` error,
with the position of the first character that is not correct. ``JSON(NULL)`` is
``NULL``, but ``JSON('null')`` is the JSON ``null``. With ``WITH UNIQUE KEYS``,
an object with two members that have the same key is a ``22037`` error.

You cannot cast or assign a character string to a ``JSON``. Thus, use this
function to make a ``JSON`` from text. The text can also be a binary string in UTF8,
UTF16 or UTF32. See :doc:`json` for the encodings, numbers, strings and
limits."
	},
	FunctionDoc{
		name:              'JSON_ARRAY'
		category:          'JSON'
		short_description: 'Make a JSON array'
		long_description:  'Makes a JSON array of the values, in sequence. vsql removes a ``NULL``, but
not with ``NULL ON NULL``. In place of the values, you can use a query with one
column. Then, its rows are the elements.

A character string, number or ``BOOLEAN`` is a string, number or boolean. A
``JSON`` is its own value. With ``FORMAT JSON``, a character string or a binary
string is JSON text, which vsql parses. vsql casts other values to a character
string.

If a value is a ``JSON``, the result is a ``JSON``. Otherwise, it is the JSON
text in a ``CHARACTER VARYING(10485760)``, or the ``RETURNING`` type. A binary
string result is the JSON text in an encoding. See :doc:`json`.'
	},
	FunctionDoc{
		name:              'JSON_ARRAYAGG'
		category:          'JSON'
		short_description: 'Make a JSON array of the values of a group'
		long_description:  'An aggregate function that makes a JSON array of the values of a group. The
sequence of the elements is the sequence of the ``ORDER BY``, or the sequence
of the rows without it. vsql removes a ``NULL``, but not with ``NULL ON NULL``.
With no rows, the result is ``NULL``.

The values and the result are the same as for ``JSON_ARRAY``. See
:doc:`json`.'
	},
	FunctionDoc{
		name:              'JSON_EXISTS'
		category:          'JSON'
		short_description: 'Whether an SQL/JSON path finds an item'
		long_description:  "``TRUE`` if the SQL/JSON path finds at least one item in the ``JSON``, and
``FALSE`` if it finds none. It is ``UNKNOWN`` if the ``JSON`` is ``NULL``.

An error of the path (such as ``'lax $ * 2'`` of a string) is ``FALSE``, unless
``ON ERROR`` is ``TRUE``, ``FALSE``, ``UNKNOWN`` or ``ERROR``. The path must be
a character string literal, and ``PASSING`` gives the values of its variables.
See :doc:`json` for the paths."
	},
	FunctionDoc{
		name:              'JSON_OBJECT'
		category:          'JSON'
		short_description: 'Make a JSON object'
		long_description:  'Makes a JSON object of the members, in sequence. Each member is a key, which is
a character string, and a value, after ``VALUE`` or ``:``. A ``NULL`` key is a
``22004`` error. vsql keeps a member with a ``NULL`` value, but not with
``ABSENT ON NULL``. With ``WITH UNIQUE KEYS``, two members with the same key
are a ``22030`` error.

The values and the result are the same as for ``JSON_ARRAY``. See
:doc:`json`.'
	},
	FunctionDoc{
		name:              'JSON_OBJECTAGG'
		category:          'JSON'
		short_description: 'Make a JSON object of the members of a group'
		long_description:  'An aggregate function that makes a JSON object with a member for each row of a
group. The sequence of the members is the sequence of the rows. A ``NULL`` key
is a ``22004`` error. vsql keeps a member with a ``NULL`` value, but not with
``ABSENT ON NULL``. With ``WITH UNIQUE KEYS``, two rows with the same key are a
``22030`` error. With no rows, the result is ``NULL``.

The member, the values and the result are the same as for ``JSON_OBJECT``. See
:doc:`json`.'
	},
	FunctionDoc{
		name:              'JSON_QUERY'
		category:          'JSON'
		short_description: 'The JSON value that an SQL/JSON path finds'
		long_description:  'The ``JSON`` value that the SQL/JSON path finds in the ``JSON``, which can also
be an array or an object. The JSON ``null`` is the JSON ``null``, not ``NULL``.
``RETURNING`` can be ``JSON``, or a character string or binary string type,
which is the JSON text of the value. ``OMIT QUOTES`` returns the characters of a
string, not its JSON text.

The path must find one item. A wrapper puts the items in an array. Thus, the
path can find a different number of items:

.. list-table::
  :header-rows: 1

  * - Wrapper
    - Array

  * - ``WITHOUT ARRAY WRAPPER`` (the default)
    - Never.

  * - ``WITH ARRAY WRAPPER`` or ``WITH UNCONDITIONAL ARRAY WRAPPER``
    - Always.

  * - ``WITH CONDITIONAL ARRAY WRAPPER``
    - Only when there is more than one item.

When the path finds nothing, the result is ``NULL``, also with a wrapper. When
there is an error, the result is also ``NULL``. ``ON EMPTY`` and ``ON ERROR``
change this. Each one is ``NULL``, ``ERROR``, ``EMPTY ARRAY`` or
``EMPTY OBJECT``. The path must be a character string literal, and ``PASSING``
gives the values of its variables. See :doc:`json` for the paths.'
	},
	FunctionDoc{
		name:              'JSON_SCALAR'
		category:          'JSON'
		short_description: 'Make a JSON scalar from a value'
		long_description:  'Makes a ``JSON`` that is one scalar. A character string is a JSON string. vsql
does not parse it as JSON text (use ``JSON`` for that). A number keeps its
digits and its scale. A ``REAL``, a ``DOUBLE PRECISION`` or a number with an
exponent is approximate.

A datetime is an SQL/JSON datetime. It shows as a string with its ISO 8601
value, but it is a datetime in a path (in ``JSON_ARRAY``, it is a string). You
cannot serialize it as JSON text. ``JSON_SCALAR(NULL)`` is ``NULL``, not the
JSON ``null``.'
	},
	FunctionDoc{
		name:              'JSON_SERIALIZE'
		category:          'JSON'
		short_description: 'JSON text of a JSON value'
		long_description:  'The JSON text of a ``JSON``, without white space. The members of an object
are in the sequence of the text that made them. ``RETURNING`` is the type of
the text. A binary string has the text in the ``ENCODING``, or UTF8 without one
(see :doc:`json`). Text that is longer than this type is a ``22001`` error.
``JSON_SERIALIZE(NULL)`` is ``NULL``, but the JSON ``null`` is the text
``null``.

The value must be a ``JSON``.'
	},
	FunctionDoc{
		name:              'JSON_TABLE'
		category:          'JSON'
		short_description: 'A table of the items that an SQL/JSON path finds'
		long_description:  'A table in ``FROM`` with a row for each item that the SQL/JSON path finds in
the ``JSON``. ``COLUMNS`` has the columns of the table. The path of each column
starts at the item of the row. A ``FOR ORDINALITY`` column is the position of
the item, from 1.

vsql finds the other columns like ``JSON_VALUE``. If the type of a column is
``JSON``, or it has ``FORMAT JSON``, vsql finds it like ``JSON_QUERY``. Without
``PATH``, the path of a column is its name, in lax mode.

A ``NESTED PATH`` has its own columns, with a row for each item that its path
finds in the item of the row. If it finds no items, its columns are ``NULL``.

It needs a correlation name, and it is lateral: it can refer to the tables
before it in ``FROM``. A ``NULL`` gives no rows. When a path has an error, there
are no rows, but not with ``ERROR ON ERROR`` after ``COLUMNS``. The path must be a
character string literal, and ``PASSING`` gives the values of its variables.
See :doc:`json` for the paths and the columns.'
	},
	FunctionDoc{
		name:              'JSON_VALUE'
		category:          'JSON'
		short_description: 'The scalar that an SQL/JSON path finds'
		long_description:  'The SQL value of the one scalar (a string, number or boolean) that the SQL/JSON
path finds in the ``JSON``. Without ``RETURNING``, it is a
``CHARACTER VARYING(10485760)``. ``RETURNING`` can be a different character
string, number, ``BOOLEAN`` or datetime type, and vsql casts the scalar to it.
The JSON ``null`` is ``NULL``.

When the path finds nothing, the result is ``NULL``, but not when ``ON EMPTY``
is ``ERROR`` or ``DEFAULT`` with a value. When there is an error, the result is
``NULL``, but not when ``ON ERROR`` is ``ERROR`` or ``DEFAULT``. For example,
it is an error when the path finds more than one item, or an array. The path must be a character string
literal, and ``PASSING`` gives the values of its variables. See :doc:`json` for
the paths.'
	},
	FunctionDoc{
		name:              'LASTVAL'
		category:          'Sequence'
		short_description: 'Last value taken from any sequence in this session'
		long_description:  '``LASTVAL`` is the last value that this session (connection) took from a
sequence. That is ``NEXT VALUE FOR`` (see :ref:`expressions:NEXT VALUE FOR`), or
the value of an identity column (see :doc:`create-table`). The identity column
can be out of the :doc:`insert`, or set to ``DEFAULT``.

If this session did not take a value from a sequence, it is a ``55000`` error.
Like ``CURRVAL``, other sessions and a rollback do not change it, and it is NOT
DETERMINISTIC.'
	},
	FunctionDoc{
		name:              'LAST_DAY'
		category:          'Date and Time'
		short_description: 'Last day of the month of a date'
		long_description:  'Returns the last day of the month of a date or timestamp (with or without a time
zone), as a ``DATE``. A value ``WITH TIME ZONE`` uses the date in its own time
zone, the same as a ``CAST`` to ``DATE``. A NULL source gives NULL.

``LAST_DAY`` is a vsql extension flagged by ``V402-22`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'LCM'
		category:          'Arithmetic'
		short_description: 'Least common multiple'
		long_description:  'The least common multiple of two integers, the smallest integer that both of
them divide. It is never negative, and it is 0 if either argument is 0.

The result has the larger of the two types, such as ``LCM(SMALLINT, BIGINT)
BIGINT``. A result that does not fit in it is a ``22003`` error (numeric value
out of range).

``LCM`` is a vsql extension flagged by ``V403-13`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'LEAST'
		category:          'Conditional'
		short_description: 'Least of the values'
		long_description:  "``LEAST`` returns the smallest of the values. If a value is ``NULL``, the
result is ``NULL``.

It needs a minimum of two values, and vsql must be able to compare them.
Otherwise, it is a ``42883`` error. Like ``COALESCE``, the type of the result
can hold all of the values. Thus, ``LEAST(1, 2.5)`` is a ``NUMERIC``.

Strings that are different only in the spaces at their end are equal, such as
``'a'`` and ``'a '``. Thus, the result can be either one. For this reason, a
``CHECK`` constraint or a generated column cannot use ``LEAST`` of strings (or
of times with a time zone).

See also `GREATEST`_."
	},
	FunctionDoc{
		name:              'LEFT'
		category:          'String'
		short_description: 'First characters or octets of a string'
		long_description:  'Returns the first ``n`` characters of a string, or the whole string if it is
shorter. A negative ``n`` returns all but the last ``-n`` characters, which is
an empty string when the string is not longer than ``-n``. A binary string (see
:doc:`binary`) is counted in octets.

The result is a varying string with the length of the argument, like
``SUBSTRING``, so a ``CHARACTER(5)`` is a ``CHARACTER VARYING(5)``. Its padding
is kept. A large object stays a large object. See also ``RIGHT``.

``LEFT`` is a vsql extension flagged by ``V404-16`` (see :doc:`sql-flagging`).
``LEFT`` is still a join (as in ``LEFT JOIN``), since a join is never followed
by ``(``.'
	},
	FunctionDoc{
		name:              'LENGTH'
		category:          'String'
		short_description: 'Number of characters in a string, or bytes in a binary string'
		long_description:  '``LENGTH`` of a character string is the same as ``CHAR_LENGTH``: the number of
characters, where a multibyte character counts as one. Spaces at the end are counted, and so is
the padding of a ``CHARACTER(n)``. The length of an empty string is 0.

The length of a binary string (see :doc:`binary`) is its number of octets, the
same as ``OCTET_LENGTH``.

``LENGTH`` is a vsql extension flagged by ``V404-10`` (see
:doc:`sql-flagging`). The standard name is ``CHAR_LENGTH``.'
	},
	FunctionDoc{
		name:              'LEVENSHTEIN'
		category:          'Fuzzy Matching'
		short_description: 'Edit distance between two strings'
		long_description:  "The edit distance between two strings: the smallest number of inserts, deletes
and substitutions of one character that change ``A`` into ``B``. Each of them
costs 1. It counts characters, not bytes (the same as ``CHAR_LENGTH``), so
``LEVENSHTEIN('£', '$')`` is 1. The padding of a ``CHARACTER`` is counted too.

The comparison is by code point, so it is case-sensitive, like the other
comparisons of text in vsql. Use ``UPPER`` on both sides to ignore the case.

``MAX_DISTANCE`` is optional, and must be at least 0 (otherwise it is a
``22023`` error). With it, the result is the distance if it is at most
``MAX_DISTANCE``, otherwise ``MAX_DISTANCE + 1``. Only a band of the table
(``2 * MAX_DISTANCE + 1`` characters wide) is calculated, and it stops early,
so ``WHERE LEVENSHTEIN(a, b, 2) <= 2`` is fast even for long strings.

The result is an ``INTEGER``. If an argument is ``NULL``, the result is
``NULL``. Binary strings are not accepted. It is an O(n·m) algorithm without
``MAX_DISTANCE``, so it is slow for long strings.

``LEVENSHTEIN`` is a vsql extension flagged by ``V404-26`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'LGAMMA'
		category:          'Error and Gamma'
		short_description: 'Natural logarithm of the gamma function'
		long_description:  'The natural logarithm of the absolute value of the gamma function, so
``LGAMMA(x)`` is ``LN(ABS(GAMMA(x)))``, but without the error when
``GAMMA(x)`` is too large. As for ``GAMMA``, 0 and the negative integers are a
``22003`` error. Only an argument more than approximately ``2.55e305`` is too
large.

``LGAMMA`` is a vsql extension flagged by ``V403-17`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'LIKE_ESCAPE'
		category:          'Quoting and Escaping'
		short_description: 'Escape the special characters of a LIKE pattern'
		long_description:  "Returns ``STRING`` with an escape character before each ``%``, ``_`` and
escape character. Thus, the result is a ``LIKE`` pattern that matches only
``STRING`` itself, when the ``LIKE`` has the same ``ESCAPE``. Use it for a
pattern that is made from a column or a parameter, which could have a ``%`` or
a ``_`` that would match too much.

``ESCAPE_CHARACTER`` is a backslash (``\\``) if it is not given. It must be
exactly one character, otherwise it is a ``22019`` invalid escape character
error, the same as for ``ESCAPE``. A ``LIKE`` has no escape character without
``ESCAPE``, so remember to add ``ESCAPE '\\'``. If an argument is ``NULL``, the
result is ``NULL``.

Each character is escaped only once, which is the same as escaping the escape
character first. The result is a ``CHARACTER VARYING``. See also
`SIMILAR_ESCAPE`_.

``LIKE_ESCAPE`` is a vsql extension flagged by ``V404-24`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'LISTAGG'
		category:          'Aggregate'
		short_description: "Join the group's strings into one"
		long_description:  "Joins the string values into one string, with the separator between them. The
values are in the order of the ``WITHIN GROUP``, which can sort by any
expression (not only the value). Values that are equal for every sort key are
in the order that they are read in. The separator (and filler) must be a string
literal.

With ``DISTINCT``, each value is only used once, in the position where it is
first seen. Values are the same if they are equal with ``=``, so ``'a'`` and
``'a  '`` are the same value.

The result cannot be longer than 10485760 characters (the longest
``VARCHAR``). The overflow clause tells what to do with a longer result:

.. list-table::
  :header-rows: 1

  * - Overflow
    - Result

  * - ``ON OVERFLOW ERROR`` (the default)
    - A ``22001`` error.

  * - ``ON OVERFLOW TRUNCATE ['filler'] WITHOUT COUNT``
    - The values that fit, then the separator and the filler (the default
      filler is ``'...'``).

  * - ``ON OVERFLOW TRUNCATE ['filler'] WITH COUNT``
    - The same, then the number of values that are not in the result, in
      parentheses, such as ``a, b, c, ...(5)``.

A value that is not a string is a ``42883`` error. Use a ``CAST`` to join other
types, such as ``LISTAGG(CAST(id AS VARCHAR(20)), ', ')``."
	},
	FunctionDoc{
		name:              'LN'
		category:          'Exponent and Logarithm'
		short_description: 'Natural logarithm'
		long_description:  'Natural logarithm (base *e*). The argument must be greater than 0, otherwise
it is a ``2201E`` error (invalid argument for natural logarithm).'
	},
	FunctionDoc{
		name:              'LOCALTIME'
		category:          'Date and Time'
		short_description: 'Current time without a time zone'
		long_description:  'Gives the time without the time zone (such as ``15:45:55``) in the time zone
of the session.

The precision is optional, and the default is ``0``. It must be an integer
from ``0`` to ``6`` (otherwise, a ``42601`` error). It sets the fraction of a
second and the type of the result.

``LOCALTIME`` is different from ``CURRENT_TIME``, which gives the same time,
but with the time zone.'
	},
	FunctionDoc{
		name:              'LOCALTIMESTAMP'
		category:          'Date and Time'
		short_description: 'Current date and time without a time zone'
		long_description:  'Gives the date and time without the time zone (such as
``2022-03-24 15:45:55.123456``) in the time zone of the session.

The precision is optional, and the default is ``6``. It must be an integer
from ``0`` to ``6`` (otherwise, a ``42601`` error). It sets the fraction of a
second and the type of the result.

``LOCALTIMESTAMP`` is different from ``CURRENT_TIMESTAMP``, which gives the
same date and time, but with the time zone.'
	},
	FunctionDoc{
		name:              'LOG'
		category:          'Exponent and Logarithm'
		short_description: 'Logarithm in any base'
		long_description:  '``LOG(BASE, NUMBER)`` is the logarithm of ``NUMBER`` in ``BASE``, so ``LOG(2, 8)`` is 3. ``NUMBER`` must be
greater than 0, and ``BASE`` must be greater than 0 and not 1, otherwise it is a
``22003`` error (numeric value out of range). A ``BASE`` between 0 and 1 gives
the negative of the logarithm in ``1 / BASE``.

``LOG(10, x)`` is the same as ``LOG10(x)``, and ``LN(x)`` is the logarithm in
base *e*. There is no ``LOG`` with one argument, because other databases
disagree on its base.'
	},
	FunctionDoc{
		name:              'LOG10'
		category:          'Exponent and Logarithm'
		short_description: 'Logarithm in base 10'
		long_description:  'Logarithm in base 10, the same as ``LOG(10, NUMBER)``. The argument must be
greater than 0, otherwise it is a ``22003`` error (numeric value out of range).'
	},
	FunctionDoc{
		name:              'LOWER'
		category:          'String'
		short_description: 'Convert a string to lower case'
		long_description:  "Returns the input string converted to lower-case. The result has the same type
as the input, such as ``CHARACTER(5)`` for ``LOWER('Hello')``.

The full Unicode case mappings are used, thus a character can become more
than one character. A result that is longer than the maximum length of the type
is truncated. If a removed character is not a space, there is a ``01004``
warning. See ``UPPER`` for an example."
	},
	FunctionDoc{
		name:              'LPAD'
		category:          'String'
		short_description: 'Pad the start of a string'
		long_description:  'Pads the start of ``STRING`` to ``LENGTH`` characters. ``PADDING`` is repeated
as many times as it fits, and the last one is cut short. If it is not provided,
it is a space, and if it is empty, nothing is added.

If ``STRING`` is already longer, it is cut to ``LENGTH`` characters by removing
characters from the end. A ``LENGTH`` of less than 1 is an empty string.
``LENGTH`` must be an exact number without a scale, such as an ``INTEGER``.

`RPAD`_ works the same way, but pads the end.'
	},
	FunctionDoc{
		name:              'LTRIM'
		category:          'String'
		short_description: 'Remove characters from the start of a string'
		long_description:  'Works like `BTRIM`_, but only removes the ``CHARACTERS`` from the start of
``STRING``.'
	},
	FunctionDoc{
		name:              'MAKE_DATE'
		category:          'Date and Time'
		short_description: 'Date from its year, month and day'
		long_description:  'Makes a ``DATE`` from its year, month and day. Each one is an integer
(``SMALLINT``, ``INTEGER`` or ``BIGINT``). A different number is a ``42883``
error.

Each field must be correct alone: the year from 1 to 9999, the month from 1
to 12, and a day of that month (February 29 only in a leap year). Otherwise, it
is a ``22007`` error (invalid datetime format), the same as a ``CAST`` of a
string that is not a correct date. A field out of range never goes into the
next unit, as in the ``DATE`` function of a spreadsheet. Thus,
``MAKE_DATE(2024, 13, 1)`` is an error, not January 2025.

``MAKE_DATE`` is a vsql extension flagged by ``V402-09`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'MAKE_DIR'
		category:          'File'
		short_description: 'Create a directory'
		long_description:  'Makes a directory at ``path``, and the directories before it that do not
exist. The result is ``TRUE`` if it made the directory, and ``FALSE`` if the
directory exists. You must be able to change the path. A file at ``path`` is a
``22023`` error. A file before it is a ``58P01`` error.

``MAKE_DIR`` is a vsql extension flagged by ``V416-07`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'MAKE_INTERVAL'
		category:          'Date and Time'
		short_description: 'Build an interval from numbers'
		long_description:  'Makes an interval from numbers (usually columns), without a string literal or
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
the same.'
	},
	FunctionDoc{
		name:              'MAKE_TIME'
		category:          'Date and Time'
		short_description: 'Time from its hour, minute and second'
		long_description:  "Makes a ``TIME(6) WITHOUT TIME ZONE`` from its hour, minute and second. The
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
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'MAKE_TIMESTAMP'
		category:          'Date and Time'
		short_description: 'Timestamp from its fields'
		long_description:  'Makes a ``TIMESTAMP(6) WITHOUT TIME ZONE`` from its fields. The date fields
are the same as in ``MAKE_DATE``. The time fields are the same as in
``MAKE_TIME``, with the leap second. A leap second can go into the next day,
but not after 9999-12-31 (a ``22007`` error).

``MAKE_TIMESTAMP`` is a vsql extension flagged by ``V402-11`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'MAKE_TIMESTAMPTZ'
		category:          'Date and Time'
		short_description: 'Timestamp with a time zone from its fields'
		long_description:  "(and the same with a ``DOUBLE PRECISION`` second).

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
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'MAX'
		category:          'Aggregate'
		short_description: 'Maximum value'
		long_description:  'Returns the maximum value, using the same rules as ``>``. The value can be any
type, including a ``BOOLEAN`` (``TRUE`` is greater than ``FALSE``), a date or
time, or a string. The result has the same type as the values.

``DISTINCT`` does not change the result.'
	},
	FunctionDoc{
		name:              'MD5'
		category:          'Hash'
		short_description: 'MD5 digest in hexadecimal'
		long_description:  'The MD5 digest, as 32 lower case hexadecimal digits.

``MD5`` is a vsql extension flagged by ``V408-02`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'MEDIAN'
		category:          'Aggregate'
		short_description: 'Middle value'
		long_description:  'Returns the middle value. When there is an even number of values it is the
average of the middle two, so the median of 1 and 2 is 1.5.

``MEDIAN(x)`` is the same as ``PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY
CAST(x AS DOUBLE PRECISION))``. The cast is necessary because
``PERCENTILE_CONT`` casts the value between the middle two to the type of the
sort key. Thus, ``PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY x)`` of the
integers 1 and 2 is 1. The result is always a ``DOUBLE PRECISION``, so a
very large ``BIGINT`` or ``DECIMAL`` can lose precision.

The value must be a number, otherwise it is a ``42883`` error. ``NULL`` values
are ignored, with a ``01003`` warning, and if there are no values the result is
``NULL``. ``MEDIAN(DISTINCT x)`` is a ``42601`` error.

``MEDIAN`` is a vsql extension flagged by ``V405-03`` (see
:doc:`sql-flagging`). Use ``PERCENTILE_CONT`` for standard SQL. It is not a
reserved word, so a column or a table can still be called ``median``.'
	},
	FunctionDoc{
		name:              'MESSAGE_TEXT'
		category:          'Diagnostics'
		short_description: 'Message of an error or warning of the previous statement'
		long_description:  'The message of condition ``n`` (1 by default) of the previous statement. If
there is no condition ``n``, it is ``NULL``, such as after a statement that
was successful without a warning. A number less than 1 is an error (``35000``
invalid condition number). It is the same as ``DIAGNOSTICS(MESSAGE_TEXT, n)``.'
	},
	FunctionDoc{
		name:              'MIN'
		category:          'Aggregate'
		short_description: 'Minimum value'
		long_description:  'Returns the minimum value, using the same rules as ``<``. The value can be any
type, including a ``BOOLEAN`` (``FALSE`` is less than ``TRUE``), a date or time,
or a string. The result has the same type as the values.

``DISTINCT`` does not change the result.'
	},
	FunctionDoc{
		name:              'MIN_SCALE'
		category:          'Rounding'
		short_description: 'Fewest decimal places a number needs'
		long_description:  'The fewest decimal places that ``X`` needs to be exactly the same number. It is
the number of decimal places without the zeros at the end, thus
``MIN_SCALE(8.4100)`` is 2. A whole number is 0.

``MIN_SCALE`` is a vsql extension flagged by ``V403-23`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'MOD'
		category:          'Arithmetic'
		short_description: 'Remainder of a division'
		long_description:  '``MOD(DIVIDEND, DIVISOR)`` is the modulus, the remainder of dividing
``DIVIDEND`` by ``DIVISOR``. The result has
the same sign as ``DIVIDEND``, so ``MOD(-7, 3)`` is -1 and ``MOD(7, -3)`` is 1.
A ``DIVISOR`` of 0 is a ``22012`` error (division by zero), for every type.

When both arguments are integers the result has the type of ``DIVISOR`` (the
result is always smaller than it), such as ``MOD(BIGINT, SMALLINT) SMALLINT``.
When either is a ``NUMERIC`` or ``DECIMAL``, the result is a ``NUMERIC`` with
the larger scale of the two. When either is approximate (``REAL`` or
``DOUBLE PRECISION``), the result is a ``DOUBLE PRECISION``.

The standard lets the arguments be only integers (exact numbers with a scale
of 0). An
argument with a scale or an approximate literal, such as ``MOD(5.5, 2)``, is a
vsql extension flagged by ``V403-01`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'MODE'
		category:          'Aggregate'
		short_description: 'Most frequent value'
		long_description:  'Returns the most frequent value of the sort key. When several values are the
most frequent, the result is the first of them in the order of the sort key.
Thus, it is the smallest with ``ASC`` and the largest with ``DESC``. Values are the
same if they are equal with ``=``.

``MODE`` has no arguments (``MODE(x)`` is a ``42883`` error), and it must have
one sort key. The sort key can be any type that you can compare with ``=``,
such as a number, a string or a date. The result has the same type. ``NULL``
values are ignored, with a ``01003`` warning. If there are no values, the
result is ``NULL``.

``MODE`` is a vsql extension flagged by ``V405-01`` (see :doc:`sql-flagging`).
It is not a reserved word, so a column or a table can still be called ``mode``.'
	},
	FunctionDoc{
		name:              'NORMALIZE'
		category:          'String'
		short_description: 'Unicode normalization'
		long_description:  'Returns ``STRING`` in a Unicode normalization form (Unicode Standard Annex
#15). ``NFC`` is canonical composition, ``NFD`` is canonical decomposition,
``NFKC`` is compatibility composition and ``NFKD`` is compatibility
decomposition. The second argument selects the form, and without it the form
is ``NFC``.

Normalization makes strings that are the same text equal. For example, ``é`` is
one character in ``NFC`` and ``e`` followed by a combining acute accent in
``NFD``. ``NFKC`` and ``NFKD`` also replace compatibility characters, such as
the ligature ``ﬁ`` with ``fi`` and ``½`` with ``1⁄2``.

A decomposition can be longer than ``STRING``. Thus, the result is a
``CHARACTER VARYING`` of the maximum length, or a ``CHARACTER LARGE OBJECT`` of
the maximum length for one. The third argument is the length of the result (in
characters, or in ``OCTETS``). A longer result is a ``22001`` error.
A ``NULL`` argument is ``NULL``.'
	},
	FunctionDoc{
		name:              'NOW'
		category:          'Date and Time'
		short_description: 'Wall clock time when it is called'
		long_description:  'Returns the time now. It reads the clock each time that you call it. It does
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
``now()``, because that function exists.'
	},
	FunctionDoc{
		name:              'NULLIF'
		category:          'Conditional'
		short_description: '``NULL`` if two values are equal'
		long_description:  "``NULLIF(VALUE1, VALUE2)`` returns ``NULL`` if ``VALUE1`` and ``VALUE2`` are
equal. Otherwise, it returns ``VALUE1``. The result has the type of ``VALUE1``.

vsql compares the values with ``=``. Thus, ``1`` and ``1.0`` are equal, and
``'a'`` and ``'a '`` are equal. Their types must be compatible. Otherwise, it is
a ``42804`` error. If one of the values is ``NULL``, they are not equal, and
the result is ``VALUE1``.

Use ``NULLIF`` to prevent a division by zero. When ``y`` is 0,
``x / NULLIF(y, 0)`` is ``NULL``, not an error.

``NULLIF(x, y)`` is the same as:

.. code-block:: sql

  CASE WHEN x = y THEN NULL ELSE x END"
	},
	FunctionDoc{
		name:              'OCCURRENCES_REGEX'
		category:          'String'
		short_description: 'How many times a regular expression matches'
		long_description:  'Returns how many times ``PATTERN`` matches ``STRING``. The matches do not
overlap: each match starts at or after the end of the one before it. A match
can be empty (such as ``x*``), and then the next match starts one character
later.

``PATTERN`` is an XQuery regular expression, the same as ``like_regex`` in a
JSON path (see :ref:`regular-expressions:XQuery Regular Expressions`). ``^``
and ``$`` match at the start and the end of ``STRING``. At each position, the
match is the one that a backtracking matcher finds first (see
:ref:`regular-expressions:Matches, Groups and Replacements`).

``FLAGS`` is a string of the XQuery flags (``i``, ``s``, ``m``, ``x`` and
``q``), in any sequence (see :ref:`regular-expressions:Flags`).

The matches start at or after ``START`` (1 when it is not given), counted in
characters, or in bytes of the UTF-8 with ``USING OCTETS``. ``^`` still only
matches at the start of ``STRING``. A ``START`` that is before the first or
after the last character returns ``-1``, even for an empty string. A ``START``
in the middle of a multibyte character starts at the next character.

The result is ``NULL`` if ``PATTERN``, ``FLAGS``, ``STRING`` or ``START`` is
``NULL``. A pattern that is not an XQuery regular expression is an error
(``2201S``), and so is a flag other than the ones above (``2201T``).'
	},
	FunctionDoc{
		name:              'OCTET_LENGTH'
		category:          'String'
		short_description: 'Length of a string in bytes'
		long_description:  'Returns the length in bytes, which is the length of the string encoded as
UTF-8. A character can be 1 to 4 bytes. For a binary string (see
:doc:`binary`), it is the number of octets. The length of a large value is known
without reading it.'
	},
	FunctionDoc{
		name:              'OVERLAY'
		category:          'String'
		short_description: 'Replace part of a string'
		long_description:  "Replaces ``LENGTH`` characters of ``STRING``, starting at ``START``, with
``REPLACEMENT``. ``REPLACEMENT`` can be shorter or longer than the part it
replaces, so the string can shrink or grow. If ``LENGTH`` is not provided, it is
the length of ``REPLACEMENT``, so the same number of characters are
overwritten.

``OVERLAY`` is defined by the SQL standard as:

.. code-block:: sql

  SUBSTRING(STRING FROM 1 FOR START - 1)
    || REPLACEMENT
    || SUBSTRING(STRING FROM START + LENGTH)

So it follows the same rules as ``SUBSTRING`` and ``||``:

- A ``LENGTH`` of 0 inserts ``REPLACEMENT`` before ``START``, and an empty
  ``REPLACEMENT`` deletes the characters.
- A ``START`` after the end of ``STRING`` appends ``REPLACEMENT``, and a
  ``LENGTH`` that goes past the end replaces the rest of ``STRING``.
- A ``START`` before 1 is a ``22011`` error (substring error), because the first
  ``SUBSTRING`` has a negative length.
- A negative ``LENGTH`` is not an error, the rest of ``STRING`` starts earlier
  and repeats some characters. So ``OVERLAY('abcdef' PLACING 'X' FROM 3 FOR -1)``
  is ``'abXbcdef'``.
- ``START`` and ``LENGTH`` must be integers (or a ``NUMERIC`` or ``DECIMAL``
  with a scale of 0), otherwise it is a ``42601`` error.
- The result is a ``CHARACTER VARYING`` that is long enough for both
  ``SUBSTRING`` results and ``REPLACEMENT``, even though the value can never be
  that long.

``USING CHARACTERS`` (the default) counts ``START`` and ``LENGTH`` in
characters, and ``USING OCTETS`` counts them in bytes, like ``SUBSTRING``.
Without ``FOR``, ``USING OCTETS`` replaces as many bytes as there are in
``REPLACEMENT``.

``STRING`` and ``REPLACEMENT`` can also both be binary strings (see
:doc:`binary`), which are counted in octets and cannot have ``USING``. The
result is a ``BINARY VARYING`` (or a ``BINARY LARGE OBJECT`` if either one is)."
	},
	FunctionDoc{
		name:              'PARSE_SIZE'
		category:          'Utility'
		short_description: 'Convert a size to a number of bytes'
		long_description:  "Changes a size, such as ``'23 MiB'``, to a number of bytes. vsql rounds it to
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
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'PERCENTILE_CONT'
		category:          'Aggregate'
		short_description: 'Interpolated value at a fraction of the sorted values'
		long_description:  'The value at ``FRACTION`` (from 0 to 1) of the way through the sorted values,
so ``PERCENTILE_CONT(0.5)`` is the median. The position is ``FRACTION * (N -
1)``, where ``N`` is the number of values. When the position is between two
values, the result is between them in proportion. Thus,
``PERCENTILE_CONT(0.5)`` of 10 and 20 is 15.

There must be one sort key, and it must be a number. ``NULL`` values are
ignored, with a ``01003`` warning, and if there are no values the result is
``NULL``. A ``FRACTION`` that is less than 0 or more than 1 is a ``22003``
error.

The value in between is cast to the type of the sort key before it is returned
as a ``DOUBLE PRECISION``. Thus, the result for integers is truncated to an
integer (``PERCENTILE_CONT(0.5)`` of 1 and 2 is 1). Sort by ``CAST(x AS DOUBLE
PRECISION)`` to keep the fraction.'
	},
	FunctionDoc{
		name:              'PERCENTILE_DISC'
		category:          'Aggregate'
		short_description: 'Value at a fraction of the sorted values'
		long_description:  'The first of the sorted values where at least ``FRACTION`` (from 0 to 1) of the
values are equal to it or before it. Unlike ``PERCENTILE_CONT``, the result is
always one of the values.

There must be one sort key, and it must be a number. ``NULL`` values are
ignored, with a ``01003`` warning, and if there are no values the result is
``NULL``. A ``FRACTION`` that is less than 0 or more than 1 is a ``22003``
error.'
	},
	FunctionDoc{
		name:              'PERCENT_RANK'
		category:          'Aggregate'
		short_description: 'Relative rank of a hypothetical row'
		long_description:  'The relative rank of a hypothetical row with the values, if it was added to
the group. It is the number of rows before it, divided by the number of rows of
the group (without the hypothetical row). If the group has no rows, it is 0. It
is between 0 and 1.

The hypothetical row has a value for each sort key. Thus, the number of
arguments must be the same as the number of sort keys (otherwise it is a
``42601`` error). Each argument must be comparable with its sort key (otherwise
it is a ``42883`` error). Rows with a ``NULL`` sort key are not ignored.'
	},
	FunctionDoc{
		name:              'PI'
		category:          'Trigonometric'
		short_description: 'The constant π'
		long_description:  "π, the ratio of a circle's circumference to its diameter (3.14159265358979...).

``PI`` is a vsql extension flagged by ``V403-05`` (see :doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'POSITION'
		category:          'String'
		short_description: 'Where a string first appears in another'
		long_description:  '``POSITION(SEARCH IN STRING)`` returns the start of the left most (first)
match of ``SEARCH`` within ``STRING``. 1 will be the smallest index on a match and 0 is returned if
``SEARCH`` does not exist in ``STRING``. The position is counted in characters
(a multibyte character counts as one), unless it is ``USING OCTETS``, which
counts the bytes of the UTF-8.

Matching is case-sensitive. An empty ``SEARCH`` is found at the start of any
``STRING`` (even an empty one), so the result is 1.

``SEARCH`` and ``STRING`` can also both be binary strings (see :doc:`binary`),
including a ``BINARY LARGE OBJECT``, and then the position is counted in
octets and cannot have ``USING``.'
	},
	FunctionDoc{
		name:              'POSITION_REGEX'
		category:          'String'
		short_description: 'Where a regular expression matches'
		long_description:  'Returns the position of a match of ``PATTERN`` in ``STRING``, counted from 1,
or 0 when there is no such match. ``PATTERN`` and ``FLAGS`` are the same as
`OCCURRENCES_REGEX`_, and so are the matches: they do not overlap, and they
start at or after ``START`` (1 when it is not given).

``OCCURRENCE`` is the number of the match (1 when it is not given), and
``GROUP`` is the number of a capture group in it, counting each ``(`` from the
left (0, when it is not given, is the whole match). A group in a quantifier is
its last match. The position is the first character of the match (or group),
or the character after it with ``AFTER``.

The result is 0 when:

- ``OCCURRENCE`` is less than 1.
- ``GROUP`` is less than 0 or more than the number of groups.
- The group is not in the match, such as the second group of ``(a)|(b)`` when
  it matches ``a``.
- ``START`` is before the first character or after the last character.

The positions are counted in characters, or in
bytes of the UTF-8 with ``USING OCTETS``.

The result is ``NULL`` if any of the arguments is ``NULL``. A pattern that
is not an XQuery regular expression is an error (``2201S``), and so is an
invalid flag (``2201T``).'
	},
	FunctionDoc{
		name:              'POWER'
		category:          'Exponent and Logarithm'
		short_description: 'A number raised to a power'
		long_description:  '``POWER(BASE, EXPONENT)`` is ``BASE`` raised to the power of ``EXPONENT``. Both are converted to
``DOUBLE PRECISION``, so the result is always approximate, even for integers,
unless either is a ``DECFLOAT``.

- ``POWER(0, 0)`` is 1.
- A ``BASE`` of 0 with a negative ``EXPONENT`` is a ``2201F`` error (invalid
  argument for power function).
- A negative ``BASE`` needs an ``EXPONENT`` that is a whole number, otherwise
  it is a ``2201F`` error.
- A result that is too large or too small (but not 0) is a ``22003`` error,
  such as ``POWER(10, 400)``.'
	},
	FunctionDoc{
		name:              'PRODUCT'
		category:          'Aggregate'
		short_description: 'Every value multiplied together'
		long_description:  'Returns the product of all values (every value multiplied together). Values
can be zero or negative.

The product of integers is an exact ``BIGINT``, and a ``22003`` error is
returned if it is out of range (larger than 9223372036854775807 or less than
-9223372036854775808). Any other number gives an approximate ``DOUBLE
PRECISION``. The scale of an exact product of ``NUMERIC`` or ``DECIMAL``
values is the sum of the scales of all of the values. That scale increases with
the number of rows, and no ``NUMERIC`` type can hold it.

The product of no rows (or only ``NULL`` values) is ``NULL``, not 1. Use
``COALESCE(PRODUCT(x), 1)`` to get 1.

A value that is not a number (such as a ``VARCHAR``) is a ``42883`` error.

``PRODUCT`` is a vsql extension flagged by ``V405-02`` (see
:doc:`sql-flagging`). It is not a reserved word, so a column or a table can
still be called ``product``.'
	},
	FunctionDoc{
		name:              'QUOTE'
		category:          'Quoting and Escaping'
		short_description: 'An SQL literal for a value'
		long_description:  "Returns an SQL literal that results in the same value, and the same kind of
type, when it is used in a statement. It is for building SQL, such as an
``INSERT`` for each row of a table:

.. list-table::
  :header-rows: 1

  * - Value
    - Result

  * - Character string
    - ``'O''Reilly'``: in single quotes, with each ``'`` doubled. The padding
      of a ``CHARACTER(n)`` is kept, and other characters are kept as they are.

  * - Exact number
    - ``42``, ``-7`` or ``1.50``, with the scale of the value.

  * - ``REAL`` or ``DOUBLE PRECISION``
    - ``1.5e0``, the shortest form that results in the same number, with an
      exponent so that it is approximate.

  * - ``DECFLOAT``
    - ``CAST('1.5' AS DECFLOAT(34))``, since there is no ``DECFLOAT`` literal.

  * - ``BOOLEAN``
    - ``TRUE`` or ``FALSE``.

  * - Date, time or timestamp
    - ``DATE '2026-11-17'``, ``TIME '12:30:00'`` or
      ``TIMESTAMP '2026-11-17 12:30:00.123456+10:00'``.

  * - Interval
    - ``INTERVAL '1-02' YEAR(2) TO MONTH``.

  * - Binary string
    - ``X'DEADBEEF'``.

  * - ``NULL`` of any type
    - ``NULL``, the word, not a ``NULL`` value.

The result is a ``CHARACTER VARYING``, or a ``CHARACTER LARGE OBJECT`` for a
``CHARACTER LARGE OBJECT`` or ``BINARY LARGE OBJECT``.

The value is the same, but the declared type might not be: ``QUOTE`` of a
``SMALLINT`` is an ``INTEGER`` literal, and ``NULL`` has no type. That does not
matter in an ``INSERT`` or ``UPDATE``, because the value is stored as the type
of the column.

``QUOTE`` is a vsql extension flagged by ``V404-14`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'QUOTE_IDENT'
		category:          'Quoting and Escaping'
		short_description: 'A delimited identifier for a name'
		long_description:  'Returns a delimited identifier: the name in double quotes, with each ``"``
doubled. It always adds the quotes, so the name keeps its case (a name that
is not quoted is upper case) and can be a reserved word. A qualified name is not
split, so ``QUOTE_IDENT(\'s.t\')`` is ``"s.t"``, which is one name. Use
``QUOTE_IDENT(s) || \'.\' || QUOTE_IDENT(t)`` instead.

If the name is ``NULL``, the result is ``NULL``. An empty name is a ``22023``
error (invalid parameter value), because an identifier cannot be empty.

``QUOTE_IDENT`` is a vsql extension flagged by ``V404-15`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'RADIANS'
		category:          'Trigonometric'
		short_description: 'Degrees to radians'
		long_description:  'Converts an angle in degrees to radians.

``RADIANS`` is a vsql extension flagged by ``V403-09`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'RANDOM'
		category:          'Random'
		short_description: 'Random number from 0 to less than 1, or in a range'
		long_description:  '``RANDOM()`` is a random number that is at least 0 and less than 1.

``RANDOM(min, max)`` is a random number from ``min`` to ``max``. The result has
the type of ``min`` and ``max`` together, the same as a ``CASE`` or a
``UNION``. Thus, ``RANDOM(1, 6)`` is an ``INTEGER``, ``RANDOM(1, 10000000000)`` is
a ``BIGINT`` and ``RANDOM(1.00, 9.99)`` is a ``NUMERIC(3, 2)``:

- An exact number (``SMALLINT``, ``INTEGER``, ``BIGINT``, ``NUMERIC`` or
  ``DECIMAL``) includes both ``min`` and ``max``, and every value with the
  scale of the result is equally likely. ``RANDOM(1.00, 9.99)`` is one of
  ``1.00``, ``1.01``, ..., ``9.99``.
- An approximate number (``REAL`` or ``DOUBLE PRECISION``) or a ``DECFLOAT`` is
  at least ``min`` and less than ``max``, like ``min + RANDOM() * (max - min)``.

If ``min`` is equal to ``max`` the result is ``min``, and if ``min`` is greater
than ``max`` it is a ``22023`` error. If either is ``NULL``, the result is
``NULL``.

It is a different number each time it is called, even in the same statement, so
it cannot be used in a ``CHECK`` constraint.

.. warning::

   ``RANDOM`` is not cryptographically secure: the numbers that it returns can
   be predicted from the ones before it. Use ``RANDOM_BINARY`` or
   ``GENERATE_UUID_V4`` for a value that must not be guessed, such as a token.

``RANDOM()`` is a vsql extension flagged by ``V403-06``, and ``RANDOM(min,
max)`` by ``V403-24`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'RANDOM_BINARY'
		category:          'Random'
		short_description: 'Random bytes'
		long_description:  "``n`` random bytes. The bytes come from a cryptographically secure generator
(unlike ``RANDOM``), so they can be used for tokens, salts and keys.

``n`` can be from 0 (which is ``X''``) to the maximum length of a ``BINARY
VARYING`` (10485760), otherwise it is a ``22023`` error. If ``n`` is ``NULL``,
the result is ``NULL``. It is a different value each time it is called, so it
cannot be used in a ``CHECK`` constraint.

``RANDOM_BINARY`` is a vsql extension flagged by ``V403-26`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'RANDOM_NORMAL'
		category:          'Random'
		short_description: 'Normally distributed random number'
		long_description:  'A random number from a normal distribution with a mean of ``mean`` (0 if it is
left out) and a standard deviation of ``stddev`` (1 if it is left out).

If ``stddev`` is 0 the result is ``mean``, and if it is negative it is a
``22023`` error. If either is ``NULL``, the result is ``NULL``. It is a
different number each time it is called, so it cannot be used in a ``CHECK``
constraint.

``RANDOM_NORMAL`` is a vsql extension flagged by ``V403-25`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'RANK'
		category:          'Aggregate'
		short_description: 'Rank of a hypothetical row'
		long_description:  'The rank that a hypothetical row with the values would have if it was added to
the group. It is one more than the number of rows before it. Rows that are equal to
it do not change its rank.

The hypothetical row has a value for each sort key. Thus, the number of
arguments must be the same as the number of sort keys (otherwise it is a
``42601`` error). Each argument must be comparable with its sort key (otherwise
it is a ``42883`` error). Rows with a ``NULL`` sort key are not ignored.'
	},
	FunctionDoc{
		name:              'READ_DIR'
		category:          'File'
		short_description: 'Files and directories in a directory'
		long_description:  "A table with a row for each file and directory in the directory at ``path``
(but not the files and directories in them), sorted by ``NAME``. The table
shows a name that starts with ``.``, but not ``.`` and ``..``:

.. list-table::
  :header-rows: 1

  * - Column
    - Value

  * - ``NAME``
    - The name of the file or directory, such as ``a.csv``.

  * - ``PATH``
    - Its full path, such as ``/data/a.csv``. You can give it to the other
      file functions.

  * - ``TYPE``
    - ``FILE`` or ``DIRECTORY``.

  * - ``SIZE``
    - The number of octets of a file, or ``NULL`` for a directory.

  * - ``MODIFIED``
    - The time of the last change, in the time zone of the session.

``READ_DIR('/')`` shows the names that are given. Their parent directories
(such as ``/my`` for ``/my/dir``), and the names of ``-fs-write-only``, have a
``NULL`` ``SIZE`` and ``MODIFIED``. The table does not show the name of a file
that does not exist. A ``NULL`` ``path`` gives no rows.

``READ_DIR`` is a vsql extension flagged by ``V416-09`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'READ_FILE'
		category:          'File'
		short_description: 'Text of a file'
		long_description:  'The text of the file at ``path``, which must be UTF-8 (otherwise, a ``22021``
error). If the file does not exist (or is not given), it is a ``58P01`` error. A
directory is a ``22023`` error.

With only ``path``, it reads all of the file. If the file has more characters
than a ``CHARACTER VARYING`` can have (10485760), it is a ``22001`` error.

With ``offset`` and ``size``, it reads a maximum of ``size`` characters, from
the character at ``offset``. ``size`` must be from 0 to 10485760 (otherwise, a
``22023`` error). The first character is 0. A negative ``offset`` is from the
end (-1 is the last character). The ``offset`` must be in the file, or at its
end (which reads nothing). Otherwise, it is a ``22011`` error.

``READ_FILE`` is a vsql extension flagged by ``V416-01`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'REGR_AVGX'
		category:          'Statistical'
		short_description: 'Average of X'
		long_description:  '``REGR_AVGX(Y, X)`` is the average of ``X``. Unlike ``AVG(X)``, it ignores the
rows where ``Y`` is ``NULL``.'
	},
	FunctionDoc{
		name:              'REGR_AVGY'
		category:          'Statistical'
		short_description: 'Average of Y'
		long_description:  '``REGR_AVGY(Y, X)`` is the average of ``Y``. Unlike ``AVG(Y)``, it ignores the
rows where ``X`` is ``NULL``.'
	},
	FunctionDoc{
		name:              'REGR_COUNT'
		category:          'Statistical'
		short_description: 'Number of rows where X and Y are not ``NULL``'
		long_description:  '``REGR_COUNT(Y, X)`` is the number of rows where neither ``Y`` nor ``X`` is
``NULL``. It is 0 when there are no rows.'
	},
	FunctionDoc{
		name:              'REGR_INTERCEPT'
		category:          'Statistical'
		short_description: 'Y intercept of the least-squares line'
		long_description:  '``REGR_INTERCEPT(Y, X)`` is the value of ``Y`` where the line that fits the
points crosses ``X = 0``, ``REGR_AVGY - REGR_SLOPE * REGR_AVGX``.

The result is ``NULL`` if there are no rows, or if every ``X`` is the same
(because the line would be vertical).'
	},
	FunctionDoc{
		name:              'REGR_R2'
		category:          'Statistical'
		short_description: 'Coefficient of determination'
		long_description:  '``REGR_R2(Y, X)`` is the coefficient of determination, between 0 and 1. It is
how well the line fits the points, from 0 (not at all) to 1 (every point is on
the line). It is the square of ``CORR``.

The result is ``NULL`` if there are no rows, or if every ``X`` is the same.
Otherwise, it is 1 if every ``Y`` is the same (because the line is horizontal).'
	},
	FunctionDoc{
		name:              'REGR_SLOPE'
		category:          'Statistical'
		short_description: 'Slope of the least-squares line'
		long_description:  '``REGR_SLOPE(Y, X)`` is the slope of the line that fits the points, which is
how much ``Y`` increases for each 1 that ``X`` increases, ``REGR_SXY /
REGR_SXX``.

The result is ``NULL`` if there are no rows, or if every ``X`` is the same
(because the line would be vertical).'
	},
	FunctionDoc{
		name:              'REGR_SXX'
		category:          'Statistical'
		short_description: 'Sum of squares of X'
		long_description:  '``REGR_SXX(Y, X)`` is the sum of the squares of the differences between each
``X`` and the average of ``X``. It is ``SUM(X * X) - SUM(X) * SUM(X) / N``,
where ``N`` is the number of rows. It is 0 if every ``X`` is the same.'
	},
	FunctionDoc{
		name:              'REGR_SXY'
		category:          'Statistical'
		short_description: 'Sum of products of X and Y'
		long_description:  '``REGR_SXY(Y, X)`` is a sum of products. Each product is the difference
between ``X`` and the average of ``X``, multiplied by the difference between
``Y`` and the average of ``Y``. It is ``SUM(X * Y) - SUM(X) * SUM(Y) / N``,
where ``N`` is the number of rows.'
	},
	FunctionDoc{
		name:              'REGR_SYY'
		category:          'Statistical'
		short_description: 'Sum of squares of Y'
		long_description:  '``REGR_SYY(Y, X)`` is the sum of the squares of the differences between each
``Y`` and the average of ``Y``. It is ``SUM(Y * Y) - SUM(Y) * SUM(Y) / N``,
where ``N`` is the number of rows. It is 0 if every ``Y`` is the same.'
	},
	FunctionDoc{
		name:              'REMOVE_DIR'
		category:          'File'
		short_description: 'Remove an empty directory'
		long_description:  'Removes the directory at ``path``, which must be empty. The result is ``TRUE``
if it removed the directory, and ``FALSE`` if the directory does not exist. You
must be able to change the path. A file (see ``DELETE_FILE``), or a directory
that is not empty, is a ``22023`` error.

``REMOVE_DIR`` is a vsql extension flagged by ``V416-08`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'REPEAT'
		category:          'String'
		short_description: 'Repeat a string'
		long_description:  'Returns the string repeated ``n`` times, or an empty string if ``n`` is 0 or
less. The padding of a ``CHARACTER(n)`` is repeated too. The result is a
``CHARACTER VARYING`` without a maximum length, but one that would be longer
than 10485760 characters is a ``22001`` error.

``REPEAT`` is a vsql extension flagged by ``V404-03`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'REPLACE'
		category:          'String'
		short_description: 'Replace every occurrence in a string'
		long_description:  "``REPLACE(STRING, FROM, TO)`` replaces every occurrence of ``FROM`` in
``STRING`` with ``TO``. The occurrences are found from left to right and do not
overlap, so ``REPLACE('aaa', 'aa', 'b')`` is ``'ba'``. Matching is
case-sensitive and compares characters, not bytes.

An empty ``FROM`` returns ``STRING`` unchanged, and an empty ``TO`` removes
each occurrence. The result is ``NULL`` if any argument is ``NULL``.

The padding of a ``CHARACTER(n)`` is searched like any other character. The
result is a ``CHARACTER VARYING`` without a maximum length, because it can be
longer than ``STRING``.

``REPLACE`` is a vsql extension flagged by ``V404-02`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'RETURNED_SQLSTATE'
		category:          'Diagnostics'
		short_description: 'SQLSTATE of an error or warning of the previous statement'
		long_description:  'The SQLSTATE (see :doc:`sqlstate`) of condition ``n`` (1 by default) of the
previous statement. If there is no condition ``n``, it is ``NULL``, such as
after a statement that was successful without a warning. A number less than 1
is an error (``35000`` invalid condition number). It is the same as
``DIAGNOSTICS(RETURNED_SQLSTATE, n)``.'
	},
	FunctionDoc{
		name:              'REVERSE'
		category:          'String'
		short_description: 'Characters or octets in the opposite order'
		long_description:  'Returns the characters of a string in the opposite order. A binary string (see
:doc:`binary`) is reversed by octet. The result has the same type as the
argument, so the padding of a ``CHARACTER(n)`` ends up at the start.

A character string is reversed by Unicode code point, not by what is seen as a
single character (a grapheme cluster). A character that is made of more than
one code point is not kept. An ``e`` followed by a combining accent (U+0301)
gets the accent on the wrong letter. Emoji that are joined (with U+200D) and
flags (two regional indicators) are split.

``REVERSE`` is a vsql extension flagged by ``V404-11`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'RIGHT'
		category:          'String'
		short_description: 'Last characters or octets of a string'
		long_description:  'Returns the last ``n`` characters of a string, or the whole string if it is
shorter. A negative ``n`` returns all but the first ``-n`` characters. It has
the same types as ``LEFT``.

``RIGHT`` is a vsql extension flagged by ``V404-17`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ROUND'
		category:          'Rounding'
		short_description: 'Round to the nearest integer or decimal place'
		long_description:  'Round to the nearest integer, or to ``PLACES`` decimal places. Half is rounded
away from zero, so ``ROUND(2.5)`` is 3 and ``ROUND(-2.5)`` is -3, for exact and
approximate numbers. ``PLACES`` can be any integer. When it is negative, the
number is rounded to the left of the decimal point, so ``ROUND(1250, -2)`` is
1300.

An exact numeric argument (such as ``INTEGER`` or ``DECIMAL``) returns a
``NUMERIC``. When ``PLACES`` is a constant, it is the scale of the result (but
not more than the scale of the argument, or less than 0). The result has one
more digit for the integer part, because rounding up can need it, such as
``ROUND(9.5)`` is 10. Otherwise, the result has the scale of the argument. A
``REAL`` argument returns a ``DOUBLE PRECISION``.

``ROUND`` is a vsql extension flagged by ``V403-02`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'ROW_COUNT'
		category:          'Diagnostics'
		short_description: 'Rows changed by the previous statement'
		long_description:  'The number of rows that the previous statement inserted, updated or deleted.
It is the same value as :c:func:`SQLRowCount` in libvsql and
``DIAGNOSTICS(ROW_COUNT)``. Thus, it is ``0`` before the first statement. It is
also ``0`` after all other statements, such as DDL, a query (also a query that
calls ``ROW_COUNT()``), or a statement that fails.'
	},
	FunctionDoc{
		name:              'RPAD'
		category:          'String'
		short_description: 'Pad the end of a string'
		long_description:  'Works like `LPAD`_, but pads the end of ``STRING``. A ``STRING`` that is
already longer is still cut by removing characters from the end.'
	},
	FunctionDoc{
		name:              'RTRIM'
		category:          'String'
		short_description: 'Remove characters from the end of a string'
		long_description:  'Works like `BTRIM`_, but only removes the ``CHARACTERS`` from the end of
``STRING``.'
	},
	FunctionDoc{
		name:              'SHA1'
		category:          'Hash'
		short_description: 'SHA-1 digest in hexadecimal'
		long_description:  'The SHA-1 digest, as 40 lower case hexadecimal digits.

``SHA1`` is a vsql extension flagged by ``V408-03`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'SHA256'
		category:          'Hash'
		short_description: 'SHA-256 digest in hexadecimal'
		long_description:  'The SHA-256 digest, as 64 lower case hexadecimal digits.

``SHA256`` is a vsql extension flagged by ``V408-04`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'SHA512'
		category:          'Hash'
		short_description: 'SHA-512 digest in hexadecimal'
		long_description:  'The SHA-512 digest, as 128 lower case hexadecimal digits.

``SHA512`` is a vsql extension flagged by ``V408-05`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'SIGN'
		category:          'Arithmetic'
		short_description: 'Sign of a number: -1, 0 or 1'
		long_description:  'The sign of a number: -1 if it is negative, 0 if it is zero and 1 if it is
positive. An integer returns the same type, a ``NUMERIC`` or ``DECIMAL`` returns
a ``NUMERIC(1)``, and a ``REAL`` returns a ``DOUBLE PRECISION``.

``SIGN`` is a vsql extension flagged by ``V403-04`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'SIMILAR_ESCAPE'
		category:          'Quoting and Escaping'
		short_description: 'Escape the special characters of a SIMILAR TO pattern'
		long_description:  'Returns ``STRING`` with an escape character before each special character of a
``SIMILAR TO`` pattern (``%``, ``_``, ``|``, ``*``, ``+``, ``?``, ``{``,
``(``, ``)``, ``[``, ``]``, ``^`` and ``-``) and before each escape character.
Thus, the result is a ``SIMILAR TO`` pattern that matches only ``STRING``
itself, when the ``SIMILAR TO`` has the same ``ESCAPE``. Use it for a pattern
from a column or a parameter, such as ``C++``. Without it, such a pattern can be
an invalid regular expression (``2201B``), or match too much.

No other character is escaped, such as ``}``, ``.`` or ``:``, because an escape
character before them is an invalid regular expression (``2201B``).

``ESCAPE_CHARACTER`` is a backslash (``\\``) if it is not given, and must be
exactly one character (``22019``), the same as for `LIKE_ESCAPE`_. Each
character is escaped only once. If an argument is ``NULL``, the result is
``NULL``. The result is a ``CHARACTER VARYING``.

``SIMILAR_ESCAPE`` is a vsql extension flagged by ``V404-25`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'SIN'
		category:          'Trigonometric'
		short_description: 'Sine'
		long_description:  'Sine of an angle in radians. The result is between -1 and 1.'
	},
	FunctionDoc{
		name:              'SINH'
		category:          'Trigonometric'
		short_description: 'Hyperbolic sine'
		long_description:  'Hyperbolic sine.'
	},
	FunctionDoc{
		name:              'SLEEP'
		category:          'Utility'
		short_description: 'Wait for a number of seconds'
		long_description:  'Waits for ``seconds`` and returns ``NULL``. The seconds can have a fraction,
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

``SLEEP`` is a vsql extension flagged by ``V414-02`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'SOME'
		category:          'Aggregate'
		short_description: 'Same as ``ANY``'
		long_description:  '``SOME`` is another name for ``ANY``, see ``ANY``.'
	},
	FunctionDoc{
		name:              'SOUNDEX'
		category:          'Fuzzy Matching'
		short_description: 'Code for how a name sounds in English'
		long_description:  'The American Soundex code of a name. Names that sound almost the same in
English have the same code, such as ``R163`` for ``Robert`` and ``Rupert``.
These are the steps:

1. Every character that is not an ASCII letter is ignored, also letters such
   as ``é``. Letters are case-insensitive.
2. The first letter is kept, in upper case.
3. The other letters get a code from the table below.
4. Letters next to each other with the same code are coded once, including the
   first letter (``Pfister`` is ``P236``). A vowel (``A``, ``E``, ``I``, ``O``,
   ``U`` or ``Y``) between them keeps both (``Tymczak`` is ``T522``), but ``H``
   and ``W`` do not (``Ashcraft`` is ``A261``).
5. The vowels, ``H`` and ``W`` are dropped, and the code is padded with zeros
   or cut to 4 characters (``Lee`` is ``L000``).

.. list-table::
  :header-rows: 1

  * - Letters
    - Code

  * - ``B``, ``F``, ``P``, ``V``
    - 1

  * - ``C``, ``G``, ``J``, ``K``, ``Q``, ``S``, ``X``, ``Z``
    - 2

  * - ``D``, ``T``
    - 3

  * - ``L``
    - 4

  * - ``M``, ``N``
    - 5

  * - ``R``
    - 6

The result is a ``CHARACTER VARYING(4)``, which is an empty string when there
are no ASCII letters. If the argument is ``NULL``, the result is ``NULL``.

``SOUNDEX`` is a vsql extension flagged by ``V404-27`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'SPLIT_PART'
		category:          'String'
		short_description: 'Nth part of a string split on a delimiter'
		long_description:  '``SPLIT_PART(STRING, DELIMITER, N)`` splits ``STRING`` on every ``DELIMITER``
and returns field ``N``, where the first field is 1. A negative ``N`` counts
from the end, so -1 is the last field. A field that does not exist is an empty
string, and ``N`` = 0 is a ``22023`` error.

The delimiter is matched as plain text, case-sensitive. An empty delimiter
does not split the string, so it is the only field. The result is a
``CHARACTER VARYING`` with the length of ``STRING``, like ``SUBSTRING``.

``SPLIT_PART`` is a vsql extension flagged by ``V404-07`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'SQRT'
		category:          'Exponent and Logarithm'
		short_description: 'Square root'
		long_description:  'Square root. The result is approximate, even for a perfect square. The argument
cannot be negative, otherwise it is a ``2201F`` error (invalid argument for power
function), because ``SQRT(x)`` is the same as ``POWER(x, 0.5)``.'
	},
	FunctionDoc{
		name:              'STARTS_WITH'
		category:          'String'
		short_description: 'Whether a string starts with a prefix'
		long_description:  '``TRUE`` if ``STRING`` starts with ``PREFIX``. Unlike ``LIKE``, no character is
special, so ``%`` and ``_`` are only themselves. An empty prefix is always
``TRUE``, and a prefix that is longer than the string is ``FALSE``. If either
argument is ``NULL``, the result is ``NULL``.

The comparison is exact, by code point, and case-sensitive. Unlike ``=``,
nothing is padded with spaces, so spaces at the end, and the padding of a
``CHARACTER(n)``, count (see :doc:`text`). Both arguments can also be binary
strings (see :doc:`binary`), which are compared by octet.

``STARTS_WITH`` is a vsql extension flagged by ``V404-12`` (see
:doc:`sql-flagging`). It cannot use an index yet.'
	},
	FunctionDoc{
		name:              'STDDEV_POP'
		category:          'Statistical'
		short_description: 'Population standard deviation'
		long_description:  '``STDDEV_POP(X)`` is the population standard deviation, the square root of
``VAR_POP``.'
	},
	FunctionDoc{
		name:              'STDDEV_SAMP'
		category:          'Statistical'
		short_description: 'Sample standard deviation'
		long_description:  '``STDDEV_SAMP(X)`` is the sample standard deviation, the square root of
``VAR_SAMP``. The result is ``NULL`` if there are less than two values.'
	},
	FunctionDoc{
		name:              'SUBSTRING'
		category:          'String'
		short_description: 'Part of a string'
		long_description:  "Returns part of ``STRING``. The result is a ``CHARACTER VARYING`` with the
maximum length of ``STRING``.

``START`` is 1 for the first character or byte. If ``START`` is after the end,
the result is empty.

If you do not give ``LENGTH``, the result has all of the characters or bytes to
the end. Otherwise, the result has only ``LENGTH`` of them, or fewer if the
string ends first. A negative ``LENGTH`` is a ``22011`` error (substring
error).

``START`` and ``LENGTH`` must be integers (or a ``NUMERIC`` or ``DECIMAL`` with
a scale of 0). Thus, ``SUBSTRING('hello' FROM 2.5)`` is an error. A dynamic
parameter (``?``) can be any number that is a whole number.

``START`` can be before 1, but the positions before the first character are
part of ``LENGTH``. Thus, ``SUBSTRING('hello' FROM 0 FOR 3)`` is ``'he'``, and
``SUBSTRING('hello' FROM -5 FOR 3)`` is empty.

With ``USING CHARACTERS`` (the default), ``START`` and ``LENGTH`` count
characters, and a multibyte character is one character. With ``USING
OCTETS``, they count bytes.

``STRING`` can also be a binary string (see :doc:`binary`). Then it is counted
in octets, and it cannot have ``USING``. The result is a ``BINARY VARYING``
with the maximum length of ``STRING``, or a ``BINARY LARGE OBJECT`` for one.
For a large value, vsql reads only the octets that are in the result.

With ``SIMILAR``, a pattern finds the part of ``STRING`` to return.
``PATTERN`` must have ``ESCAPE_CHARACTER`` followed by a double quote character
two times. Otherwise, it is a ``2200C`` error (invalid use of escape
character). They split it into three patterns. All of ``STRING`` must match
the three patterns together, the same as ``SIMILAR TO`` (see
:doc:`expressions`). The result is the part that matches the middle pattern,
or ``NULL`` if ``STRING`` does not match.

The first pattern matches as little as it can from the start, and the last
pattern matches as little as it can from the end. The middle pattern gets the
remaining part. Each pattern can be empty. Otherwise, it must be a valid
pattern (a ``2201B`` error).

``SUBSTRING(STRING, START, LENGTH)``, with commas, is the same as
``SUBSTRING(STRING FROM START FOR LENGTH)``, and ``LENGTH`` is optional. It is
a vsql extension flagged by ``V404-20`` (see :doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'SUBSTRING_REGEX'
		category:          'String'
		short_description: 'The part of a string that a regular expression matches'
		long_description:  'Returns the characters of a match of ``PATTERN`` in ``STRING``, or ``NULL``
when there is no such match. ``PATTERN`` and ``FLAGS`` are the same as
`OCCURRENCES_REGEX`_, and the match is the same as `POSITION_REGEX`_.
``OCCURRENCE`` is the number of the match (1 when it is not given). ``GROUP``
is the number of a capture group in it (0, when it is not given, is the whole
match). The matches start at or after ``START`` (1 when it is not given). The
positions are counted in characters, or in bytes of the UTF-8 with ``USING
OCTETS``.

The result is ``NULL`` when:

- ``OCCURRENCE`` is less than 1.
- ``GROUP`` is less than 0 or more than the number of groups.
- The group is not in the match.
- ``START`` is before the first character or after the last character.
- An argument is ``NULL``.

An empty match is an empty string.

The result is a ``CHARACTER VARYING`` with the maximum length of ``STRING``, or
a ``CHARACTER LARGE OBJECT`` for one. A pattern that is not an XQuery regular
expression is an error (``2201S``), and so is an invalid flag (``2201T``).'
	},
	FunctionDoc{
		name:              'SUM'
		category:          'Aggregate'
		short_description: 'Sum of the values'
		long_description:  'Returns the sum (total) of all values. The sum of integers is a ``BIGINT``, so
it can be larger than any one value. The sum of exact numbers keeps their scale
but has no limit on the precision. A ``22003`` error is returned if the sum is
out of range for the result type (such as a sum of ``BIGINT`` values that is
larger than 9223372036854775807). The sum of intervals has the same fields,
with a leading field precision of 8. If it does not fit, it is a ``2200P``
error.

The sum of no rows (or only ``NULL`` values) is ``NULL``, not 0. Use
``COALESCE(SUM(x), 0)`` to get 0.

A value that is not a number or an interval (such as a ``VARCHAR``) is a
``42883`` error.'
	},
	FunctionDoc{
		name:              'TAN'
		category:          'Trigonometric'
		short_description: 'Tangent'
		long_description:  'Tangent of an angle in radians.'
	},
	FunctionDoc{
		name:              'TANH'
		category:          'Trigonometric'
		short_description: 'Hyperbolic tangent'
		long_description:  'Hyperbolic tangent. The result is between -1 and 1.'
	},
	FunctionDoc{
		name:              'TEXT_TO_BINARY'
		category:          'Encoding'
		short_description: 'Convert text to its UTF-8 octets'
		long_description:  'Converts text to its UTF-8 octets, as a binary string (see :doc:`binary`).
Thus text can be passed to a function of binary strings, such as ``COMPRESS``
or ``BINARY_TO_BASE64``. A ``CHARACTER(n)`` includes its padding spaces. A
result that is longer than 10485760 octets (the longest ``BINARY VARYING``) is a
``22001`` error. ``BINARY_TO_TEXT`` converts it back.

``TEXT_TO_BINARY`` is a vsql extension flagged by ``V406-07`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'TO_TIMESTAMP'
		category:          'Date and Time'
		short_description: 'Timestamp from a Unix epoch'
		long_description:  'Returns the timestamp that is a number of seconds after 1970-01-01 00:00:00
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
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'TRANSACTION_ACTIVE'
		category:          'Diagnostics'
		short_description: 'Whether a transaction is active after the previous statement'
		long_description:  '``1`` if there is an active transaction after the previous statement.
Otherwise, ``0``. A statement without ``START TRANSACTION`` is a transaction
alone, which stops before the next statement starts. It is the same as
``DIAGNOSTICS(TRANSACTION_ACTIVE)``.'
	},
	FunctionDoc{
		name:              'TRANSLATE'
		category:          'String'
		short_description: 'Replace or remove single characters'
		long_description:  "``TRANSLATE(STRING, FROM, TO)`` replaces each character of ``STRING`` that is in
``FROM`` with the character at the same position in ``TO``. A character of
``FROM`` that has no partner in ``TO`` (because ``TO`` is shorter) is removed,
and extra characters in ``TO`` are not used. If a character is in ``FROM`` more
than once, its first position is used. Characters are compared exactly, so
it is case-sensitive.

It works on characters, not octets, so a multibyte character (such as ``😊``)
is replaced as one character. The result is a ``CHARACTER VARYING`` with the
length of ``STRING``, because it cannot be longer. If any argument is ``NULL``,
the result is ``NULL``.

``TRANSLATE(STRING USING TRANSLITERATION)`` is the standard's transliteration
(F695). It calls the function of the transliteration with ``STRING``. A name
without a schema is in the ``INFORMATION_SCHEMA``, which has:

- ``UPPERCASE`` and ``LOWERCASE``, the same as ``UPPER`` and ``LOWER``.
- ``NFC``, the same as ``NORMALIZE(STRING, NFC)``.

Others can be created with :doc:`create-translation`, and must be used with
their schema (such as ``PUBLIC.MY_TRANSLATION``). The result is a ``CHARACTER
VARYING`` of the maximum length (a ``CHARACTER LARGE OBJECT`` for one) in the
target character set of the transliteration. A ``NULL`` is ``NULL``, and the
function is not called.

``TRANSLATE`` with three arguments is a vsql extension flagged by ``V404-18``
(see :doc:`sql-flagging`). The two are told apart by ``USING``."
	},
	FunctionDoc{
		name:              'TRANSLATE_REGEX'
		category:          'String'
		short_description: 'Replace the matches of a regular expression'
		long_description:  "Returns ``STRING`` with each match of ``PATTERN`` replaced by ``REPLACEMENT``
(``''`` when it is not given, which removes the matches). ``PATTERN`` and ``FLAGS``
are the same as `OCCURRENCES_REGEX`_, and the matches do not overlap. With
``OCCURRENCE``, only the match with that number (from 1) is replaced, and
``OCCURRENCE ALL`` is the same as no ``OCCURRENCE``. The matches start at or
after ``START`` (1 when it is not given), counted in characters, or in bytes of
the UTF-8 with ``USING OCTETS``. The characters before ``START`` do not change.

In ``REPLACEMENT``, ``$N`` is the capture group N, ``$0`` is the whole match,
``\\$`` is a ``$`` and ``\\\\`` is a ``\\``. A group that is not in the match
is an empty string. A digit after the first one is part of ``N`` only if there
are that many groups. With the ``q`` flag, ``REPLACEMENT`` is only text. Any
other ``\\`` or ``$`` is an error (``2201V``).

If there is no match to replace, the result is ``STRING``. This occurs when
``OCCURRENCE`` is less than 1 or more than the number of matches. The result is
``NULL`` when ``START`` is before the first character or after the last
character. It is also ``NULL`` when an argument is ``NULL``.

A match cannot be empty, and ``PATTERN`` cannot match an empty string (as in
XQuery's ``fn:replace``). Both are an error (``2201U``) if there is a match to
replace. Thus, use ``a+`` instead of ``a*``.

Without ``REPLACEMENT`` (or with ``''``), the result is a ``CHARACTER VARYING``
with the maximum length of ``STRING``. Otherwise, it has no maximum length,
because it can be longer than ``STRING``. A ``CHARACTER LARGE OBJECT`` gives a
``CHARACTER LARGE OBJECT``. A pattern that is not an XQuery regular expression
is an error (``2201S``), and so is an invalid flag (``2201T``)."
	},
	FunctionDoc{
		name:              'TRIM'
		category:          'String'
		short_description: 'Remove a character from the ends of a string'
		long_description:  "Removes ``CHARACTER`` from the start (``LEADING``), the end (``TRAILING``) or
both ends (``BOTH``) of ``STRING``, as many times as it is repeated. The result
is a ``CHARACTER VARYING`` with the maximum length of ``STRING``.

If ``LEADING``, ``TRAILING`` or ``BOTH`` is not provided, ``BOTH`` is used.

If ``CHARACTER`` is not provided, a space (``' '``) is used. Only that
character is removed, not other white space such as tabs or new lines.
``CHARACTER`` must be exactly one character, otherwise it is a ``22027`` error
(trim error).

``STRING`` can also be a binary string (see :doc:`binary`). Then
``CHARACTER`` is a binary string of one octet, and its default is ``X'00'``. The result is a ``BINARY VARYING`` with the maximum length of
``STRING``, or a ``BINARY LARGE OBJECT`` for one.

``TRIM(FROM STRING)``, without ``LEADING``, ``TRAILING``, ``BOTH`` or
``CHARACTER``, is a vsql extension flagged by ``V404-01`` (see
:doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'TRIM_SCALE'
		category:          'Rounding'
		short_description: 'Number without trailing zero decimal places'
		long_description:  '``X`` without the trailing zeros after the decimal point (see ``MIN_SCALE``),
so ``TRIM_SCALE(8.4100)`` is 8.41. The zeros of a whole number are kept, so
``TRIM_SCALE(100.0)`` is 100.

Every value of a ``NUMERIC`` or ``DECIMAL`` has exactly the scale of its type,
so ``AVG`` and division can show many zeros, such as ``2.1875000000000000``.
The result of ``TRIM_SCALE`` is a ``DECFLOAT`` instead, which has only the
decimal places of each value (see :doc:`numbers`). An exact number with more
than 34 significant digits is rounded to 34, like a ``CAST`` to a
``DECFLOAT``. A ``DECFLOAT`` that is very small or large (such as
``0.000000123``) is shown with an exponent (``1.23E-7``). Cast the result to a
``NUMERIC`` to use its scale again.

``TRIM_SCALE`` is a vsql extension flagged by ``V403-22`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'TRUNC'
		category:          'Rounding'
		short_description: 'Truncate towards zero'
		long_description:  'Truncate towards zero to an integer, or to ``PLACES`` decimal places, so
``TRUNC(-9.99)`` is -9. ``PLACES`` can be negative, like ``ROUND``, and the type
of the result is the same as ``ROUND``, but without the extra digit.

``TRUNC`` is a vsql extension flagged by ``V403-03`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'TYPEOF'
		category:          'Utility'
		short_description: 'Declared type of an expression'
		long_description:  'Returns the declared type of ``expression`` as a character string, such as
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

``TYPEOF`` is a vsql extension flagged by ``V414-03`` (see :doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'UNICODE'
		category:          'Encoding'
		short_description: 'Unicode code point of a character'
		long_description:  "The Unicode code point of the first character of the string. An empty string is
0, and the padding of a ``CHARACTER(n)`` counts, so
``UNICODE(CAST('' AS CHARACTER(3)))`` is 32 (a space). It is the opposite of
``CHR``.

``UNICODE`` is a vsql extension flagged by ``V404-06`` (see :doc:`sql-flagging`)."
	},
	FunctionDoc{
		name:              'UNQUOTE_IDENT'
		category:          'Quoting and Escaping'
		short_description: 'The name of one part of an identifier'
		long_description:  'Returns the name of one part of an identifier, without the quotes. It is the
opposite of ``QUOTE_IDENT``. The identifier can be a chain of parts with a
``.`` between them, such as ``"PUBLIC"."PRODUCTS"."NAME"``. ``n`` is the
position of the part, from 1, and the default is 1. When ``n`` is negative,
the position is from the end, so -1 is the last part.

A part in double quotes keeps its case, each ``""`` in it is one ``"``, and a
``.`` in it does not split the name. A part without quotes is in upper case, as
in SQL, so ``UNQUOTE_IDENT(\'foo\')`` is ``FOO``.

If a part with that position does not exist, or an argument is ``NULL``, the
result is ``NULL``. A position of 0 is a ``22023`` error (invalid parameter
value). Text that is not an identifier is the same error. Examples are an empty
part, a double quote that is not closed, or a space that is not in double
quotes.

``UNQUOTE_IDENT`` is a vsql extension flagged by ``V404-29`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'UPPER'
		category:          'String'
		short_description: 'Convert a string to upper case'
		long_description:  "Returns the input string converted to upper-case. The result has the same type
as the input, such as ``CHARACTER(5)`` for ``UPPER('Hello')``.

The full Unicode case mappings are used, thus a character can become more
than one character, such as ``ß`` to ``SS``. A result that is longer than the
maximum length of the type is truncated. If a removed character is not a space,
there is a ``01004`` warning."
	},
	FunctionDoc{
		name:              'UUID_TO_BINARY'
		category:          'UUID'
		short_description: 'Convert a UUID string to 16 octets'
		long_description:  'Changes the text of a UUID (with digits in uppercase or lowercase) to its 16
octets. The text must be 8, 4, 4, 4 and 12 hexadecimal digits, with dashes
between the groups. A different text is a ``22018`` error, also without the
dashes or in braces.

``UUID_TO_BINARY`` is a vsql extension flagged by ``V407-03`` (see
:doc:`sql-flagging`).'
	},
	FunctionDoc{
		name:              'VAR_POP'
		category:          'Statistical'
		short_description: 'Population variance'
		long_description:  '``VAR_POP(X)`` is the population variance. It is the average of the squares of
the differences between each value and the average. It is ``(SUM(X * X) -
SUM(X) * SUM(X) / N) / N``, where ``N`` is the number of values.'
	},
	FunctionDoc{
		name:              'VAR_SAMP'
		category:          'Statistical'
		short_description: 'Sample variance'
		long_description:  '``VAR_SAMP(X)`` is the sample variance, ``(SUM(X * X) - SUM(X) * SUM(X) /
N) / (N - 1)`` where ``N`` is the number of values. The result is ``NULL`` if
there are less than two values.'
	},
	FunctionDoc{
		name:              'WIDTH_BUCKET'
		category:          'Arithmetic'
		short_description: 'Which equal-width bucket a value is in'
		long_description:  '``WIDTH_BUCKET(VALUE, BOUND1, BOUND2, COUNT)`` divides the range from
``BOUND1`` to ``BOUND2`` into ``COUNT`` buckets of the same width, numbered from
1. It returns the bucket that ``VALUE`` is in. Each bucket includes its start
but not its end. A ``VALUE`` before the range is in bucket 0, and one at
``BOUND2`` or after it is in bucket ``COUNT + 1``. ``BOUND1`` can be greater
than ``BOUND2``, then the buckets go down from ``BOUND1``.

``VALUE`` and the bounds can be any numbers. ``COUNT`` must be an integer (an
exact number with a scale of 0), and the result has its type. The bucket is
calculated exactly, even for approximate numbers.

A ``COUNT`` that is not positive, or bounds that are equal, is a ``2201G`` error
(invalid argument for width bucket function). If ``COUNT + 1`` is too large
for the type of ``COUNT`` it is a ``22003`` error, but only when ``VALUE`` is
after the range.'
	},
	FunctionDoc{
		name:              'WRITE_FILE'
		category:          'File'
		short_description: 'Write text to a file'
		long_description:  'Writes ``content`` to the file at ``path`` as UTF-8. It returns the number of
octets that it wrote. If the file exists, it replaces the file. Otherwise, it
makes the file. You must be able to change the path (otherwise, a ``42501``
error). The directory of a new file must exist (otherwise, a ``58P01`` error).

``WRITE_FILE`` is a vsql extension flagged by ``V416-02`` (see
:doc:`sql-flagging`).'
	},
]
