SQLSTATE
========

.. contents::

Handling Errors
---------------

:doc:`errors-and-warnings` tells how errors and warnings get to an
application, and what an error does to its transaction.

SQLSTATE Classes
----------------

A SQLSTATE has five characters. The first two are the class, which is the type
of condition. The last three are the subclass. A subclass of ``000`` is the
class without more detail, such as ``22000`` for a data exception.

.. list-table::
  :header-rows: 1

  * - Class
    - Type of condition
    - The statement

  * - ``00`` (successful completion), ``01`` (warning), ``02`` (no data)
    - Completion condition
    - Succeeds

  * - All other classes
    - Exception
    - Fails

Each SQLSTATE that vsql returns is below, in its class.

Class ``01``: Warning
---------------------

The statement succeeded, but something happened that you may want to know
about. A warning does not stop the statement or roll back the transaction.

``01001`` cursor operation conflict
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``01001`` is a warning (the statement still succeeds). It occurs when a
positioned ``DELETE`` or ``UPDATE`` changes a row that a different statement
changed after the cursor opened, or the opposite. See :ref:`delete:Positioned DELETE`
and :ref:`update:Positioned UPDATE`.

**Examples**

.. code-block:: sql

  CREATE TABLE foo (x INT, y INT);
  INSERT INTO foo (x, y) VALUES (1, 10);
  START TRANSACTION;
  DECLARE c CURSOR FOR SELECT * FROM foo;
  OPEN c;
  FETCH c;
  UPDATE foo SET y = 5 WHERE x = 1;
  UPDATE foo SET y = 3 WHERE CURRENT OF c;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: START TRANSACTION
  -- msg: DECLARE CURSOR
  -- msg: OPEN
  -- X: 1 Y: 10
  -- msg: UPDATE 1
  -- warning 01001: cursor operation conflict: C
  -- msg: UPDATE 1

``01003`` null value eliminated in set function
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``01003`` is a warning (the query still succeeds) when an aggregate function,
such as ``SUM(x)``, ignores one or more ``NULL`` values.

**Examples**

.. code-block:: sql

  CREATE TABLE foo (x FLOAT);
  INSERT INTO foo (x) VALUES (NULL);
  INSERT INTO foo (x) VALUES (1.5);
  SELECT SUM(x) FROM foo;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: INSERT 1
  -- warning 01003: null value eliminated in set function
  -- COL1: 1.5e0

``01004`` string data, right truncation
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``01004`` is a warning (the query still succeeds) when a ``CAST`` of a
character string to a shorter ``CHAR`` or ``VARCHAR`` removes characters that
are not spaces. The value is truncated. Storing the same value in a column with
``INSERT`` or ``UPDATE`` is an error instead (``22001``).

**Examples**

.. code-block:: sql

  VALUES CAST('hello' AS VARCHAR(2));
  -- warning 01004: string data, right truncation
  -- COL1: he

``01012`` invalid number of conditions
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``01012`` is a warning when the ``DIAGNOSTICS SIZE`` of :doc:`set-transaction`
is more than 100, which is used instead.

Class ``02``: No Data
---------------------

The statement succeeded but there were no rows for it to act on. Like a
warning, this is a completion condition rather than an error.

``02000`` no data
^^^^^^^^^^^^^^^^^

``02000`` is a completion condition (the statement still succeeds, like a
warning) when an ``UPDATE`` or ``DELETE`` does not match any rows. The server
sends it as a ``NOTICE``.

**Examples**

.. code-block:: sql

  CREATE TABLE foo (x INT);
  DELETE FROM foo;
  -- msg: CREATE TABLE 1
  -- warning 02000: no data
  -- msg: DELETE 0

Class ``07``: Dynamic SQL Error
-------------------------------

The values given to a prepared statement do not match its dynamic parameters.

``07006`` restricted data type attribute violation
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``07006`` occurs when a prepared statement gets a value for a dynamic
parameter, and vsql cannot cast the value to the type of the parameter.
An example is a ``DOUBLE PRECISION`` for ``d < ?`` when ``d`` is a
``DATE``. See :doc:`prepared-statements`.

Class ``08``: Connection Exception
----------------------------------

A connection could not be opened, used or closed.

``08001`` sql-client unable to establish sql-connection
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``08001`` occurs when :doc:`connect` (or the first statement of
:doc:`cli`) cannot open the database file.

``08002`` connection name in use
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``08002`` occurs when :doc:`connect` uses the name of a connection that
already exists.

``08003`` connection does not exist
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``08003`` occurs when :doc:`set-connection` or :doc:`disconnect` uses a
connection that does not exist. It also occurs for a statement when there is
no current connection after :doc:`disconnect`.

Class ``0A``: Feature Not Supported
-----------------------------------

The statement is valid but uses something that vsql does not support, or a file
that this version of vsql cannot open.

``0A000`` feature not supported
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``0A000`` occurs when vsql opens a database file (or its write-ahead log) that
needs a newer version of vsql, or that an old version of vsql created. See
*Compatibility* in :doc:`file-format`.

It also occurs for an option that vsql does not support, such as:

- Some options of :doc:`create-function` and :doc:`create-procedure`, such as
  ``SPECIFIC``.
- A ``FOREIGN KEY`` that references a table in a different catalog.
- A collation that is not supported in that location.
- The binary format of a parameter type that the server does not support.

Class ``0B``: Invalid Transaction Initiation
--------------------------------------------

A transaction could not be started.

``0B000`` invalid transaction initiation
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``0B000`` occurs when a transaction cannot start because the pool of
in-flight transactions is full (see :doc:`limitations`).

Class ``0F``: Locator Exception
-------------------------------

A large value could not be read, or a locator is not valid.

``0F001`` invalid LOB locator
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

vsql can keep a ``CHARACTER LARGE OBJECT`` or ``BINARY LARGE OBJECT`` outside
of its row (see *Large Values* in :doc:`file-format`). Then vsql reads it when
it is used, not with its row. A different transaction can change or delete the
row, and commit before then. Then the value is removed. Thus, vsql returns
``0F001``, not a different value.

A function in a different language can get or return a locator (see *Locators*
in :doc:`create-function`). A locator is valid only until its transaction ends.
A locator that is not valid is also ``0F001``.

Class ``21``: Cardinality Violation
-----------------------------------

A query returned a different number of rows than was expected where it was
used.

