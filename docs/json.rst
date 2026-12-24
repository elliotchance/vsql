.. vernacular: checked

JSON
====

.. contents::

JSON Type
---------

A ``JSON`` column (or value) holds a JSON value: an object, an array, a string,
a number, ``true``, ``false`` or ``null``. It is the ``JSON`` type of SQL:2023
(Feature T801):

.. code-block:: sql

  CREATE TABLE events (id INT, payload JSON);
  -- msg: CREATE TABLE 1

  INSERT INTO events VALUES (1, JSON('{"type": "click", "at": [10, 20]}'));
  -- msg: INSERT 1

  SELECT * FROM events;
  -- ID: 1 PAYLOAD: {"type":"click","at":[10,20]}

A ``JSON`` value is shown as JSON text without any white space. The JSON
``null`` is a value, which is different from ``NULL``: a ``JSON`` column can be
``NULL``, or it can be the JSON ``null``.

A ``JSON`` is stored in a binary encoding (see :ref:`file-format:JSON Values`),
so it is not parsed again when it is read.

Parsing JSON Text
-----------------

``JSON(text)`` parses a character string into a ``JSON``. The text must be one
JSON value (RFC 8259), with only white space around it. Otherwise it is a
``22032`` error, with the position of the first character that is not valid:

.. code-block:: sql

  VALUES JSON(' [1, "two", {"three": 3}] ');
  -- COL1: [1,"two",{"three":3}]

  VALUES JSON('{"a": 1,}');
  -- error 22032: invalid JSON text: expected a string for the key at position 9

  VALUES JSON(CAST(NULL AS VARCHAR(10)));
  -- COL1: NULL

``JSON(NULL)`` is ``NULL``, but ``JSON('null')`` is the JSON ``null``.

A character string is not a ``JSON``, so it must be parsed with ``JSON``. It
cannot be stored in a ``JSON`` column, and it cannot be cast to a ``JSON``. A
``JSON`` can only be cast to a ``JSON``, and cannot be stored in any other kind
of column (see :doc:`type-conversion`).

``JSON_SERIALIZE`` does the opposite: it is the JSON text of a ``JSON``, as a
character string or a binary string (see `Binary Strings`_). ``RETURNING``
gives the type of the text:

.. code-block:: sql

  VALUES JSON_SERIALIZE(JSON(' [1, "two"] ') RETURNING VARCHAR(20));
  -- COL1: [1,"two"]

``JSON_SCALAR`` makes a ``JSON`` from one character string, number,
``BOOLEAN`` or datetime, without parsing it. So ``JSON_SCALAR('[1]')`` is the
JSON string ``"[1]"``, but ``JSON('[1]')`` is an array. A datetime is an
SQL/JSON datetime (see `SQL/JSON Paths`_), not a string as in the
constructors:

.. code-block:: sql

  VALUES JSON_VALUE(JSON_SCALAR(DATE '2024-02-29'), 'lax $.type()');
  -- COL1: date

IS JSON
^^^^^^^

``IS JSON`` is ``TRUE`` if a character string is valid JSON text, and ``FALSE``
if it is not (Feature T821). It is ``UNKNOWN`` for a ``NULL``. ``ARRAY``,
``OBJECT`` or ``SCALAR`` after it also checks the kind of the value (``VALUE``
is any kind, which is the default), and ``IS NOT JSON`` is the opposite:

.. code-block:: sql

  VALUES ('{"a": 1}' IS JSON, '{"a": 1,}' IS JSON, '[1, 2]' IS JSON OBJECT, '"a"' IS JSON SCALAR);
  -- COL1: TRUE COL2: FALSE COL3: FALSE COL4: TRUE

  VALUES '[1' IS NOT JSON;
  -- COL1: TRUE

It is ``FALSE`` for text that cannot be parsed for any reason, such as arrays
nested more than 1000 deep. A ``JSON`` is always ``TRUE``, unless it is
``NULL``. ``FORMAT JSON`` can be before ``IS``, which changes nothing.

``WITH UNIQUE KEYS`` at the end also checks that no object in the text (also a
nested object) has two members with the same key (Feature T822). Text with a
duplicate key is ``FALSE``, not an error. ``WITHOUT UNIQUE KEYS`` is the
default, and ``KEYS`` is optional:

.. code-block:: sql

  VALUES ('{"a": 1, "a": 2}' IS JSON, '{"a": 1, "a": 2}' IS JSON WITH UNIQUE KEYS, '[{"a": 1}, {"a": 2}]' IS JSON ARRAY WITH UNIQUE KEYS);
  -- COL1: TRUE COL2: FALSE COL3: TRUE

A ``JSON`` is not text, so vsql does not check its keys. It is always ``TRUE``
with ``WITH UNIQUE KEYS``, also if an object in it has the same key two
times.

Numbers
^^^^^^^

A number has the type of an SQL literal with the same characters (see
:doc:`numbers`):

- A number without an exponent is exact, and keeps all of its digits, so
  ``1.50`` stays ``1.50``.
- A number with an exponent (such as ``1e2``) is approximate (a
  ``DOUBLE PRECISION``), so it is always shown with an exponent. One that is too
  large for a ``DOUBLE PRECISION`` is a ``22003`` error.

.. code-block:: sql

  VALUES JSON('[12, 1.50, 123456789012345678901234567890, 1e2]');
  -- COL1: [12,1.50,123456789012345678901234567890,100.0e0]

Strings
^^^^^^^

A string is stored without its escapes, and is shown with only a quote, a
backslash and the control characters escaped. A ``\u`` escape outside of the
Basic Multilingual Plane must be a surrogate pair:

.. code-block:: sql

  VALUES JSON('"caf\u00e9 \ud83d\ude00 \/ \t"');
  -- COL1: "café 😀 / \t"

Objects
^^^^^^^

The members of an object stay in the order of the text. An object can have
more than one member with the same key, and they are all kept:

.. code-block:: sql

  VALUES JSON('{"b": 1, "a": 2, "b": 3}');
  -- COL1: {"b":1,"a":2,"b":3}

``WITH UNIQUE KEYS`` (Feature T802) makes two members with the same key a
``22037`` error, in any object of the text. ``KEYS`` is optional, and
``WITHOUT UNIQUE KEYS`` is the default:

.. code-block:: sql

  VALUES JSON('{"b": 1, "a": 2, "b": 3}' WITH UNIQUE KEYS);
  -- error 22037: non-unique keys in a JSON object: b

Limits
^^^^^^

Arrays and objects can be nested up to 1000 deep. Deeper text is a ``54000``
error. An exact number can have up to 1000 digits (not counting a 0 before
the point), like a ``NUMERIC``. More is a ``22003`` error.

