V4XX: Functions
===============

.. contents::
   :local:
   :depth: 1

A function, by its category in :doc:`functions`. See :doc:`sql-flagging` for how
the language is flagged.

.. list-table::
   :header-rows: 1

   * - Feature ID
     - Description

   * - ``V401``
     - Conditional functions (see :doc:`functions-conditional`).

   * - ``V401-01``
     - ``IF``.

   * - ``V402``
     - Date and time functions (see :doc:`functions-date-and-time`).

   * - ``V402-01``
     - ``NOW()`` instead of ``CURRENT_TIMESTAMP``.

   * - ``V402-02``
     - ``EXTRACT(DOW FROM ...)``.

   * - ``V402-03``
     - ``EXTRACT(ISODOW FROM ...)``.

   * - ``V402-04``
     - ``EXTRACT(DOY FROM ...)``.

   * - ``V402-05``
     - ``EXTRACT(WEEK FROM ...)``.

   * - ``V402-06``
     - ``EXTRACT(ISOYEAR FROM ...)``.

   * - ``V402-07``
     - ``EXTRACT(QUARTER FROM ...)``.

   * - ``V402-08``
     - ``EXTRACT(EPOCH FROM ...)``.

   * - ``V402-09``
     - ``MAKE_DATE``.

   * - ``V402-10``
     - ``MAKE_TIME``.

   * - ``V402-11``
     - ``MAKE_TIMESTAMP``.

   * - ``V402-12``
     - ``MAKE_TIMESTAMPTZ``.

   * - ``V402-13``
     - ``EXTRACT(JULIAN FROM ...)``.

   * - ``V402-14``
     - ``EXTRACT(CENTURY FROM ...)``.

   * - ``V402-15``
     - ``EXTRACT(DECADE FROM ...)``.

   * - ``V402-16``
     - ``EXTRACT(MILLENNIUM FROM ...)``.

   * - ``V402-17``
     - ``EXTRACT(MILLISECONDS FROM ...)``.

   * - ``V402-18``
     - ``EXTRACT(MICROSECONDS FROM ...)``.

   * - ``V402-19``
     - ``EXTRACT(TIMEZONE FROM ...)``.

   * - ``V402-20``
     - ``DATE_TRUNC``.

   * - ``V402-21``
     - ``MAKE_INTERVAL``.

   * - ``V402-22``
     - ``LAST_DAY``.

   * - ``V402-23``
     - ``AGE``.

   * - ``V402-24``
     - ``TO_TIMESTAMP``.

   * - ``V403``
     - Mathematical functions: the arithmetic, exponent and logarithm, rounding
       and trigonometric functions (see :doc:`functions`).

   * - ``V403-01``
     - ``MOD`` with an argument that contains a literal that has a scale or is
       approximate, such as ``MOD(5.5, 2)``. It is only flagged from the syntax,
       so a column of such a type is not flagged.

   * - ``V403-02``
     - ``ROUND``.

   * - ``V403-03``
     - ``TRUNC``.

   * - ``V403-04``
     - ``SIGN``.

   * - ``V403-05``
     - ``PI()``.

   * - ``V403-06``
     - ``RANDOM()``.

   * - ``V403-07``
     - ``ATAN2``.

   * - ``V403-08``
     - ``DEGREES``.

   * - ``V403-09``
     - ``RADIANS``.

   * - ``V403-10``
     - ``CBRT``.

   * - ``V403-11``
     - ``FACTORIAL``.

   * - ``V403-12``
     - ``GCD``.

   * - ``V403-13``
     - ``LCM``.

   * - ``V403-14``
     - ``ERF``.

   * - ``V403-15``
     - ``ERFC``.

   * - ``V403-16``
     - ``GAMMA``.

   * - ``V403-17``
     - ``LGAMMA``.

   * - ``V403-18``
     - ``INTEGER_TO_BASE``.

   * - ``V403-19``
     - ``BASE_TO_INTEGER``.

   * - ``V403-20``
     - ``INTEGER_TO_HEX``.

   * - ``V403-21``
     - ``HEX_TO_INTEGER``.

   * - ``V403-22``
     - ``TRIM_SCALE``.

   * - ``V403-23``
     - ``MIN_SCALE``.

   * - ``V403-24``
     - ``RANDOM`` with a minimum and maximum, such as ``RANDOM(1, 6)``.

   * - ``V403-25``
     - ``RANDOM_NORMAL``.

   * - ``V403-26``
     - ``RANDOM_BINARY``.

   * - ``V403-27``
     - ``ASINH``.

   * - ``V403-28``
     - ``ACOSH``.

   * - ``V403-29``
     - ``ATANH``.

   * - ``V404``
     - String functions (see :doc:`functions-string`,
       :doc:`functions-encoding`, :doc:`functions-fuzzy-matching` and
       :doc:`functions-quoting-and-escaping`).

   * - ``V404-01``
     - ``TRIM`` with only ``FROM``, such as ``TRIM(FROM x)``.

   * - ``V404-02``
     - ``REPLACE``.

   * - ``V404-03``
     - ``REPEAT``.

   * - ``V404-04``
     - ``INITCAP``.

   * - ``V404-05``
     - ``CHR``.

   * - ``V404-06``
     - ``UNICODE``.

   * - ``V404-07``
     - ``SPLIT_PART``.

   * - ``V404-08``
     - ``CONCAT``.

   * - ``V404-09``
     - ``CONCAT_WS``.

   * - ``V404-10``
     - ``LENGTH``.

   * - ``V404-11``
     - ``REVERSE``.

   * - ``V404-12``
     - ``STARTS_WITH``.

   * - ``V404-13``
     - ``ENDS_WITH``.

   * - ``V404-14``
     - ``QUOTE``.

   * - ``V404-15``
     - ``QUOTE_IDENT``.

   * - ``V404-16``
     - ``LEFT``.

   * - ``V404-17``
     - ``RIGHT``.

   * - ``V404-18``
     - ``TRANSLATE`` with three arguments.

   * - ``V404-20``
     - ``SUBSTRING`` with commas, such as ``SUBSTRING(x, 2, 3)``.

   * - ``V404-24``
     - ``LIKE_ESCAPE``.

   * - ``V404-25``
     - ``SIMILAR_ESCAPE``.

   * - ``V404-26``
     - ``LEVENSHTEIN``.

   * - ``V404-27``
     - ``SOUNDEX``.

   * - ``V404-28``
     - ``FORMAT``.

   * - ``V404-29``
     - ``UNQUOTE_IDENT``.

   * - ``V405``
     - Aggregate functions (see :doc:`functions-aggregate`).

   * - ``V405-01``
     - ``MODE() WITHIN GROUP``.

   * - ``V405-02``
     - ``PRODUCT``.

   * - ``V405-03``
     - ``MEDIAN``.

   * - ``V405-04``
     - ``BIT_AND``.

   * - ``V405-05``
     - ``BIT_OR``.

   * - ``V405-06``
     - ``BIT_XOR``.

   * - ``V405-07``
     - ``ARG_MIN``.

   * - ``V405-08``
     - ``ARG_MAX``.

   * - ``V406``
     - Binary string functions (see :doc:`functions-encoding` and
       :doc:`functions-compression`).

   * - ``V406-01``
     - ``BINARY_TO_HEX``.

   * - ``V406-02``
     - ``HEX_TO_BINARY``.

   * - ``V406-03``
     - ``BINARY_TO_BASE64``.

   * - ``V406-04``
     - ``BASE64_TO_BINARY``.

   * - ``V406-05``
     - ``COMPRESS``.

   * - ``V406-06``
     - ``DECOMPRESS``.

   * - ``V406-07``
     - ``TEXT_TO_BINARY``.

   * - ``V406-08``
     - ``BINARY_TO_TEXT``.

   * - ``V407``
     - UUID functions (see :doc:`functions-uuid`).

   * - ``V407-01``
     - ``GENERATE_UUID_V4``.

   * - ``V407-02``
     - ``GENERATE_UUID_V7``.

   * - ``V407-03``
     - ``UUID_TO_BINARY``.

   * - ``V407-04``
     - ``BINARY_TO_UUID``.

   * - ``V408``
     - Hash functions (see :doc:`functions-hash`).

   * - ``V408-01``
     - ``HASH``.

   * - ``V408-02``
     - ``MD5``.

   * - ``V408-03``
     - ``SHA1``.

   * - ``V408-04``
     - ``SHA256``.

   * - ``V408-05``
     - ``SHA512``.

   * - ``V409``
     - Encryption functions (see :doc:`functions-encryption`).

   * - ``V409-01``
     - ``ENCRYPT``.

   * - ``V409-02``
     - ``DECRYPT``.

   * - ``V409-03``
     - ``ENCRYPT_AES``.

   * - ``V409-04``
     - ``DECRYPT_AES``.

   * - ``V410``
     - Size functions (see :doc:`functions-utility`).

   * - ``V410-01``
     - ``FORMAT_SIZE``.

   * - ``V410-02``
     - ``PARSE_SIZE``.

   * - ``V411``
     - Build functions (see :doc:`functions-build`).

   * - ``V411-01``
     - ``BUILD_VERSION``.

   * - ``V411-02``
     - ``BUILD_COMMIT``.

   * - ``V411-03``
     - ``BUILD_DATE``.

   * - ``V411-04``
     - ``BUILD_V_VERSION``.

   * - ``V411-05``
     - ``BUILD_V_COMMIT``.

   * - ``V411-06``
     - ``BUILD_C_COMPILER``.

   * - ``V412``
     - Series functions (see :doc:`functions-series`).

   * - ``V412-01``
     - ``GENERATE_SERIES``.

   * - ``V413``
     - Sequence functions (see :doc:`functions-sequences`).

   * - ``V413-01``
     - ``CURRVAL``.

   * - ``V413-02``
     - ``LASTVAL``.

   * - ``V414``
     - Utility functions (see :doc:`functions-utility`).

   * - ``V414-01``
     - ``ERROR``.

   * - ``V414-02``
     - ``SLEEP``.

   * - ``V414-03``
     - ``TYPEOF``.

   * - ``V415``
     - Diagnostics functions (see :doc:`functions-diagnostics`).

   * - ``V415-01``
     - ``ROW_COUNT``.

   * - ``V415-02``
     - ``TRANSACTION_ACTIVE``.

   * - ``V415-03``
     - ``RETURNED_SQLSTATE``.

   * - ``V415-04``
     - ``MESSAGE_TEXT``.

   * - ``V415-05``
     - ``DIAGNOSTICS(COMMAND_FUNCTION)``.

   * - ``V415-06``
     - ``DIAGNOSTICS(COMMAND_FUNCTION_CODE)``.

   * - ``V415-07``
     - ``DIAGNOSTICS(DYNAMIC_FUNCTION)``.

   * - ``V415-08``
     - ``DIAGNOSTICS(DYNAMIC_FUNCTION_CODE)``.

   * - ``V415-09``
     - ``DIAGNOSTICS(MORE)``.

   * - ``V415-10``
     - ``DIAGNOSTICS(NUMBER)``.

   * - ``V415-11``
     - ``DIAGNOSTICS(ROW_COUNT)``.

   * - ``V415-12``
     - ``DIAGNOSTICS(TRANSACTION_ACTIVE)``.

   * - ``V415-13``
     - ``DIAGNOSTICS(TRANSACTIONS_COMMITTED)``.

   * - ``V415-14``
     - ``DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK)``.

   * - ``V415-15``
     - ``DIAGNOSTICS(CATALOG_NAME, n)``.

   * - ``V415-16``
     - ``DIAGNOSTICS(CLASS_ORIGIN, n)``.

   * - ``V415-17``
     - ``DIAGNOSTICS(COLUMN_NAME, n)``.

   * - ``V415-18``
     - ``DIAGNOSTICS(CONDITION_NUMBER, n)``.

   * - ``V415-19``
     - ``DIAGNOSTICS(CONNECTION_NAME, n)``.

   * - ``V415-20``
     - ``DIAGNOSTICS(CONSTRAINT_CATALOG, n)``.

   * - ``V415-21``
     - ``DIAGNOSTICS(CONSTRAINT_NAME, n)``.

   * - ``V415-22``
     - ``DIAGNOSTICS(CONSTRAINT_SCHEMA, n)``.

   * - ``V415-23``
     - ``DIAGNOSTICS(CURSOR_NAME, n)``.

   * - ``V415-24``
     - ``DIAGNOSTICS(MESSAGE_LENGTH, n)``.

   * - ``V415-25``
     - ``DIAGNOSTICS(MESSAGE_OCTET_LENGTH, n)``.

   * - ``V415-26``
     - ``DIAGNOSTICS(MESSAGE_TEXT, n)``.

   * - ``V415-27``
     - ``DIAGNOSTICS(PARAMETER_MODE, n)``.

   * - ``V415-28``
     - ``DIAGNOSTICS(PARAMETER_NAME, n)``.

   * - ``V415-29``
     - ``DIAGNOSTICS(PARAMETER_ORDINAL_POSITION, n)``.

   * - ``V415-30``
     - ``DIAGNOSTICS(RETURNED_SQLSTATE, n)``.

   * - ``V415-31``
     - ``DIAGNOSTICS(ROUTINE_CATALOG, n)``.

   * - ``V415-32``
     - ``DIAGNOSTICS(ROUTINE_NAME, n)``.

   * - ``V415-33``
     - ``DIAGNOSTICS(ROUTINE_SCHEMA, n)``.

   * - ``V415-34``
     - ``DIAGNOSTICS(SCHEMA_NAME, n)``.

   * - ``V415-35``
     - ``DIAGNOSTICS(SERVER_NAME, n)``.

   * - ``V415-36``
     - ``DIAGNOSTICS(SPECIFIC_NAME, n)``.

   * - ``V415-37``
     - ``DIAGNOSTICS(SUBCLASS_ORIGIN, n)``.

   * - ``V415-38``
     - ``DIAGNOSTICS(TABLE_NAME, n)``.

   * - ``V415-39``
     - ``DIAGNOSTICS(TRIGGER_CATALOG, n)``.

   * - ``V415-40``
     - ``DIAGNOSTICS(TRIGGER_NAME, n)``.

   * - ``V415-41``
     - ``DIAGNOSTICS(TRIGGER_SCHEMA, n)``.

   * - ``V416``
     - File functions (see :doc:`functions-file`).

   * - ``V416-01``
     - ``READ_FILE``.

   * - ``V416-02``
     - ``WRITE_FILE``.

   * - ``V416-03``
     - ``APPEND_FILE``.

   * - ``V416-04``
     - ``FILE_EXISTS``.

   * - ``V416-05``
     - ``FILE_SIZE``.

   * - ``V416-06``
     - ``DELETE_FILE``.

   * - ``V416-07``
     - ``MAKE_DIR``.

   * - ``V416-08``
     - ``REMOVE_DIR``.

   * - ``V416-09``
     - ``READ_DIR``.

   * - ``V416-10``
     - ``DIR_EXISTS``.

   * - ``V417``
     - IP address functions (see :doc:`functions-ip`).

   * - ``V417-01``
     - ``IP_TO_BINARY``.

   * - ``V417-02``
     - ``BINARY_TO_IP``.

   * - ``V417-03``
     - ``IP_IN_RANGE``.

   * - ``V417-04``
     - ``IS_IPV4``.

   * - ``V417-05``
     - ``IS_IPV6``.

   * - ``V418``
     - Unit functions (see :doc:`functions-units`).

   * - ``V418-01``
     - ``CONVERT_UNIT``.

