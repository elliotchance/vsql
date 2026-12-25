.. vernacular: checked

SQLite3 Functions
=================

.. contents::
   :local:
   :depth: 1

This page tells how to write the SQL functions of SQLite 3 in vsql. It has
every built-in function: the core, date and time, aggregate, window, math and
JSON functions. They are in the same groups as in the SQLite documentation.
You can link to each function by its name, such as
``compatibility-sqlite3.html#instr``. The functions that have no equivalent in
vsql are on the page too, so you know that they are not missing.

Differences from SQLite
-----------------------

Each function shows its SQLite signature. Below it is the same statement in
vsql, with each argument as a comment where its value goes. Then an example
on the example table shows the SQLite statement and its result in vsql:

.. code-block:: sql

  -- instr(X, Y)
  VALUES POSITION(/*Y*/ IN /*X*/);
  -- SELECT instr('Banana', 'na');
  VALUES POSITION('na' IN 'Banana');
  -- COL1: 3

When an optional argument changes the statement, each form has its own
statement and example. A comment that is not the name of an argument tells
what goes there, such as ``/*table*/``. A ``SELECT`` without a ``FROM`` is
written as a ``VALUES``, which is the standard form. (vsql also accepts the
``SELECT`` as an extension.)

These are the other differences:

.. list-table::
  :header-rows: 1

  * - SQLite
    - vsql

  * - A column can hold a value of a different type, such as ``'many'`` in an
      ``INTEGER`` column.
    - A column holds only values of its type. A different type is an error.

  * - Text and numbers change into each other automatically, so ``'10' + 1``
      is 11.
    - ``'10' + 1`` is an error. Use ``CAST``, such as
      ``CAST(qty AS VARCHAR(11))`` to join a number to a text with ``||``.

  * - A ``DECIMAL`` (or ``NUMERIC``) is an integer or a floating point number,
      so a ``price`` of 4.00 is 4.
    - A ``DECIMAL`` is exact, so a ``price`` of 4.00 is 4.00.

  * - ``10 / 4`` is 2, and ``1 / 3.0`` is 0.333333333333333.
    - ``10 / 4`` is 2, and ``1 / 3.0`` is 0.3333333333333333 (a ``DECIMAL``
      with 16 decimal places). Write ``1 / 3e0`` for a floating point result.

  * - Division by zero, ``sqrt(-1)`` and ``CAST('abc' AS INTEGER)`` are
      ``NULL``, ``NULL`` and 0.
    - Each one is an error (see :doc:`sqlstate`).

  * - ``exp(1)`` is 2.71828182845905.
    - ``EXP(1)`` is 2.718281828459e0. A ``DOUBLE PRECISION`` shows a maximum
      of 12 significant digits and an exponent.

  * - Booleans are 1 and 0.
    - Booleans are ``TRUE`` and ``FALSE``.

  * - ``LIKE`` ignores the case of ASCII letters.
    - ``LIKE`` is case-sensitive. Use ``ILIKE``, or ``UPPER`` on the two sides.

  * - ``"Apple"`` is a text when there is no column with that name.
    - Double quotes are always names. Text is in single quotes
      (``'Apple'``).

  * - Names keep their case.
    - Names without quotes are upper case, so the column ``name`` shows as
      ``NAME``. A column without a name is ``COL1``, ``COL2``, and so on.

  * - Dates and times are text or numbers.
    - Dates and times are ``DATE``, ``TIME`` and ``TIMESTAMP`` values. Cast a
      text (or write ``DATE '2024-03-05'``) before you compare it with them.

``NULL`` and the empty text are different in the two databases. ``||`` with a
``NULL`` is ``NULL`` in the two databases.

Example Table
-------------

The examples use this table, which is the same in SQLite:

.. code-block:: sql

  CREATE TABLE products (sku VARCHAR(10), name VARCHAR(20), price DECIMAL(10, 2), qty INTEGER);
  INSERT INTO products VALUES ('A1', 'Apple', 1.50, 10), ('B2', 'Banana', 0.25, 40), ('C3', 'Cherry', 4.00, 5), ('D4', 'Date', 3.00, NULL);

Core Functions
--------------

abs
^^^

Returns the absolute value of a number.

.. code-block:: sql

  -- abs(X)
  VALUES ABS(/*X*/);
  -- SELECT abs(-2.5);
  VALUES ABS(-2.5);
  -- COL1: 2.5

changes
^^^^^^^

Returns the number of rows that the last INSERT, UPDATE or DELETE on the connection changed.

.. code-block:: sql

  -- changes()
  VALUES ROW_COUNT();
  -- UPDATE products SET qty = qty + 1 WHERE qty < 20; SELECT changes();
  UPDATE products SET qty = qty + 1 WHERE qty < 20;
  VALUES ROW_COUNT();
  -- msg: UPDATE 2
  -- COL1: 2

See :ref:`ROW_COUNT <functions-diagnostics:ROW_COUNT>`. It is 0 after any other
statement, where SQLite keeps the count of the last INSERT, UPDATE or DELETE.

char
^^^^

Returns the text made of the characters with the given Unicode code points.

.. code-block:: sql

  -- char(X1, X2, ..., XN)
  VALUES CHR(/*X1*/) || CHR(/*X2*/);
  -- SELECT char(72, 105);
  VALUES CHR(72) || CHR(105);
  -- COL1: Hi

coalesce
^^^^^^^^

Returns the first of its arguments that is not NULL.

.. code-block:: sql

  -- coalesce(X, Y, ...)
  VALUES COALESCE(/*X*/, /*Y*/);
  -- SELECT coalesce(qty, 0) FROM products WHERE sku = 'D4';
  SELECT COALESCE(qty, 0) FROM products WHERE sku = 'D4';
  -- COL1: 0

concat
^^^^^^

Joins its arguments into one text, where a NULL counts as an empty text.

.. code-block:: sql

  -- concat(X, ...)
  VALUES CONCAT(/*X1*/, /*X2*/, ...);
  -- SELECT concat(sku, ':', name) FROM products WHERE sku = 'A1';
  SELECT CONCAT(sku, ':', name) FROM products WHERE sku = 'A1';
  -- COL1: A1:Apple

A number has to be cast to text first, such as ``CAST(qty AS VARCHAR(11))``.

concat_ws
^^^^^^^^^

Joins its arguments into one text with a separator between them. It does not include the ones that are NULL.

.. code-block:: sql

  -- concat_ws(SEP, X, ...)
  VALUES CONCAT_WS(/*SEP*/, /*X1*/, /*X2*/, ...);
  -- SELECT concat_ws('-', 'A1', 'Apple');
  VALUES CONCAT_WS('-', 'A1', 'Apple');
  -- COL1: A1-Apple

format
^^^^^^

Builds a text from a format string and values, in the way of the C printf function.

.. code-block:: sql

  -- format(FORMAT, ...)
  VALUES FORMAT(/*FORMAT*/, /*value*/, ...);
  -- SELECT format('%s costs %.2f', 'Cherry', 4);
  VALUES FORMAT('%s costs %s', 'Cherry', CAST(4 AS DECIMAL(10, 2)));
  -- COL1: Cherry costs 4.00

vsql's ``FORMAT`` is PostgreSQL's, so each conversion is ``%s``, ``%I`` or
``%L``. Cast a number to a ``DECIMAL`` first for a number of decimal places.
Widths (``%5s`` and ``%-5s``) and positions (``%2$s``) are the same, and
``%L`` is like ``%Q``.

glob
^^^^

Tells whether a text matches a pattern, where ``*`` matches any characters and ``?`` matches one. The case is important.

.. code-block:: sql

  -- glob(X, Y)
  VALUES /*Y*/ LIKE /*X with % for * and _ for ?*/;
  -- SELECT glob('Ch*', 'Cherry');
  VALUES 'Cherry' LIKE 'Ch%';
  -- COL1: TRUE

SQLite returns 1 or 0, and vsql ``TRUE`` or ``FALSE``. ``Y GLOB X`` is the
same as ``glob(X, Y)``. A list of characters such as ``[abc]`` needs
``SIMILAR TO`` instead of ``LIKE``.

hex
^^^

Returns the bytes of a value (a blob, or the UTF-8 of a text or number) as hexadecimal digits.

.. code-block:: sql

  -- hex(X)
  VALUES BINARY_TO_HEX(TEXT_TO_BINARY(/*X*/));
  -- SELECT hex('é');
  VALUES BINARY_TO_HEX(TEXT_TO_BINARY('é'));
  -- COL1: C3A9

For a blob, leave out ``TEXT_TO_BINARY``. Cast a number to text first, such as
``CAST(qty AS VARCHAR(11))``. See
:ref:`BINARY_TO_HEX <functions-encoding:BINARY_TO_HEX>`.

if
^^^

Returns the value that goes with the first condition that is true, or the last value when none is.

.. code-block:: sql

  -- if(B1, V1, B2, V2, ..., E)
  VALUES CASE WHEN /*B1*/ THEN /*V1*/ WHEN /*B2*/ THEN /*V2*/ ELSE /*E*/ END;
  -- SELECT if(10 > 20, 'many', 'few');
  VALUES CASE WHEN 10 > 20 THEN 'many' ELSE 'few' END;
  -- COL1: few

``if`` is another name for ``iif``. Without the last value, both return
``NULL`` when no condition is true, the same as a ``CASE`` without ``ELSE``.
With one condition and the last value, it is vsql's ``IF(B1, V1, E)``.

ifnull
^^^^^^

Returns its first argument, or the second one when the first is NULL.

