.. vernacular: checked

JSON Functions
==============

.. contents::
   :local:
   :depth: 1

JSON functions make a ``JSON`` value from JSON text or from SQL values. They
also find items in a ``JSON`` with an SQL/JSON path, such as
``'lax $.items[0].price'``. See :doc:`json` for the ``JSON`` type and the
SQL/JSON paths.

Their arguments are not only values. Thus, they have the syntax of the SQL
standard, not the usual syntax of a function. The sequence of the members of
an object is implementation-dependent. Thus, ``JSON``, ``JSON_EXISTS``,
``JSON_QUERY``, ``JSON_SERIALIZE`` and ``JSON_VALUE`` are ``NOT DETERMINISTIC``.
A ``CHECK`` constraint or a generated column cannot use them. The constructors
(``JSON_ARRAY``, ``JSON_ARRAYAGG``, ``JSON_OBJECT``, ``JSON_OBJECTAGG`` and
``JSON_SCALAR``) are deterministic.

JSON
^^^^

.. code-block:: sql

   JSON(text CHARACTER VARYING [FORMAT JSON] [unique UNIQUE [KEYS]]) JSON
   JSON(text BINARY VARYING [FORMAT JSON [ENCODING encoding]] [unique UNIQUE [KEYS]]) JSON

   encoding: UTF8 | UTF16 | UTF32
   unique: WITH | WITHOUT

Parses JSON text (RFC 8259) into a ``JSON`` value. The text must be one JSON
value, with only white space around it. Otherwise, it is a ``22032`` error,
with the position of the first character that is not correct. ``JSON(NULL)`` is
``NULL``, but ``JSON('null')`` is the JSON ``null``. With ``WITH UNIQUE KEYS``,
an object with two members that have the same key is a ``22037`` error.

You cannot cast or assign a character string to a ``JSON``. Thus, use this
function to make a ``JSON`` from text. The text can also be a binary string in UTF8,
UTF16 or UTF32. See :doc:`json` for the encodings, numbers, strings and
limits.

**Examples**

.. code-block:: sql

  VALUES JSON(' [1, "two", {"three": 3}] ');
  -- COL1: [1,"two",{"three":3}]

  VALUES JSON('{"a": 1,}');
  -- error 22032: invalid JSON text: expected a string for the key at position 9

  VALUES JSON('{"a": 1, "a": 2}' WITH UNIQUE KEYS);
  -- error 22037: non-unique keys in a JSON object: a

**Compatibility**

- **SQL standard:** T801 (JSON data type). An explicit ``FORMAT JSON`` is T851,
  and ``WITH`` or ``WITHOUT UNIQUE KEYS`` is T802.
- **Other databases:**

  - PostgreSQL: ``'...'::jsonb`` (``JSON()`` since PostgreSQL 16).
  - MySQL: ``CAST('...' AS JSON)``.
  - SQLite: ``json('...')`` or ``jsonb('...')``.
  - SQL Server: ``JSON`` is only text in an ``NVARCHAR`` (``ISJSON`` checks
    it). SQL Server 2025 has a ``json`` type.
  - Oracle: ``JSON('...')`` (Oracle 21c).

JSON_ARRAY
^^^^^^^^^^

.. code-block:: sql

   JSON_ARRAY([value [FORMAT JSON [ENCODING encoding]], ... [null ON NULL]] [RETURNING type [FORMAT JSON [ENCODING encoding]]]) type
   JSON_ARRAY(query [FORMAT JSON [ENCODING encoding]] [null ON NULL] [RETURNING type [FORMAT JSON [ENCODING encoding]]]) type

   null: NULL | ABSENT
   type: JSON, a character string type or a binary string type
   encoding: UTF8 | UTF16 | UTF32

Makes a JSON array of the values, in sequence. vsql removes a ``NULL``, but
not with ``NULL ON NULL``. In place of the values, you can use a query with one
column. Then, its rows are the elements.

A character string, number or ``BOOLEAN`` is a string, number or boolean. A
``JSON`` is its own value. With ``FORMAT JSON``, a character string or a binary
string is JSON text, which vsql parses. vsql casts other values to a character
string.