JSON Text and SQL/JSON Values
-----------------------------

JSON text (RFC 8259) and a ``JSON`` value are not the same thing, which can be
confusing. RFC 8259 only describes text: which characters make a valid
document. The SQL standard has its own data model, the *SQL/JSON data model*,
and ``JSON(text)`` converts the text into it. A ``JSON`` value is an
*SQL/JSON item*, which is one of:

- An *SQL/JSON scalar*, which is an SQL value that is not ``NULL``: a character
  string, a number, a ``BOOLEAN`` or a datetime.
- The *SQL/JSON null*, which is a value. It is not the SQL ``NULL``.
- An *SQL/JSON array*, which is an ordered list of items.
- An *SQL/JSON object*, which is a collection of members. Each member is a key
  (a character string) and a value (an item).

Thus, every number, string and literal in the text becomes an SQL value, with
an SQL type. The rules of SQL apply to it, not only the rules of RFC 8259:

.. list-table::
  :header-rows: 1

  * - Topic
    - RFC 8259
    - SQL:2023 (and vsql)

  * - Numbers
    - A number is only text that matches the grammar. There is no type, no
      integer and no limit, though many programs read every number as a
      64-bit floating point number.
    - A number is the value of the SQL literal with the same characters (see
      `Numbers`_). ``1`` and ``1.50`` are exact, and keep their digits and
      scale. ``1e2`` is a ``DOUBLE PRECISION``. A number that no SQL type can
      hold is an error, such as ``1e309`` or an exact number with more than
      1000 digits.

  * - Integers
    - There are no integers.
    - There are no integers either: ``1`` is an exact number with a scale of
      0. vsql stores small exact numbers in less space, but that does not make
      them a different type.

  * - Strings
    - A string can have any escape, also ``\ud800`` without a pair, which
      is not a character.
    - A string is an SQL character string, so it must be characters. An
      unpaired surrogate is a ``22032`` error. A Unicode noncharacter (such
      as ``\uFFFF``) is a ``22029`` error.

  * - ``null``
    - One of three literals.
    - The SQL/JSON null, which is a value. A ``JSON`` column can be ``NULL``
      (no value) or the SQL/JSON null.

  * - Duplicate keys
    - The keys of an object should be unique, but what a program does with a
      duplicate is unpredictable.
    - Duplicate keys are permitted, and each implementation decides if it
      keeps them. vsql keeps all of them. ``WITH UNIQUE KEYS`` rejects them.

  * - Order of members
    - An object has no order.
    - An object still has no order, and the order of its members is up to the
      implementation. vsql keeps the order of the text.

  * - Datetimes
    - There are no datetimes, only strings.
    - A scalar can be a datetime, but only from SQL (such as ``JSON_SCALAR``
      of a datetime, or the item method ``datetime()``). A parse of text
      never makes one: ``"2024-01-01"`` is a string. JSON text cannot have
      one, so ``JSON_SERIALIZE`` of a datetime is a ``22032`` error.

  * - Limits
    - Each program can limit the size, depth and range of what it reads.
    - The limits are implementation-defined: 1000 nested arrays and objects,
      and the limits of the SQL types for numbers.

  * - Text that comes out
    - \-
    - A ``JSON`` is shown as new JSON text, which is not always the text it was
      parsed from:

      - White space is removed.
      - Escapes that are not necessary are removed.
      - An approximate number is shown in its own form (``1E2`` becomes
        ``100.0e0``).

      A parse of that text again gives the same value.

A comparison of two ``JSON`` values also uses SQL rules, for each kind of
value. Two scalars that are equal SQL values are equivalent. Thus, ``1``,
``1.0`` and ``1e0`` are equal (see `Comparisons`_). This is true also if they
have different types and vsql stores and shows them differently.

Constructing JSON
-----------------

``JSON_OBJECT`` and ``JSON_ARRAY`` make an object or an array from SQL values,
and ``JSON_ARRAYAGG`` makes an array from the values of a group (Feature T811).
``JSON_OBJECTAGG`` makes an object from the values of a group (Feature T812):

.. code-block:: sql

  VALUES JSON_OBJECT('name' VALUE 'Bob', 'tags' VALUE JSON_ARRAY('a', 'b'));
  -- COL1: {"name":"Bob","tags":["a","b"]}

  CREATE TABLE items (id INT, name VARCHAR(20));
  INSERT INTO items VALUES (1, 'pen'), (2, 'cup');
  SELECT JSON_ARRAYAGG(name) FROM items;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- COL1: ["pen","cup"]

Each value becomes an SQL/JSON item:

- A character string, a number or a ``BOOLEAN`` is a string, a number or
  ``true`` or ``false``.
- A ``JSON`` is its own value, so it is not a string.
- A ``NULL`` is the JSON ``null``.
- With ``FORMAT JSON`` after it, a character string or a binary string is JSON
  text, which is parsed (Feature T803, see `Binary Strings`_). Text that is not
  valid is a ``22032`` error.
- A datetime is a string with its value in ISO 8601 form, so other systems can
  read it. For example, ``DATE '2024-01-01'`` is ``"2024-01-01"`` and
  ``TIMESTAMP '2024-01-02 03:04:05'`` is ``"2024-01-02T03:04:05"``. The SQL
  standard says to cast it, which would give the SQL literal (such as
  ``"DATE '2024-01-01'"``), so this is a deviation.
- Other values, such as intervals, are cast to a character string. A cast gives
  the SQL literal, so ``INTERVAL '3' DAY`` is ``"INTERVAL '3' DAY(2)"``. A
  binary string needs ``FORMAT JSON``.

``JSON_OBJECT``, ``JSON_ARRAY``, ``JSON_OBJECTAGG`` and ``JSON_ARRAYAGG`` are
JSON-returning functions, so their JSON text is parsed when they are a value of another one,
without ``FORMAT JSON``. Any other expression of them (such as
``JSON_ARRAY(1) || ''``) is a character string.

Results
^^^^^^^

The SQL standard says that the result is a ``JSON`` only if one of the values
is a ``JSON``. Otherwise, it is JSON text in a character string, which is a
``VARCHAR(10485760)`` in vsql (Feature T803). ``RETURNING`` can have ``JSON``,
another character string type or a binary string type (see `Binary Strings`_).
JSON text that is longer than the type is a ``22001`` error:

.. code-block:: sql

  VALUES JSON_ARRAY(1, 2 RETURNING JSON);
  -- COL1: [1,2]

  VALUES JSON_ARRAY(1, 2, 3 RETURNING VARCHAR(6));
  -- error 22001: string data right truncation for CHARACTER VARYING(6)

Use ``RETURNING JSON`` to store the result in a ``JSON`` column.