.. code-block:: sql

  -- ifnull(X, Y)
  VALUES COALESCE(/*X*/, /*Y*/);
  -- SELECT ifnull(qty, -1) FROM products WHERE sku = 'D4';
  SELECT COALESCE(qty, -1) FROM products WHERE sku = 'D4';
  -- COL1: -1

iif
^^^

Returns the value that goes with the first condition that is true, or the last value when none is.

.. code-block:: sql

  -- iif(B1, V1, B2, V2, ..., E)
  VALUES CASE WHEN /*B1*/ THEN /*V1*/ WHEN /*B2*/ THEN /*V2*/ ELSE /*E*/ END;
  -- SELECT iif(4 < 1, 'cheap', 4 < 3.5, 'fair', 'dear');
  VALUES CASE WHEN 4 < 1 THEN 'cheap' WHEN 4 < 3.5 THEN 'fair' ELSE 'dear' END;
  -- COL1: dear

instr
^^^^^

Returns the position of the first place a text is found in another, or 0 when it is not there.

.. code-block:: sql

  -- instr(X, Y)
  VALUES POSITION(/*Y*/ IN /*X*/);
  -- SELECT instr('Banana', 'na');
  VALUES POSITION('na' IN 'Banana');
  -- COL1: 3

last_insert_rowid
^^^^^^^^^^^^^^^^^

Returns the rowid of the row that the last successful INSERT on the connection added.

.. code-block:: sql

  -- last_insert_rowid()
  VALUES LASTVAL();
  -- CREATE TABLE orders (id INTEGER PRIMARY KEY, sku VARCHAR(10));
  -- INSERT INTO orders (sku) VALUES ('A1');
  -- SELECT last_insert_rowid();
  CREATE TABLE orders (id INTEGER GENERATED BY DEFAULT AS IDENTITY, sku VARCHAR(10));
  INSERT INTO orders (sku) VALUES ('A1');
  VALUES LASTVAL();
  -- COL1: 1

vsql tables do not have a rowid. An ``INTEGER PRIMARY KEY`` that numbers the rows
is an identity column in vsql (see :doc:`create-table`), and ``LASTVAL`` is the
last value it was given (see :ref:`LASTVAL <functions-sequences:LASTVAL>`).

length
^^^^^^

Returns the number of characters in a text (or of bytes in a blob).

.. code-block:: sql

  -- length(X)
  VALUES LENGTH(/*X*/);
  -- SELECT length('Cherry');
  VALUES LENGTH('Cherry');
  -- COL1: 6

SQLite counts the characters of a number as text, such as 3 for
``length(1.5)``. In vsql cast it to text first.

like
^^^^

Tells whether a text matches a pattern, where ``%`` matches any characters and ``_`` matches one. The case of ASCII letters is not important.

.. code-block:: sql

  -- like(X, Y)
  VALUES UPPER(/*Y*/) LIKE UPPER(/*X*/);
  -- SELECT like('%AN%', name) FROM products WHERE sku = 'B2';
  SELECT UPPER(name) LIKE UPPER('%AN%') FROM products WHERE sku = 'B2';
  -- COL1: TRUE

  -- like(X, Y, Z)
  VALUES /*Y*/ LIKE /*X*/ ESCAPE /*Z*/;
  -- SELECT like('10!%', '10%', '!');
  VALUES '10%' LIKE '10!%' ESCAPE '!';
  -- COL1: TRUE

``Y LIKE X`` is the same as ``like(X, Y)``. ``LIKE`` in vsql is
case-sensitive, so both sides are upper-cased when the case must not matter
(``ILIKE`` does the same). SQLite returns 1 or 0, and vsql ``TRUE`` or
``FALSE``.

likelihood
^^^^^^^^^^

Returns its first argument unchanged, and tells the query planner how likely it is to be true.

.. code-block:: sql

  -- likelihood(X, Y)
  SELECT /*columns*/ FROM /*table*/ WHERE /*X*/;
  -- SELECT name FROM products WHERE likelihood(price > 3.5, 0.25);
  SELECT name FROM products WHERE price > 3.5;
  -- NAME: Cherry

vsql has no hints for the planner, so the condition is used on its own.

likely
^^^^^^

Returns its argument unchanged, and tells the query planner that it is almost always true.

.. code-block:: sql

  -- likely(X)
  SELECT /*columns*/ FROM /*table*/ WHERE /*X*/;
  -- SELECT name FROM products WHERE likely(qty > 20);
  SELECT name FROM products WHERE qty > 20;
  -- NAME: Banana

load_extension
^^^^^^^^^^^^^^

.. code-block:: text

  load_extension(X, [Y])

Loads an extension from a shared library file into the connection.

No equivalent.

lower
^^^^^

Returns a text in lower case.

.. code-block:: sql

  -- lower(X)
  VALUES LOWER(/*X*/);
  -- SELECT lower('Apple');
  VALUES LOWER('Apple');
  -- COL1: apple

SQLite only changes the ASCII letters, and vsql changes every letter, so
``LOWER('É')`` is ``'é'``.

ltrim
^^^^^

Removes spaces, or any of the given characters, from the start of a text.

.. code-block:: sql

  -- ltrim(X)
  VALUES LTRIM(/*X*/);
  -- SELECT ltrim('  Apple');
  VALUES LTRIM('  Apple');
  -- COL1: Apple

  -- ltrim(X, Y)
  VALUES LTRIM(/*X*/, /*Y*/);
  -- SELECT ltrim('xxAxx', 'x');
  VALUES LTRIM('xxAxx', 'x');
  -- COL1: Axx

max
^^^

With several arguments, returns the largest of them, and with one, the largest value of a column.

.. code-block:: sql

  -- max(X, Y, ...)
  VALUES GREATEST(/*X*/, /*Y*/);
  -- SELECT max(3, 7, 5);
  VALUES GREATEST(3, 7, 5);
  -- COL1: 7

  -- max(X)
  SELECT MAX(/*X*/) FROM /*table*/;
  -- SELECT max(price) FROM products;
  SELECT MAX(price) FROM products;
  -- COL1: 4.00

SQLite stores 4.00 in a ``DECIMAL`` column as the integer 4, and vsql keeps it
as 4.00. Both return ``NULL`` when an argument of the scalar form is
``NULL``.

min
^^^

With several arguments, returns the smallest of them, and with one, the smallest value of a column.

.. code-block:: sql

  -- min(X, Y, ...)
  VALUES LEAST(/*X*/, /*Y*/);
  -- SELECT min(3, 7, 5);
  VALUES LEAST(3, 7, 5);
  -- COL1: 3

  -- min(X)
  SELECT MIN(/*X*/) FROM /*table*/;
  -- SELECT min(qty) FROM products;
  SELECT MIN(qty) FROM products;
  -- warning 01003: null value eliminated in set function
  -- COL1: 5

nullif
^^^^^^

Returns NULL when its two arguments are equal, otherwise the first one.

.. code-block:: sql

  -- nullif(X, Y)
  VALUES NULLIF(/*X*/, /*Y*/);
  -- SELECT nullif(qty, 10) FROM products WHERE sku = 'A1';
  SELECT NULLIF(qty, 10) FROM products WHERE sku = 'A1';
  -- COL1: NULL

octet_length
^^^^^^^^^^^^

Returns the number of bytes in the UTF-8 form of a text.

.. code-block:: sql

  -- octet_length(X)
  VALUES OCTET_LENGTH(/*X*/);
  -- SELECT octet_length('café');
  VALUES OCTET_LENGTH('café');
  -- COL1: 5

printf
^^^^^^

Builds a text from a format string and values, the same as format.

.. code-block:: sql

  -- printf(FORMAT, ...)
  VALUES FORMAT(/*FORMAT*/, /*value*/, ...);
  -- SELECT printf('%d left', 10);
  VALUES FORMAT('%s left', 10);
  -- COL1: 10 left

See `format`_.

quote
^^^^^

Returns a value written as an SQL literal, such as a text in single quotes.

.. code-block:: sql

  -- quote(X)
  VALUES QUOTE(/*X*/);
  -- SELECT quote('It''s');
  VALUES QUOTE('It''s');
  -- COL1: 'It''s'

``QUOTE`` works for every type, and a ``NULL`` is ``NULL``, the same as SQLite.
A real number has an exponent (``1.5e0``) so that it stays approximate, and a
date or time is a literal such as ``DATE '2026-11-17'``.

random
^^^^^^

Returns a random integer.

.. code-block:: sql

  -- random()
  VALUES RANDOM();
  -- SELECT abs(random() % 6) + 1 BETWEEN 1 AND 6;
  VALUES FLOOR(RANDOM() * 6) + 1 BETWEEN 1 AND 6;
  -- COL1: TRUE

SQLite's ``random()`` is any 64-bit integer. vsql's ``RANDOM()`` is a
``DOUBLE PRECISION`` that is at least 0 and less than 1. Multiply it to get a
range.

randomblob
^^^^^^^^^^

Returns a blob of N random bytes.

.. code-block:: sql

  -- randomblob(N)
  VALUES RANDOM_BINARY(/*N*/);
  -- SELECT length(randomblob(16));
  VALUES OCTET_LENGTH(RANDOM_BINARY(16));
  -- COL1: 16

SQLite's ``randomblob`` gives 1 byte when N is less than 1. vsql's
``RANDOM_BINARY`` gives no bytes for 0, and an error for a negative N.

replace
^^^^^^^

Replaces every place a text is found in another text with a third text.

.. code-block:: sql

  -- replace(X, Y, Z)
  VALUES REPLACE(/*X*/, /*Y*/, /*Z*/);
  -- SELECT replace('Banana', 'an', 'AN');
  VALUES REPLACE('Banana', 'an', 'AN');
  -- COL1: BANANa

round
^^^^^

Rounds a number to a number of decimal places (0 when it is left out), with halves going away from zero.