If a value is a ``JSON``, the result is a ``JSON``. Otherwise, it is the JSON
text in a ``CHARACTER VARYING(10485760)``, or the ``RETURNING`` type. A binary
string result is the JSON text in an encoding. See :doc:`json`.

**Examples**

.. code-block:: sql

  VALUES JSON_ARRAY(1, 'two', TRUE, CAST(NULL AS INT));
  -- COL1: [1,"two",true]

  VALUES JSON_ARRAY('{"a": 1}' FORMAT JSON, CAST(NULL AS INT) NULL ON NULL RETURNING JSON);
  -- COL1: [{"a":1},null]

**Compatibility**

- **SQL standard:** T811 (Basic SQL/JSON constructor functions). A string
  result or ``FORMAT JSON`` of a string is T803, and an explicit
  ``FORMAT JSON`` of a ``JSON`` is T851.
- **Other databases:**

  - PostgreSQL: ``JSON_ARRAY`` (PostgreSQL 16), ``json_build_array``.
  - MySQL: ``JSON_ARRAY``, which keeps ``NULL`` as ``null``.
  - SQLite: ``json_array``, which keeps ``NULL`` as ``null``.
  - SQL Server: ``JSON_ARRAY`` (SQL Server 2022).
  - Oracle: ``JSON_ARRAY``.

JSON_ARRAYAGG
^^^^^^^^^^^^^

.. code-block:: sql

   JSON_ARRAYAGG(value [FORMAT JSON [ENCODING encoding]] [ORDER BY sort, ...] [null ON NULL] [RETURNING type [FORMAT JSON [ENCODING encoding]]]) [FILTER (WHERE condition)] type

   sort: expr [ASC | DESC] [NULLS FIRST | NULLS LAST]
   null: NULL | ABSENT
   type: JSON, a character string type or a binary string type
   encoding: UTF8 | UTF16 | UTF32

An aggregate function that makes a JSON array of the values of a group. The
sequence of the elements is the sequence of the ``ORDER BY``, or the sequence
of the rows without it. vsql removes a ``NULL``, but not with ``NULL ON NULL``.
With no rows, the result is ``NULL``.

The values and the result are the same as for ``JSON_ARRAY``. See
:doc:`json`.

**Examples**

.. code-block:: sql

  CREATE TABLE t (x INT);
  INSERT INTO t VALUES (1), (NULL), (3);
  SELECT JSON_ARRAYAGG(x), JSON_ARRAYAGG(x ORDER BY x DESC NULL ON NULL) FROM t;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 3
  -- COL1: [1,3] COL2: [3,1,null]

**Compatibility**

- **SQL standard:** T811 (Basic SQL/JSON constructor functions). ``ORDER BY``
  is T813.
- **Other databases:**

  - PostgreSQL: ``JSON_ARRAYAGG`` (PostgreSQL 16), ``json_agg``.
  - MySQL: ``JSON_ARRAYAGG``, which keeps ``NULL`` as ``null``.
  - SQLite: ``json_group_array``, which keeps ``NULL`` as ``null``.
  - SQL Server: ``JSON_ARRAYAGG`` (SQL Server 2025).
  - Oracle: ``JSON_ARRAYAGG``.

JSON_EXISTS
^^^^^^^^^^^

.. code-block:: sql

   JSON_EXISTS(context JSON or a string [FORMAT JSON [ENCODING encoding]], path [PASSING value [FORMAT JSON [ENCODING encoding]] AS name, ...]) BOOLEAN
   JSON_EXISTS(context, path ... { TRUE | FALSE | UNKNOWN | ERROR } ON ERROR) BOOLEAN

``TRUE`` if the SQL/JSON path finds at least one item in the ``JSON``, and
``FALSE`` if it finds none. It is ``UNKNOWN`` if the ``JSON`` is ``NULL``.

An error of the path (such as ``'lax $ * 2'`` of a string) is ``FALSE``, unless
``ON ERROR`` is ``TRUE``, ``FALSE``, ``UNKNOWN`` or ``ERROR``. The path must be
a character string literal, and ``PASSING`` gives the values of its variables.
See :doc:`json` for the paths.

**Examples**

.. code-block:: sql

  VALUES JSON_EXISTS(JSON('{"a": [1]}'), 'lax $.a[0]');
  -- COL1: TRUE

  VALUES JSON_EXISTS(JSON('"a"'), 'lax $ * 2' ERROR ON ERROR);
  -- error 22038: singleton SQL/JSON item required