``21000`` cardinality violation
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A subquery used as a value (a scalar subquery) returned more than one row. A
scalar subquery that returns no rows is ``NULL``.

**Examples**

.. code-block:: sql

  VALUES (SELECT x FROM (VALUES 1, 2) AS t (x));
  -- error 21000: cardinality violation: more than one row returned by a subquery used as an expression

Class ``22``: Data Exception
----------------------------

A value was not valid for its operation. For example, it is out of range for a
type, or it has the wrong format for a ``CAST``. Or it is not a valid argument
of a function. vsql finds these errors while the statement runs, thus they depend
on the data.

``22001`` string data right truncation
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A character value is too large for the type that it is converted to.
``READ_FILE`` of a whole file with more characters than a
``CHARACTER VARYING`` can have is also this error (see :doc:`functions-file`).

**Examples**

.. code-block:: sql

  CREATE TABLE foo (x CHARACTER VARYING(4));
  INSERT INTO foo (x) VALUES ('hello');
  -- msg: CREATE TABLE 1
  -- error 22001: string data right truncation for CHARACTER VARYING(4)

A ``CAST`` to a shorter type is a ``01004`` warning instead.

``LISTAGG`` also returns this error when its result would be longer than
10485760 characters, unless it has ``ON OVERFLOW TRUNCATE``, and so does
``REPEAT``.

``22003`` numeric value out of range
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE TABLE foo (x SMALLINT);
  INSERT INTO foo (x) VALUES (-32769);
  -- msg: CREATE TABLE 1
  -- error 22003: numeric value out of range

``22004`` null value not allowed
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A value that cannot be ``NULL`` is ``NULL``. Examples are the key of a member
in ``JSON_OBJECT`` (see :doc:`json`), or the argument of a ``%I`` of
``FORMAT`` (see :doc:`functions-string`).

**Examples**

.. code-block:: sql

  VALUES JSON_OBJECT(CAST(NULL AS VARCHAR(10)) VALUE 1);
  -- error 22004: null value not allowed: key of a JSON object member

``22006`` invalid interval format
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A character string cast to an interval must be an interval literal, or the part
of one in quotes, for that type.

**Examples**

.. code-block:: sql

  VALUES CAST('1' AS INTERVAL YEAR TO MONTH);
  -- error 22006: invalid interval format

``22007`` invalid datetime format
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A character string cast to a date or time type must be a valid value for that
type.

**Examples**

.. code-block:: sql

  VALUES CAST('2022-02-30' AS DATE);
  -- error 22007: invalid datetime format

``22008`` datetime field overflow
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

Datetime arithmetic gives a date that does not exist, or a year that is not
between 1 and 9999.

**Examples**

.. code-block:: sql

  VALUES DATE '2021-01-31' + INTERVAL '1' MONTH;
  -- error 22008: datetime field overflow

``22009`` invalid time zone displacement value
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A character string is cast to a time or timestamp, and its time zone is
outside of ``-14:00`` to ``+14:00``. Or the time zone has more than 59
minutes. A time zone of
``AT TIME ZONE`` or ``SET TIME ZONE`` that is outside of that range also causes
it. In a literal, it is a syntax error (``42601``).

**Examples**

.. code-block:: sql

  VALUES CAST('2022-06-30 12:34:56+15:00' AS TIMESTAMP WITH TIME ZONE);
  -- error 22009: invalid time zone displacement value

``2200B`` escape character conflict
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The ``ESCAPE`` of a ``SIMILAR TO`` cannot be ``:`` when the pattern has a
character class such as ``[:ALPHA:]``.

**Examples**

.. code-block:: sql

  VALUES 'a' SIMILAR TO '[[:ALPHA:]]' ESCAPE ':';
  -- error 2200B: escape character conflict

``2200C`` invalid use of escape character
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The ``ESCAPE`` of a ``SIMILAR TO`` can be a character with a special meaning
(such as ``%``). Then, the pattern can use it only to escape a character.

The pattern of a ``SUBSTRING`` with ``SIMILAR`` must have exactly two of the
escape character followed by a double quote.

**Examples**

.. code-block:: sql

  VALUES 'abc' SIMILAR TO 'a%' ESCAPE '%';
  -- error 2200C: invalid use of escape character

  VALUES SUBSTRING('abc' SIMILAR '%b%' ESCAPE '#');
  -- error 2200C: invalid use of escape character

``2200D`` invalid escape octet
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The ``ESCAPE`` of a ``LIKE`` of binary strings must be exactly one octet.

**Examples**

.. code-block:: sql

  VALUES X'0102' LIKE X'0125' ESCAPE X'0102';
  -- error 2200D: invalid escape octet

``2200H`` sequence generator limit exceeded
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE SEQUENCE seq1 START WITH 10 INCREMENT BY 5 MAXVALUE 20 NO CYCLE;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  SELECT NEXT VALUE FOR seq1 FROM (VALUES 1) AS t;
  -- msg: CREATE SEQUENCE 1
  -- COL1: 10
  -- COL1: 15
  -- COL1: 20
  -- error 2200H: sequence generator limit exceeded: PUBLIC.SEQ1

``2200P`` interval value out of range
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The ``SUM`` or ``AVG`` of intervals does not fit in an interval.

**Examples**

.. code-block:: sql

  CREATE TABLE foo (x INTERVAL DAY(8));
  INSERT INTO foo (x) VALUES (INTERVAL '99999999' DAY(8)), (INTERVAL '1' DAY);
  SELECT SUM(x) FROM foo;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- error 2200P: interval value out of range

``22011`` substring error
^^^^^^^^^^^^^^^^^^^^^^^^^

The length of a ``SUBSTRING`` must not be negative.
Nor can the offset of ``READ_FILE`` be outside of the file (see
:doc:`functions-file`).

**Examples**

.. code-block:: sql

  VALUES SUBSTRING('hello' FROM 2 FOR -1);
  -- error 22011: substring error

``22012`` division by zero
^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  VALUES 2.5 / 0;
  -- error 22012: division by zero

``22015`` interval field overflow
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

An interval has more digits in its start field than its type permits. Or the
result of interval arithmetic does not fit in an interval.

**Examples**

.. code-block:: sql

  CREATE TABLE foo (x INTERVAL HOUR);
  INSERT INTO foo (x) VALUES (INTERVAL '5' DAY);
  -- msg: CREATE TABLE 1
  -- error 22015: interval field overflow