.. code-block:: sql

  -- round(X)
  VALUES ROUND(/*X*/);
  -- SELECT round(2.5);
  VALUES ROUND(2.5);
  -- COL1: 3

  -- round(X, Y)
  VALUES ROUND(/*X*/, /*Y*/);
  -- SELECT round(price * 1.1, 2) FROM products WHERE sku = 'A1';
  SELECT ROUND(price * 1.1, 2) FROM products WHERE sku = 'A1';
  -- COL1: 1.65

SQLite always returns a floating point number, such as 3.0. vsql keeps the
type of ``X``, so the result of a ``DECIMAL`` is exact.

rtrim
^^^^^

Removes spaces, or any of the given characters, from the end of a text.

.. code-block:: sql

  -- rtrim(X)
  VALUES RTRIM(/*X*/);
  -- SELECT rtrim('Apple  ') || '|';
  VALUES RTRIM('Apple  ') || '|';
  -- COL1: Apple|

  -- rtrim(X, Y)
  VALUES RTRIM(/*X*/, /*Y*/);
  -- SELECT rtrim('xxAxx', 'x');
  VALUES RTRIM('xxAxx', 'x');
  -- COL1: xxA

sign
^^^^

Returns -1, 0 or 1 for a negative number, zero or a positive number.

.. code-block:: sql

  -- sign(X)
  VALUES SIGN(/*X*/);
  -- SELECT sign(-7.5);
  VALUES SIGN(-7.5);
  -- COL1: -1

SQLite returns ``NULL`` for a text that is not a number, where vsql will not
accept a text at all.

soundex
^^^^^^^

Returns the four character Soundex code of a text. Only when SQLite is built with SQLITE_SOUNDEX.

.. code-block:: sql

  -- soundex(X)
  VALUES SOUNDEX(/*X*/);
  -- SELECT soundex('Robert');
  VALUES SOUNDEX('Robert');
  -- COL1: R163

For a text without letters, SQLite returns ``?000``, where vsql returns an empty
string.

sqlite_compileoption_get
^^^^^^^^^^^^^^^^^^^^^^^^

.. code-block:: text

  sqlite_compileoption_get(N)

Returns the Nth option that SQLite was compiled with.

No equivalent.

sqlite_compileoption_used
^^^^^^^^^^^^^^^^^^^^^^^^^

.. code-block:: text

  sqlite_compileoption_used(X)

Tells whether SQLite was compiled with an option.

No equivalent.

sqlite_offset
^^^^^^^^^^^^^

.. code-block:: text

  sqlite_offset(X)

Returns the byte offset in the database file of the record that a column was read from.

No equivalent.

sqlite_source_id
^^^^^^^^^^^^^^^^

.. code-block:: text

  sqlite_source_id()

Returns the date and check-in hash of the source code of SQLite.

No equivalent.

sqlite_version
^^^^^^^^^^^^^^

.. code-block:: text

  sqlite_version()

Returns the version of the SQLite library.

No equivalent. ``BUILD_VERSION()`` returns the version of vsql (see
:ref:`BUILD_VERSION <functions-build:BUILD_VERSION>`).

substr
^^^^^^

Returns part of a text, from a starting character, for a number of characters (or to the end).

.. code-block:: sql

  -- substr(X, Y, Z)
  VALUES SUBSTRING(/*X*/, /*Y*/, /*Z*/);
  -- SELECT substr('Cherry', 2, 3);
  VALUES SUBSTRING('Cherry', 2, 3);
  -- COL1: her

  -- substr(X, Y)
  VALUES SUBSTRING(/*X*/, /*Y*/);
  -- SELECT substr('Cherry', 3);
  VALUES SUBSTRING('Cherry', 3);
  -- COL1: erry

A negative ``Y`` counts from the end in SQLite, so ``substr('Cherry', -3)``
is ``'rry'``. In vsql that is ``SUBSTRING('Cherry' FROM CHAR_LENGTH('Cherry') -
2)``, since a start before the first character only shortens the result.

substring
^^^^^^^^^

Returns part of a text, the same as substr.

.. code-block:: sql

  -- substring(X, Y, Z)
  VALUES SUBSTRING(/*X*/, /*Y*/, /*Z*/);
  -- SELECT substring('Banana', 3, 2);
  VALUES SUBSTRING('Banana', 3, 2);
  -- COL1: na

  -- substring(X, Y)
  VALUES SUBSTRING(/*X*/, /*Y*/);
  -- SELECT substring('Banana', 3);
  VALUES SUBSTRING('Banana', 3);
  -- COL1: nana

See `substr`_.

total_changes
^^^^^^^^^^^^^

.. code-block:: text

  total_changes()

Returns the number of rows that every INSERT, UPDATE and DELETE has changed since the connection was opened.

No equivalent.

trim
^^^^

Removes spaces, or any of the given characters, from both ends of a text.

.. code-block:: sql

  -- trim(X)
  VALUES TRIM(/*X*/);
  -- SELECT '|' || trim('  Apple  ') || '|';
  VALUES '|' || TRIM('  Apple  ') || '|';
  -- COL1: |Apple|

  -- trim(X, Y)
  VALUES BTRIM(/*X*/, /*Y*/);
  -- SELECT trim('xxAxx', 'x');
  VALUES BTRIM('xxAxx', 'x');
  -- COL1: A

typeof
^^^^^^

.. code-block:: text

  typeof(X)

Returns the storage class of a value: null, integer, real, text or blob.

See :ref:`TYPEOF <functions-utility:TYPEOF>`. SQLite returns the storage class of the value (such as ``'integer'``), but ``TYPEOF`` returns the declared type of the expression (such as ``INTEGER``).

unhex
^^^^^

Returns the blob of the bytes that a text of hexadecimal digits stands for.

.. code-block:: sql

  -- unhex(X)
  VALUES BINARY_TO_TEXT(HEX_TO_BINARY(/*X*/));
  -- SELECT CAST(unhex('436865727279') AS TEXT);
  VALUES BINARY_TO_TEXT(HEX_TO_BINARY('436865727279'));
  -- COL1: Cherry

``HEX_TO_BINARY`` returns the blob, and ``BINARY_TO_TEXT`` reads it as UTF-8.
A character that is not a hexadecimal digit is an error, where SQLite returns
``NULL``. The ``Y`` argument of ``unhex`` has no equivalent. See
:ref:`HEX_TO_BINARY <functions-encoding:HEX_TO_BINARY>`.

unicode
^^^^^^^

Returns the Unicode code point of the first character of a text.

.. code-block:: sql

  -- unicode(X)
  VALUES UNICODE(/*X*/);
  -- SELECT unicode('A');
  VALUES UNICODE('A');
  -- COL1: 65

unistr
^^^^^^

Returns a text with its ``\uXXXX`` and ``\UXXXXXXXX`` escapes replaced by the characters they stand for.

.. code-block:: sql

  -- unistr(X)
  VALUES /*text before*/ || CHR(/*code point*/) || /*text after*/;
  -- SELECT unistr('caf\u00e9');
  VALUES 'caf' || CHR(233);
  -- COL1: café

For a literal, vsql also has Unicode strings: ``U&'caf\00e9'`` (and
``\+XXXXXX`` for six digits).

unistr_quote
^^^^^^^^^^^^

.. code-block:: text

  unistr_quote(X)

Returns a value written as an SQL literal, with the control characters as unistr() escapes.

No equivalent.

unlikely
^^^^^^^^

Returns its argument unchanged, and tells the query planner that it is almost always false.

.. code-block:: sql

  -- unlikely(X)
  SELECT /*columns*/ FROM /*table*/ WHERE /*X*/;
  -- SELECT name FROM products WHERE unlikely(qty IS NULL);
  SELECT name FROM products WHERE qty IS NULL;
  -- NAME: Date

upper
^^^^^

Returns a text in upper case.

.. code-block:: sql

  -- upper(X)
  VALUES UPPER(/*X*/);
  -- SELECT upper('Apple');
  VALUES UPPER('Apple');
  -- COL1: APPLE

SQLite only changes the ASCII letters, and vsql changes every letter, so
``UPPER('é')`` is ``'É'``.

zeroblob
^^^^^^^^

Returns a blob of N zero bytes.

.. code-block:: sql

  -- zeroblob(N)
  VALUES HEX_TO_BINARY(REPEAT('00', /*N*/));
  -- SELECT hex(zeroblob(4));
  VALUES HEX_TO_BINARY(REPEAT('00', 4));
  -- COL1: 00000000

Date and Time Functions
-----------------------

A time value in SQLite is a text, a Julian day number or a Unix time. The
functions take modifiers such as ``'+1 day'`` or ``'start of month'``. vsql
has ``DATE``, ``TIME`` and ``TIMESTAMP`` types instead (see
:doc:`dates-times`):

- A modifier such as ``'+1 day'`` is the addition of an ``INTERVAL``, such as
  ``+ INTERVAL '1' DAY`` (see `date`_).
- A modifier such as ``'start of month'`` is ``DATE_TRUNC``.
- ``EXTRACT`` gets a part of a value.
- ``MAKE_DATE``, ``MAKE_TIME`` and ``MAKE_TIMESTAMP`` make a value from its
  parts (see :doc:`functions-date-and-time`).

The other modifiers have no equivalent.

date
^^^^

Returns the date of a time value as YYYY-MM-DD.