**Compatibility**

- **SQL standard:** T821 (Basic SQL/JSON query operators). ``PASSING`` is T823,
  ``ON ERROR`` is T825, JSON text is T803 and an explicit ``FORMAT JSON`` of a
  ``JSON`` is T851.
- **Other databases:**

  - PostgreSQL: ``JSON_EXISTS`` (PostgreSQL 17).
  - MySQL: ``JSON_CONTAINS_PATH(j, 'one', path)``.
  - SQLite: ``json_type(j, path) IS NOT NULL``.
  - SQL Server: ``JSON_PATH_EXISTS`` (SQL Server 2022).
  - Oracle: ``JSON_EXISTS``.

JSON_OBJECT
^^^^^^^^^^^

.. code-block:: sql

   JSON_OBJECT([member, ... [null ON NULL] [unique UNIQUE [KEYS]]] [RETURNING type [FORMAT JSON [ENCODING encoding]]]) type

   member: [KEY] key VALUE value [FORMAT JSON [ENCODING encoding]]
         | key : value [FORMAT JSON [ENCODING encoding]]
   null: NULL | ABSENT
   unique: WITH | WITHOUT
   type: JSON, a character string type or a binary string type
   encoding: UTF8 | UTF16 | UTF32

Makes a JSON object of the members, in sequence. Each member is a key, which is
a character string, and a value, after ``VALUE`` or ``:``. A ``NULL`` key is a
``22004`` error. vsql keeps a member with a ``NULL`` value, but not with
``ABSENT ON NULL``. With ``WITH UNIQUE KEYS``, two members with the same key
are a ``22030`` error.

The values and the result are the same as for ``JSON_ARRAY``. See
:doc:`json`.

**Examples**

.. code-block:: sql

  VALUES JSON_OBJECT('a' VALUE 1, 'b' VALUE JSON_ARRAY('x'), 'c' VALUE CAST(NULL AS INT));
  -- COL1: {"a":1,"b":["x"],"c":null}

  VALUES JSON_OBJECT(KEY 'a' VALUE CAST(NULL AS INT) ABSENT ON NULL RETURNING JSON);
  -- COL1: {}

  VALUES JSON_OBJECT('a' : 1);
  -- COL1: {"a":1}

**Compatibility**

- **SQL standard:** T811 (Basic SQL/JSON constructor functions). ``:`` is T814,
  and ``WITH`` or ``WITHOUT UNIQUE KEYS`` is T830. A string result or ``FORMAT
  JSON`` of a string is T803, and an explicit ``FORMAT JSON`` of a ``JSON`` is
  T851.
- **Other databases:**

  - PostgreSQL: ``JSON_OBJECT`` (PostgreSQL 16), ``json_build_object``.
  - MySQL: ``JSON_OBJECT(key, value, ...)``.
  - SQLite: ``json_object(key, value, ...)``.
  - SQL Server: ``JSON_OBJECT`` (SQL Server 2022).
  - Oracle: ``JSON_OBJECT``.

JSON_OBJECTAGG
^^^^^^^^^^^^^^

.. code-block:: sql

   JSON_OBJECTAGG(member [null ON NULL] [unique UNIQUE [KEYS]] [RETURNING type [FORMAT JSON [ENCODING encoding]]]) [FILTER (WHERE condition)] type

   member: [KEY] key VALUE value [FORMAT JSON [ENCODING encoding]]
         | key : value [FORMAT JSON [ENCODING encoding]]
   null: NULL | ABSENT
   unique: WITH | WITHOUT
   type: JSON, a character string type or a binary string type
   encoding: UTF8 | UTF16 | UTF32

An aggregate function that makes a JSON object with a member for each row of a
group. The sequence of the members is the sequence of the rows. A ``NULL`` key
is a ``22004`` error. vsql keeps a member with a ``NULL`` value, but not with
``ABSENT ON NULL``. With ``WITH UNIQUE KEYS``, two rows with the same key are a
``22030`` error. With no rows, the result is ``NULL``.

The member, the values and the result are the same as for ``JSON_OBJECT``. See
:doc:`json`.