NULLs
^^^^^

``NULL ON NULL`` keeps the members or elements whose value is the JSON
``null``, and ``ABSENT ON NULL`` removes them. ``NULL ON NULL`` is the default
of ``JSON_OBJECT`` and ``JSON_OBJECTAGG``, and ``ABSENT ON NULL`` is the
default of ``JSON_ARRAY`` and ``JSON_ARRAYAGG``. A ``JSON`` that is ``null`` is also removed:

.. code-block:: sql

  VALUES JSON_OBJECT('a' VALUE CAST(NULL AS INT), 'b' VALUE JSON('null') ABSENT ON NULL);
  -- COL1: {}

  VALUES JSON_ARRAY(1, CAST(NULL AS INT) NULL ON NULL);
  -- COL1: [1,null]

JSON_OBJECT
^^^^^^^^^^^

Each member is a key, ``VALUE`` and a value. ``KEY`` can be before the key, so
``KEY 'a' VALUE 1`` is the same as ``'a' VALUE 1``. A ``:`` can be instead of
``VALUE``, without ``KEY`` (Feature T814):

.. code-block:: sql

  VALUES JSON_OBJECT('a' : 1, 'b' : 'x');
  -- COL1: {"a":1,"b":"x"}

The key is any character string expression, and a ``NULL`` key is a ``22004``
error. The members are in the order of the arguments, and a key can be in more
than one member, as in `Objects`_.

``WITH UNIQUE KEYS`` after the members (and their ``ON NULL``) makes two
members with the same key a ``22030`` error, also when ``ABSENT ON NULL``
removes one of them (Feature T830). The text of a value with ``FORMAT JSON`` is
parsed with ``WITH UNIQUE KEYS`` too, so a duplicate key in it is a ``22037``
error. A ``JSON`` value is not parsed, so it is not checked. ``KEYS`` is
optional, and ``WITHOUT UNIQUE KEYS`` is the default:

.. code-block:: sql

  VALUES JSON_OBJECT('a' VALUE 1, 'a' VALUE 2 WITH UNIQUE KEYS);
  -- error 22030: duplicate JSON object key value: a

The first ``:`` after the key is always the separator, also with no space
after it. Thus, ``'a' :x`` has the column ``x`` as its value. A host parameter
(in an SQL-client module or embedded SQL) needs its own ``:``, as in
``'a' : :x``. A key can be a host parameter, as in ``:k : 1``.

JSON_ARRAY
^^^^^^^^^^

The elements are in the order of the arguments. ``JSON_ARRAY`` can also have a
query with one column, instead of values. Its rows are the elements:

.. code-block:: sql

  CREATE TABLE t (x INT);
  INSERT INTO t VALUES (1), (2);
  VALUES JSON_ARRAY(SELECT x FROM t);
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- COL1: [1,2]

A value of a query is not a value of the constructor. Thus, the result is a
character string without ``RETURNING JSON``, also for a ``JSON`` column. To
put ``FORMAT JSON`` after the query, put the query in parentheses:
``JSON_ARRAY((SELECT s FROM t) FORMAT JSON)``. Without them, ``FORMAT`` is the
name of the table.

JSON_ARRAYAGG
^^^^^^^^^^^^^

``JSON_ARRAYAGG`` is an aggregate function (see :doc:`functions-aggregate`).
``ORDER BY`` sorts the elements (Feature T813). Without it, the elements are in
the order of the rows, which is up to the implementation:

.. code-block:: sql

  CREATE TABLE items (id INT, name VARCHAR(20));
  INSERT INTO items VALUES (1, 'pen'), (2, 'cup');
  SELECT JSON_ARRAYAGG(name ORDER BY name) FROM items;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- COL1: ["cup","pen"]

With no rows, the result is ``NULL``, but with only ``NULL`` values, it is
``[]``. It can have a ``FILTER``.

JSON_OBJECTAGG
^^^^^^^^^^^^^^

``JSON_OBJECTAGG`` is an aggregate function with one member, like a member of
``JSON_OBJECT``. Each row is a member:

.. code-block:: sql

  CREATE TABLE prices (name VARCHAR(20), price INT);
  INSERT INTO prices VALUES ('pen', 2), ('cup', 5);
  SELECT JSON_OBJECTAGG(name VALUE price) FROM prices;
  -- msg: CREATE TABLE 1
  -- msg: INSERT 2
  -- COL1: {"pen":2,"cup":5}

The members are in the order of the rows, which the implementation decides. A
key can be in more than one member, unless there is ``WITH UNIQUE KEYS`` (as
for ``JSON_OBJECT``). A ``NULL`` key is a ``22004`` error. With no rows,
the result is ``NULL``. It can have a ``FILTER``.

Querying JSON
-------------

``JSON_VALUE``, ``JSON_QUERY`` and ``JSON_EXISTS`` find items in a ``JSON``
with an *SQL/JSON path*, such as ``'lax $.items[0].price'`` (Feature T821):

.. code-block:: sql

  CREATE TABLE orders (id INT, doc JSON);
  -- msg: CREATE TABLE 1

  INSERT INTO orders VALUES (1, JSON('{"customer": "Bob", "items": [{"price": 9.99}, {"price": 5}]}'));
  -- msg: INSERT 1

  SELECT JSON_VALUE(doc, 'lax $.customer') AS customer,
         JSON_VALUE(doc, 'lax $.items[0].price' RETURNING NUMERIC(10, 2)) AS price
  FROM orders
  WHERE JSON_EXISTS(doc, 'lax $.items[1]');
  -- CUSTOMER: Bob PRICE: 9.99

The first argument is a ``JSON``, or JSON text in a character string (see
`JSON Text Arguments`_). The path must be a character string literal.

JSON_VALUE
^^^^^^^^^^

``JSON_VALUE`` is the SQL value of the one scalar (a string, number or boolean)
that the path finds. It is a ``VARCHAR(10485760)``, unless ``RETURNING`` has
another character string, number, ``BOOLEAN`` or datetime type, which the
scalar is cast to. The JSON ``null`` is ``NULL``.

When the path finds nothing, the result is ``NULL``. When there is an error,
such as when the path finds more than one item or an array, the result is also
``NULL``. ``ON EMPTY`` and ``ON ERROR`` change this (Feature T825). Each is
``NULL``, ``ERROR`` or ``DEFAULT`` with a value, and ``ON EMPTY`` must be first:

.. code-block:: sql

  VALUES JSON_VALUE(JSON('{}'), 'lax $.a' DEFAULT 'none' ON EMPTY);
  -- COL1: none

  VALUES JSON_VALUE(JSON('[1, 2]'), 'lax $[*]' ERROR ON ERROR);
  -- error 22034: more than one SQL/JSON item