.. code-block:: sql

  -- date(time-value)
  VALUES CAST(/*time-value*/ AS DATE);
  -- SELECT date('2024-03-05 14:30:15');
  VALUES CAST(TIMESTAMP '2024-03-05 14:30:15' AS DATE);
  -- COL1: 2024-03-05

  -- date('now')
  VALUES CURRENT_DATE;
  -- SELECT date('now') > '2020-01-01';
  VALUES CURRENT_DATE > DATE '2020-01-01';
  -- COL1: TRUE

  -- date(time-value, 'start of month')
  VALUES CAST(DATE_TRUNC('month', /*time-value*/) AS DATE);
  -- SELECT date('2024-03-05 14:30:15', 'start of month');
  VALUES CAST(DATE_TRUNC('month', TIMESTAMP '2024-03-05 14:30:15') AS DATE);
  -- COL1: 2024-03-01

  -- date(time-value, '+N days')
  VALUES CAST(/*time-value*/ + INTERVAL '/*N*/' DAY AS DATE);
  -- SELECT date('2024-03-05 14:30:15', '+30 days');
  VALUES CAST(TIMESTAMP '2024-03-05 14:30:15' + INTERVAL '30' DAY AS DATE);
  -- COL1: 2024-04-04

Make a text into a timestamp literal (or cast it to ``TIMESTAMP``) first. Only
a text such as ``'2024-03-05'`` can be cast to a ``DATE``.

``'now'`` is in UTC in SQLite. ``CURRENT_DATE`` is in the time zone of the
session.

``'start of year'`` is ``DATE_TRUNC('year', ...)``, and ``'start of day'`` (of
a ``datetime``) is ``DATE_TRUNC('day', ...)``. The other units of an
``INTERVAL`` are ``YEAR``, ``MONTH``, ``HOUR``, ``MINUTE`` and ``SECOND``. For a
number in a column, multiply an interval, such as ``qty * INTERVAL '1' DAY``.

datetime
^^^^^^^^

Returns the date and time of a time value as YYYY-MM-DD HH:MM:SS.

.. code-block:: sql

  -- datetime(time-value)
  VALUES CAST(/*time-value*/ AS TIMESTAMP(0));
  -- SELECT datetime('2024-03-05 14:30:15.250');
  VALUES CAST(TIMESTAMP '2024-03-05 14:30:15.25' AS TIMESTAMP(0));
  -- COL1: 2024-03-05T14:30:15

  -- datetime('now')
  VALUES LOCALTIMESTAMP(0);
  -- SELECT datetime('now') > '2020-01-01 00:00:00';
  VALUES LOCALTIMESTAMP(0) > TIMESTAMP '2020-01-01 00:00:00';
  -- COL1: TRUE

vsql shows a ``TIMESTAMP`` with a ``T`` between the date and the time.

julianday
^^^^^^^^^

Returns the Julian day number of a time value, a number of days with a fraction.

.. code-block:: sql

  -- julianday(time-value)
  VALUES EXTRACT(EPOCH FROM /*time-value*/) / 86400 + 2440587.5;
  -- SELECT julianday('2024-03-05 14:30:15');
  VALUES EXTRACT(EPOCH FROM TIMESTAMP '2024-03-05 14:30:15') / 86400 + 2440587.5;
  -- COL1: 2460375.1043402777777777

The Julian day is the number of seconds since 1970, divided into days, plus the
Julian day of 1970-01-01 (2440587.5). The result has 16 decimal places, and vsql
cuts it (it does not round it). SQLite shows 2460375.10434028. Division by
``86400e0`` gives a ``DOUBLE PRECISION``, which shows only 12 significant
digits.

``EXTRACT(JULIAN FROM ...)`` (as in PostgreSQL) is a Julian day that starts at
local midnight, not at noon UTC. Thus, it is 0.5 more than ``julianday`` for a
value without a time zone:

.. code-block:: sql

  VALUES EXTRACT(JULIAN FROM TIMESTAMP '2024-03-05 14:30:15') - 0.5;
  -- COL1: 2460375.104340277777

strftime
^^^^^^^^

Returns parts of a time value written by a format, such as %Y for the year.

.. code-block:: sql

  -- strftime('%Y', time-value)
  VALUES EXTRACT(YEAR FROM /*time-value*/);
  -- SELECT strftime('%Y', '2024-03-05');
  VALUES EXTRACT(YEAR FROM DATE '2024-03-05');
  -- COL1: 2024

  -- strftime('%j', time-value)
  VALUES EXTRACT(DOY FROM /*time-value*/);
  -- SELECT strftime('%j', '2024-03-05');
  VALUES EXTRACT(DOY FROM DATE '2024-03-05');
  -- COL1: 65

  -- strftime('%w', time-value)
  VALUES EXTRACT(DOW FROM /*time-value*/);
  -- SELECT strftime('%w', '2024-03-05');
  VALUES EXTRACT(DOW FROM DATE '2024-03-05');
  -- COL1: 2

  -- strftime('%H:%M', time-value)
  VALUES SUBSTRING(CAST(/*time-value*/ AS VARCHAR(15)) FROM 7 FOR 5);
  -- SELECT strftime('%H:%M', '14:30:15');
  VALUES SUBSTRING(CAST(TIME '14:30:15' AS VARCHAR(15)) FROM 7 FOR 5);
  -- COL1: 14:30

``EXTRACT`` returns an ``INTEGER``, where SQLite returns a text with zeros
before it (``'065'``). These are the fields of ``EXTRACT`` for the other
formats:

.. list-table::
  :header-rows: 1

  * - SQLite
    - ``EXTRACT``

  * - ``%m``, ``%d``
    - ``MONTH``, ``DAY``

  * - ``%H``, ``%M``, ``%S``
    - ``HOUR``, ``MINUTE``, ``SECOND``

  * - ``%u``
    - ``ISODOW``

  * - ``%V``, ``%G``
    - ``WEEK``, ``ISOYEAR``

  * - ``%s``
    - ``EPOCH`` (see `unixepoch`_)

For a text with zeros, cut it from the value cast to text. A ``DATE`` cast to
text is ``DATE '2024-03-05'``, and a ``TIME`` is ``TIME '14:30:15'``. The
positions come from these texts, so ``%m`` is ``FROM 12 FOR 2`` and ``%d`` is
``FROM 15 FOR 2``. Cast a ``TIMESTAMP`` to ``DATE`` or ``TIME`` first.

time
^^^^

Returns the time of a time value as HH:MM:SS.

.. code-block:: sql

  -- time(time-value)
  VALUES CAST(/*time-value*/ AS TIME);
  -- SELECT time('2024-03-05 14:30:15');
  VALUES CAST(TIMESTAMP '2024-03-05 14:30:15' AS TIME);
  -- COL1: 14:30:15

  -- time('now')
  VALUES LOCALTIME;
  -- SELECT time('now') >= '00:00:00';
  VALUES LOCALTIME >= TIME '00:00:00';
  -- COL1: TRUE

``'now'`` is in UTC in SQLite, and ``LOCALTIME`` is in the time zone of the
session.

timediff
^^^^^^^^

Returns the years, months, days, hours, minutes and seconds between two time values.

.. code-block:: sql

  -- timediff(A, B)
  VALUES (/*A*/ - /*B*/) DAY(8) TO SECOND;
  -- SELECT timediff('2024-03-15 12:00:00', '2023-01-01 00:00:00');
  VALUES (TIMESTAMP '2024-03-15 12:00:00' - TIMESTAMP '2023-01-01 00:00:00') DAY(8) TO SECOND;
  -- COL1: 439 12:00:00.000000

SQLite gives ``+0001-02-14 12:00:00.000``. vsql gives the difference in days,
hours, minutes and seconds. ``AGE(A, B)`` gives the years and months (see
:ref:`AGE <functions-date-and-time:AGE>`).

unixepoch
^^^^^^^^^

Returns the number of seconds between 1970-01-01 00:00:00 UTC and a time value.

.. code-block:: sql

  -- unixepoch(time-value)
  VALUES EXTRACT(EPOCH FROM /*time-value*/);
  -- SELECT unixepoch('2024-03-05 14:30:15');
  VALUES EXTRACT(EPOCH FROM TIMESTAMP '2024-03-05 14:30:15');
  -- COL1: 1709649015

A ``TIMESTAMP`` without a time zone is taken to be in UTC, the same as in
SQLite. vsql keeps the fraction of a second of a ``TIMESTAMP(p)``, where SQLite
drops it unless the ``'subsec'`` modifier is given.

Aggregate Functions
-------------------

``max`` and ``min`` have both a scalar and an aggregate form, and are under
`Core Functions`_.

avg
^^^

Returns the average of the values of a column that are not NULL.

.. code-block:: sql

  -- avg(X)
  SELECT AVG(CAST(/*X*/ AS DOUBLE PRECISION)) FROM /*table*/;
  -- SELECT avg(price) FROM products;
  SELECT AVG(CAST(price AS DOUBLE PRECISION)) FROM products;
  -- COL1: 2.1875e0

SQLite always returns a floating point number. In vsql, the average of a
``DECIMAL`` is a ``DECIMAL`` with a minimum of 16 decimal places, so
``AVG(price)`` is 2.1875000000000000. The cast gives a floating point number.

count
^^^^^

Counts the rows, or the values of a column that are not NULL.

.. code-block:: sql

  -- count(X)
  SELECT COUNT(/*X*/) FROM /*table*/;
  -- SELECT count(qty) FROM products;
  SELECT COUNT(qty) FROM products;
  -- warning 01003: null value eliminated in set function
  -- COL1: 3

  -- count(*)
  SELECT COUNT(*) FROM /*table*/;
  -- SELECT count(*) FROM products;
  SELECT COUNT(*) FROM products;
  -- COL1: 4

group_concat
^^^^^^^^^^^^

Joins the values of a column that are not NULL into one text, with a comma (or another separator) between them.

