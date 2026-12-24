.. vernacular: checked

Fuzzy Matching Functions
========================

.. contents::
   :local:
   :depth: 1

Fuzzy matching functions compare how alike two strings are, such as to find a
name that is spelled differently. They accept a ``CHARACTER VARYING`` or a
``CHARACTER LARGE OBJECT`` (see :doc:`text`). They are vsql extensions (see
:doc:`sql-flagging`).

LEVENSHTEIN
^^^^^^^^^^^

.. code-block:: sql

   LEVENSHTEIN(a CHARACTER VARYING, b CHARACTER VARYING) INTEGER
   LEVENSHTEIN(a CHARACTER VARYING, b CHARACTER VARYING, max_distance BIGINT) INTEGER
   LEVENSHTEIN(a CHARACTER LARGE OBJECT, b CHARACTER LARGE OBJECT) INTEGER
   LEVENSHTEIN(a CHARACTER LARGE OBJECT, b CHARACTER LARGE OBJECT, max_distance BIGINT) INTEGER

The edit distance between two strings: the smallest number of inserts, deletes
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
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES LEVENSHTEIN('kitten', 'sitting');
  -- COL1: 3

  VALUES LEVENSHTEIN('kitten', 'sitting', 2);
  -- COL1: 3

  VALUES LEVENSHTEIN('kitten', 'sitting', 5);
  -- COL1: 3

  VALUES LEVENSHTEIN('Johnson', 'JOHNSTON');
  -- COL1: 7

  VALUES LEVENSHTEIN(UPPER('Johnson'), 'JOHNSTON', 2);
  -- COL1: 1

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - PostgreSQL (the fuzzystrmatch extension): ``levenshtein``, and
    ``levenshtein_less_equal`` with a maximum, which can return any value
    greater than the maximum. Its ``levenshtein`` can also have the cost of
    each kind of edit.
  - DuckDB: ``levenshtein``. Snowflake: ``EDITDISTANCE``. BigQuery:
    ``EDIT_DISTANCE``. ClickHouse: ``editDistance``. SQL Server (recent
    versions): ``EDIT_DISTANCE``. Oracle: ``UTL_MATCH.EDIT_DISTANCE``.
  - SQLite: ``editdist3`` of the spellfix1 extension, which has different
    costs.
  - MySQL and Db2: no equivalent.

SOUNDEX
^^^^^^^

.. code-block:: sql

   SOUNDEX(string CHARACTER VARYING) CHARACTER VARYING(4)
   SOUNDEX(string CHARACTER LARGE OBJECT) CHARACTER VARYING(4)

The American Soundex code of a name. Names that sound almost the same in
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
:doc:`sql-flagging`).

**Examples**

.. code-block:: sql

  VALUES ROW(SOUNDEX('Robert'), SOUNDEX('Rupert'), SOUNDEX('Rubin'));
  -- COL1: R163 COL2: R163 COL3: R150

  VALUES ROW(SOUNDEX('Ashcraft'), SOUNDEX('Tymczak'), SOUNDEX('Pfister'));
  -- COL1: A261 COL2: T522 COL3: P236

  VALUES SOUNDEX('Lee');
  -- COL1: L000

  VALUES SOUNDEX('Smith') = SOUNDEX('Smyth');
  -- COL1: TRUE

**Compatibility**

- **SQL standard:** not standard.
- **Other databases:**

  - Oracle, SQL Server, Db2, Snowflake, BigQuery and ClickHouse: ``SOUNDEX``.
  - PostgreSQL (the fuzzystrmatch extension): ``soundex``, which also returns
    an empty string for no letters.
  - SQLite: ``soundex``, only when it is built with ``SQLITE_SOUNDEX``. It is
    ``?000`` for a string with no letters.
  - MySQL and MariaDB: ``SOUNDEX``, whose code is not cut to 4 characters.
  - SQL Server, Db2 and PostgreSQL also have ``DIFFERENCE``, the number of
    matching characters of two codes, which vsql does not have.