**Examples**

.. code-block:: sql

  CREATE TABLE t (k VARCHAR(10), x INT);
  INSERT INTO t VALUES ('a', 1), ('b', NULL);
  SELECT JSON_OBJECTAGG(k VALUE x), JSON_OBJECTAGG(k : x ABSENT ON NULL) FROM t;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- COL1: {"a":1,"b":null} COL2: {"a":1}

**Compatibility**

- **SQL standard:** T812 (SQL/JSON: JSON_OBJECTAGG). ``:`` is T814, and
  ``WITH`` or ``WITHOUT UNIQUE KEYS`` is T830.
- **Other databases:**

  - PostgreSQL: ``JSON_OBJECTAGG`` (PostgreSQL 16), ``json_object_agg``.
  - MySQL: ``JSON_OBJECTAGG(key, value)``.
  - SQLite: ``json_group_object(key, value)``.
  - SQL Server: ``JSON_OBJECTAGG`` (SQL Server 2025).
  - Oracle: ``JSON_OBJECTAGG``.

JSON_QUERY
^^^^^^^^^^

.. code-block:: sql

   JSON_QUERY(context JSON [FORMAT JSON], path [PASSING value [FORMAT JSON [ENCODING encoding]] AS name, ...]) JSON
   JSON_QUERY(context string [FORMAT JSON [ENCODING encoding]], path ...) CHARACTER VARYING(10485760)
   JSON_QUERY(context, path ... RETURNING type [FORMAT JSON [ENCODING encoding]] [wrapper WRAPPER] [quotes QUOTES [ON SCALAR STRING]] [behavior ON EMPTY] [behavior ON ERROR]) type

   type: JSON, a character string type or a binary string type
   encoding: UTF8 | UTF16 | UTF32
   quotes: KEEP | OMIT

   wrapper: WITHOUT [ARRAY] | WITH [CONDITIONAL | UNCONDITIONAL] [ARRAY]
   behavior: NULL | ERROR | EMPTY ARRAY | EMPTY OBJECT

The ``JSON`` value that the SQL/JSON path finds in the ``JSON``, which can also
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
gives the values of its variables. See :doc:`json` for the paths.

**Examples**

.. code-block:: sql

  VALUES JSON_QUERY(JSON('{"tags": ["a", "b"]}'), 'lax $.tags');
  -- COL1: ["a","b"]

  VALUES JSON_QUERY(JSON('{"items": [{"id": 1}, {"id": 2}]}'), 'lax $.items[*].id' WITH ARRAY WRAPPER);
  -- COL1: [1,2]

  VALUES JSON_QUERY(JSON('{}'), 'lax $.tags' EMPTY ARRAY ON EMPTY);
  -- COL1: []

  VALUES JSON_QUERY(JSON('"abc"'), 'lax $' RETURNING VARCHAR(20) OMIT QUOTES);
  -- COL1: abc

**Compatibility**

- **SQL standard:** T828 (JSON_QUERY). A wrapper is T829, ``PASSING`` is T823,
  ``ON EMPTY`` and ``ON ERROR`` are T825, JSON text is T803 and an explicit
  ``FORMAT JSON`` of a ``JSON`` is T851.
- **Other databases:**

  - PostgreSQL: ``JSON_QUERY`` (PostgreSQL 17).
  - MySQL: ``JSON_EXTRACT(j, path)`` or ``j -> path``.
  - SQLite: ``json_extract(j, path)`` or ``j -> path``.
  - SQL Server: ``JSON_QUERY``, without ``RETURNING`` or ``PASSING``.
  - Oracle: ``JSON_QUERY``.

JSON_SCALAR
^^^^^^^^^^^

.. code-block:: sql

   JSON_SCALAR(value) JSON

   value: a character string, number, BOOLEAN or datetime

Makes a ``JSON`` that is one scalar. A character string is a JSON string. vsql
does not parse it as JSON text (use ``JSON`` for that). A number keeps its
digits and its scale. A ``REAL``, a ``DOUBLE PRECISION`` or a number with an
exponent is approximate.

A datetime is an SQL/JSON datetime. It shows as a string with its ISO 8601
value, but it is a datetime in a path (in ``JSON_ARRAY``, it is a string). You
cannot serialize it as JSON text. ``JSON_SCALAR(NULL)`` is ``NULL``, not the
JSON ``null``.