``22018`` invalid character value for cast
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A character string cast to a number or a ``BOOLEAN`` must be a valid number or
boolean literal, once leading and trailing spaces are removed. A ``BOOLEAN``
cast to a character string that is too short for ``TRUE`` or ``FALSE`` is also
an error.

**Examples**

.. code-block:: sql

  VALUES CAST('abc' AS INT);
  -- error 22018: invalid character value for cast

``22019`` invalid escape character
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The ``ESCAPE`` of a ``LIKE``, ``SIMILAR TO`` or ``SUBSTRING`` with ``SIMILAR``
must be exactly one character.

**Examples**

.. code-block:: sql

  VALUES 'abc' LIKE 'a%' ESCAPE '!!';
  -- error 22019: invalid escape character

``2201B`` invalid regular expression
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The pattern of a ``SIMILAR TO`` (or a part of the pattern of a ``SUBSTRING``
with ``SIMILAR``) is not a valid regular expression.

**Examples**

.. code-block:: sql

  VALUES 'abc' SIMILAR TO '(a';
  -- error 2201B: invalid regular expression

``2201E`` invalid argument for natural logarithm
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  VALUES LN(0e0);
  -- error 2201E: invalid argument for natural logarithm

``2201F`` invalid argument for power function
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  VALUES POWER(0e0, -1e0);
  -- error 2201F: invalid argument for power function

  VALUES SQRT(-1e0);
  -- error 2201F: invalid argument for power function

``2201G`` invalid argument for width bucket function
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The count of a ``WIDTH_BUCKET`` must be positive, and its bounds cannot be equal.

**Examples**

.. code-block:: sql

  VALUES WIDTH_BUCKET(5, 0, 10, 0);
  -- error 2201G: invalid argument for width bucket function

  VALUES WIDTH_BUCKET(5, 1, 1, 3);
  -- error 2201G: invalid argument for width bucket function

``2201S`` invalid XQuery regular expression
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The pattern of a regex function such as ``OCCURRENCES_REGEX``, or of a
``LIKE_REGEX`` predicate, is not an XQuery regular expression (see
:doc:`functions-string`).

**Examples**

.. code-block:: sql

  VALUES OCCURRENCES_REGEX('(a' IN 'abc');
  -- error 2201S: invalid XQuery regular expression: expected ")"

  VALUES 'abc' LIKE_REGEX '(';
  -- error 2201S: invalid XQuery regular expression: expected ")"

``2201T`` invalid XQuery option flag
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The ``FLAG`` of a regex function (such as ``OCCURRENCES_REGEX``) or of a
``LIKE_REGEX`` predicate has a character that is not ``s``, ``m``, ``i``,
``x`` or ``q``.

**Examples**

.. code-block:: sql

  VALUES OCCURRENCES_REGEX('a' FLAG 'g' IN 'abc');
  -- error 2201T: invalid XQuery option flag: "g"

``2201U`` attempt to replace a zero-length string
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``TRANSLATE_REGEX`` found an empty match to replace, or its pattern can match
an empty string.

**Examples**

.. code-block:: sql

  VALUES TRANSLATE_REGEX('x*' IN 'abc' WITH '-');
  -- error 2201U: attempt to replace a zero-length string

``2201V`` invalid XQuery replacement string
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The replacement of ``TRANSLATE_REGEX`` has a ``\`` that is not before a ``\``
or a ``$``, or a ``$`` that is not before a digit.

**Examples**

.. code-block:: sql

  VALUES TRANSLATE_REGEX('a' IN 'abc' WITH '$x');
  -- error 2201V: invalid XQuery replacement string: "$" must be before a digit

``2201W`` invalid row count in fetch first clause
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The row count of a ``FETCH FIRST`` must be one or more.

**Examples**

.. code-block:: sql

  VALUES 1, 2, 3 FETCH FIRST 0 ROWS ONLY;
  -- error 2201W: invalid row count in fetch first clause

``2201X`` invalid row count in result offset clause
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The row count of an ``OFFSET`` must not be negative.

**Examples**

.. code-block:: sql

  VALUES 1, 2, 3 OFFSET -1 ROWS;
  -- error 2201X: invalid row count in result offset clause

``22021`` character not in repertoire
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``READ_FILE`` read a file that is not UTF-8 (see :doc:`functions-file`), or
``DECRYPT_AES`` decrypted a binary string that is not UTF-8 (see
:doc:`functions-encryption`).

``22023`` invalid parameter value
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A function does not accept the value of an argument, such as:

- ``CHR`` of a number that is not a Unicode code point (see
  :doc:`functions-encoding`).
- Field 0 of ``SPLIT_PART`` (see :doc:`functions-string`).
- ``QUOTE_IDENT`` of an empty string (see
  :doc:`functions-quoting-and-escaping`).
- A method of ``HASH`` that does not exist (see :doc:`functions-hash`).
- A template of ``FORMAT`` that has an unknown specifier, or that needs more
  arguments than it has (see :doc:`functions-string`).
- A path of a file function that contains ``..``, or that is a directory when
  it must be a file, or the opposite (see :doc:`functions-file`).
- A unit of ``CONVERT_UNIT`` that is not known, or two units of different
  quantities (see :doc:`functions-units`).

**Examples**

.. code-block:: sql

  VALUES CHR(0);
  -- error 22023: invalid parameter value: CHR: 0 is not a valid Unicode code point

  VALUES HASH('abc', 'SHA-256');
  -- error 22023: invalid parameter value: HASH: SHA-256 is not a hash method

``22025`` invalid escape sequence
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

In the pattern of a ``LIKE`` with an ``ESCAPE``, the escape character must be
followed by ``%``, ``_`` or the escape character.

**Examples**

.. code-block:: sql

  VALUES 'abc' LIKE 'a!bc' ESCAPE '!';
  -- error 22025: invalid escape sequence

``22027`` trim error
^^^^^^^^^^^^^^^^^^^^

The trim character must be exactly one character.

**Examples**

.. code-block:: sql

  VALUES TRIM('ab' FROM 'abcab');
  -- error 22027: trim error

``22029`` non-character in character string
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A character string cannot contain a Unicode noncharacter (U+FDD0 to U+FDEF, and
the last two code points of each plane).

**Examples**