.. code-block:: sql

  -- group_concat(X ORDER BY Z)
  SELECT LISTAGG(/*X*/, ',') WITHIN GROUP (ORDER BY /*Z*/) FROM /*table*/;
  -- SELECT group_concat(name ORDER BY name) FROM products;
  SELECT LISTAGG(name, ',') WITHIN GROUP (ORDER BY name) FROM products;
  -- COL1: Apple,Banana,Cherry,Date

  -- group_concat(X, Y ORDER BY Z)
  SELECT LISTAGG(/*X*/, /*Y*/) WITHIN GROUP (ORDER BY /*Z*/) FROM /*table*/;
  -- SELECT group_concat(sku, '; ' ORDER BY price DESC) FROM products;
  SELECT LISTAGG(sku, '; ') WITHIN GROUP (ORDER BY price DESC) FROM products;
  -- COL1: C3; D4; A1; B2

The separator has to be a literal. ``LISTAGG`` needs a ``WITHIN GROUP``,
where SQLite's order is arbitrary without the ``ORDER BY``.

median
^^^^^^

Returns the middle value of a column, or the average of the two in the middle. Only when SQLite is built with SQLITE_ENABLE_PERCENTILE.

.. code-block:: sql

  -- median(X)
  SELECT MEDIAN(/*X*/) FROM /*table*/;
  -- SELECT median(price) FROM products;
  SELECT MEDIAN(price) FROM products;
  -- COL1: 2.25e0

``MEDIAN`` is a vsql extension. The standard equivalent is
``PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY CAST(X AS DOUBLE PRECISION))``.
vsql's ``PERCENTILE_CONT`` returns a value between two values with the type of
the sort key. Thus, without the cast, vsql cuts the result to the 2 decimal
places of ``price``.

percentile
^^^^^^^^^^

Returns the value of a column at a percentage (0 to 100) of the way through its sorted values, between two values when it falls between them. Only when SQLite is built with SQLITE_ENABLE_PERCENTILE.

.. code-block:: sql

  -- percentile(Y, P)
  SELECT PERCENTILE_CONT(/*P*/ / 100e0) WITHIN GROUP (ORDER BY CAST(/*Y*/ AS DOUBLE PRECISION)) FROM /*table*/;
  -- SELECT percentile(price, 25) FROM products;
  SELECT PERCENTILE_CONT(25 / 100e0) WITHIN GROUP (ORDER BY CAST(price AS DOUBLE PRECISION)) FROM products;
  -- COL1: 1.1875e0

Division by ``100e0`` gives a ``DOUBLE PRECISION``, the same as in SQLite.
See `median`_ for the cast.

percentile_cont
^^^^^^^^^^^^^^^

Returns the value of a column at a fraction (0 to 1) of the way through its sorted values, between two values when it falls between them. Only when SQLite is built with SQLITE_ENABLE_PERCENTILE.

.. code-block:: sql

  -- percentile_cont(Y, P)
  SELECT PERCENTILE_CONT(/*P*/) WITHIN GROUP (ORDER BY CAST(/*Y*/ AS DOUBLE PRECISION)) FROM /*table*/;
  -- SELECT percentile_cont(price, 0.75) FROM products;
  SELECT PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY CAST(price AS DOUBLE PRECISION)) FROM products;
  -- COL1: 3.25e0

percentile_disc
^^^^^^^^^^^^^^^

Returns the first value of a column that is at least a fraction (0 to 1) of the way through its sorted values. Only when SQLite is built with SQLITE_ENABLE_PERCENTILE.

.. code-block:: sql

  -- percentile_disc(Y, P)
  SELECT PERCENTILE_DISC(/*P*/) WITHIN GROUP (ORDER BY /*Y*/) FROM /*table*/;
  -- SELECT percentile_disc(price, 0.5) FROM products;
  SELECT PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY price) FROM products;
  -- COL1: 1.5e0

string_agg
^^^^^^^^^^

Joins the values of a column that are not NULL into one text, with a separator between them.

.. code-block:: sql

  -- string_agg(X, Y ORDER BY Z)
  SELECT LISTAGG(/*X*/, /*Y*/) WITHIN GROUP (ORDER BY /*Z*/) FROM /*table*/;
  -- SELECT string_agg(name, ' / ' ORDER BY qty) FROM products;
  SELECT LISTAGG(name, ' / ') WITHIN GROUP (ORDER BY qty) FROM products;
  -- COL1: Date / Cherry / Apple / Banana

See `group_concat`_.

sum
^^^

Adds up the values of a column that are not NULL, or returns NULL when there are none.

.. code-block:: sql

  -- sum(X)
  SELECT SUM(/*X*/) FROM /*table*/;
  -- SELECT sum(qty) FROM products;
  SELECT SUM(qty) FROM products;
  -- warning 01003: null value eliminated in set function
  -- COL1: 55

total
^^^^^

Adds up the values of a column that are not NULL as a floating point number, and returns 0.0 when there are none.

.. code-block:: sql

  -- total(X)
  SELECT COALESCE(SUM(CAST(/*X*/ AS DOUBLE PRECISION)), 0e0) FROM /*table*/;
  -- SELECT total(qty) FROM products WHERE qty > 100;
  SELECT COALESCE(SUM(CAST(qty AS DOUBLE PRECISION)), 0e0) FROM products WHERE qty > 100;
  -- COL1: 0e0

Window Functions
----------------

vsql does not have window functions (``OVER``). For most of them, a subquery
that looks at the other rows gives the same result. The examples show this
with ``OVER (ORDER BY price)``. ``/*key*/`` is the ``ORDER BY`` of the window.
A ``PARTITION BY`` becomes one more condition in the ``WHERE`` of the
subquery, such as ``t2.category = t.category``.

cume_dist
^^^^^^^^^

Returns the fraction of the rows that come before the current row or are tied with it.

.. code-block:: sql

  -- cume_dist() OVER (ORDER BY key)
  SELECT (SELECT COUNT(*) FROM /*table*/ AS t2 WHERE t2./*key*/ <= t./*key*/) / CAST((SELECT COUNT(*) FROM /*table*/) AS DOUBLE PRECISION) FROM /*table*/ AS t;
  -- SELECT name, cume_dist() OVER (ORDER BY price) AS cd FROM products ORDER BY price;
  SELECT name, (SELECT COUNT(*) FROM products AS p2 WHERE p2.price <= p.price)
    / CAST((SELECT COUNT(*) FROM products) AS DOUBLE PRECISION) AS cd
  FROM products AS p ORDER BY price;
  -- NAME: Banana CD: 0.25e0
  -- NAME: Apple CD: 0.5e0
  -- NAME: Date CD: 0.75e0
  -- NAME: Cherry CD: 1e0

dense_rank
^^^^^^^^^^

Returns the rank of the current row, where tied rows have the same rank and no ranks are skipped after them.

.. code-block:: sql

  -- dense_rank() OVER (ORDER BY key)
  SELECT (SELECT COUNT(DISTINCT t2./*key*/) FROM /*table*/ AS t2 WHERE t2./*key*/ <= t./*key*/) FROM /*table*/ AS t;
  -- SELECT name, dense_rank() OVER (ORDER BY price) AS r FROM products ORDER BY price;
  SELECT name, (SELECT COUNT(DISTINCT p2.price) FROM products AS p2 WHERE p2.price <= p.price) AS r
  FROM products AS p ORDER BY price;
  -- NAME: Banana R: 1
  -- NAME: Apple R: 2
  -- NAME: Date R: 3
  -- NAME: Cherry R: 4

A ``NULL`` key is never ``<=`` another one, so its rank is 0 here, where
SQLite sorts ``NULL`` first and gives it rank 1.

first_value
^^^^^^^^^^^

Returns an expression for the first row of the window frame.

.. code-block:: sql

  -- first_value(expr) OVER (ORDER BY key)
  SELECT (SELECT t2./*expr*/ FROM /*table*/ AS t2 ORDER BY t2./*key*/ FETCH FIRST 1 ROW ONLY) FROM /*table*/ AS t;
  -- SELECT name, first_value(name) OVER (ORDER BY price) AS f FROM products ORDER BY price;
  SELECT name, (SELECT p2.name FROM products AS p2 ORDER BY p2.price FETCH FIRST 1 ROW ONLY) AS f
  FROM products AS p ORDER BY price;
  -- NAME: Banana F: Banana
  -- NAME: Apple F: Banana
  -- NAME: Date F: Banana
  -- NAME: Cherry F: Banana

lag
^^^

Returns an expression for the row a number of rows (1 by default) before the current row, or a default (NULL by default) when there is no such row.

.. code-block:: sql

  -- lag(expr) OVER (ORDER BY key)
  SELECT (SELECT t2./*expr*/ FROM /*table*/ AS t2 WHERE t2./*key*/ < t./*key*/ ORDER BY t2./*key*/ DESC FETCH FIRST 1 ROW ONLY) FROM /*table*/ AS t;
  -- SELECT name, lag(name) OVER (ORDER BY price) AS prev FROM products ORDER BY price;
  SELECT name, (SELECT p2.name FROM products AS p2 WHERE p2.price < p.price
    ORDER BY p2.price DESC FETCH FIRST 1 ROW ONLY) AS prev
  FROM products AS p ORDER BY price;
  -- NAME: Banana PREV: NULL
  -- NAME: Apple PREV: Banana
  -- NAME: Date PREV: Apple
  -- NAME: Cherry PREV: Date

For ``lag(expr, offset, default)``, add ``OFFSET offset - 1 ROWS`` before the
``FETCH`` and put the subquery in a ``COALESCE`` with the default. The key
must be unique, or the rows tied with the current row are skipped.

last_value
^^^^^^^^^^

Returns an expression for the last row of the window frame.