An error of ``ON EMPTY`` (such as ``ERROR ON EMPTY``, which is a ``22035``
error) is handled by ``ON ERROR`` too. The ``DEFAULT`` is cast to the type of
the result. It can be any value expression, such as a column (Feature T826).

JSON_QUERY
^^^^^^^^^^

``JSON_QUERY`` is the ``JSON`` value that the path finds, which can also be an
array or an object (Feature T828):

.. code-block:: sql

  VALUES JSON_QUERY(JSON('{"tags": ["a", "b"]}'), 'lax $.tags');
  -- COL1: ["a","b"]

The path must find one item. A wrapper puts the items in an array, so the path
can find any number of them (Feature T829):

- ``WITHOUT ARRAY WRAPPER`` (the default) does not use an array.
- ``WITH ARRAY WRAPPER`` (or ``WITH UNCONDITIONAL ARRAY WRAPPER``) always puts
  the items in an array.
- ``WITH CONDITIONAL ARRAY WRAPPER`` only puts the items in an array when
  there is more than one.

``ARRAY`` is optional in each of them:

.. code-block:: sql

  VALUES JSON_QUERY(JSON('{"items": [{"id": 1}, {"id": 2}]}'), 'lax $.items[*].id' WITH ARRAY WRAPPER);
  -- COL1: [1,2]

  VALUES JSON_QUERY(JSON('[[1, 2]]'), 'lax $[0]' WITH CONDITIONAL WRAPPER);
  -- COL1: [1,2]

When the path finds nothing, the result is ``NULL``, even with a wrapper. When
there is an error, such as more than one item without a wrapper, the result is
also ``NULL``. ``ON EMPTY`` and ``ON ERROR`` change this (Feature T825). Each
is ``NULL``, ``ERROR``, ``EMPTY ARRAY`` or ``EMPTY OBJECT``:

.. code-block:: sql

  VALUES JSON_QUERY(JSON('{}'), 'lax $.tags' EMPTY ARRAY ON EMPTY);
  -- COL1: []

  VALUES JSON_QUERY(JSON('[1, 2]'), 'lax $[*]' ERROR ON ERROR);
  -- error 22034: more than one SQL/JSON item

The JSON ``null`` is a ``JSON`` value, so it is not ``NULL``.

The result is a ``JSON``, unless the first argument is JSON text, when it is a
``VARCHAR(10485760)``. ``RETURNING`` can be ``JSON``, a character string type,
such as ``RETURNING VARCHAR(100)``, or a binary string type (see
`Binary Strings`_). A character string is the JSON text of the value, without
white space, which is also how to turn a ``JSON`` into text (Feature T803):

.. code-block:: sql

  VALUES JSON_QUERY(JSON('{"a": [1, "b"]}'), 'lax $.a' RETURNING VARCHAR(20));
  -- COL1: [1,"b"]

  VALUES JSON_QUERY(JSON('"abc"'), 'lax $' RETURNING VARCHAR(20) OMIT QUOTES);
  -- COL1: abc

``OMIT QUOTES`` returns the characters of a string, rather than its JSON text
(``"abc"``). It cannot be used with ``RETURNING JSON``. JSON text that is
longer than the type is a ``22001`` error, which is handled by ``ON ERROR``.
``OMIT QUOTES`` casts the string instead, so a string that is too long is
truncated, with a ``01004`` warning.

``WITH CONDITIONAL ARRAY WRAPPER`` is a little different for a character
string. It puts one scalar in an array, so the text is always an array or an
object.

Simplified Accessor
^^^^^^^^^^^^^^^^^^^

The accessors of a path can also come directly after a ``JSON`` value, such as
a column. This is the same as ``JSON_QUERY`` with the path ``lax $`` followed
by the accessors, ``WITH CONDITIONAL ARRAY WRAPPER``, and ``NULL`` on empty and
on error:

.. code-block:: sql

  VALUES JSON('{"items": [{"id": 1}, {"id": 2}]}')."items"[1]."id";
  -- COL1: 2

  VALUES JSON('[1, 2, 3]')[1 to 2];
  -- COL1: [2,3]

The accessors are a member accessor (``.key``, ``."key"`` or ``.'key'``), the
wildcard member accessor (``.*``), an array accessor (``[0]``, ``[last]`` or
``[1 to 2]``) and the wildcard array accessor (``[*]``). The value must be a
``JSON``, but it can be any value, such as a column, a function or an
expression in parentheses (Features T860 and T864).

A key keeps its case, even when it is not in double quotes, so ``j.name`` is
the member ``"name"``, not ``"NAME"``. It can also be a key word, such as
``j.value``. A key that is a word (or a key in double quotes with a ``\`` or a
double quote) needs Feature T861. A key in single quotes needs Feature T863,
and also T861 if it has a ``\`` or a single quote.

A member accessor can come directly after a column that has its table (or
correlation name), such as ``t.j.key``. The name can also be a column in a
schema (``s.t.c``). Then it is that column if ``t`` is not a ``JSON`` column.
If ``t`` is a ``JSON`` column, it is ambiguous (a ``42702`` error):

.. code-block:: sql

  CREATE TABLE t (j JSON);
  INSERT INTO t VALUES (JSON('{"a": {"b": 1}}'));
  SELECT t.j.a.b FROM t;
  -- COL1: 1

The wildcard member accessor (``.*``) is the value of each member of an object
(Feature T862). More than one value is put in an array:

.. code-block:: sql

  VALUES JSON('{"a": 1, "b": [2]}').*;
  -- COL1: [1,[2]]

In a select list, a name followed by ``.*`` (such as ``t.j.*``) is all of the
columns of a table. Put the value in parentheses to use the wildcard member
accessor there, such as ``(t.j).*``.

vsql does not support these yet:

- An item method, such as ``.size()``.

JSON_EXISTS
^^^^^^^^^^^

``JSON_EXISTS`` is ``TRUE`` if the path finds at least one item, and ``FALSE``
if it finds none. It is ``UNKNOWN`` for a ``NULL``. An error is ``FALSE``,
unless it has ``TRUE``, ``FALSE``, ``UNKNOWN`` or ``ERROR`` followed by
``ON ERROR``:

.. code-block:: sql

  VALUES JSON_EXISTS(JSON('{"a": [1]}'), 'lax $.a[0]');
  -- COL1: TRUE

  VALUES JSON_EXISTS(JSON('"a"'), 'lax $ * 2' ERROR ON ERROR);
  -- error 22038: singleton SQL/JSON item required

JSON_TABLE
^^^^^^^^^^