.. code-block:: sql

  VALUES U&'\FFFF';
  -- error 22029: non-character in character string

``2202V`` non-boolean SQL/JSON item
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The item method ``boolean()`` in an SQL/JSON path is applied to an item that is not a Boolean or a string (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('1'), 'lax $.boolean()' ERROR ON ERROR);
  -- error 2202V: non-boolean SQL/JSON item

``2202W`` non-date SQL/JSON item
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The item method ``date()`` in an SQL/JSON path is applied to an item that is not a string (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('1'), 'lax $.date()' ERROR ON ERROR);
  -- error 2202W: non-date SQL/JSON item

``2202X`` non-string SQL/JSON item
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The item method ``string()`` in an SQL/JSON path is applied to an item that is not a string, a number or a Boolean (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('[1]'), 'strict $.string()' ERROR ON ERROR);
  -- error 2202X: non-string SQL/JSON item

``2202Y`` non-time SQL/JSON item
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The item method ``time()`` or ``time_tz()`` in an SQL/JSON path is applied to an item that is not a string (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('1'), 'lax $.time()' ERROR ON ERROR);
  -- error 2202Y: non-time SQL/JSON item

``2202Z`` non-timestamp SQL/JSON item
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The item method ``timestamp()`` or ``timestamp_tz()`` in an SQL/JSON path is applied to an item that is not a string (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('1'), 'lax $.timestamp()' ERROR ON ERROR);
  -- error 2202Z: non-timestamp SQL/JSON item