Most of these functions are routines of the ``VSQL`` schema. vsql flags a call
of one when it finds the function that the call uses (the "Catalog Lookup"
extent of checking, see :doc:`sql-flagging`). Thus, a column with the same name
is not flagged. A function that you register with the same name, but with other
parameter types, is not flagged either. Some functions are parsed from their
syntax, such as ``IF`` and ``EXTRACT``, and each rule says when that is so.

V401: Conditional Functions
---------------------------

The conditional functions choose a value from a condition (see
:doc:`functions-conditional`). ``IF`` is not a reserved word, so ``IF`` is only
the function when a ``(`` comes after it.

**Conformance Rules**

1. Without Feature V401-01, "``IF``", conforming SQL language shall not contain
   ``IF`` followed by a ``(``, a ``<search condition>`` and two ``<result>``\ s.

   .. code-block:: sql

      SELECT IF(price > 100, 'high', 'low') FROM products;

   ``CASE WHEN price > 100 THEN 'high' ELSE 'low' END`` is the same in
   standard SQL.

V402: Date and Time Functions
-----------------------------

The date and time functions make, change and read datetimes (see
:doc:`functions-date-and-time`). The fields of ``EXTRACT`` that the standard
does not have are parsed from the syntax. Each of them also needs F052, as all
of ``EXTRACT`` does.

**Conformance Rules**

1. Without Feature V402-01, "``NOW()`` instead of ``CURRENT_TIMESTAMP``",
   conforming SQL language shall not contain a ``<routine invocation>`` whose
   ``<routine name>`` is ``NOW``. The parser flags it, so a function that you
   register with the name ``NOW`` is also flagged.

   .. code-block:: sql

      VALUES NOW();

   ``CURRENT_TIMESTAMP`` is almost the same in standard SQL. But it does not
   change during the statement, and ``NOW()`` does.

2. Without Feature V402-02, "``EXTRACT(DOW FROM ...)``", conforming SQL language
   shall not contain an ``<extract expression>`` whose ``<extract field>`` is
   ``DOW``.

   .. code-block:: sql

      VALUES EXTRACT(DOW FROM CURRENT_DATE);

3. Without Feature V402-03, "``EXTRACT(ISODOW FROM ...)``", conforming SQL
   language shall not contain an ``<extract expression>`` whose ``<extract
   field>`` is ``ISODOW``.

   .. code-block:: sql

      VALUES EXTRACT(ISODOW FROM CURRENT_DATE);

4. Without Feature V402-04, "``EXTRACT(DOY FROM ...)``", conforming SQL language
   shall not contain an ``<extract expression>`` whose ``<extract field>`` is
   ``DOY``.

   .. code-block:: sql

      VALUES EXTRACT(DOY FROM CURRENT_DATE);

5. Without Feature V402-05, "``EXTRACT(WEEK FROM ...)``", conforming SQL
   language shall not contain an ``<extract expression>`` whose ``<extract
   field>`` is ``WEEK``.

   .. code-block:: sql

      VALUES EXTRACT(WEEK FROM CURRENT_DATE);

6. Without Feature V402-06, "``EXTRACT(ISOYEAR FROM ...)``", conforming SQL
   language shall not contain an ``<extract expression>`` whose ``<extract
   field>`` is ``ISOYEAR``.

   .. code-block:: sql

      VALUES EXTRACT(ISOYEAR FROM CURRENT_DATE);

7. Without Feature V402-07, "``EXTRACT(QUARTER FROM ...)``", conforming SQL
   language shall not contain an ``<extract expression>`` whose ``<extract
   field>`` is ``QUARTER``.

   .. code-block:: sql

      VALUES EXTRACT(QUARTER FROM CURRENT_DATE);

8. Without Feature V402-08, "``EXTRACT(EPOCH FROM ...)``", conforming SQL
   language shall not contain an ``<extract expression>`` whose ``<extract
   field>`` is ``EPOCH``.

   .. code-block:: sql

      VALUES EXTRACT(EPOCH FROM CURRENT_TIMESTAMP);

9. Without Feature V402-09, "``MAKE_DATE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``MAKE_DATE``.

   .. code-block:: sql

      VALUES MAKE_DATE(2026, 11, 17);

   ``DATE '2026-11-17'`` is the same in standard SQL, for a constant date.

10. Without Feature V402-10, "``MAKE_TIME``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``MAKE_TIME``.

    .. code-block:: sql

       VALUES MAKE_TIME(14, 35, 21.5);

11. Without Feature V402-11, "``MAKE_TIMESTAMP``", conforming SQL language
    shall not contain a ``<routine invocation>`` of ``MAKE_TIMESTAMP``.

    .. code-block:: sql

       VALUES MAKE_TIMESTAMP(2026, 11, 17, 14, 35, 21.5);

12. Without Feature V402-12, "``MAKE_TIMESTAMPTZ``", conforming SQL language
    shall not contain a ``<routine invocation>`` of ``MAKE_TIMESTAMPTZ``, with
    or without a time zone argument.

    .. code-block:: sql

       VALUES MAKE_TIMESTAMPTZ(2026, 11, 17, 14, 35, 21.5, '+11:00');

13. Without Feature V402-13, "``EXTRACT(JULIAN FROM ...)``", conforming SQL
    language shall not contain an ``<extract expression>`` whose ``<extract
    field>`` is ``JULIAN``.

    .. code-block:: sql

       VALUES EXTRACT(JULIAN FROM CURRENT_DATE);

14. Without Feature V402-14, "``EXTRACT(CENTURY FROM ...)``", conforming SQL
    language shall not contain an ``<extract expression>`` whose ``<extract
    field>`` is ``CENTURY``.

    .. code-block:: sql

       VALUES EXTRACT(CENTURY FROM CURRENT_DATE);

15. Without Feature V402-15, "``EXTRACT(DECADE FROM ...)``", conforming SQL
    language shall not contain an ``<extract expression>`` whose ``<extract
    field>`` is ``DECADE``.

    .. code-block:: sql

       VALUES EXTRACT(DECADE FROM CURRENT_DATE);

16. Without Feature V402-16, "``EXTRACT(MILLENNIUM FROM ...)``", conforming SQL
    language shall not contain an ``<extract expression>`` whose ``<extract
    field>`` is ``MILLENNIUM``.

    .. code-block:: sql

       VALUES EXTRACT(MILLENNIUM FROM CURRENT_DATE);

17. Without Feature V402-17, "``EXTRACT(MILLISECONDS FROM ...)``", conforming
    SQL language shall not contain an ``<extract expression>`` whose
    ``<extract field>`` is ``MILLISECONDS``.

    .. code-block:: sql

       VALUES EXTRACT(MILLISECONDS FROM CURRENT_TIMESTAMP);

18. Without Feature V402-18, "``EXTRACT(MICROSECONDS FROM ...)``", conforming
    SQL language shall not contain an ``<extract expression>`` whose
    ``<extract field>`` is ``MICROSECONDS``.

    .. code-block:: sql

       VALUES EXTRACT(MICROSECONDS FROM CURRENT_TIMESTAMP);

19. Without Feature V402-19, "``EXTRACT(TIMEZONE FROM ...)``", conforming SQL
    language shall not contain an ``<extract expression>`` whose ``<extract
    field>`` is ``TIMEZONE``. It is also flagged with F411, like
    ``TIMEZONE_HOUR``.

    .. code-block:: sql

       VALUES EXTRACT(TIMEZONE FROM CURRENT_TIMESTAMP);

20. Without Feature V402-20, "``DATE_TRUNC``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``DATE_TRUNC``.

    .. code-block:: sql

       VALUES DATE_TRUNC('month', CURRENT_DATE);

21. Without Feature V402-21, "``MAKE_INTERVAL``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``MAKE_INTERVAL``.

    .. code-block:: sql

       VALUES MAKE_INTERVAL(1, 2);

22. Without Feature V402-22, "``LAST_DAY``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``LAST_DAY``.

    .. code-block:: sql

       VALUES LAST_DAY(CURRENT_DATE);

23. Without Feature V402-23, "``AGE``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``AGE``, with one or two arguments.

    .. code-block:: sql

       VALUES AGE(TIMESTAMP '2000-01-01 00:00:00');

24. Without Feature V402-24, "``TO_TIMESTAMP``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``TO_TIMESTAMP``.

    .. code-block:: sql

       VALUES TO_TIMESTAMP(0);

V403: Mathematical Functions
----------------------------

The mathematical functions that the standard does not have (see
:doc:`functions-arithmetic`, :doc:`functions-exponent-and-logarithm`,
:doc:`functions-rounding`, :doc:`functions-trigonometric`,
:doc:`functions-random` and :doc:`functions-error-and-gamma`). ``MOD`` is in
the standard, but only for exact numbers with a scale of 0.

**Conformance Rules**

1. Without Feature V403-01, "``MOD`` with an argument that contains a literal
   that has a scale or is approximate", conforming SQL language shall not
   contain a ``<modulus expression>`` with such a literal in an argument. This
   literal is an ``<exact numeric literal>`` with a scale greater than 0, or an
   ``<approximate numeric literal>``. Only a literal in the arithmetic of the
   argument is found. A column, a ``CAST`` or a function call is not looked
   into.

   .. code-block:: sql

      VALUES MOD(5.5, 2);

2. Without Feature V403-02, "``ROUND``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``ROUND``, with one or two arguments.

   .. code-block:: sql

      VALUES ROUND(2.567, 2);

3. Without Feature V403-03, "``TRUNC``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``TRUNC``, with one or two arguments.

   .. code-block:: sql

      VALUES TRUNC(2.567, 2);

4. Without Feature V403-04, "``SIGN``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``SIGN``.

   .. code-block:: sql

      VALUES SIGN(-5);

5. Without Feature V403-05, "``PI()``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``PI``.

   .. code-block:: sql

      VALUES PI();

6. Without Feature V403-06, "``RANDOM()``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``RANDOM`` without arguments.

   .. code-block:: sql

      VALUES RANDOM();

7. Without Feature V403-07, "``ATAN2``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``ATAN2``.

   .. code-block:: sql

      VALUES ATAN2(1, 1);

8. Without Feature V403-08, "``DEGREES``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``DEGREES``.

   .. code-block:: sql

      VALUES DEGREES(1.5);

9. Without Feature V403-09, "``RADIANS``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``RADIANS``.

   .. code-block:: sql

      VALUES RADIANS(90);

10. Without Feature V403-10, "``CBRT``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``CBRT``.

    .. code-block:: sql

       VALUES CBRT(27);

11. Without Feature V403-11, "``FACTORIAL``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``FACTORIAL``.

    .. code-block:: sql

       VALUES FACTORIAL(5);

12. Without Feature V403-12, "``GCD``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``GCD``.

    .. code-block:: sql

       VALUES GCD(12, 18);

13. Without Feature V403-13, "``LCM``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``LCM``.

    .. code-block:: sql

       VALUES LCM(4, 6);

14. Without Feature V403-14, "``ERF``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``ERF``.

    .. code-block:: sql

       VALUES ERF(0.5);

15. Without Feature V403-15, "``ERFC``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``ERFC``.

    .. code-block:: sql

       VALUES ERFC(0.5);

16. Without Feature V403-16, "``GAMMA``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``GAMMA``.

    .. code-block:: sql

       VALUES GAMMA(5);

17. Without Feature V403-17, "``LGAMMA``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``LGAMMA``.

    .. code-block:: sql

       VALUES LGAMMA(5);

18. Without Feature V403-18, "``INTEGER_TO_BASE``", conforming SQL language
    shall not contain a ``<routine invocation>`` of ``INTEGER_TO_BASE``.

    .. code-block:: sql

       VALUES INTEGER_TO_BASE(255, 2);

19. Without Feature V403-19, "``BASE_TO_INTEGER``", conforming SQL language
    shall not contain a ``<routine invocation>`` of ``BASE_TO_INTEGER``.

    .. code-block:: sql

       VALUES BASE_TO_INTEGER('11111111', 2);

20. Without Feature V403-20, "``INTEGER_TO_HEX``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``INTEGER_TO_HEX``.

    .. code-block:: sql

       VALUES INTEGER_TO_HEX(255);

21. Without Feature V403-21, "``HEX_TO_INTEGER``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``HEX_TO_INTEGER``.

    .. code-block:: sql

       VALUES HEX_TO_INTEGER('FF');

22. Without Feature V403-22, "``TRIM_SCALE``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``TRIM_SCALE``.

    .. code-block:: sql

       VALUES TRIM_SCALE(2.500);

23. Without Feature V403-23, "``MIN_SCALE``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``MIN_SCALE``.

    .. code-block:: sql

       VALUES MIN_SCALE(2.500);

24. Without Feature V403-24, "``RANDOM`` with a minimum and maximum",
    conforming SQL language shall not contain a ``<routine invocation>`` of
    ``RANDOM`` with two arguments. It is not flagged with V403-06.

    .. code-block:: sql

       VALUES RANDOM(1, 6);

25. Without Feature V403-25, "``RANDOM_NORMAL``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``RANDOM_NORMAL``, with zero, one
    or two arguments.

    .. code-block:: sql

       VALUES RANDOM_NORMAL(100, 15);

26. Without Feature V403-26, "``RANDOM_BINARY``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``RANDOM_BINARY``.

    .. code-block:: sql

       VALUES RANDOM_BINARY(16);

27. Without Feature V403-27, "``ASINH``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``ASINH``.

    .. code-block:: sql

       VALUES ASINH(1);

28. Without Feature V403-28, "``ACOSH``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``ACOSH``.

    .. code-block:: sql

       VALUES ACOSH(2);

29. Without Feature V403-29, "``ATANH``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``ATANH``.

    .. code-block:: sql

       VALUES ATANH(0.5);

V404: String Functions
----------------------

The string functions that the standard does not have (see
:doc:`functions-string`, :doc:`functions-encoding`,
:doc:`functions-fuzzy-matching` and :doc:`functions-quoting-and-escaping`).
``TRIM`` and ``TRANSLATE`` are reserved words, so their extensions are parsed
from the syntax. ``LEFT`` and ``RIGHT`` are also reserved words, but they are
functions when a ``(`` comes after them. A join, such as ``LEFT JOIN``, is not
flagged.

**Conformance Rules**

1. Without Feature V404-01, "``TRIM`` with only ``FROM``", conforming SQL
   language shall not contain a ``<trim function>`` whose ``<trim operands>``
   are only ``FROM`` and a ``<trim source>``. Thus, there is no
   ``<trim specification>`` or ``<trim character>``.

   .. code-block:: sql

      VALUES TRIM(FROM '  abc  ');

   ``TRIM(BOTH FROM '  abc  ')`` and ``TRIM('  abc  ')`` are the same in
   standard SQL.

2. Without Feature V404-02, "``REPLACE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``REPLACE``.

   .. code-block:: sql

      VALUES REPLACE('a-b-c', '-', '+');

3. Without Feature V404-03, "``REPEAT``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``REPEAT``.

   .. code-block:: sql

      VALUES REPEAT('ab', 3);

4. Without Feature V404-04, "``INITCAP``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``INITCAP``.

   .. code-block:: sql

      VALUES INITCAP('hello world');

5. Without Feature V404-05, "``CHR``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``CHR``.

   .. code-block:: sql

      VALUES CHR(65);

6. Without Feature V404-06, "``UNICODE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``UNICODE``.

   .. code-block:: sql

      VALUES UNICODE('A');

7. Without Feature V404-07, "``SPLIT_PART``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``SPLIT_PART``.

   .. code-block:: sql

      VALUES SPLIT_PART('a,b,c', ',', 2);

8. Without Feature V404-08, "``CONCAT``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``CONCAT``, without a schema name or
   with the schema ``VSQL``.

   .. code-block:: sql

      VALUES CONCAT('a', CAST(NULL AS VARCHAR(1)), 'b');

   ``'a' || 'b'`` is the same in standard SQL, but a ``NULL`` operand of
   ``||`` makes the result ``NULL``.

9. Without Feature V404-09, "``CONCAT_WS``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``CONCAT_WS``, without a schema name
   or with the schema ``VSQL``.

   .. code-block:: sql

      VALUES CONCAT_WS(', ', 'a', 'b');

10. Without Feature V404-10, "``LENGTH``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``LENGTH``.

    .. code-block:: sql

       VALUES LENGTH('abc');

    ``CHAR_LENGTH('abc')`` is the same in standard SQL. For a binary string,
    ``OCTET_LENGTH`` is the same.

11. Without Feature V404-11, "``REVERSE``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``REVERSE``.

    .. code-block:: sql

       VALUES REVERSE('abc');

12. Without Feature V404-12, "``STARTS_WITH``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``STARTS_WITH``.

    .. code-block:: sql

       VALUES STARTS_WITH('abc', 'ab');

13. Without Feature V404-13, "``ENDS_WITH``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``ENDS_WITH``.

    .. code-block:: sql

       VALUES ENDS_WITH('abc', 'bc');

14. Without Feature V404-14, "``QUOTE``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``QUOTE``.

    .. code-block:: sql

       VALUES QUOTE('it''s');

15. Without Feature V404-15, "``QUOTE_IDENT``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``QUOTE_IDENT``.

    .. code-block:: sql

       VALUES QUOTE_IDENT('my table');

16. Without Feature V404-16, "``LEFT``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``LEFT``.

    .. code-block:: sql

       VALUES LEFT('abcdef', 3);

    ``SUBSTRING('abcdef' FROM 1 FOR 3)`` is the same in standard SQL.

17. Without Feature V404-17, "``RIGHT``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``RIGHT``.

    .. code-block:: sql

       VALUES RIGHT('abcdef', 3);

18. Without Feature V404-18, "``TRANSLATE`` with three arguments", conforming
    SQL language shall not contain ``TRANSLATE`` with three arguments.

    .. code-block:: sql

       VALUES TRANSLATE('abc', 'ab', 'xy');

24. Without Feature V404-24, "``LIKE_ESCAPE``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``LIKE_ESCAPE``.

    .. code-block:: sql

       VALUES LIKE_ESCAPE('100%');

25. Without Feature V404-25, "``SIMILAR_ESCAPE``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``SIMILAR_ESCAPE``.

    .. code-block:: sql

       VALUES SIMILAR_ESCAPE('C++');

26. Without Feature V404-26, "``LEVENSHTEIN``", conforming SQL language shall
    not contain a ``<routine invocation>`` of ``LEVENSHTEIN``.

    .. code-block:: sql

       VALUES LEVENSHTEIN('kitten', 'sitting');

27. Without Feature V404-27, "``SOUNDEX``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``SOUNDEX``.

    .. code-block:: sql

       VALUES SOUNDEX('Robert');

28. Without Feature V404-28, "``FORMAT``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``FORMAT``, without a schema name or
    with the schema ``VSQL``.

    .. code-block:: sql

       VALUES FORMAT('%s and %s', 'a', 'b');

    ``'a' || ' and ' || 'b'`` is the same in standard SQL.

29. Without Feature V404-29, "``UNQUOTE_IDENT``", conforming SQL language
    shall not contain a ``<routine invocation>`` of ``UNQUOTE_IDENT``.

    .. code-block:: sql

       VALUES UNQUOTE_IDENT('"PUBLIC"."my table"', 2);

V405: Aggregate Functions
-------------------------

The aggregate functions that the standard does not have (see
:doc:`functions-aggregate`). Their names are not reserved words.

**Conformance Rules**

1. Without Feature V405-01, "``MODE() WITHIN GROUP``", conforming SQL language
   shall not contain a ``<routine invocation>`` whose ``<routine name>`` is
   ``MODE``, followed by a ``<within group specification>``. The parser flags
   it.

   .. code-block:: sql

      SELECT MODE() WITHIN GROUP (ORDER BY city) FROM products;

2. Without Feature V405-02, "``PRODUCT``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``PRODUCT``.

   .. code-block:: sql

      SELECT PRODUCT(rate) FROM rates;

3. Without Feature V405-03, "``MEDIAN``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``MEDIAN``.

   .. code-block:: sql

      SELECT MEDIAN(price) FROM products;

   ``PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY CAST(price AS DOUBLE
   PRECISION))`` is the same in standard SQL.

4. Without Feature V405-04, "``BIT_AND``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``BIT_AND``.

   .. code-block:: sql

      SELECT BIT_AND(flags) FROM t;

5. Without Feature V405-05, "``BIT_OR``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``BIT_OR``.

   .. code-block:: sql

      SELECT BIT_OR(flags) FROM t;

6. Without Feature V405-06, "``BIT_XOR``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``BIT_XOR``.

   .. code-block:: sql

      SELECT BIT_XOR(flags) FROM t;

7. Without Feature V405-07, "``ARG_MIN``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``ARG_MIN``.

   .. code-block:: sql

      SELECT item, ARG_MIN(store, price) FROM prices GROUP BY item;

8. Without Feature V405-08, "``ARG_MAX``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``ARG_MAX``.

   .. code-block:: sql

      SELECT item, ARG_MAX(store, price) FROM prices GROUP BY item;

V406: Binary String Functions
-----------------------------

The functions that change a binary string to text and back (see
:doc:`functions-encoding`), and compress it and back (see
:doc:`functions-compression`).

**Conformance Rules**

1. Without Feature V406-01, "``BINARY_TO_HEX``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``BINARY_TO_HEX``.

   .. code-block:: sql

      VALUES BINARY_TO_HEX(X'CAFE');

2. Without Feature V406-02, "``HEX_TO_BINARY``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``HEX_TO_BINARY``.

   .. code-block:: sql

      VALUES HEX_TO_BINARY('CAFE');

   ``X'CAFE'`` is the same in standard SQL, for a constant.

3. Without Feature V406-03, "``BINARY_TO_BASE64``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``BINARY_TO_BASE64``.

   .. code-block:: sql

      VALUES BINARY_TO_BASE64(X'CAFE');

4. Without Feature V406-04, "``BASE64_TO_BINARY``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``BASE64_TO_BINARY``.

   .. code-block:: sql

      VALUES BASE64_TO_BINARY('yv4=');

5. Without Feature V406-05, "``COMPRESS``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``COMPRESS``.

   .. code-block:: sql

      VALUES COMPRESS(X'CAFE');

6. Without Feature V406-06, "``DECOMPRESS``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``DECOMPRESS``.

   .. code-block:: sql

      VALUES DECOMPRESS(X'1F8B0800000000000003CB48CDC9C9070086A6103605000000');

7. Without Feature V406-07, "``TEXT_TO_BINARY``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``TEXT_TO_BINARY``.

   .. code-block:: sql

      VALUES TEXT_TO_BINARY('hello');

8. Without Feature V406-08, "``BINARY_TO_TEXT``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``BINARY_TO_TEXT``.

   .. code-block:: sql

      VALUES BINARY_TO_TEXT(X'68656C6C6F');

V407: UUID Functions
--------------------

The functions that make and change a UUID (see :doc:`functions-uuid`).

**Conformance Rules**

1. Without Feature V407-01, "``GENERATE_UUID_V4``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``GENERATE_UUID_V4``.

   .. code-block:: sql

      VALUES GENERATE_UUID_V4();

2. Without Feature V407-02, "``GENERATE_UUID_V7``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``GENERATE_UUID_V7``.

   .. code-block:: sql

      VALUES GENERATE_UUID_V7();

3. Without Feature V407-03, "``UUID_TO_BINARY``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``UUID_TO_BINARY``.

   .. code-block:: sql

      VALUES UUID_TO_BINARY('0190b4a2-7c3e-7d6f-8a1b-2c3d4e5f6a7b');

4. Without Feature V407-04, "``BINARY_TO_UUID``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``BINARY_TO_UUID``.

   .. code-block:: sql

      VALUES BINARY_TO_UUID(X'0190B4A27C3E7D6F8A1B2C3D4E5F6A7B');

V408: Hash Functions
--------------------

The functions that hash a binary or character string (see
:doc:`functions-hash`).

**Conformance Rules**

1. Without Feature V408-01, "``HASH``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``HASH``.

   .. code-block:: sql

      VALUES HASH('abc', 'SHA256');

2. Without Feature V408-02, "``MD5``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``MD5``.

   .. code-block:: sql

      VALUES MD5('abc');

3. Without Feature V408-03, "``SHA1``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``SHA1``.

   .. code-block:: sql

      VALUES SHA1('abc');

4. Without Feature V408-04, "``SHA256``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``SHA256``.

   .. code-block:: sql

      VALUES SHA256('abc');

5. Without Feature V408-05, "``SHA512``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``SHA512``.

   .. code-block:: sql

      VALUES SHA512('abc');

V409: Encryption Functions
--------------------------

The functions that encrypt and decrypt a value with a key (see
:doc:`functions-encryption`).

**Conformance Rules**

1. Without Feature V409-01, "``ENCRYPT``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``ENCRYPT``.

   .. code-block:: sql

      VALUES ENCRYPT(X'CAFE', X'000102030405060708090A0B0C0D0E0F', 'AES_128_GCM');

2. Without Feature V409-02, "``DECRYPT``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``DECRYPT``.

   .. code-block:: sql

      VALUES DECRYPT(X'00', X'000102030405060708090A0B0C0D0E0F', 'AES_128_GCM');

3. Without Feature V409-03, "``ENCRYPT_AES``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``ENCRYPT_AES``.

   .. code-block:: sql

      VALUES ENCRYPT_AES('hello', X'000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F');

4. Without Feature V409-04, "``DECRYPT_AES``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``DECRYPT_AES``.

   .. code-block:: sql

      VALUES DECRYPT_AES('aGVsbG8=', X'000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F');

V410: Size Functions
--------------------

The functions that format and read a number of bytes, such as ``1.5 MB`` (see
:doc:`functions-utility`).

**Conformance Rules**

1. Without Feature V410-01, "``FORMAT_SIZE``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``FORMAT_SIZE``, with one to four
   arguments.

   .. code-block:: sql

      VALUES FORMAT_SIZE(1500000);

2. Without Feature V410-02, "``PARSE_SIZE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``PARSE_SIZE``, with one or two
   arguments.

   .. code-block:: sql

      VALUES PARSE_SIZE('23 MiB');

V411: Build Functions
---------------------

The functions that return how vsql was built (see :doc:`functions-build`).
Each one has no arguments.

**Conformance Rules**

1. Without Feature V411-01, "``BUILD_VERSION``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``BUILD_VERSION``.

   .. code-block:: sql

      VALUES BUILD_VERSION();

2. Without Feature V411-02, "``BUILD_COMMIT``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``BUILD_COMMIT``.

   .. code-block:: sql

      VALUES BUILD_COMMIT();

3. Without Feature V411-03, "``BUILD_DATE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``BUILD_DATE``.

   .. code-block:: sql

      VALUES BUILD_DATE();

4. Without Feature V411-04, "``BUILD_V_VERSION``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``BUILD_V_VERSION``.

   .. code-block:: sql

      VALUES BUILD_V_VERSION();

5. Without Feature V411-05, "``BUILD_V_COMMIT``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``BUILD_V_COMMIT``.

   .. code-block:: sql

      VALUES BUILD_V_COMMIT();

6. Without Feature V411-06, "``BUILD_C_COMPILER``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``BUILD_C_COMPILER``.

   .. code-block:: sql

      VALUES BUILD_C_COMPILER();

V412: Series Functions
----------------------

A function call in ``FROM`` is a table, such as ``GENERATE_SERIES(1, 3)`` (see
:doc:`functions-series`). The table functions of the standard (T326) are
different, and use ``TABLE (...)``. ``READ_DIR`` is also a function in
``FROM``, but it is flagged with V416-09.

**Conformance Rules**

1. Without Feature V412-01, "``GENERATE_SERIES``", conforming SQL language
   shall not contain a ``<table primary>`` that is a function call whose name
   is ``GENERATE_SERIES``.

   .. code-block:: sql

      SELECT * FROM GENERATE_SERIES(1, 3);

V413: Sequence Functions
------------------------

The functions that return the value that ``NEXT VALUE FOR`` last returned in
the session (see :doc:`functions-sequences`).

**Conformance Rules**

1. Without Feature V413-01, "``CURRVAL``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``CURRVAL``.

   .. code-block:: sql

      VALUES CURRVAL('seq1');

2. Without Feature V413-02, "``LASTVAL``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``LASTVAL``.

   .. code-block:: sql

      VALUES LASTVAL();

V414: Utility Functions
-----------------------

The functions that raise an error or wait (see :doc:`functions-utility`).

**Conformance Rules**

1. Without Feature V414-01, "``ERROR``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``ERROR``, without a schema name or
   with the schema ``VSQL``.

   .. code-block:: sql

      VALUES CASE WHEN 1 > 0 THEN ERROR('bad value') END;

   ``SIGNAL SQLSTATE '45000'`` of SQL/PSM (ISO/IEC 9075-4) is like it.

2. Without Feature V414-02, "``SLEEP``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``SLEEP``.

   .. code-block:: sql

      VALUES SLEEP(0.5);

3. Without Feature V414-03, "``TYPEOF``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``TYPEOF``.

   .. code-block:: sql

      VALUES TYPEOF(1);

V415: Diagnostics Functions
---------------------------

The functions that read the diagnostics area of the previous statement of the
connection (see :doc:`functions-diagnostics`). A ``<get diagnostics
statement>`` reads the same items in standard SQL, such as ``GET DIAGNOSTICS
:n = ROW_COUNT``.

``DIAGNOSTICS`` is not a reserved word, so ``DIAGNOSTICS`` is only the function
when a ``(`` comes after it. The parser flags each item with its own Feature
ID. The Feature IDs are in the order of the statement information items
(Table 37), and then the condition information items (Table 38) of ISO/IEC
9075-2. The name of the item is not case sensitive.

**Conformance Rules**

1. Without Feature V415-01, "``ROW_COUNT``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``ROW_COUNT``.

   .. code-block:: sql

      VALUES ROW_COUNT();

2. Without Feature V415-02, "``TRANSACTION_ACTIVE``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``TRANSACTION_ACTIVE``.

   .. code-block:: sql

      VALUES TRANSACTION_ACTIVE();

3. Without Feature V415-03, "``RETURNED_SQLSTATE``", conforming SQL language
   shall not contain a ``<routine invocation>`` of ``RETURNED_SQLSTATE``, with
   zero or one argument.

   .. code-block:: sql

      VALUES RETURNED_SQLSTATE();

4. Without Feature V415-04, "``MESSAGE_TEXT``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``MESSAGE_TEXT``, with zero or one
   argument.

   .. code-block:: sql

      VALUES MESSAGE_TEXT(1);

5. Without Feature V415-05, "``DIAGNOSTICS(COMMAND_FUNCTION)``", conforming SQL
   language shall not contain ``DIAGNOSTICS(COMMAND_FUNCTION)``.

   .. code-block:: sql

      VALUES DIAGNOSTICS(COMMAND_FUNCTION);

6. Without Feature V415-06, "``DIAGNOSTICS(COMMAND_FUNCTION_CODE)``",
   conforming SQL language shall not contain
   ``DIAGNOSTICS(COMMAND_FUNCTION_CODE)``.

   .. code-block:: sql

      VALUES DIAGNOSTICS(COMMAND_FUNCTION_CODE);

7. Without Feature V415-07, "``DIAGNOSTICS(DYNAMIC_FUNCTION)``", conforming SQL
   language shall not contain ``DIAGNOSTICS(DYNAMIC_FUNCTION)``.

   .. code-block:: sql

      VALUES DIAGNOSTICS(DYNAMIC_FUNCTION);

8. Without Feature V415-08, "``DIAGNOSTICS(DYNAMIC_FUNCTION_CODE)``",
   conforming SQL language shall not contain
   ``DIAGNOSTICS(DYNAMIC_FUNCTION_CODE)``.

   .. code-block:: sql

      VALUES DIAGNOSTICS(DYNAMIC_FUNCTION_CODE);

9. Without Feature V415-09, "``DIAGNOSTICS(MORE)``", conforming SQL language
   shall not contain ``DIAGNOSTICS(MORE)``.

   .. code-block:: sql

      VALUES DIAGNOSTICS(MORE);

10. Without Feature V415-10, "``DIAGNOSTICS(NUMBER)``", conforming SQL language
    shall not contain ``DIAGNOSTICS(NUMBER)``.

    .. code-block:: sql

       VALUES DIAGNOSTICS(NUMBER);

11. Without Feature V415-11, "``DIAGNOSTICS(ROW_COUNT)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(ROW_COUNT)``.

    .. code-block:: sql

       VALUES DIAGNOSTICS(ROW_COUNT);

12. Without Feature V415-12, "``DIAGNOSTICS(TRANSACTION_ACTIVE)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(TRANSACTION_ACTIVE)``.

    .. code-block:: sql

       VALUES DIAGNOSTICS(TRANSACTION_ACTIVE);

13. Without Feature V415-13, "``DIAGNOSTICS(TRANSACTIONS_COMMITTED)``",
    conforming SQL language shall not contain
    ``DIAGNOSTICS(TRANSACTIONS_COMMITTED)``.

    .. code-block:: sql

       VALUES DIAGNOSTICS(TRANSACTIONS_COMMITTED);

14. Without Feature V415-14, "``DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK)``",
    conforming SQL language shall not contain
    ``DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK)``.

    .. code-block:: sql

       VALUES DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK);

15. Without Feature V415-15, "``DIAGNOSTICS(CATALOG_NAME, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(CATALOG_NAME, n)``, where ``n`` is
    a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(CATALOG_NAME, 1);

16. Without Feature V415-16, "``DIAGNOSTICS(CLASS_ORIGIN, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(CLASS_ORIGIN, n)``, where ``n`` is
    a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(CLASS_ORIGIN, 1);

17. Without Feature V415-17, "``DIAGNOSTICS(COLUMN_NAME, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(COLUMN_NAME, n)``, where ``n`` is a
    condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(COLUMN_NAME, 1);

18. Without Feature V415-18, "``DIAGNOSTICS(CONDITION_NUMBER, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(CONDITION_NUMBER, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(CONDITION_NUMBER, 1);

19. Without Feature V415-19, "``DIAGNOSTICS(CONNECTION_NAME, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(CONNECTION_NAME, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(CONNECTION_NAME, 1);

20. Without Feature V415-20, "``DIAGNOSTICS(CONSTRAINT_CATALOG, n)``",
    conforming SQL language shall not contain ``DIAGNOSTICS(CONSTRAINT_CATALOG,
    n)``, where ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(CONSTRAINT_CATALOG, 1);

21. Without Feature V415-21, "``DIAGNOSTICS(CONSTRAINT_NAME, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(CONSTRAINT_NAME, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(CONSTRAINT_NAME, 1);

22. Without Feature V415-22, "``DIAGNOSTICS(CONSTRAINT_SCHEMA, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(CONSTRAINT_SCHEMA, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(CONSTRAINT_SCHEMA, 1);

23. Without Feature V415-23, "``DIAGNOSTICS(CURSOR_NAME, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(CURSOR_NAME, n)``, where ``n`` is a
    condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(CURSOR_NAME, 1);

24. Without Feature V415-24, "``DIAGNOSTICS(MESSAGE_LENGTH, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(MESSAGE_LENGTH, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(MESSAGE_LENGTH, 1);

25. Without Feature V415-25, "``DIAGNOSTICS(MESSAGE_OCTET_LENGTH, n)``",
    conforming SQL language shall not contain
    ``DIAGNOSTICS(MESSAGE_OCTET_LENGTH, n)``, where ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(MESSAGE_OCTET_LENGTH, 1);

26. Without Feature V415-26, "``DIAGNOSTICS(MESSAGE_TEXT, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(MESSAGE_TEXT, n)``, where ``n`` is
    a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(MESSAGE_TEXT, 1);

27. Without Feature V415-27, "``DIAGNOSTICS(PARAMETER_MODE, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(PARAMETER_MODE, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(PARAMETER_MODE, 1);

28. Without Feature V415-28, "``DIAGNOSTICS(PARAMETER_NAME, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(PARAMETER_NAME, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(PARAMETER_NAME, 1);

29. Without Feature V415-29, "``DIAGNOSTICS(PARAMETER_ORDINAL_POSITION, n)``",
    conforming SQL language shall not contain
    ``DIAGNOSTICS(PARAMETER_ORDINAL_POSITION, n)``, where ``n`` is a condition
    number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(PARAMETER_ORDINAL_POSITION, 1);

30. Without Feature V415-30, "``DIAGNOSTICS(RETURNED_SQLSTATE, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(RETURNED_SQLSTATE, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(RETURNED_SQLSTATE, 1);

31. Without Feature V415-31, "``DIAGNOSTICS(ROUTINE_CATALOG, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(ROUTINE_CATALOG, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(ROUTINE_CATALOG, 1);

32. Without Feature V415-32, "``DIAGNOSTICS(ROUTINE_NAME, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(ROUTINE_NAME, n)``, where ``n`` is
    a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(ROUTINE_NAME, 1);

33. Without Feature V415-33, "``DIAGNOSTICS(ROUTINE_SCHEMA, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(ROUTINE_SCHEMA, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(ROUTINE_SCHEMA, 1);

34. Without Feature V415-34, "``DIAGNOSTICS(SCHEMA_NAME, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(SCHEMA_NAME, n)``, where ``n`` is a
    condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(SCHEMA_NAME, 1);

35. Without Feature V415-35, "``DIAGNOSTICS(SERVER_NAME, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(SERVER_NAME, n)``, where ``n`` is a
    condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(SERVER_NAME, 1);

36. Without Feature V415-36, "``DIAGNOSTICS(SPECIFIC_NAME, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(SPECIFIC_NAME, n)``, where ``n`` is
    a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(SPECIFIC_NAME, 1);

37. Without Feature V415-37, "``DIAGNOSTICS(SUBCLASS_ORIGIN, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(SUBCLASS_ORIGIN, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(SUBCLASS_ORIGIN, 1);

38. Without Feature V415-38, "``DIAGNOSTICS(TABLE_NAME, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(TABLE_NAME, n)``, where ``n`` is a
    condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(TABLE_NAME, 1);

39. Without Feature V415-39, "``DIAGNOSTICS(TRIGGER_CATALOG, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(TRIGGER_CATALOG, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(TRIGGER_CATALOG, 1);

40. Without Feature V415-40, "``DIAGNOSTICS(TRIGGER_NAME, n)``", conforming SQL
    language shall not contain ``DIAGNOSTICS(TRIGGER_NAME, n)``, where ``n`` is
    a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(TRIGGER_NAME, 1);

41. Without Feature V415-41, "``DIAGNOSTICS(TRIGGER_SCHEMA, n)``", conforming
    SQL language shall not contain ``DIAGNOSTICS(TRIGGER_SCHEMA, n)``, where
    ``n`` is a condition number.

    .. code-block:: sql

       VALUES DIAGNOSTICS(TRIGGER_SCHEMA, 1);

V416: File Functions
--------------------

The functions that read and change the files and directories that the
connection gives access to (see :doc:`functions-file`). ``READ_DIR`` is a
function in ``FROM``, like ``GENERATE_SERIES`` (V412-01).

**Conformance Rules**

1. Without Feature V416-01, "``READ_FILE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``READ_FILE``, with one or three
   arguments.

   .. code-block:: sql

      VALUES READ_FILE('/data/a.txt');

2. Without Feature V416-02, "``WRITE_FILE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``WRITE_FILE``.

   .. code-block:: sql

      VALUES WRITE_FILE('/data/a.txt', 'hello');

3. Without Feature V416-03, "``APPEND_FILE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``APPEND_FILE``.

   .. code-block:: sql

      VALUES APPEND_FILE('/data/a.txt', 'hello');

4. Without Feature V416-04, "``FILE_EXISTS``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``FILE_EXISTS``.

   .. code-block:: sql

      VALUES FILE_EXISTS('/data/a.txt');

5. Without Feature V416-05, "``FILE_SIZE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``FILE_SIZE``.

   .. code-block:: sql

      VALUES FILE_SIZE('/data/a.txt');

6. Without Feature V416-06, "``DELETE_FILE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``DELETE_FILE``.

   .. code-block:: sql

      VALUES DELETE_FILE('/data/a.txt');

7. Without Feature V416-07, "``MAKE_DIR``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``MAKE_DIR``.

   .. code-block:: sql

      VALUES MAKE_DIR('/data/2026');

8. Without Feature V416-08, "``REMOVE_DIR``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``REMOVE_DIR``.

   .. code-block:: sql

      VALUES REMOVE_DIR('/data/2026');

9. Without Feature V416-09, "``READ_DIR``", conforming SQL language shall not
   contain a ``<table primary>`` that is a function call whose name is
   ``READ_DIR``.

   .. code-block:: sql

      SELECT name FROM READ_DIR('/data');

10. Without Feature V416-10, "``DIR_EXISTS``", conforming SQL language shall not
    contain a ``<routine invocation>`` of ``DIR_EXISTS``.

    .. code-block:: sql

       VALUES DIR_EXISTS('/data');

V417: IP Address Functions
--------------------------

The functions that convert an IPv4 or IPv6 address between its text and a
binary string. Also, the functions that test if an address is in a CIDR range
(see :doc:`functions-ip`).

**Conformance Rules**

1. Without Feature V417-01, "``IP_TO_BINARY``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``IP_TO_BINARY``.

   .. code-block:: sql

      VALUES IP_TO_BINARY('192.168.1.10');

2. Without Feature V417-02, "``BINARY_TO_IP``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``BINARY_TO_IP``.

   .. code-block:: sql

      VALUES BINARY_TO_IP(X'C0A8010A');

3. Without Feature V417-03, "``IP_IN_RANGE``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``IP_IN_RANGE``.

   .. code-block:: sql

      VALUES IP_IN_RANGE('192.168.1.10', '192.168.0.0/16');

4. Without Feature V417-04, "``IS_IPV4``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``IS_IPV4``.

   .. code-block:: sql

      VALUES IS_IPV4('192.168.1.10');

5. Without Feature V417-05, "``IS_IPV6``", conforming SQL language shall not
   contain a ``<routine invocation>`` of ``IS_IPV6``.

   .. code-block:: sql

      VALUES IS_IPV6('2001:db8::1');

V418: Unit Functions
--------------------

The functions that convert a value from one unit of measure to another (see
:doc:`functions-units`).

**Conformance Rules**

1. Without Feature V418-01, "``CONVERT_UNIT``", conforming SQL language shall
   not contain a ``<routine invocation>`` of ``CONVERT_UNIT``.

   .. code-block:: sql

      VALUES CONVERT_UNIT(10, 'kilometer', 'mile');