``JSON_TABLE`` is a table in ``FROM`` with a row for each item that the path
finds (Feature T821). ``COLUMNS`` has the columns of the table, and the path
of each column starts at the item of the row:

.. code-block:: sql

  CREATE TABLE orders (id INT, doc JSON);
  -- msg: CREATE TABLE 1

  INSERT INTO orders VALUES (1, JSON('{"items": [{"sku": "a", "qty": 2}, {"sku": "b"}]}'));
  -- msg: INSERT 1

  SELECT o.id, i.*
  FROM orders o,
       JSON_TABLE(o.doc, 'lax $.items[*]'
         COLUMNS (n FOR ORDINALITY,
                  sku VARCHAR(10),
                  qty INT PATH 'lax $.qty' DEFAULT 1 ON EMPTY)) AS i;
  -- ID: 1 N: 1 SKU: a QTY: 2
  -- ID: 1 N: 2 SKU: b QTY: 1

``JSON_TABLE`` needs a correlation name (``AS i``). It can refer to the tables
before it in ``FROM`` (it is *lateral*), so it has the rows of each order, one
order after the other. A ``NULL`` is no rows. The tables on the left of a
``RIGHT`` or ``FULL`` join cannot be used.

There are four kinds of column:

- ``name FOR ORDINALITY`` is the position of the item, which starts at 1. It is
  an ``INTEGER``.
- ``name type [PATH 'path']`` is found like ``JSON_VALUE``. The type must be a
  character string, a number, a ``BOOLEAN`` or a datetime. It can have
  ``ON EMPTY`` and ``ON ERROR``, the same as ``JSON_VALUE``.
- ``name JSON [PATH 'path']``, or a character string type with ``FORMAT
  JSON``, is found like ``JSON_QUERY``. It can have a wrapper, ``KEEP QUOTES``
  or ``OMIT QUOTES``, ``ON EMPTY`` and ``ON ERROR``, the same as
  ``JSON_QUERY``.
- ``NESTED [PATH] 'path' COLUMNS (...)`` has its own columns, with a row for
  each item that its path finds in the item of the row. A row that has no
  items for the ``NESTED PATH`` has ``NULL`` for its columns.

Without ``PATH``, the path of a column is its name, as it is written, in lax
mode. So the path of ``sku`` is ``'lax $."sku"'``, even though vsql stores the
name as ``SKU``. A path in ``COLUMNS`` cannot use the variables of ``PASSING``.

.. code-block:: sql

  SELECT *
  FROM JSON_TABLE(JSON('[{"id": 1, "tags": ["a", "b"]}, {"id": 2, "tags": []}]'), 'lax $[*]'
         COLUMNS (id INT,
                  NESTED PATH 'lax $.tags[*]' COLUMNS (tag VARCHAR(10) PATH 'lax $'))) AS t;
  -- ID: 1 TAG: a
  -- ID: 1 TAG: b
  -- ID: 2 TAG: NULL

When the path of the ``JSON_TABLE`` or of a ``NESTED PATH`` has an error (or
the JSON text is not valid), it has no rows. ``ERROR ON ERROR`` after
``COLUMNS`` raises the error instead, and it is also the default ``ON ERROR``
of each column. ``EMPTY ON ERROR`` is the default.

The path of the ``JSON_TABLE`` and of each ``NESTED PATH`` can have a name
after ``AS``. The names and the names of the columns must all be different.

A ``COLUMNS`` can have more than one ``NESTED PATH`` (Feature T827). Their rows
are one after the other: the rows of the first, then the rows of the second,
and so on. Each row has ``NULL`` for the columns of the other paths.

``PLAN`` after ``COLUMNS`` (Feature T824) joins the ``NESTED PATH`` rows in
another way. It needs a name for the path of the ``JSON_TABLE`` and for each
``NESTED PATH``, and each name must be in the plan once:

- ``parent OUTER child`` has a row for each row of ``parent``, even if
  ``child`` has no rows for it (this is the default).
- ``parent INNER child`` only has the rows of ``parent`` that ``child`` has
  rows for.
- ``a UNION b`` has the rows of ``a``, then the rows of ``b`` (this is the
  default).
- ``a CROSS b`` has each combination of a row of ``a`` and a row of ``b``.

The ``child`` of ``OUTER`` and ``INNER`` is a name, or the ``NESTED PATH``
names of the children of ``parent`` joined with ``UNION`` or ``CROSS``, in
parentheses. ``UNION`` and ``CROSS`` cannot be mixed without parentheses.

.. code-block:: sql

  SELECT *
  FROM JSON_TABLE(JSON('[{"id": 1, "a": [1, 2], "b": ["x"]}, {"id": 2, "a": [3], "b": []}]'), 'lax $[*]' AS r
         COLUMNS (id INT,
                  NESTED PATH 'lax $.a[*]' AS pa COLUMNS (a INT PATH 'lax $'),
                  NESTED PATH 'lax $.b[*]' AS pb COLUMNS (b VARCHAR(10) PATH 'lax $'))
         PLAN (r INNER (pa CROSS pb))) AS t;
  -- ID: 1 A: 1 B: x
  -- ID: 1 A: 2 B: x

``PLAN DEFAULT`` (Feature T838) changes the default joins of every ``NESTED
PATH`` instead. It has ``INNER`` or ``OUTER``, ``UNION`` or ``CROSS``, or one
of each, such as ``PLAN DEFAULT (INNER, CROSS)``. Each ``NESTED PATH`` needs a
name, like with ``PLAN``.

SQL/JSON Paths
^^^^^^^^^^^^^^

A path starts with its mode, which is ``lax`` or ``strict`` (see `Strict
Mode`_). The result of a path is a sequence of zero or more items. A path has:

.. list-table::
  :header-rows: 1

  * - Path
    - Result

  * - ``$``
    - The ``JSON`` (the context item).

  * - ``$name``
    - The value of a variable of ``PASSING`` (see below).

  * - ``.key`` or ``."key"``
    - The member of an object with the key. If the object has more than one
      member with the key, it is the last one. An item that is not an object,
      or does not have the key, is skipped. An array is replaced by its
      elements first, so ``$.items.price`` is the price of every item.

  * - ``[n]``
    - The element of an array at ``n``, which starts at 0. ``last`` is the last
      element, so ``[last - 1]`` is the one before it. An item that is not an
      array is treated as an array of only that item. An element that is not
      in the array is skipped.

  * - ``[n to m]``
    - The elements from ``n`` to ``m``.

  * - ``[n, m to k]``
    - The elements of each subscript, in order (Feature T833). An element can
      be in the result more than once.

  * - ``[*]``
    - Every element of an array.

  * - ``.*``
    - The value of every member of an object, in the order of the text
      (Feature T834). An item that is not an object is skipped, and an array is
      replaced by its elements first.

  * - ``? (predicate)``
    - Each item for which the predicate is true (see `Filters`_).

  * - ``1``, ``1.5e3``, ``0x1F``, ``"text"``, ``'text'``, ``true``, ``false``,
      ``null``
    - A literal. A number with an exponent is approximate, and other numbers
      are exact. ``0x`` starts a hexadecimal integer (Feature T840). A string
      has the escapes of JavaScript, such as ``\n`` and ``\u00e9``.

  * - ``+``, ``-``, ``*``, ``/`` and ``%``
    - Arithmetic, which works like SQL (``%`` is ``MOD``). Each operand must be
      one number, or it is a ``22038`` error. An array is replaced by its
      elements for ``*``, ``/`` and ``%``, but not for ``+`` and ``-``.

  * - ``( ... )``
    - Parentheses.