``22030`` duplicate JSON object key value
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``JSON_OBJECT`` or ``JSON_OBJECTAGG`` with ``WITH UNIQUE KEYS`` has two members
with the same key (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_OBJECT('a' VALUE 1, 'a' VALUE 2 WITH UNIQUE KEYS);
  -- error 22030: duplicate JSON object key value: a

``22031`` invalid argument for SQL/JSON datetime function
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The item method ``datetime()`` in an SQL/JSON path is applied to an item that
is not a string. Or the string is not a datetime (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('"2024-02-30"'), 'lax $.datetime()' ERROR ON ERROR);
  -- error 22031: invalid argument for SQL/JSON datetime function

``22032`` invalid JSON text
^^^^^^^^^^^^^^^^^^^^^^^^^^^

The text given to ``JSON`` is not valid JSON text (RFC 8259). The message has
the position of the first character (counted in octets) that is not valid (see
:doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON('[1, 2');
  -- error 22032: invalid JSON text: expected , or ] at position 6

``22033`` invalid SQL/JSON subscript
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A subscript of an array in an SQL/JSON path is not one number (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('[1, 2]'), 'lax $["0"]' ERROR ON ERROR);
  -- error 22033: invalid SQL/JSON subscript

``22034`` more than one SQL/JSON item
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The SQL/JSON path of ``JSON_VALUE`` found more than one item, so there is no single value to return (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('[1, 2]'), 'lax $[*]' ERROR ON ERROR);
  -- error 22034: more than one SQL/JSON item

``22035`` no SQL/JSON item
^^^^^^^^^^^^^^^^^^^^^^^^^^

The SQL/JSON path of ``JSON_VALUE`` found no item, and it has ``ERROR ON EMPTY`` (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('{}'), 'lax $.a' ERROR ON EMPTY ERROR ON ERROR);
  -- error 22035: no SQL/JSON item

``22036`` non-numeric SQL/JSON item
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

An item method of numbers (such as ``double()`` or ``abs()``) in an SQL/JSON path is applied to an item that is not a number (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('true'), 'lax $.abs()' ERROR ON ERROR);
  -- error 22036: non-numeric SQL/JSON item

``22037`` non-unique keys in a JSON object
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

JSON text that is parsed with ``WITH UNIQUE KEYS`` has an object with two
members that have the same key (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON('{"a": 1, "a": 2}' WITH UNIQUE KEYS);
  -- error 22037: non-unique keys in a JSON object: a

``22038`` singleton SQL/JSON item required
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

An operand of ``+``, ``-``, ``*``, ``/`` or ``%`` in an SQL/JSON path is not one number (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('"a"'), 'lax $ * 2' ERROR ON ERROR);
  -- error 22038: singleton SQL/JSON item required

``22039`` SQL/JSON array not found
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

An array accessor (such as ``[0]`` or ``[*]``) in a strict SQL/JSON path is applied to an item that is not an array (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('{"a": 1}'), 'strict $[0]' ERROR ON ERROR);
  -- error 22039: SQL/JSON array not found

``2203A`` SQL/JSON member not found
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A member accessor (such as ``.a``) in a strict SQL/JSON path is applied to an
item that is not an object. Or the object does not have the member (see
:doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('{"a": 1}'), 'strict $.b' ERROR ON ERROR);
  -- error 2203A: SQL/JSON member not found

``2203B`` SQL/JSON number not found
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

An operand of ``+`` or ``-`` before an item in an SQL/JSON path is not a number (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('"a"'), 'lax -$' ERROR ON ERROR);
  -- error 2203B: SQL/JSON number not found

``2203C`` SQL/JSON object not found
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The wildcard member accessor (``.*``) in a strict SQL/JSON path is applied to an item that is not an object (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_QUERY(JSON('[1]'), 'strict $.*' ERROR ON ERROR);
  -- error 2203C: SQL/JSON object not found

``2203F`` SQL/JSON scalar required
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The SQL/JSON path of ``JSON_VALUE`` found an array or an object, which is not an SQL value (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('{"a": [1]}'), 'lax $.a' ERROR ON ERROR);
  -- error 2203F: SQL/JSON scalar required

``2203G`` SQL/JSON item cannot be cast to target type
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``JSON_VALUE`` found an item that can never be cast to the type of its ``RETURNING``, such as a number to a ``DATE`` (see :doc:`json`).

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('1'), 'lax $' RETURNING DATE ERROR ON ERROR);
  -- error 2203G: SQL/JSON item cannot be cast to target type

``22V01`` decryption failed
^^^^^^^^^^^^^^^^^^^^^^^^^^^

``DECRYPT`` or ``DECRYPT_AES`` got data that was not encrypted with the key and
method, or that changed after it was encrypted. This code is a vsql extension.

**Examples**

.. code-block:: sql

  VALUES DECRYPT(X'000000000000000000000000AB6E47D42CEC13BDF53A67B21257BD',
    X'000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F', 'CHACHA20_POLY1305');
  -- error 22V01: decryption failed: wrong key or corrupt data

Class ``23``: Integrity Constraint Violation
--------------------------------------------

A change to a table would break one of its constraints. The statement has no
effect.

``23001`` restrict violation
^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A row that is referenced by a ``FOREIGN KEY`` with ``ON DELETE RESTRICT`` was
deleted, or its referenced columns were changed when the ``FOREIGN KEY`` has
``ON UPDATE RESTRICT``.

**Examples**

.. code-block:: sql

  CREATE TABLE t1 (id INT PRIMARY KEY);
  CREATE TABLE t2 (t1_id INT REFERENCES t1 ON DELETE RESTRICT);
  INSERT INTO t1 (id) VALUES (1);
  INSERT INTO t2 (t1_id) VALUES (1);
  DELETE FROM t1;
  -- msg: CREATE TABLE 1
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- msg: INSERT 1
  -- error 23001: restrict violation: FOREIGN KEY (T1_ID) REFERENCES ":memory:".PUBLIC.T1 (ID) on ":memory:".PUBLIC.T2

``23502`` violates not-null constraint
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE TABLE t1 (f1 CHARACTER VARYING(10), f2 FLOAT NOT NULL);
  INSERT INTO t1 (f1, f2) VALUES ('a', NULL);
  -- msg: CREATE TABLE 1
  -- error 23502: violates non-null constraint: column F2

``23503`` violates foreign key constraint
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A row does not reference a row of the table that a ``FOREIGN KEY`` references.
Or a referenced row was deleted, or its referenced columns were changed.

**Examples**

.. code-block:: sql

  CREATE TABLE t1 (id INT PRIMARY KEY);
  CREATE TABLE t2 (t1_id INT REFERENCES t1);
  INSERT INTO t2 (t1_id) VALUES (1);
  -- msg: CREATE TABLE 1
  -- msg: CREATE TABLE 1
  -- error 23503: violates foreign key constraint: FOREIGN KEY (T1_ID) REFERENCES ":memory:".PUBLIC.T1 (ID) on ":memory:".PUBLIC.T2

``23505`` violates unique constraint
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A row with the same ``PRIMARY KEY``, or the same values for the columns of a
``UNIQUE`` constraint or a ``UNIQUE`` index (see :doc:`create-index`), already
exists.

**Examples**

.. code-block:: sql

  CREATE TABLE t1 (id INT, PRIMARY KEY (id));
  INSERT INTO t1 (id) VALUES (1);
  INSERT INTO t1 (id) VALUES (1);
  -- msg: CREATE TABLE 1
  -- msg: INSERT 1
  -- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T1

``23514`` violates check constraint
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A row does not satisfy a ``CHECK`` constraint of the table.

**Examples**

.. code-block:: sql

  CREATE TABLE t1 (price INT CHECK (price > 0));
  INSERT INTO t1 (price) VALUES (0);
  -- msg: CREATE TABLE 1
  -- error 23514: violates check constraint: CHECK (PRICE > 0) on ":memory:".PUBLIC.T1

Class ``24``: Invalid Cursor State
----------------------------------

A cursor is not in the right state for the statement that uses it.

``24000`` invalid cursor state
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``24000`` occurs if a cursor is not in the correct state for the statement
(see :doc:`cursors`). Examples are a ``FETCH`` of a cursor that is not open,
or a ``DELETE ... WHERE CURRENT OF`` a cursor that is not on a row.

**Examples**

.. code-block:: sql

  CREATE TABLE products (x INT);
  DECLARE c CURSOR FOR SELECT * FROM products;
  FETCH c;
  -- msg: CREATE TABLE 1
  -- msg: DECLARE CURSOR
  -- error 24000: invalid cursor state: cursor C is not open

Class ``25``: Invalid Transaction State
---------------------------------------

The statement cannot be run in the current state of the transaction.

``25001`` invalid transaction state: active sql transaction
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``25001`` is caused by a transaction state transition that is not legal on an
already active transaction.

**Examples**

.. code-block:: sql

   START TRANSACTION;
   START TRANSACTION;
   -- msg: START TRANSACTION
   -- error 25001: invalid transaction state: active sql transaction

``25002`` invalid transaction state: branch transaction already active
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``SET LOCAL TRANSACTION`` (see :doc:`set-transaction`) cannot be used once the
transaction has started on the current connection.

``25003`` invalid transaction state: inappropriate access mode for branch transaction
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``SET LOCAL TRANSACTION READ WRITE`` cannot be used when the transaction is
``READ ONLY``.

``25004`` invalid transaction state: inappropriate isolation level for branch transaction
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``SET LOCAL TRANSACTION`` cannot set an isolation level that is less strict than
the isolation level of the transaction, such as ``READ COMMITTED`` when it is
``SERIALIZABLE``.

``25005`` invalid transaction state: no active sql transaction for branch transaction
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``SET LOCAL TRANSACTION`` sets the characteristics of the part of a
transaction on a different connection. Thus, you can use it only when the
transaction is active on a different connection (see :doc:`set-transaction`).

``25006`` read-only sql transaction
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``25006`` occurs for a statement that changes the database in a ``READ ONLY``
transaction (see :doc:`set-transaction`).

It also occurs for a statement that changes a database file, if a newer
version of vsql changed the file. This version cannot safely change it. You can still read the file. See *Compatibility* in
:doc:`file-format`.

**Examples**

.. code-block:: sql

   CREATE TABLE t (x INT);
   START TRANSACTION READ ONLY;
   INSERT INTO t (x) VALUES (1);
   -- msg: CREATE TABLE 1
   -- msg: START TRANSACTION
   -- error 25006: read-only sql transaction: cannot execute INSERT

``25008`` held cursor requires same isolation level
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``25008`` is returned when :doc:`set-transaction` or :doc:`start-transaction`
sets a different isolation level while a holdable cursor is still open from the
previous transaction.

Class ``27``: Triggered Data Change Violation
---------------------------------------------

The changes made by referential actions would conflict with each other.

``27000`` triggered data change violation
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``27000`` occurs when the referential actions (such as ``ON DELETE SET
NULL``) of a statement change a column of a row to two different values. It
also occurs when they change and delete the same row. See :doc:`create-table`.

Class ``28``: Invalid Authorization Specification
-------------------------------------------------

The user given for a connection is not valid.

``28000`` invalid authorization specification
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``28000`` is returned when the ``USER`` of :doc:`connect` is not an
identifier.

Class ``2B``: Dependent Privilege Descriptors Still Exist
---------------------------------------------------------

An object cannot be dropped because other objects still depend on it. vsql
uses the PostgreSQL code ``2BP01`` for this.

``2BP01`` dependent objects still exist
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``2BP01`` occurs when a statement without ``CASCADE`` tries to drop one of these:

- A schema that still has objects in it.
- A table or constraint that a ``FOREIGN KEY`` references.
- A column that is in an index.
- A character set or translation that is in use (see
  :doc:`drop-character-set` and :doc:`drop-translation`).
- A collation that a view or a ``CHECK`` constraint uses (see
  :doc:`drop-collation`).

Class ``2C``: Invalid Character Set Name
----------------------------------------

The name of a character set is not valid.

``2C000`` invalid character set name
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

.. list-table::
  :header-rows: 1

  * - Statement
    - Returns ``2C000`` for

  * - :doc:`set-names`
    - A name other than ``UTF8``.

  * - A ``CHARACTER SET`` clause (of a data type, the default character set of
      a schema, a module or a host variable), or the introducer of a literal
      (``_UTF8'abc'``)
    - A name that is not ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT``,
      ``SQL_IDENTIFIER``, or a character set from ``CREATE CHARACTER SET``.

  * - :doc:`create-collation`, and the ``FOR`` of :doc:`set-collation`
    - A name that is not ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` or
      ``SQL_IDENTIFIER``.

  * - :doc:`drop-character-set`
    - The character set of ``SET NAMES``.

Class ``2H``: Invalid Collation Name
------------------------------------

The name of a collation is not valid.

``2H000`` invalid collation name
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``2H000`` is returned by :doc:`set-collation` when the value is not the name
of a collation.

Class ``2E``: Invalid Connection Name
-------------------------------------

The name of a connection is not valid.

``2E000`` invalid connection name
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``2E000`` is returned when the name of a connection in :doc:`connect` is not
an identifier.

Class ``34``: Invalid Cursor Name
---------------------------------

A cursor name does not refer to a cursor that can be used for the statement.

``34000`` invalid cursor name
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``34000`` occurs if there is no declared cursor with the name. It also occurs
if a positioned ``DELETE`` or ``UPDATE`` uses a cursor that is not updatable
(see :doc:`cursors`).

**Examples**

.. code-block:: sql

  OPEN c;
  -- error 34000: invalid cursor name: cursor C does not exist

Class ``35``: Invalid Condition Number
--------------------------------------

The number of diagnostic conditions is not valid.

``35000`` invalid condition number
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``35000`` occurs when the ``DIAGNOSTICS SIZE`` of :doc:`set-transaction` or
:doc:`start-transaction` is less than 1. It also occurs when the condition
number of a diagnostics function (see :doc:`functions-diagnostics`) is less
than 1.

Class ``3B``: Savepoint Exception
---------------------------------

A savepoint could not be used.

``3B001`` savepoint exception: invalid specification
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``3B001`` is returned when :doc:`release-savepoint` or ``ROLLBACK TO SAVEPOINT``
(see :doc:`rollback`) uses the name of a savepoint that does not exist in the
current transaction.

Class ``3D``: Invalid Catalog Name
----------------------------------

A catalog name does not refer to a catalog of the connection.

``3D000`` invalid catalog name
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``3D000`` occurs if the catalog does not exist or is otherwise invalid.

**Examples**

.. code-block:: sql

  SET CATALOG 'nope';
  -- error 3D000: invalid catalog name: nope

Class ``3F``: Invalid Schema Name
---------------------------------

A schema name does not refer to a schema that exists.

``3F000`` invalid schema name
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``3F000`` occurs if the schema does not exist or is otherwise invalid.

**Examples**

.. code-block:: sql

  SET SCHEMA 'NOPE';
  -- error 3F000: invalid schema name: NOPE

Class ``40``: Transaction Rollback
----------------------------------

The whole transaction was rolled back, so nothing that it changed was kept.
The only exception is when the rollback also fails (see ``40V01``).

``40001`` serialization failure
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``40001`` occurs if concurrent transactions try to change (or delete) the same
row. If vsql permitted this, the data would not be consistent. In some
conditions, this can also be a deadlock. But vsql always prevents the deadlock,
because it rolls back the transaction that gets this error.

It also occurs when:

- A ``SERIALIZABLE`` transaction (also a statement on its own) waited too long
  for the transaction of a different connection to finish.
- A ``READ COMMITTED`` or ``REPEATABLE READ`` transaction commits changes
  while a different connection has a ``SERIALIZABLE`` transaction.
- A ``REPEATABLE READ`` transaction changes something that a different
  transaction changed after it started. See *Isolation Levels* in :doc:`transactions`.

A client that receives this error should retry the transaction. See
:doc:`transactions`.

``40002`` integrity constraint violation
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A deferred constraint (see :ref:`create-table:Deferrable Constraints`)
is not satisfied at the ``COMMIT``. The whole transaction is rolled back.

**Examples**

.. code-block:: sql

  CREATE TABLE t (x INT UNIQUE INITIALLY DEFERRED);
  INSERT INTO t (x) VALUES (1);
  START TRANSACTION;
  INSERT INTO t (x) VALUES (1);
  COMMIT;
  -- error 40002: integrity constraint violation: violates unique constraint: UNIQUE (X) on ":memory:".PUBLIC.T

``40V01`` transaction rollback
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

An error other than a constraint that is not satisfied (such as an I/O error)
prevented a ``COMMIT``. The whole transaction is rolled back, and the message
has the original error.

If vsql also cannot roll it back, the error is the one that prevented the
rollback. The message says that the transaction is still active. You can try
the ``COMMIT`` again.

Class ``42``: Syntax Error or Access Rule Violation
---------------------------------------------------

The statement is not valid SQL, refers to something that does not exist, or
is not permitted. vsql finds most of these errors before the statement runs.
The codes that end in ``P`` and a number are the same as PostgreSQL, because
the standard has no code for them.

``42501`` insufficient privilege
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

You cannot change the ``INFORMATION_SCHEMA`` (see :doc:`information-schema`),
or a file of ``-fs-read-only``. You cannot read a file of ``-fs-write-only``
(see :doc:`functions-file`).

**Examples**

.. code-block:: sql

  CREATE TABLE information_schema.foo (x INT);
  -- error 42501: insufficient privilege: INFORMATION_SCHEMA is read-only

``42601`` syntax error
^^^^^^^^^^^^^^^^^^^^^^

When vsql cannot parse a statement, the error tells which token was not
expected. It also gives its location (the line and column, which start at 1)
and the text near it on that line. It also shows the expected tokens, if there
are only a few (see :ref:`contributing:Syntax Errors`).

For some frequent mistakes, a hint follows the error. Examples are a reserved
word as a name (see :doc:`keywords`), a missing or extra comma, or the syntax
of a different database (such as ``AUTO_INCREMENT``, ``SERIAL`` or
``SELECT TOP``).

**Examples**

.. code-block:: sql

  TABLE;
  -- error 42601: syntax error: unexpected end of statement at line 1, column 6 near "TABLE"

  CREATE TABLE t (a INT NOT NULL DEFAULT 3);
  -- error 42601: syntax error: unexpected DEFAULT at line 1, column 32 near "INT NOT NULL DEFAULT 3"; hint: the DEFAULT of a column must be before its constraints, such as x INTEGER DEFAULT 0 NOT NULL (see https://vsql.readthedocs.io/en/latest/create-table.html#defaults)

  CREATE TABLE foo (b BOOLEAN);
  INSERT INTO foo (b) VALUES (123, 456);
  -- msg: CREATE TABLE 1
  -- error 42601: syntax error: INSERT has more values than columns

  CREATE TABLE ABS (x INT);
  -- error 42601: syntax error: unexpected ABS at line 1, column 14 near "CREATE TABLE ABS ("; hint: ABS is a reserved word, so it must be quoted to be used as a name, such as "ABS" (see https://vsql.readthedocs.io/en/latest/keywords.html)

``42602`` invalid name
^^^^^^^^^^^^^^^^^^^^^^

An identifier given to the API, such as the name in the prototype of a custom
function, cannot be parsed.

``42702`` ambiguous column
^^^^^^^^^^^^^^^^^^^^^^^^^^

A column name without a table is in more than one table of the ``FROM`` clause.

**Examples**

.. code-block:: sql

  CREATE TABLE a (id INT);
  CREATE TABLE b (id INT);
  SELECT id FROM a JOIN b ON TRUE;
  -- msg: CREATE TABLE 1
  -- msg: CREATE TABLE 1
  -- error 42702: ambiguous column: ID

``42703`` column does not exist
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE TABLE foo (b BOOLEAN);
  INSERT INTO foo (c) VALUES (true);
  -- msg: CREATE TABLE 1
  -- error 42703: no such column: C

``42704`` object does not exist
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE TABLE t (a INT);
  ALTER TABLE t DROP CONSTRAINT foo;
  -- msg: CREATE TABLE 1
  -- error 42704: no such constraint: FOO on ":memory:".PUBLIC.T

``42710`` object already exists
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE TABLE t (a INT CONSTRAINT foo CHECK (a > 0));
  CREATE TABLE u (a INT CONSTRAINT foo UNIQUE);
  -- msg: CREATE TABLE 1
  -- error 42710: duplicate constraint: FOO

``42723`` function already exists
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A function with the same name and argument types has already been registered,
see :ref:`language-v:Custom Functions`. It also occurs if a schema already has a
function or a procedure with the name (see :doc:`create-function` and
:doc:`create-procedure`).

``42803`` grouping error
^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE TABLE t (a INT, b INT);
  SELECT b, COUNT(*) FROM t GROUP BY a;
  -- msg: CREATE TABLE 1
  -- error 42803: column B must be in the GROUP BY clause or used in an aggregate function

``42804`` data type mismatch
^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  VALUES 1, 'a';
  -- error 42804: data type mismatch in row 2, column 1 of VALUES: expected INTEGER but got CHARACTER(1)

``42830`` invalid foreign key
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The columns that a ``FOREIGN KEY`` references are not the ``PRIMARY KEY`` or a
``UNIQUE`` constraint of the referenced table. Or the number of columns is
different.

**Examples**

.. code-block:: sql

  CREATE TABLE t1 (id INT);
  CREATE TABLE t2 (t1_id INT REFERENCES t1);
  -- msg: CREATE TABLE 1
  -- error 42830: invalid foreign key: ":memory:".PUBLIC.T1 has no PRIMARY KEY

``42846`` cannot coerce
^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  VALUES CAST(123 AS BOOLEAN);
  -- error 42846: cannot coerce INTEGER to BOOLEAN

  CREATE TABLE foo (b BOOLEAN);
  INSERT INTO foo (b) VALUES (123);
  -- msg: CREATE TABLE 1
  -- error 42846: cannot coerce INTEGER to BOOLEAN

  VALUES CAST(DATE '2020-01-01' AS INT);
  -- error 42846: cannot coerce DATE to INTEGER

``42883`` function does not exist
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

There is no function or operator with that name for the types of its arguments.
It also occurs for a procedure that does not exist (see :doc:`call`).

**Examples**

.. code-block:: sql

  VALUES ABS('hello');
  -- error 42883: function does not exist: ABS(CHARACTER(5))

  VALUES 123 || 'bar';
  -- error 42883: operator does not exist: INTEGER || CHARACTER

``428C9`` generated always
^^^^^^^^^^^^^^^^^^^^^^^^^^

A generated column, or an identity column that is ``GENERATED ALWAYS``, can only
be assigned ``DEFAULT``, see :doc:`create-table`.

**Examples**

.. code-block:: sql

  CREATE TABLE foo (id INTEGER GENERATED ALWAYS AS IDENTITY, x INTEGER);
  INSERT INTO foo (id, x) VALUES (5, 1);
  -- msg: CREATE TABLE 1
  -- error 428C9: cannot assign a value other than DEFAULT to column ID, which is GENERATED ALWAYS

``42P01`` table does not exist
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  DELETE FROM foo;
  -- error 42P01: no such table: ":memory:".PUBLIC.FOO

``42P02`` parameter does not exist
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A statement of a program (such as ``Connection.query`` in V) has a dynamic
parameter (``?``) that has no value (see :doc:`prepared-statements`). In
:doc:`cli`, a statement cannot have a dynamic parameter (``42601``).

**Examples**

.. code-block:: sql

  CREATE TABLE t1 (x FLOAT);
  INSERT INTO t1 (x) VALUES (?);
  -- msg: CREATE TABLE 1
  -- error 42P02: parameter does not exist: ?1

``42P03`` duplicate cursor
^^^^^^^^^^^^^^^^^^^^^^^^^^

A cursor has already been declared with the name (see :doc:`declare-cursor`).

**Examples**

.. code-block:: sql

  CREATE TABLE products (x INT);
  DECLARE c CURSOR FOR SELECT * FROM products;
  DECLARE c CURSOR FOR SELECT * FROM products;
  -- msg: CREATE TABLE 1
  -- msg: DECLARE CURSOR
  -- error 42P03: duplicate cursor: C

``42P04`` catalog already exists
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``add_catalog()`` was called with the name of a catalog that already exists on
the connection.

``42P06`` schema already exists
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE SCHEMA foo;
  CREATE SCHEMA foo;
  -- msg: CREATE SCHEMA 1
  -- error 42P06: duplicate schema: FOO

``42P07`` table or sequence already exists
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE TABLE foo (x FLOAT);
  CREATE TABLE foo (baz CHARACTER VARYING(10));
  -- msg: CREATE TABLE 1
  -- error 42P07: duplicate table: ":memory:".PUBLIC.FOO

  CREATE SEQUENCE seq1;
  CREATE SEQUENCE seq1;
  -- msg: CREATE SEQUENCE 1
  -- error 42P07: duplicate sequence: ":memory:".PUBLIC.SEQ1

``42P10`` invalid column reference
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**Examples**

.. code-block:: sql

  CREATE TABLE t (a INT, b INT);
  SELECT DISTINCT a FROM t ORDER BY b;
  -- msg: CREATE TABLE 1
  -- error 42P10: column B must be in the select list to be used in ORDER BY with SELECT DISTINCT

Class ``44``: With Check Option Violation
-----------------------------------------

``44000`` with check option violation
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

An ``INSERT`` or ``UPDATE`` through a view ``WITH CHECK OPTION`` made a row that
cannot be seen through the view (see :doc:`create-view`). The view is the table
of the condition (for ``GET DIAGNOSTICS``).

**Examples**

.. code-block:: sql

  CREATE TABLE t (x INT);
  CREATE VIEW v AS SELECT * FROM t WHERE x > 0 WITH CHECK OPTION;
  INSERT INTO v VALUES (-1);
  -- msg: CREATE TABLE 1
  -- msg: CREATE VIEW 1
  -- error 44000: with check option violation: ":memory:".PUBLIC.V

Class ``45``: Unhandled User-Defined Exception
----------------------------------------------

An error that was raised on purpose by the SQL itself.

``45000`` unhandled user-defined exception
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``45000`` is returned by :ref:`ERROR <functions-utility:ERROR>`, with its
message.

**Examples**

.. code-block:: sql

  VALUES ERROR('something went wrong');
  -- error 45000: something went wrong

Class ``54``: Program Limit Exceeded
------------------------------------

The statement went beyond a limit of vsql (see :doc:`limitations`). This
class, and the classes after it, are not in the SQL standard. They are the same as
PostgreSQL.

``54000`` program limit exceeded
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

A table has more than 1600 columns:

.. code-block:: sql

  CREATE TABLE t (c1 INT, c2 INT, ..., c1601 INT);
  -- error 54000: table PUBLIC.T has 1601 columns, but the maximum is 1600

The name of a schema or sequence is part of the key of an object in the file,
so it must fit in a page. This can only happen with a small page size. So are
the values of the columns of an index (see :doc:`create-index`), which must fit
in half a page.

``ConnectionOptions.page_size`` must be more than 16 and at most 65535 bytes
when a database is created.

JSON text cannot have arrays and objects that are nested more than 1000 deep:

.. code-block:: sql

  VALUES JSON(REPEAT('[', 1001) || REPEAT(']', 1001));
  -- error 54000: JSON text is nested deeper than 1000 arrays and objects

Class ``55``: Object Not In Prerequisite State
----------------------------------------------

An object was not in a state that lets the statement run.

``55000`` object not in prerequisite state
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``CURRVAL`` or ``LASTVAL`` was called before this session took a value from the
sequence (see :doc:`functions-session`):

.. code-block:: sql

  CREATE SEQUENCE seq1;
  VALUES CURRVAL('seq1');
  -- msg: CREATE SEQUENCE 1
  -- error 55000: currval of sequence ":memory:".PUBLIC.SEQ1 is not yet defined in this session

``55P03`` lock not available
^^^^^^^^^^^^^^^^^^^^^^^^^^^^

``CREATE INDEX`` waited for ``create_index_timeout`` (60 seconds by default)
for other transactions with changes to the table to finish (see
:doc:`create-index`). Nothing was changed, so it can be tried again.

Class ``57``: Operator Intervention
-----------------------------------

``57014`` query canceled
^^^^^^^^^^^^^^^^^^^^^^^^

The statement was stopped by ``Connection.cancel()`` from another thread. Like
any other exception, the statement has no effect, and the transaction it is in
continues. libvsql raises ``HY008`` (operation canceled) instead, see
``SQLCancel``.

Class ``58``: System Error
--------------------------

An error outside of vsql, such as from the operating system.

``58030`` io error
^^^^^^^^^^^^^^^^^^

Opening, locking, reading or writing a file (including the write-ahead log)
failed. The message has the reason from the operating system. The statement has
no effect, except for a change that a file function already made (see
:doc:`functions-file`).

``58P01`` undefined file
^^^^^^^^^^^^^^^^^^^^^^^^

A file function used a path that does not exist, or that is not permitted (see
:doc:`functions-file`).

**Examples**

.. code-block:: sql

  VALUES READ_FILE('/a.txt');
  -- error 58P01: file does not exist: /a.txt

Class ``XX``: Internal Error
----------------------------

vsql found a problem with itself or with the database file.

``XX000`` internal error
^^^^^^^^^^^^^^^^^^^^^^^^

Something that should never happen, which is a bug in vsql. Please
`report it <https://github.com/elliotchance/vsql/issues>`_.

``XX001`` data corrupted
^^^^^^^^^^^^^^^^^^^^^^^^

The file is not a vsql database, or something in it is not valid.