**Examples**

.. code-block:: sql

  VALUES JSON_SCALAR('[1]');
  -- COL1: "[1]"

  VALUES JSON_SCALAR(1.50);
  -- COL1: 1.50

  VALUES JSON_SCALAR(DATE '2024-02-29');
  -- COL1: "2024-02-29"

  VALUES JSON_VALUE(JSON_SCALAR(DATE '2024-02-29'), 'lax $.type()');
  -- COL1: date

**Compatibility**

- **SQL standard:** T801 (JSON data type).
- **Other databases:**

  - PostgreSQL: ``JSON_SCALAR`` (PostgreSQL 16) or ``to_jsonb``.
  - MySQL: ``CAST(value AS JSON)`` for a number, or ``JSON_QUOTE`` for a
    string.
  - SQLite: ``json_quote``.
  - SQL Server: not supported.
  - Oracle: ``JSON_SCALAR`` (Oracle 21c).

JSON_SERIALIZE
^^^^^^^^^^^^^^

.. code-block:: sql

   JSON_SERIALIZE(value JSON) CHARACTER VARYING(10485760)
   JSON_SERIALIZE(value JSON RETURNING type [FORMAT JSON [ENCODING encoding]]) type

   type: a character string type or a binary string type
   encoding: UTF8 | UTF16 | UTF32

The JSON text of a ``JSON``, without white space. The members of an object
are in the sequence of the text that made them. ``RETURNING`` is the type of
the text. A binary string has the text in the ``ENCODING``, or UTF8 without one
(see :doc:`json`). Text that is longer than this type is a ``22001`` error.
``JSON_SERIALIZE(NULL)`` is ``NULL``, but the JSON ``null`` is the text
``null``.

The value must be a ``JSON``.

**Examples**

.. code-block:: sql

  VALUES JSON_SERIALIZE(JSON(' { "a" : [1, 1.50] } '));
  -- COL1: {"a":[1,1.50]}

  VALUES JSON_SERIALIZE(JSON('[1, 2, 3]') RETURNING VARCHAR(6));
  -- error 22001: string data right truncation for CHARACTER VARYING(6)

  VALUES JSON_SERIALIZE(JSON('[1]') RETURNING VARBINARY(10) FORMAT JSON ENCODING UTF16);
  -- COL1: 005B0031005D

**Compatibility**

- **SQL standard:** T801 (JSON data type). The result is JSON text, which is
  T803, and an explicit ``FORMAT JSON`` is T851.
- **Other databases:**

  - PostgreSQL: ``JSON_SERIALIZE`` (PostgreSQL 17) or ``j::text``.
  - MySQL: ``CAST(j AS CHAR)``.
  - SQLite: ``json(j)``.
  - SQL Server: a JSON is already text in an ``NVARCHAR``. SQL Server 2025
    casts its ``json`` type to ``NVARCHAR``.
  - Oracle: ``JSON_SERIALIZE`` (Oracle 19c).

JSON_TABLE
^^^^^^^^^^

.. code-block:: sql

   JSON_TABLE(context JSON or CHARACTER VARYING [FORMAT JSON], path [AS name] [PASSING value [FORMAT JSON] AS name, ...] COLUMNS (column, ...) [{ ERROR | EMPTY } ON ERROR]) TABLE (column, ...)

   column: name FOR ORDINALITY
         | name type [PATH path] [behavior ON EMPTY] [behavior ON ERROR]
         | name type FORMAT JSON [PATH path] [wrapper] [{ KEEP | OMIT } QUOTES] [behavior ON EMPTY] [behavior ON ERROR]
         | NESTED [PATH] path [AS name] COLUMNS (column, ...)

A table in ``FROM`` with a row for each item that the SQL/JSON path finds in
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
See :doc:`json` for the paths and the columns.

**Examples**