A key name has letters, digits, ``_`` and ``$`` (it cannot start with ``$``).
Other keys must be in quotes. A path that is not valid is a ``42601`` error.
An item method (see `Item Methods`_) is a name followed by ``(``, so ``.size``
is still the key ``size``.

Strict Mode
^^^^^^^^^^^

In ``lax`` mode, a path skips the parts of the JSON that do not match it. In
``strict`` mode (Feature T831), they are errors:

.. list-table::
  :header-rows: 1

  * - Path
    - ``lax``
    - ``strict``

  * - ``.key`` of an item that is not an object, or does not have the key
    - Skipped
    - ``2203A`` error

  * - ``.*`` of an item that is not an object
    - Skipped
    - ``2203C`` error

  * - ``[n]`` or ``[*]`` of an item that is not an array
    - The item is treated as an array of only that item
    - ``22039`` error

  * - ``[n]`` that is not in the array, or ``[n to m]`` where ``n`` is after
      ``m``
    - Skipped
    - ``22033`` error

  * - An array in ``.key``, ``.*``, a filter, a comparison, ``starts with``,
      ``*``, ``/``, ``%``, or after ``+`` or ``-``
    - Replaced by its elements
    - Not replaced

The error is handled by ``ON ERROR``, like any other error of a path:

.. code-block:: sql

  VALUES (JSON_VALUE(JSON('{"a": 1}'), 'lax $.b'), JSON_VALUE(JSON('{"a": 1}'), 'strict $.b' DEFAULT 0 ON ERROR));
  -- COL1: NULL COL2: 0

Filters
^^^^^^^

A filter (Feature T835) keeps each item for which its predicate is true. ``@``
is the item that the predicate tests:

.. code-block:: sql

  VALUES JSON_QUERY(JSON('[{"n": "a", "p": 5}, {"n": "b", "p": 15}]'), 'lax $[*] ? (@.p > 10).n');
  -- COL1: "b"

A predicate is one of:

.. list-table::
  :header-rows: 1

  * - Predicate
    - Result

  * - ``a == b``, ``a != b`` (or ``a <> b``), ``a < b``, ``a > b``, ``a <= b``
      and ``a >= b``
    - True if any item of ``a`` and any item of ``b`` compare that way.
      Numbers, strings and Booleans can each be compared with their own kind,
      and strings are compared by their characters (code points). ``null`` is
      only equal to ``null``. Comparisons cannot be chained, so ``1 < @ < 3``
      is a ``42601`` error.

  * - ``a like_regex "pattern"`` or ``a like_regex "pattern" flag "flags"``
    - True if any string of ``a`` matches the XQuery regular expression
      (Feature T837), as ``fn:matches`` does in XQuery. See
      `Regular Expressions`_.

  * - ``a starts with "text"`` or ``a starts with $name``
    - True if any string of ``a`` starts with the string (Feature T836). The
      variable must be a character string without ``FORMAT JSON``, or it is a
      ``42804`` or ``42601`` error.

  * - ``exists (path)``
    - True if the path has at least one item.

  * - ``(predicate) is unknown``
    - True if the predicate is unknown.

  * - ``!(predicate)``, ``p && q`` and ``p || q``
    - Not, and, or. ``&&`` is before ``||``, and parentheses change the order.

A predicate is true, false or unknown. An error in a predicate makes it
unknown, rather than an error of the path. Items that cannot be compared, such
as a number and a string, make a comparison unknown, unless other items make
it true (in ``lax`` mode). A filter only keeps an item when its predicate is
true:

.. code-block:: sql

  VALUES (JSON_EXISTS(JSON('["a", 2]'), 'lax $ ? (@ > 1)'), JSON_EXISTS(JSON('["a"]'), 'lax $ ? ((@ > 1) is unknown)'));
  -- COL1: TRUE COL2: TRUE

Regular Expressions
^^^^^^^^^^^^^^^^^^^

``like_regex`` (Feature T837) is true if a string matches an XQuery regular
expression. The match can be anywhere in the string, unless the pattern starts
with ``^`` or ends with ``$``:

.. code-block:: sql

  VALUES JSON_QUERY(JSON('["abc", "xAbXc", "ab"]'), 'lax $ ? (@ like_regex "^ab.*c" flag "i")' WITH WRAPPER);
  -- COL1: ["abc"]

The pattern is the regular expression of XML Schema, with the additions of
XQuery: ``^`` and ``$``, non-capturing groups (``(?:...)``), back-references
(``\1``) and reluctant quantifiers (``*?``). It has character class
expressions (``[a-z]``, ``[^a]`` and ``[a-z-[aeiou]]``), the escapes ``\s``,
``\d``, ``\w``, ``\i`` and ``\c`` (and their upper case forms), General
Categories (``\p{Lu}``) and blocks (``\p{IsBasicLatin}``). A ``\`` in a path
string must be written as ``\\``. ``\s``, ``^``, ``$`` and ``.`` use the line
terminators of Unicode Technical Standard #18 (``\n``, ``\r``, ``\r\n``,
U+000B, U+000C, U+0085, U+2028 and U+2029).

The flags are zero or more of:

.. list-table::
  :header-rows: 1

  * - Flag
    - Effect

  * - ``s``
    - ``.`` also matches a line terminator.

  * - ``m``
    - ``^`` and ``$`` also match at the start and the end of each line.

  * - ``i``
    - Upper case and lower case letters match each other.

  * - ``x``
    - White space in the pattern is removed, except in ``[...]``.

  * - ``q``
    - Each character of the pattern only matches itself. ``m``, ``s`` and
      ``x`` have no effect.

When the path is parsed, a pattern that is not a regular expression is a
``42601`` error. A flag that is not one of these is also a ``42601`` error. Like ``starts with``, an item
that is not a string makes the predicate unknown. See :doc:`regular-expressions`
for all of the syntax, and for how it differs from PCRE and POSIX.