.. code-block:: sql

  -- last_value(expr) OVER (ORDER BY key ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING)
  SELECT (SELECT t2./*expr*/ FROM /*table*/ AS t2 ORDER BY t2./*key*/ DESC FETCH FIRST 1 ROW ONLY) FROM /*table*/ AS t;
  -- SELECT name, last_value(name) OVER (ORDER BY price ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS l FROM products ORDER BY price;
  SELECT name, (SELECT p2.name FROM products AS p2 ORDER BY p2.price DESC FETCH FIRST 1 ROW ONLY) AS l
  FROM products AS p ORDER BY price;
  -- NAME: Banana L: Cherry
  -- NAME: Apple L: Cherry
  -- NAME: Date L: Cherry
  -- NAME: Cherry L: Cherry

With only ``ORDER BY``, the frame ends at the current row, so
``last_value`` is the expression of the current row itself (or of the last
row tied with it).

lead
^^^^

Returns an expression for the row a number of rows (1 by default) after the current row, or a default (NULL by default) when there is no such row.

.. code-block:: sql

  -- lead(expr) OVER (ORDER BY key)
  SELECT (SELECT t2./*expr*/ FROM /*table*/ AS t2 WHERE t2./*key*/ > t./*key*/ ORDER BY t2./*key*/ FETCH FIRST 1 ROW ONLY) FROM /*table*/ AS t;
  -- SELECT name, lead(name) OVER (ORDER BY price) AS next FROM products ORDER BY price;
  SELECT name, (SELECT p2.name FROM products AS p2 WHERE p2.price > p.price
    ORDER BY p2.price FETCH FIRST 1 ROW ONLY) AS next
  FROM products AS p ORDER BY price;
  -- NAME: Banana NEXT: Apple
  -- NAME: Apple NEXT: Date
  -- NAME: Date NEXT: Cherry
  -- NAME: Cherry NEXT: NULL

See `lag`_ for the offset and the default.

nth_value
^^^^^^^^^

Returns an expression for the Nth row of the window frame, or NULL when the frame has fewer rows.

.. code-block:: sql

  -- nth_value(expr, N) OVER (ORDER BY key ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING)
  SELECT (SELECT t2./*expr*/ FROM /*table*/ AS t2 ORDER BY t2./*key*/ OFFSET /*N*/ - 1 ROWS FETCH FIRST 1 ROW ONLY) FROM /*table*/ AS t;
  -- SELECT name, nth_value(name, 2) OVER (ORDER BY price ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS n FROM products ORDER BY price;
  SELECT name, (SELECT p2.name FROM products AS p2 ORDER BY p2.price OFFSET 1 ROW FETCH FIRST 1 ROW ONLY) AS n
  FROM products AS p ORDER BY price;
  -- NAME: Banana N: Apple
  -- NAME: Apple N: Apple
  -- NAME: Date N: Apple
  -- NAME: Cherry N: Apple

With only ``ORDER BY``, the frame ends at the current row, so SQLite
returns ``NULL`` until the frame has N rows.

ntile
^^^^^

Splits the rows into N groups of nearly the same size, and returns the number of the group of the current row.

.. code-block:: sql

  -- ntile(N) OVER (ORDER BY key)
  SELECT ((SELECT COUNT(*) FROM /*table*/ AS t2 WHERE t2./*key*/ < t./*key*/) * /*N*/ / (SELECT COUNT(*) FROM /*table*/)) + 1 FROM /*table*/ AS t;
  -- SELECT name, ntile(2) OVER (ORDER BY price) AS g FROM products ORDER BY price;
  SELECT name, ((SELECT COUNT(*) FROM products AS p2 WHERE p2.price < p.price) * 2
    / (SELECT COUNT(*) FROM products)) + 1 AS g
  FROM products AS p ORDER BY price;
  -- NAME: Banana G: 1
  -- NAME: Apple G: 1
  -- NAME: Date G: 2
  -- NAME: Cherry G: 2

When the groups cannot have the same size, SQLite makes the first groups the
larger ones. This subquery can put a larger group after a smaller one. For example, 10
rows in 4 groups are 3, 2, 3 and 2 rows, not 3, 3, 2 and 2. The key must be
unique.

percent_rank
^^^^^^^^^^^^

Returns the rank of the current row as a fraction from 0 to 1, which is (rank - 1) / (rows - 1).

.. code-block:: sql

  -- percent_rank() OVER (ORDER BY key)
  SELECT (SELECT COUNT(*) FROM /*table*/ AS t2 WHERE t2./*key*/ < t./*key*/) / CAST((SELECT COUNT(*) FROM /*table*/) - 1 AS DOUBLE PRECISION) FROM /*table*/ AS t;
  -- SELECT name, percent_rank() OVER (ORDER BY price) AS pr FROM products ORDER BY price;
  SELECT name, (SELECT COUNT(*) FROM products AS p2 WHERE p2.price < p.price)
    / CAST((SELECT COUNT(*) FROM products) - 1 AS DOUBLE PRECISION) AS pr
  FROM products AS p ORDER BY price;
  -- NAME: Banana PR: 0e0
  -- NAME: Apple PR: 0.333333333333e0
  -- NAME: Date PR: 0.666666666667e0
  -- NAME: Cherry PR: 1e0

rank
^^^^

Returns the rank of the current row, where tied rows have the same rank and the ranks after them are skipped.

.. code-block:: sql

  -- rank() OVER (ORDER BY key)
  SELECT 1 + (SELECT COUNT(*) FROM /*table*/ AS t2 WHERE t2./*key*/ < t./*key*/) FROM /*table*/ AS t;
  -- SELECT name, rank() OVER (ORDER BY price DESC) AS r FROM products ORDER BY price DESC;
  SELECT name, 1 + (SELECT COUNT(*) FROM products AS p2 WHERE p2.price > p.price) AS r
  FROM products AS p ORDER BY price DESC;
  -- NAME: Cherry R: 1
  -- NAME: Date R: 2
  -- NAME: Apple R: 3
  -- NAME: Banana R: 4

For ``ORDER BY key DESC``, count the rows where ``t2.key > t.key``. vsql's
``RANK(x) WITHIN GROUP (ORDER BY key)`` gives the rank that a value would
have.

row_number
^^^^^^^^^^

Returns the number of the current row. The first row is 1.

.. code-block:: sql

  -- row_number() OVER (ORDER BY key)
  SELECT (SELECT COUNT(*) FROM /*table*/ AS t2 WHERE t2./*key*/ <= t./*key*/) FROM /*table*/ AS t;
  -- SELECT name, row_number() OVER (ORDER BY price) AS rn FROM products ORDER BY price;
  SELECT name, (SELECT COUNT(*) FROM products AS p2 WHERE p2.price <= p.price) AS rn
  FROM products AS p ORDER BY price;
  -- NAME: Banana RN: 1
  -- NAME: Apple RN: 2
  -- NAME: Date RN: 3
  -- NAME: Cherry RN: 4

The key must be unique, or tied rows have the same number.

Math Functions
--------------

acos
^^^^

Returns the arccosine of a number, in radians.

.. code-block:: sql

  -- acos(X)
  VALUES ACOS(/*X*/);
  -- SELECT acos(0.5);
  VALUES ACOS(0.5);
  -- COL1: 1.047197551197e0

acosh
^^^^^

Returns the inverse hyperbolic cosine of a number.

.. code-block:: sql

  -- acosh(X)
  VALUES ACOSH(/*X*/);
  -- SELECT acosh(2);
  VALUES ACOSH(2);
  -- COL1: 1.316957896925e0

SQLite returns ``NULL`` for a number less than 1, but vsql returns a ``22003``
error.

asin
^^^^

Returns the arcsine of a number, in radians.

.. code-block:: sql

  -- asin(X)
  VALUES ASIN(/*X*/);
  -- SELECT asin(0.5);
  VALUES ASIN(0.5);
  -- COL1: 0.523598775598e0

asinh
^^^^^

Returns the inverse hyperbolic sine of a number.

.. code-block:: sql

  -- asinh(X)
  VALUES ASINH(/*X*/);
  -- SELECT asinh(1);
  VALUES ASINH(1);
  -- COL1: 0.88137358702e0

atan
^^^^

Returns the arctangent of a number, in radians.

.. code-block:: sql

  -- atan(X)
  VALUES ATAN(/*X*/);
  -- SELECT atan(1);
  VALUES ATAN(1);
  -- COL1: 0.785398163397e0

atan2
^^^^^

Returns the angle, in radians, of the point (X, Y) from the X axis.

.. code-block:: sql

  -- atan2(Y, X)
  VALUES ATAN2(/*Y*/, /*X*/);
  -- SELECT atan2(1, 2);
  VALUES ATAN2(1, 2);
  -- COL1: 0.463647609001e0

atanh
^^^^^

Returns the inverse hyperbolic tangent of a number.

.. code-block:: sql

  -- atanh(X)
  VALUES ATANH(/*X*/);
  -- SELECT atanh(0.5);
  VALUES ATANH(0.5);
  -- COL1: 0.549306144334e0

SQLite returns ``NULL`` for -1, 1 and anything outside of them, but vsql
returns a ``22003`` error.

ceil
^^^^

Rounds a number up to the next integer.

.. code-block:: sql

  -- ceil(X)
  VALUES CEIL(/*X*/);
  -- SELECT ceil(1.2);
  VALUES CEIL(1.2);
  -- COL1: 2

SQLite returns a floating point number for a floating point ``X``, such as
2.0. vsql keeps the type of ``X``.

ceiling
^^^^^^^

Rounds a number up to the next integer, the same as ceil.

.. code-block:: sql

  -- ceiling(X)
  VALUES CEILING(/*X*/);
  -- SELECT ceiling(-1.2);
  VALUES CEILING(-1.2);
  -- COL1: -1

cos
^^^

Returns the cosine of an angle in radians.

.. code-block:: sql

  -- cos(X)
  VALUES COS(/*X*/);
  -- SELECT cos(0);
  VALUES COS(0);
  -- COL1: 1e0

cosh
^^^^

Returns the hyperbolic cosine of a number.

.. code-block:: sql

  -- cosh(X)
  VALUES COSH(/*X*/);
  -- SELECT cosh(1);
  VALUES COSH(1);
  -- COL1: 1.543080634815e0

degrees
^^^^^^^

Converts an angle from radians to degrees.

.. code-block:: sql

  -- degrees(X)
  VALUES DEGREES(/*X*/);
  -- SELECT degrees(pi());
  VALUES DEGREES(PI());
  -- COL1: 180e0

exp
^^^

Returns e raised to a power.

.. code-block:: sql

  -- exp(X)
  VALUES EXP(/*X*/);
  -- SELECT exp(1);
  VALUES EXP(1);
  -- COL1: 2.718281828459e0

floor
^^^^^

Rounds a number down to the next integer.

.. code-block:: sql

  -- floor(X)
  VALUES FLOOR(/*X*/);
  -- SELECT floor(-1.2);
  VALUES FLOOR(-1.2);
  -- COL1: -2

ln
^^^

Returns the natural logarithm of a number.

.. code-block:: sql

  -- ln(X)
  VALUES LN(/*X*/);
  -- SELECT ln(10);
  VALUES LN(10);
  -- COL1: 2.302585092994e0

log
^^^

Returns the logarithm of a number to base 10, or to a given base.

.. code-block:: sql

  -- log(X)
  VALUES LOG10(/*X*/);
  -- SELECT log(1000);
  VALUES LOG10(1000);
  -- COL1: 3e0

  -- log(B, X)
  VALUES LOG(/*B*/, /*X*/);
  -- SELECT log(2, 8);
  VALUES LOG(2, 8);
  -- COL1: 3e0

With one argument, SQLite's ``log`` is to base 10, the same as ``log10``.

log10
^^^^^

Returns the logarithm of a number to base 10.

.. code-block:: sql

  -- log10(X)
  VALUES LOG10(/*X*/);
  -- SELECT log10(0.01);
  VALUES LOG10(0.01);
  -- COL1: -2e0

log2
^^^^

Returns the logarithm of a number to base 2.

.. code-block:: sql

  -- log2(X)
  VALUES LOG(2, /*X*/);
  -- SELECT log2(1024);
  VALUES LOG(2, 1024);
  -- COL1: 10e0

mod
^^^

Returns the remainder of dividing one number by another.

.. code-block:: sql

  -- mod(X, Y)
  VALUES MOD(/*X*/, /*Y*/);
  -- SELECT mod(7.5, 2);
  VALUES MOD(7.5, 2);
  -- COL1: 1.5

The ``%`` operator of SQLite is the same for integers. vsql has no ``%``
operator.

pi
^^^

Returns the number pi.

.. code-block:: sql

  -- pi()
  VALUES PI();
  -- SELECT pi();
  VALUES PI();
  -- COL1: 3.14159265359e0

pow
^^^

Raises a number to a power.

.. code-block:: sql

  -- pow(X, Y)
  VALUES POWER(/*X*/, /*Y*/);
  -- SELECT pow(2, 10);
  VALUES POWER(2, 10);
  -- COL1: 1024e0

power
^^^^^

Raises a number to a power, the same as pow.

.. code-block:: sql

  -- power(X, Y)
  VALUES POWER(/*X*/, /*Y*/);
  -- SELECT power(9, 0.5);
  VALUES POWER(9, 0.5);
  -- COL1: 3e0

radians
^^^^^^^

Converts an angle from degrees to radians.

.. code-block:: sql

  -- radians(X)
  VALUES RADIANS(/*X*/);
  -- SELECT radians(180);
  VALUES RADIANS(180);
  -- COL1: 3.14159265359e0

sin
^^^

Returns the sine of an angle in radians.

.. code-block:: sql

  -- sin(X)
  VALUES SIN(/*X*/);
  -- SELECT sin(pi() / 2);
  VALUES SIN(PI() / 2);
  -- COL1: 1e0

sinh
^^^^

Returns the hyperbolic sine of a number.

.. code-block:: sql

  -- sinh(X)
  VALUES SINH(/*X*/);
  -- SELECT sinh(1);
  VALUES SINH(1);
  -- COL1: 1.175201193644e0

sqrt
^^^^

Returns the square root of a number.

.. code-block:: sql

  -- sqrt(X)
  VALUES SQRT(/*X*/);
  -- SELECT sqrt(2);
  VALUES SQRT(2);
  -- COL1: 1.414213562373e0

A negative number is ``NULL`` in SQLite and a ``2201F`` error in vsql.

tan
^^^

Returns the tangent of an angle in radians.

.. code-block:: sql

  -- tan(X)
  VALUES TAN(/*X*/);
  -- SELECT tan(pi() / 4);
  VALUES TAN(PI() / 4);
  -- COL1: 1e0

tanh
^^^^

Returns the hyperbolic tangent of a number.

.. code-block:: sql

  -- tanh(X)
  VALUES TANH(/*X*/);
  -- SELECT tanh(1);
  VALUES TANH(1);
  -- COL1: 0.761594155956e0

trunc
^^^^^

Removes the fraction of a number, so the result is nearer to zero.

.. code-block:: sql

  -- trunc(X)
  VALUES TRUNC(/*X*/);
  -- SELECT trunc(-2.7);
  VALUES TRUNC(-2.7);
  -- COL1: -2

JSON Functions
--------------

vsql has a ``JSON`` type and the SQL/JSON functions of the SQL standard (see
:doc:`json` and :doc:`functions-json`). A path in vsql starts with ``lax`` or
``strict``, such as ``'lax $.a'`` for the SQLite path ``'$.a'``. The SQL/JSON
functions take a JSON text or a ``JSON`` value.

There are no functions that change a JSON value, such as ``json_set``. Each
``jsonb`` function uses the binary JSONB form that only SQLite reads, so the
``jsonb`` functions have no equivalent.

->
^^^

Returns the part of a JSON text at a path, as JSON.

.. code-block:: sql

  -- json -> path
  VALUES JSON_QUERY(/*json*/, 'lax /*path*/');
  -- SELECT '{"a": [1, 2]}' -> '$.a';
  VALUES JSON_QUERY('{"a": [1, 2]}', 'lax $.a');
  -- COL1: [1,2]

See :ref:`JSON_QUERY <functions-json:JSON_QUERY>`.

->>
^^^

Returns the part of a JSON text at a path, as an SQL value.

.. code-block:: sql

  -- json ->> path
  VALUES JSON_VALUE(/*json*/, 'lax /*path*/');
  -- SELECT '{"a": {"b": "x"}}' ->> '$.a.b';
  VALUES JSON_VALUE('{"a": {"b": "x"}}', 'lax $.a.b');
  -- COL1: x

The result is a text. Add ``RETURNING`` for a different type, such as
``RETURNING INTEGER``. An array or an object is ``NULL``, where SQLite returns
its JSON text. See :ref:`JSON_VALUE <functions-json:JSON_VALUE>`.

json
^^^^

Checks a JSON text and returns it without its extra whitespace.

.. code-block:: sql

  -- json(json)
  VALUES JSON(/*json*/);
  -- SELECT json(' { "a" : [1, 2] } ');
  VALUES JSON(' { "a" : [1, 2] } ');
  -- COL1: {"a":[1,2]}

The result is a ``JSON`` value. ``JSON_SERIALIZE`` changes it back to text (see
:doc:`json`).

jsonb
^^^^^

.. code-block:: text

  jsonb(json)

Returns a JSON text in the binary JSONB form.

No equivalent.

jsonb_array
^^^^^^^^^^^

.. code-block:: text

  jsonb_array(value1, value2, ...)

Works like json_array, and returns JSONB.

No equivalent.

jsonb_array_insert
^^^^^^^^^^^^^^^^^^

.. code-block:: text

  jsonb_array_insert(json, path, value, ...)

Works like json_array_insert, and returns JSONB.

No equivalent.

jsonb_each
^^^^^^^^^^

.. code-block:: text

  jsonb_each(json, [path])

Works like json_each, with JSONB in the result.

No equivalent.

jsonb_extract
^^^^^^^^^^^^^

.. code-block:: text

  jsonb_extract(json, path, ...)

Works like json_extract, and returns JSONB for an array or object.

No equivalent.

jsonb_group_array
^^^^^^^^^^^^^^^^^

.. code-block:: text

  jsonb_group_array(value)

Works like json_group_array, and returns JSONB.

No equivalent.

jsonb_group_object
^^^^^^^^^^^^^^^^^^

.. code-block:: text

  jsonb_group_object(label, value)

Works like json_group_object, and returns JSONB.

No equivalent.

jsonb_insert
^^^^^^^^^^^^

.. code-block:: text

  jsonb_insert(json, path, value, ...)

Works like json_insert, and returns JSONB.

No equivalent.

jsonb_object
^^^^^^^^^^^^

.. code-block:: text

  jsonb_object(label1, value1, ...)

Works like json_object, and returns JSONB.

No equivalent.

jsonb_patch
^^^^^^^^^^^

.. code-block:: text

  jsonb_patch(json1, json2)

Works like json_patch, and returns JSONB.

No equivalent.

jsonb_remove
^^^^^^^^^^^^

.. code-block:: text

  jsonb_remove(json, path, ...)

Works like json_remove, and returns JSONB.

No equivalent.

jsonb_replace
^^^^^^^^^^^^^

.. code-block:: text

  jsonb_replace(json, path, value, ...)

Works like json_replace, and returns JSONB.

No equivalent.

jsonb_set
^^^^^^^^^

.. code-block:: text

  jsonb_set(json, path, value, ...)

Works like json_set, and returns JSONB.

No equivalent.

jsonb_tree
^^^^^^^^^^

.. code-block:: text

  jsonb_tree(json, [path])

Works like json_tree, with JSONB in the result.

No equivalent.

json_array
^^^^^^^^^^

Returns a JSON array of its arguments.

.. code-block:: sql

  -- json_array(value1, value2, ...)
  VALUES JSON_ARRAY(/*value1*/, /*value2*/, ... NULL ON NULL);
  -- SELECT json_array('A1', 10, NULL);
  VALUES JSON_ARRAY('A1', 10, CAST(NULL AS INTEGER) NULL ON NULL);
  -- COL1: ["A1",10,null]

Without ``NULL ON NULL``, ``JSON_ARRAY`` leaves out a ``NULL``. See
:ref:`JSON_ARRAY <functions-json:JSON_ARRAY>`.

json_array_insert
^^^^^^^^^^^^^^^^^

.. code-block:: text

  json_array_insert(json, path, value, ...)

Inserts values into a JSON array at the positions of the paths, moving the elements after them along.

No equivalent.

json_array_length
^^^^^^^^^^^^^^^^^

Returns the number of elements of a JSON array.

.. code-block:: sql

  -- json_array_length(json)
  VALUES JSON_VALUE(/*json*/, 'lax $.size()' RETURNING INTEGER);
  -- SELECT json_array_length('[1, 2, 3]');
  VALUES JSON_VALUE('[1, 2, 3]', 'lax $.size()' RETURNING INTEGER);
  -- COL1: 3

  -- json_array_length(json, path)
  VALUES JSON_VALUE(/*json*/, 'lax /*path*/.size()' RETURNING INTEGER);
  -- SELECT json_array_length('{"a": [1, 2]}', '$.a');
  VALUES JSON_VALUE('{"a": [1, 2]}', 'lax $.a.size()' RETURNING INTEGER);
  -- COL1: 2

``size()`` of a value that is not an array is 1, where SQLite returns 0.

json_each
^^^^^^^^^

A table-valued function with a row for each element of a JSON array or object.

.. code-block:: sql

  -- SELECT value FROM json_each(json)
  SELECT v FROM JSON_TABLE(/*json*/, 'lax $[*]' COLUMNS (v /*type*/ PATH 'lax $')) AS t;
  -- SELECT value FROM json_each('[1, 2, 3]');
  SELECT v FROM JSON_TABLE('[1, 2, 3]', 'lax $[*]' COLUMNS (v INTEGER PATH 'lax $')) AS t;
  -- V: 1
  -- V: 2
  -- V: 3

  -- SELECT key, value FROM json_each(json) (for an object)
  SELECT k, v FROM JSON_TABLE(/*json*/, 'lax $.keyvalue()' COLUMNS (k VARCHAR(/*n*/) PATH 'lax $.key', v /*type*/ PATH 'lax $.value')) AS t;
  -- SELECT key, value FROM json_each('{"a": 1, "b": 2}');
  SELECT k, v FROM JSON_TABLE('{"a": 1, "b": 2}', 'lax $.keyvalue()' COLUMNS (k VARCHAR(10) PATH 'lax $.key', v INTEGER PATH 'lax $.value')) AS t;
  -- K: a V: 1
  -- K: b V: 2

Each column has a type. See :ref:`JSON_TABLE <functions-json:JSON_TABLE>`.

json_error_position
^^^^^^^^^^^^^^^^^^^

.. code-block:: text

  json_error_position(json)

Returns the position of the first syntax error in a JSON text, or 0 when there is no error.

No equivalent. ``IS JSON`` tells if a text is valid (see `json_valid`_). The
error of ``JSON`` gives the position (see :doc:`json`).

json_extract
^^^^^^^^^^^^

Returns the values of a JSON text at one or more paths.

.. code-block:: sql

  -- json_extract(json, path)
  VALUES JSON_VALUE(/*json*/, 'lax /*path*/');
  -- SELECT json_extract('{"a": {"b": 2}}', '$.a.b');
  VALUES JSON_VALUE('{"a": {"b": 2}}', 'lax $.a.b');
  -- COL1: 2

  -- json_extract(json, path) (for an array or object)
  VALUES JSON_QUERY(/*json*/, 'lax /*path*/');
  -- SELECT json_extract('{"a": {"b": 2}}', '$.a');
  VALUES JSON_QUERY('{"a": {"b": 2}}', 'lax $.a');
  -- COL1: {"b":2}

With more than one path, SQLite returns an array. For that, use one
``JSON_QUERY`` (or ``JSON_VALUE``) for each path in a ``JSON_ARRAY``.

json_group_array
^^^^^^^^^^^^^^^^

Returns a JSON array of the values of a column.

.. code-block:: sql

  -- json_group_array(value ORDER BY key)
  SELECT JSON_ARRAYAGG(/*value*/ ORDER BY /*key*/ NULL ON NULL) FROM /*table*/;
  -- SELECT json_group_array(name ORDER BY name) FROM products;
  SELECT JSON_ARRAYAGG(name ORDER BY name NULL ON NULL) FROM products;
  -- COL1: ["Apple","Banana","Cherry","Date"]

Without ``NULL ON NULL``, ``JSON_ARRAYAGG`` leaves out a ``NULL``. See
:ref:`JSON_ARRAYAGG <functions-json:JSON_ARRAYAGG>`.

json_group_object
^^^^^^^^^^^^^^^^^

Returns a JSON object with a label and a value from each row.

.. code-block:: sql

  -- json_group_object(label, value)
  SELECT JSON_OBJECTAGG(/*label*/ VALUE /*value*/) FROM /*table*/;
  -- SELECT json_group_object(sku, price) FROM products;
  SELECT JSON_OBJECTAGG(sku VALUE price) FROM products;
  -- COL1: {"A1":1.50,"B2":0.25,"C3":4.00,"D4":3.00}

SQLite writes 4.00 as 4, because it stores the price as an integer. vsql keeps
the decimal places of the column. See
:ref:`JSON_OBJECTAGG <functions-json:JSON_OBJECTAGG>`.

json_insert
^^^^^^^^^^^

.. code-block:: text

  json_insert(json, path, value, ...)

Adds values to a JSON text at paths that do not exist.

No equivalent.

json_object
^^^^^^^^^^^

Returns a JSON object of pairs of labels and values.

.. code-block:: sql

  -- json_object(label1, value1, ...)
  VALUES JSON_OBJECT(/*label1*/ VALUE /*value1*/, ...);
  -- SELECT json_object('sku', 'A1', 'qty', 10);
  VALUES JSON_OBJECT('sku' VALUE 'A1', 'qty' VALUE 10);
  -- COL1: {"sku":"A1","qty":10}

See :ref:`JSON_OBJECT <functions-json:JSON_OBJECT>`.

json_patch
^^^^^^^^^^

.. code-block:: text

  json_patch(json1, json2)

Merges one JSON object into another (an RFC 7396 merge patch).

No equivalent.

json_pretty
^^^^^^^^^^^

.. code-block:: text

  json_pretty(json, [indent])

Returns a JSON text laid out over several lines with indentation.

No equivalent.

json_quote
^^^^^^^^^^

Returns a value as JSON, such as a text in double quotes.

.. code-block:: sql

  -- json_quote(value)
  VALUES JSON_SCALAR(/*value*/);
  -- SELECT json_quote('Ban"ana');
  VALUES JSON_SCALAR('Ban"ana');
  -- COL1: "Ban\"ana"

The result is a ``JSON`` value (see :doc:`json`).

json_remove
^^^^^^^^^^^

.. code-block:: text

  json_remove(json, path, ...)

Removes the parts of a JSON text at the paths.

No equivalent.

json_replace
^^^^^^^^^^^^

.. code-block:: text

  json_replace(json, path, value, ...)

Changes the values of a JSON text at paths that already exist.

No equivalent.

json_set
^^^^^^^^

.. code-block:: text

  json_set(json, path, value, ...)

Sets values of a JSON text at paths, whether they exist or not.

No equivalent.

json_tree
^^^^^^^^^

.. code-block:: text

  json_tree(json, [path])

A table-valued function with a row for every element of a JSON text, at every depth.

No equivalent.

json_type
^^^^^^^^^

Returns the type of a JSON value, such as object, array, text or integer.

.. code-block:: sql

  -- json_type(json, path)
  VALUES JSON_VALUE(/*json*/, 'lax /*path*/.type()');
  -- SELECT json_type('{"a": [1, 2]}', '$.a');
  VALUES JSON_VALUE('{"a": [1, 2]}', 'lax $.a.type()');
  -- COL1: array

Without a path, use ``'lax $.type()'``. The types are ``object``, ``array``,
``string``, ``number``, ``boolean`` and ``null``. SQLite has ``text`` for a
string, ``integer`` and ``real`` for a number, and ``true`` and ``false`` for a
boolean.

json_valid
^^^^^^^^^^

Tells whether a text (or blob) is well-formed JSON or JSONB.

.. code-block:: sql

  -- json_valid(json)
  VALUES /*json*/ IS JSON;
  -- SELECT json_valid('{"a": 1');
  VALUES '{"a": 1' IS JSON;
  -- COL1: FALSE

SQLite returns 1 or 0, and vsql returns ``TRUE`` or ``FALSE``. The flags have
no equivalent. See :ref:`json:IS JSON`.