.. code-block:: sql

  SELECT *
  FROM JSON_TABLE(JSON('[{"sku": "a", "qty": 2}, {"sku": "b"}]'), 'lax $[*]'
         COLUMNS (n FOR ORDINALITY,
                  sku VARCHAR(10),
                  qty INT PATH 'lax $.qty' DEFAULT 1 ON EMPTY)) AS t;
  -- N: 1 SKU: a QTY: 2
  -- N: 2 SKU: b QTY: 1

  SELECT *
  FROM JSON_TABLE(JSON('[{"id": 1, "tags": ["a", "b"]}, {"id": 2, "tags": []}]'), 'lax $[*]'
         COLUMNS (id INT,
                  NESTED PATH 'lax $.tags[*]' COLUMNS (tag VARCHAR(10) PATH 'lax $'))) AS t;
  -- ID: 1 TAG: a
  -- ID: 1 TAG: b
  -- ID: 2 TAG: NULL

**Compatibility**

- **SQL standard:** T821 (Basic SQL/JSON query operators). ``PASSING`` is
  T823, and ``ON EMPTY`` and ``ON ERROR`` are T825. A ``DEFAULT`` that is not a
  literal is T826, and a wrapper is T829. JSON text is T803, and an explicit
  ``FORMAT JSON`` of a ``JSON`` is T851. vsql does not have more than one
  ``NESTED PATH`` in a ``COLUMNS`` (T827), or the ``PLAN`` clause (T824 and
  T838).
- **Other databases:**

  - PostgreSQL: ``JSON_TABLE`` (PostgreSQL 17), without ``PLAN``.
  - MySQL: ``JSON_TABLE`` (MySQL 8.0), without ``PASSING`` or path names.
  - SQLite: ``json_each(j, path)`` or ``json_tree(j, path)``.
  - SQL Server: ``OPENJSON(j, path) WITH (...)``.
  - Oracle: ``JSON_TABLE``.

JSON_VALUE
^^^^^^^^^^

.. code-block:: sql

   JSON_VALUE(context JSON or a string [FORMAT JSON [ENCODING encoding]], path [PASSING value [FORMAT JSON [ENCODING encoding]] AS name, ...]) CHARACTER VARYING(10485760)
   JSON_VALUE(context, path ... RETURNING type) type
   JSON_VALUE(context, path ... [behavior ON EMPTY] [behavior ON ERROR]) type

   behavior: NULL | ERROR | DEFAULT value

The SQL value of the one scalar (a string, number or boolean) that the SQL/JSON
path finds in the ``JSON``. Without ``RETURNING``, it is a
``CHARACTER VARYING(10485760)``. ``RETURNING`` can be a different character
string, number, ``BOOLEAN`` or datetime type, and vsql casts the scalar to it.
The JSON ``null`` is ``NULL``.

When the path finds nothing, the result is ``NULL``, but not when ``ON EMPTY``
is ``ERROR`` or ``DEFAULT`` with a value. When there is an error, the result is
``NULL``, but not when ``ON ERROR`` is ``ERROR`` or ``DEFAULT``. For example,
it is an error when the path finds more than one item, or an array. The path must be a character string
literal, and ``PASSING`` gives the values of its variables. See :doc:`json` for
the paths.

**Examples**

.. code-block:: sql

  VALUES JSON_VALUE(JSON('{"price": 9.99}'), 'lax $.price' RETURNING NUMERIC(10, 2));
  -- COL1: 9.99

  VALUES JSON_VALUE(JSON('{}'), 'lax $.a' DEFAULT 'none' ON EMPTY);
  -- COL1: none

  VALUES JSON_VALUE(JSON('[1, 2]'), 'lax $[*]' ERROR ON ERROR);
  -- error 22034: more than one SQL/JSON item

**Compatibility**

- **SQL standard:** T821 (Basic SQL/JSON query operators). ``PASSING`` is T823,
  and ``ON EMPTY`` and ``ON ERROR`` are T825. A ``DEFAULT`` that is not a
  literal is T826. JSON text is T803, and an explicit ``FORMAT JSON`` of a
  ``JSON`` is T851.
- **Other databases:**

  - PostgreSQL: ``JSON_VALUE`` (PostgreSQL 17).
  - MySQL: ``JSON_VALUE``, without ``PASSING`` (MySQL 8.0.21).
  - SQLite: ``json_extract(j, path)`` or ``j ->> path``.
  - SQL Server: ``JSON_VALUE``, without ``RETURNING`` or ``PASSING``.
  - Oracle: ``JSON_VALUE``.