Item Methods
^^^^^^^^^^^^

An item method (Feature T832) is after ``.``, and changes each item:

.. code-block:: sql

  VALUES JSON_QUERY(JSON('[[1, 2], -3]'), 'lax $[*].size()' WITH WRAPPER);
  -- COL1: [2,1]

.. list-table::
  :header-rows: 1

  * - Method
    - Result

  * - ``type()``
    - The type of the item, as one of these strings:

      - ``"null"``, ``"boolean"``, ``"number"`` or ``"string"``
      - ``"array"`` or ``"object"``
      - ``"date"``
      - ``"time without time zone"`` or ``"time with time zone"``
      - ``"timestamp without time zone"`` or ``"timestamp with time zone"``

  * - ``size()``
    - The number of elements of an array. In ``lax`` mode, another item is
      ``1``. In ``strict`` mode, it is a ``22039`` error.

  * - ``double()``
    - A number or a string, cast to ``DOUBLE PRECISION``.

  * - ``ceiling()``, ``floor()`` and ``abs()``
    - The same as the SQL functions, for a number.

  * - ``datetime()`` and ``datetime("template")``
    - A string, as a datetime (see below).

  * - ``keyvalue()``
    - An object for each member of an object, such as
      ``{"key": "a", "value": 1, "id": 0}``.

  * - ``bigint()``, ``integer()``, ``decimal()``, ``decimal(p)``,
      ``decimal(p, s)`` and ``number()``
    - A number or a string, cast to ``BIGINT``, ``INTEGER``, ``DECIMAL`` or
      ``DECFLOAT(34)``.

  * - ``boolean()``
    - A Boolean or a string, cast to ``BOOLEAN``.

  * - ``string()``
    - A string, a number or a Boolean, cast to a character string.

  * - ``date()``, ``time()``, ``time(p)``, ``time_tz()``, ``time_tz(p)``,
      ``timestamp()``, ``timestamp(p)``, ``timestamp_tz()`` and
      ``timestamp_tz(p)``
    - A string, cast to ``DATE``, ``TIME``, ``TIME WITH TIME ZONE``,
      ``TIMESTAMP`` or ``TIMESTAMP WITH TIME ZONE``.

In ``lax`` mode, an array is replaced by its elements, except for ``type()``
and ``size()``. A method of numbers on an item that is not a number (or a
string, for ``double()``) is a ``22036`` error. ``keyvalue()`` of an item that
is not an object is a ``2203C`` error.

The methods that cast an item work like ``CAST``. Thus, a string that cannot
be cast is an error. The precision of a ``DECIMAL``, ``TIME`` or ``TIMESTAMP``
is the same as in ``CAST``. Another kind of item is an error: ``2202V`` for
``boolean()``, ``2202W`` for ``date()``, ``2202X`` for ``string()``, ``2202Y``
for ``time()`` and ``2202Z`` for ``timestamp()``:

.. code-block:: sql

  VALUES JSON_VALUE(JSON('{"n": "12.345"}'), 'lax $.n.decimal(4, 2) * 2');
  -- COL1: 24.68

``datetime()`` without a template converts a string with the format of a
``DATE``, ``TIME`` or ``TIMESTAMP`` literal, with or without a time zone. A
template has the format of ``CAST ... FORMAT`` (see :doc:`dates-times`),
and its fields give the type. A string that cannot be converted is a ``22031``
error. Datetimes can be compared with each other, and with ``PASSING`` values:

.. code-block:: sql

  VALUES JSON_QUERY(JSON('["02/01/2024", "06/05/2023"]'), 'lax $[*] ? (@.datetime("DD/MM/YYYY") > $D)' PASSING DATE '2024-01-01' AS d WITH WRAPPER);
  -- COL1: ["02/01/2024"]

A datetime can be a result of ``JSON_VALUE``. It can also be in a ``JSON``
value from ``JSON_QUERY`` or ``JSON_SCALAR``, which a table can store. A
``JSON`` value shows a datetime as a string, but it is still a datetime in a
path. JSON text does not
have datetimes, so ``JSON_QUERY ... RETURNING VARCHAR`` of a datetime is a
``22032`` error:

.. code-block:: sql

  VALUES JSON_VALUE(JSON_QUERY(JSON('"2024-01-02"'), 'lax $.datetime()'), 'lax $.type()');
  -- COL1: date

The members of ``keyvalue()`` are in the order of the text, and a key can be
more than once. ``id`` is the same for the members of one object. It is the
position of the object in the context item. For an object in a variable, it is
10000000000 times the position of the variable in ``PASSING``, plus its
position in the variable.

Variables
^^^^^^^^^

``PASSING`` gives values to the variables of the path (Feature T823). Each
value is followed by ``AS`` and its name:

.. code-block:: sql

  VALUES JSON_VALUE(JSON('[10, 20, 30]'), 'lax $[$I] * $M' PASSING 1 AS i, 3 AS m);
  -- COL1: 60

The name of a variable is case sensitive, and is the name of the identifier as
vsql stores it. So ``AS i`` is the variable ``$I``, and ``AS "i"`` is the
variable ``$i``. A variable that is not in ``PASSING`` is a ``42601`` error.

A ``JSON`` value is that JSON, and a ``NULL`` ``JSON`` is an empty sequence. A
character string, number or ``BOOLEAN`` is a scalar with the same value, and
another ``NULL`` is the JSON ``null``. A ``DATE``, ``TIME`` or ``TIMESTAMP`` is
a datetime (see `Item Methods`_). Other values, including intervals, are cast
to a character string. A binary string needs ``FORMAT JSON``.

A character string or a binary string with ``FORMAT JSON`` after it is JSON
text, which is parsed (see `JSON Text Arguments`_). A ``NULL`` with ``FORMAT JSON`` is an empty
sequence.

A ``JSON_QUERY``, ``JSON_OBJECT``, ``JSON_ARRAY`` or ``JSON_ARRAYAGG`` that
returns a character string has an implicit ``FORMAT JSON``, so its JSON text
is parsed. This is only when the value is only the function:

.. code-block:: sql

  VALUES JSON_VALUE(JSON('{}'), 'lax $A[0]' PASSING JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARCHAR(10)) AS a);
  -- COL1: 1

JSON Text Arguments
^^^^^^^^^^^^^^^^^^^

The first argument of ``JSON_VALUE``, ``JSON_QUERY`` and ``JSON_EXISTS`` can
be a ``JSON`` (Feature T803). It can also be JSON text in a character string or
a binary string (see `Binary Strings`_). The text is parsed each time, so a
``JSON`` column is faster:

.. code-block:: sql

  VALUES JSON_VALUE('{"a": [1, 2]}', 'lax $.a[1]');
  -- COL1: 2

Text that is not valid JSON is an error of the path, so it is handled by
``ON ERROR``. It is parsed even when the path does not use it:

.. code-block:: sql

  VALUES JSON_VALUE('[1', 'lax $[0]' ERROR ON ERROR);
  -- error 22032: invalid JSON text: expected , or ] at position 3

``FORMAT JSON`` after a value says that it is JSON text (Feature T851). It is
optional after the first argument, after a ``JSON`` and in ``JSON(text)``,
but a variable in ``PASSING`` is only parsed with it (or when it is a function
that returns JSON text, see `Variables`_). ``RETURNING`` can also have
``FORMAT JSON``, which changes nothing.

Binary Strings
^^^^^^^^^^^^^^

JSON text can also be in a binary string, in UTF8, UTF16 or UTF32 (Feature
T803). ``FORMAT JSON`` can have an ``ENCODING`` after it, which only a binary
string can have:

.. code-block:: sql

  VALUES JSON_VALUE(X'007B002200610022003A0031007D' FORMAT JSON ENCODING UTF16, 'lax $.a');
  -- COL1: 1

  VALUES JSON_QUERY(JSON('[1]'), 'lax $' RETURNING VARBINARY(10) FORMAT JSON ENCODING UTF16);
  -- COL1: 005B0031005D

  VALUES JSON_SERIALIZE(JSON('[1]') RETURNING VARBINARY(12) FORMAT JSON ENCODING UTF32);
  -- COL1: 0000005B000000310000005D

Without an ``ENCODING``, vsql finds the encoding of the text from its zero
octets (as RFC 4627 says, because the first two characters of JSON text are
ASCII), or from a byte order mark. A result is UTF8. The SQL standard does not
say which byte order UTF16 and UTF32 have:

- A result is big-endian, without a byte order mark.
- Text with a byte order mark has its byte order, and the mark is not a part of
  the text. Otherwise, the zero octets of the first character give the byte
  order.

Octets that are not valid in the encoding (such as a surrogate that is not in a
pair) are a ``22032`` error, like other JSON text that is not valid. The length
of a binary string result is in octets, so ``RETURNING VARBINARY(5)`` can only
have two characters in UTF16. A ``BINARY`` result is padded with zero octets,
as a cast does.

JSON_VALUE and JSON_EXISTS cannot be in a ``CHECK`` constraint or a generated
column. This is because, when a key is not unique, the implementation decides
which member they find.

Comparisons
-----------

Two ``JSON`` values can be compared with ``=``, ``<>``, ``IN``, ``IS DISTINCT
FROM``, ``NULLIF``, a simple ``CASE`` or a join with ``USING`` (Feature T879).
They are equal when they are equivalent:

- Numbers are equal when they have the same value, so ``1.5``, ``1.50`` and
  ``15e-1`` are equal. A number with an exponent is an approximate number. It
  has the value of the shortest exact number with the same approximate value,
  so ``1e-1`` is equal to ``0.1``, but not to ``0.10000000000000001``.

- Strings are equal when they have the same characters. A space at the end
  is not ignored, as it is for a ``VARCHAR``.

- Arrays are equal when they have equal elements in the same order.

- Objects are equal when each member is equal to a different member of the
  other object, in any order. ``{"a": 1, "b": 2}`` is equal to
  ``{"b": 2, "a": 1}``, but ``{"a": 1, "a": 1}`` is not equal to ``{"a": 1}``.

- The JSON ``null`` is only equal to the JSON ``null``. It is not the SQL
  ``NULL``, so ``JSON('null') = JSON('null')`` is ``TRUE``, and a comparison
  with ``NULL`` is ``UNKNOWN``, as usual.

Values of different kinds (such as the number ``1`` and the string ``"1"``)
are never equal. A ``JSON`` can only be compared with another ``JSON``, so
``JSON('1') = 1`` is a ``42883`` error.

.. code-block:: sql

   VALUES JSON('{"a": [1.50, "x"]}') = JSON('{"a": [1.5, "x"]}');
   -- COL1: TRUE

Equal values are also the same in a grouping operation, such as ``GROUP BY``,
``DISTINCT``, ``COUNT(DISTINCT ...)``, ``UNION``, ``EXCEPT``, ``INTERSECT`` or
the ``UNIQUE`` predicate (Feature T880). A ``JSON`` can be in a ``PRIMARY
KEY``, ``UNIQUE`` constraint or ``FOREIGN KEY``:

.. code-block:: sql

   CREATE TABLE t (j JSON PRIMARY KEY);
   INSERT INTO t VALUES (JSON('{"a": 1, "b": 2}'));
   INSERT INTO t VALUES (JSON('{"b": 2.0, "a": 1}'));
   -- msg: CREATE TABLE 1
   -- msg: INSERT 1
   -- error 23505: violates unique constraint: PRIMARY KEY on ":memory:".PUBLIC.T

The value of a group is one of its values, so ``SELECT DISTINCT`` can show
``1.50`` or ``1.5``.

``JSON`` values also have an order (Feature T881). Thus, you can use a
``JSON`` with ``<``, ``BETWEEN``, ``GREATEST`` and ``LEAST``, in
``ORDER BY``, ``MIN`` and ``MAX``, and in an index:

- The JSON ``null`` is less than everything else.
- Then come strings, then numbers, then SQL/JSON datetimes (such as the
  result of ``datetime()``), then ``false`` and ``true``. A ``TIME`` is less
  than a ``DATE`` or ``TIMESTAMP``. A ``DATE`` is compared as a ``TIMESTAMP``
  at the start of the day. A datetime with a time zone is compared in UTC. A
  datetime without a time zone is compared as if it is in UTC (not in the time
  zone of the session).
- Then arrays. Arrays compare their elements in order. An array that has the
  first elements of a longer array is less than it. Thus, ``[1, 2]`` is less
  than ``[1, 2, 0]``, which is less than ``[1, 3]``.
- Then objects. vsql sorts the members of each object by key and then by
  value, and compares them in that order, like arrays.

.. code-block:: sql

   SELECT j FROM (VALUES JSON('[1]'), JSON('"a"'), JSON('2'), JSON('{}')) AS t (j)
   ORDER BY j;
   -- J: "a"
   -- J: 2
   -- J: [1]
   -- J: {}

The implementation decides the order of different kinds of scalars and the
order of objects. The vsql order of strings, numbers and Booleans is the same
as the PostgreSQL ``jsonb`` order. But vsql compares arrays and objects as
given above, not by their size first.

There is no ``JSON`` literal, so the ``DEFAULT`` of a ``JSON`` column can only
be ``NULL``.
