.. vernacular: checked

Regular Expressions
===================

.. contents::

vsql has two kinds of regular expressions. Both are from the SQL standard, and
vsql has its own matcher for each of them (written in V, without PCRE, POSIX
regex or any other library):

- **SQL regular expressions** are for ``SIMILAR TO`` and ``SUBSTRING`` with
  ``SIMILAR``. They extend the ``%`` and ``_`` of ``LIKE``, and must match the
  whole string.
- **XQuery regular expressions** are for ``LIKE_REGEX``, the ``*_REGEX``
  functions and ``like_regex`` in a JSON path. Their syntax is the syntax of
  XML Schema and XQuery, which is similar to Perl and PCRE, and they can match
  any part of the string.

Which One to Use
----------------

.. list-table::
   :header-rows: 1

   * - Feature
     - Syntax
     - Matches
     - Case
     - Details

   * - ``X LIKE Y``
     - ``%`` and ``_`` only
     - The whole string
     - Sensitive
     - :ref:`expressions:LIKE`

   * - ``X ILIKE Y``
     - ``%`` and ``_`` only
     - The whole string
     - Insensitive
     - :ref:`expressions:ILIKE`

   * - ``X SIMILAR TO Y``
     - SQL
     - The whole string
     - Sensitive
     - :ref:`expressions:SIMILAR TO`

   * - ``SUBSTRING(X SIMILAR Y ESCAPE Z)``
     - SQL
     - The whole string, and returns a part of it
     - Sensitive
     - :ref:`functions-string:SUBSTRING`

   * - ``X LIKE_REGEX Y``
     - XQuery
     - Any part of the string
     - ``FLAG 'i'``
     - :ref:`expressions:LIKE_REGEX`

   * - ``OCCURRENCES_REGEX``
     - XQuery
     - Counts the matches
     - ``FLAG 'i'``
     - :ref:`functions-string:OCCURRENCES_REGEX`

   * - ``POSITION_REGEX``
     - XQuery
     - The position of a match
     - ``FLAG 'i'``
     - :ref:`functions-string:POSITION_REGEX`

   * - ``SUBSTRING_REGEX``
     - XQuery
     - The text of a match
     - ``FLAG 'i'``
     - :ref:`functions-string:SUBSTRING_REGEX`

   * - ``TRANSLATE_REGEX``
     - XQuery
     - Replaces the matches
     - ``FLAG 'i'``
     - :ref:`functions-string:TRANSLATE_REGEX`

   * - ``like_regex`` in a JSON path
     - XQuery
     - Any part of each string item
     - ``flag "i"``
     - :ref:`json:Regular Expressions`

Use ``LIKE`` for a prefix or a suffix (such as ``name LIKE 'A%'``), because it
is the simplest. For the other searches, use ``LIKE_REGEX`` and the
``*_REGEX`` functions. Their syntax is the one that
most people know from other languages, and they can find, count and replace
the matches.

.. code-block:: sql

  VALUES 'banana' SIMILAR TO 'an';          -- FALSE (must match all of it)
  VALUES 'banana' SIMILAR TO '%an%';        -- TRUE
  VALUES 'banana' LIKE_REGEX 'an';          -- TRUE (a part is sufficient)
  VALUES 'banana' LIKE_REGEX '^an';         -- FALSE

SQL Regular Expressions
-----------------------

``SIMILAR TO`` and ``SUBSTRING`` with ``SIMILAR`` use the regular expressions
of the SQL standard (ISO/IEC 9075-2, 8.6). The pattern always matches the whole
string, so put ``%`` before and after it to find it anywhere in the string.

.. list-table::
   :header-rows: 1

   * - Syntax
     - Matches

   * - ``%``
     - Zero or more characters (the same as ``.*`` in other regular
       expressions).
   * - ``_``
     - One character (the same as ``.``).
   * - ``.``
     - Only a ``.``. It is not a special character.
   * - ``A|B``
     - ``A`` or ``B``.
   * - ``*``, ``+``, ``?``
     - The item before it zero or more times, one or more times, or zero or
       one time.
   * - ``{m}``, ``{m,}``, ``{m,n}``
     - The item before it exactly ``m`` times, ``m`` or more times, or from
       ``m`` to ``n`` times.
   * - ``(...)``
     - A group. There are no capture groups or back-references.
   * - ``[abc]``, ``[a-z]``, ``[^a-z]``
     - One character that is (or is not) in the brackets.
   * - ``[a-z^x]``
     - One character that is before the ``^`` and is not after it.
   * - ``[[:ALPHA:]]``
     - One character of a class: ``ALPHA``, ``UPPER``, ``LOWER`` (Latin
       letters only), ``DIGIT``, ``ALNUM``, ``SPACE`` (only the space character)
       or ``WHITESPACE``.

To match one of the special characters ``[ ] ( ) | ^ - + * _ % ? {``, put the
``ESCAPE`` character before it. Every other use of a special character is an
error (``2201B``). For a pattern made from a column or a parameter, use
:ref:`SIMILAR_ESCAPE <functions-quoting-and-escaping:SIMILAR_ESCAPE>`:

.. code-block:: sql

  VALUES '1+2' SIMILAR TO '[0-9]!+[0-9]' ESCAPE '!';                      -- TRUE
  VALUES 'C++ code' SIMILAR TO SIMILAR_ESCAPE('C++') || '%' ESCAPE '\';   -- TRUE

The trailing spaces of the string are not important (the same as ``=``), so
``'a ' SIMILAR TO 'a'`` is true. Matching is always case-sensitive. To ignore
case, use ``LOWER`` on both sides, or use ``LIKE_REGEX`` with ``FLAG 'i'``.

XQuery Regular Expressions
--------------------------

``LIKE_REGEX``, ``OCCURRENCES_REGEX``, ``POSITION_REGEX``, ``SUBSTRING_REGEX``,
``TRANSLATE_REGEX`` and the ``like_regex`` of a JSON path use XQuery regular
expressions (ISO/IEC 9075-2, 9.28). This is the syntax of XML Schema, with the
changes of ``fn:matches`` in XQuery and XPath Functions and Operators 3.1. A
match can be at any position in the string.

.. list-table::
   :header-rows: 1

   * - Syntax
     - Matches

   * - ``.``
     - One character, other than a line terminator (with the ``s`` flag, any
       character).
   * - ``^``, ``$``
     - The start and the end of the string (with the ``m`` flag, also of each
       line).
   * - ``A|B``
     - ``A`` or ``B``. The left branch is tried first.
   * - ``*``, ``+``, ``?``
     - The item before it zero or more times, one or more times, or zero or
       one time.
   * - ``{m}``, ``{m,}``, ``{m,n}``
     - The item before it exactly ``m`` times, ``m`` or more times, or from
       ``m`` to ``n`` times.
   * - ``*?``, ``+?``, ``??``, ``{m,n}?``
     - A reluctant quantifier: as few repetitions as possible. It does not
       change if a string matches, but it changes which match a function finds.
   * - ``(...)``
     - A capture group. The groups are numbered from 1, for each ``(`` from the
       left.
   * - ``(?:...)``
     - A group that does not capture.
   * - ``\1`` to ``\99``
     - A back-reference: the same characters as a group before it matched.
   * - ``[abc]``, ``[a-z]``, ``[^a-z]``
     - One character that is (or is not) in the brackets.
   * - ``[a-z-[aeiou]]``
     - Subtraction: one character in ``[a-z]`` that is not in ``[aeiou]``.
   * - ``\d``, ``\D``
     - A decimal digit of any script (General Category ``Nd``, such as ``٣``),
       or any other character.
   * - ``\s``, ``\S``
     - A space, tab or line terminator, or any other character.
   * - ``\w``, ``\W``
     - A character that is not a punctuation, separator or other character
       (General Categories ``P``, ``Z`` and ``C``), or any other character.
   * - ``\i``, ``\c``
     - A character that can start an XML name, or a character that can be in
       an XML name (``\I`` and ``\C`` are the other characters).
   * - ``\p{Lu}``, ``\p{L}``
     - A character of a Unicode General Category, or of all of the categories
       that start with that letter (``\P{...}`` is the other characters).
   * - ``\p{IsBasicLatin}``
     - A character in a Unicode block. The name is the block name of the
       Unicode Character Database, and case, spaces, ``-`` and ``_`` are not
       important (``\p{IsGreekandCoptic}``).
   * - ``\n``, ``\r``, ``\t``
     - A line feed, carriage return or tab.
   * - ``\\``, ``\.``, ``\*`` ...
     - The character after the ``\``. It can be one of
       ``\ | . ? * + ( ) { } - [ ] ^ $``.

The line terminators (for ``.``, ``^``, ``$`` and ``\s``) are the ones of
Unicode Technical Standard #18: ``\n``, ``\r``, ``\r\n``, U+000B, U+000C,
U+0085, U+2028 and U+2029.

Flags
^^^^^

The flags are a string after ``FLAG`` (or ``flag`` in a JSON path). Each
character is a flag, in any sequence:

.. list-table::
   :header-rows: 1

   * - Flag
     - Effect

   * - ``i``
     - Upper case and lower case letters match each other. This uses the
       simple case mapping of each character, so ``'ÉCOLE'`` matches ``'école'``
       but ``'STRASSE'`` does not match ``'Straße'``.
   * - ``s``
     - ``.`` also matches a line terminator.
   * - ``m``
     - ``^`` and ``$`` also match at the start and the end of each line.
   * - ``x``
     - The white space in the pattern is removed, except in ``[...]``. Use it
       to make a long pattern easier to read.
   * - ``q``
     - Each character of the pattern matches only itself (there are no special
       characters). ``m``, ``s`` and ``x`` then have no effect. Use it to
       search for text from a column or a parameter.

Any other character is an error (``2201T``).

.. code-block:: sql

  VALUES 'BANANA' LIKE_REGEX 'an' FLAG 'i';                       -- TRUE
  VALUES 'a.b' LIKE_REGEX 'a.b' FLAG 'q';                         -- TRUE
  VALUES 'line1
  line2' LIKE_REGEX '^line2$' FLAG 'm';                           -- TRUE

Matches, Groups and Replacements
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The functions find the matches from the left. A match starts at the first
position where the pattern can match. Of the matches at that position, the
match is the one that a backtracking matcher (such as PCRE) finds first:

- An alternation tries its branches from the left.
- A greedy quantifier tries more repetitions first.
- A reluctant quantifier tries fewer repetitions first.

The next match starts at or after the end of the match before it, so the
matches do not overlap.

- ``OCCURRENCES_REGEX`` counts the matches.
- ``POSITION_REGEX`` and ``SUBSTRING_REGEX`` return the position or the text
  of one match (``OCCURRENCE``), or of a capture group in it (``GROUP``).
- ``TRANSLATE_REGEX`` replaces the matches. In the replacement, ``$1`` is
  group 1, ``$0`` is the whole match, and ``\$`` and ``\\`` are ``$`` and
  ``\``.

All of the functions can start at a position (``FROM``), counted in characters
or in octets of the UTF-8 (``USING OCTETS``).

.. code-block:: sql

  VALUES OCCURRENCES_REGEX('[a-z]+' IN 'one two  three');                    -- 3
  VALUES POSITION_REGEX('b+' IN 'abbbc');                                    -- 2
  VALUES SUBSTRING_REGEX('(\w+)@(\w+)' IN 'mail bob@example' GROUP 2);       -- example
  VALUES TRANSLATE_REGEX('(\w+) (\w+)' IN 'hello world' WITH '$2 $1');       -- world hello

Differences from PCRE and POSIX
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

Most simple patterns are the same in PCRE (such as ``REGEXP_LIKE`` in MySQL),
POSIX (such as ``~`` in PostgreSQL) and XQuery. These are the differences that
are most frequently a problem:

.. list-table::
   :header-rows: 1

   * - PCRE or POSIX
     - In vsql

   * - Lookahead and lookbehind (``(?=...)``, ``(?!...)``, ``(?<=...)``,
       ``(?<!...)``)
     - Not available. ``(?`` must be followed by ``:``.
   * - Word boundary (``\b``, ``\B``) and string anchors (``\A``, ``\z``,
       ``\Z``)
     - Not available. Use ``^`` and ``$``, or a group such as ``(^|\W)``.
   * - Named groups (``(?<name>...)``), atomic groups, possessive
       quantifiers (``a*+``), recursion and conditionals
     - Not available.
   * - Inline flags (``(?i)``)
     - Not available. Use ``FLAG 'i'``.
   * - POSIX classes (``[[:alpha:]]``)
     - Use ``\p{L}``, ``\d`` or ``\s``. (``[:ALPHA:]`` is only for ``SIMILAR
       TO``.)
   * - Escapes such as ``\x41``, ``A``, ``\e`` and ``\0``
     - Not available. Put the character in the pattern, or use ``CHR`` to make
       the pattern.
   * - ``\d`` is only ``[0-9]``
     - ``\d`` is a decimal digit of any script. Use ``[0-9]`` for only the
       ASCII digits.
   * - ``\w`` is only ``[A-Za-z0-9_]``
     - ``\w`` is each character that is not punctuation, a separator or a
       control character. Thus, it includes letters of all scripts and symbols
       such as ``$`` and ``+``.
   * - ``{,n}``
     - Not available. Use ``{0,n}``.
   * - A ``\`` before any punctuation
     - Only the characters ``\ | . ? * + ( ) { } - [ ] ^ $`` can be after
       ``\``. ``\/`` or ``\"`` is an error.
   * - The replacement of ``REGEXP_REPLACE`` can use ``\1``
     - ``TRANSLATE_REGEX`` uses ``$1``.
   * - The replacement can be empty (such as ``REGEXP_REPLACE('abc', 'x*',
       '-')``)
     - ``TRANSLATE_REGEX`` cannot replace an empty match (``2201U``), as in
       XQuery. Use ``x+`` instead of ``x*``.

:doc:`compatibility-postgresql` and :doc:`compatibility-mysql` show the vsql
version of each ``REGEXP_*`` function.

Performance
-----------

vsql does not use a backtracking matcher. It keeps all of the possible positions
in the string at the same time. Thus, a pattern such as ``(a|aa)*b`` cannot
take exponential time, as it can in a backtracking matcher. For most patterns, the
time increases only with the length of the string and the length of the
pattern.

These are slower:

- A quantifier on a group that has a quantifier, such as ``(a*)*``. Its time
  can increase with the square of the length of the string (see
  `#2418 <https://github.com/elliotchance/vsql/issues/2418>`_).
  Usually you can write the pattern without the nested quantifier, such as
  ``a*`` for ``(a*)*``.
- A back-reference (such as ``\1``) makes vsql keep a different state for each
  value of the groups, which can be many more states.

The pattern is parsed each time that it is used (such as for each row), so a
long pattern on many rows has a cost.

Errors and NULL
---------------

.. list-table::
   :header-rows: 1

   * - SQLSTATE
     - When

   * - ``2201B``
     - The pattern of a ``SIMILAR TO`` or ``SUBSTRING ... SIMILAR`` is not a
       valid SQL regular expression, such as ``'(a'``.
   * - ``2200C``, ``22019``, ``2200B``
     - The ``ESCAPE`` character is used incorrectly, is not one character, or
       conflicts with ``[:ALPHA:]`` (see :doc:`sqlstate`).
   * - ``2201S``
     - The pattern of ``LIKE_REGEX`` or of a ``*_REGEX`` function is not a
       valid XQuery regular expression, such as ``'(a'`` or ``'a(?=b)'``.
   * - ``2201T``
     - A flag is not ``i``, ``s``, ``m``, ``x`` or ``q``.
   * - ``2201U``
     - ``TRANSLATE_REGEX`` found an empty match to replace.
   * - ``2201V``
     - The replacement of ``TRANSLATE_REGEX`` has a ``\`` or ``$`` that is not
       valid.
   * - ``42601``
     - The ``like_regex`` pattern or flags of a JSON path are not valid. The
       error is when the path is parsed.

If the string, the pattern, the flags or the escape character is ``NULL``, the
result is ``NULL`` (or ``UNKNOWN`` for a predicate). The pattern and the flags
can be from a column or a parameter, not only a literal.

Compatibility
-------------

- **SQL standard:** these are the features:

  .. list-table::
    :header-rows: 1

    * - Feature
      - Syntax

    * - T141
      - ``SIMILAR TO``

    * - T581
      - ``SUBSTRING`` with ``SIMILAR``

    * - F841
      - ``LIKE_REGEX``

    * - F842
      - ``OCCURRENCES_REGEX``

    * - F843
      - ``POSITION_REGEX``

    * - F844
      - ``SUBSTRING_REGEX``

    * - F845
      - ``TRANSLATE_REGEX``

    * - F846
      - ``USING OCTETS``

    * - F847
      - A pattern that is not a literal

    * - T837
      - ``like_regex`` in a JSON path

- **Other databases:** PostgreSQL has ``SIMILAR TO`` and POSIX regular
  expressions (``~``, ``REGEXP_LIKE``, ``REGEXP_REPLACE`` ...). MySQL uses ICU
  regular expressions (``REGEXP``, ``REGEXP_LIKE`` ...). Oracle uses POSIX
  regular expressions (``REGEXP_LIKE`` ...). SQLite has no regular expressions
  without an extension.
