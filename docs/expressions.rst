.. vernacular: checked

Expressions
===========

.. contents::

BETWEEN
-------

.. code-block:: text

  X [ NOT ] BETWEEN [ ASYMMETRIC | SYMMETRIC ] Y AND Z

A ``BETWEEN`` expression returns ``TRUE`` if ``X`` is between ``Y`` and ``Z``
(``Y`` and ``Z`` are included). It is the same as ``X >= Y AND X <= Z``.

With ``SYMMETRIC``, the order of ``Y`` and ``Z`` is not important: if
``Y > Z``, they are swapped.

If there is no ``ASYMMETRIC`` or ``SYMMETRIC``, it is ``ASYMMETRIC``.

``X``, ``Y`` and ``Z`` can also be rows with the same number of values (see
`Comparing Rows`_).

*Examples*

.. code-block:: sql

  30 BETWEEN 25 AND 45             -- TRUE
  30 BETWEEN 45 AND 32             -- FALSE
  30 NOT BETWEEN 25 AND 45         -- FALSE
  30 BETWEEN SYMMETRIC 45 AND 25   -- TRUE

IN
--

.. code-block:: text

  X [ NOT ] IN ( Y1 [ , Y2 ... ] )
  X [ NOT ] IN ( <query> )

An ``IN`` expression returns ``TRUE`` if ``X`` is equal to a value in the list,
or to a row of the subquery (which must have one column). It is the same as ``X = Y1 OR X = Y2 ...``, and as ``X = ANY (...)``.
``X NOT IN (...)`` is the same as ``NOT (X IN (...))``.

``X`` can also be a row (see `Comparing Rows`_). Then, each value in the list
must be a row with the same number of values, and the subquery must have that
number of columns.

Thus, the result is ``UNKNOWN`` if ``X`` is ``NULL``. It is also ``UNKNOWN``
if no values are equal, but one or more of them is ``NULL``. So ``NOT IN`` is never
``TRUE`` when a subquery returns a ``NULL``. A subquery without any rows is
``FALSE`` for ``IN`` (and ``TRUE`` for ``NOT IN``), even when ``X`` is ``NULL``.

*Examples*

.. code-block:: sql

  30 IN (25, 30, 45)               -- TRUE
  30 IN (45)                       -- FALSE
  30 NOT IN (25, 30, 45)           -- FALSE
  30 IN (45, CAST(NULL AS INT))    -- UNKNOWN
  30 IN (SELECT price FROM products)
  30 IN (VALUES 25, 30)            -- TRUE

ALL, SOME and ANY
-----------------

.. code-block:: text

  X <op> ALL ( <query> )
  X <op> { SOME | ANY } ( <query> )

Compares ``X`` with each row of the subquery (which must have one column, or
one for each value when ``X`` is a row, see `Comparing Rows`_), where ``<op>``
is ``=``, ``<>``, ``!=``, ``<``, ``>``, ``<=`` or ``>=``. ``SOME`` and
``ANY`` are the same. ``!=`` is a vsql extension, see :doc:`operators`.

``ALL`` is ``TRUE`` if the comparison is ``TRUE`` for every row (or there are no
rows), and ``FALSE`` if it is ``FALSE`` for any row. ``SOME`` is ``TRUE`` if the
comparison is ``TRUE`` for any row, and ``FALSE`` if it is ``FALSE`` for every row
(or there are no rows). Otherwise, because of a ``NULL``, the result is
``UNKNOWN``.

*Examples*

.. code-block:: sql

  4 > ALL (VALUES 1, 2, 3)                     -- TRUE
  2 > ALL (VALUES 1, 2, 3)                     -- FALSE
  2 > SOME (VALUES 1, 2, 3)                    -- TRUE
  1 = ANY (VALUES 2, CAST(NULL AS INT))        -- UNKNOWN
  1 = ALL (SELECT x FROM t WHERE x > 100)      -- TRUE (no rows)

OVERLAPS
--------

.. code-block:: text

  ( START1 , END1 ) OVERLAPS ( START2 , END2 )

Returns ``TRUE`` if two periods of time have an instant that is the same. Each
start must be a ``DATE``, ``TIME`` or ``TIMESTAMP`` that you can compare with
the other values (see :doc:`dates-times`). Each end must be the same, or an
interval, which is added to its start, such as
``(DATE '2020-01-01', INTERVAL '3' DAY)``.

A period includes its start, but not its end. So periods that only meet, where
one ends when the other starts, do not overlap. A period that is a single instant
(its start and end are the same) overlaps a period that starts at that instant.
If the end of a period is before its start, they are swapped.

If both values of either period are ``NULL``, the result is ``UNKNOWN``. If one
of them is ``NULL``, the other one is the start of the period and its end is
unknown. That can still be ``TRUE``, such as when the start is inside the other
period, otherwise it is ``UNKNOWN``.

``OVERLAPS`` is Feature F053, it is not part of Core SQL.

*Examples*

.. code-block:: sql

  (DATE '2020-01-01', DATE '2020-01-10') OVERLAPS
    (DATE '2020-01-05', DATE '2020-01-20')       -- TRUE
  (DATE '2020-01-01', DATE '2020-01-10') OVERLAPS
    (DATE '2020-01-10', DATE '2020-01-20')       -- FALSE
  (TIME '12:00:00', TIME '10:00:00') OVERLAPS
    (TIME '11:00:00', TIME '13:00:00')           -- TRUE
  (DATE '2020-01-05', CAST(NULL AS DATE)) OVERLAPS
    (DATE '2020-01-01', DATE '2020-01-10')       -- TRUE
  (starts, ends) OVERLAPS (DATE '2020-01-04', DATE '2020-01-06')

Comparing Rows
--------------

.. code-block:: text

  ( X1 , X2 [ , X3 ... ] ) <op> ( Y1 , Y2 [ , Y3 ... ] )
  ROW ( X1 [ , X2 ... ] ) <op> ROW ( Y1 [ , Y2 ... ] )

You can compare two rows with the same number of values. Use one of the
comparison operators (``=``, ``<>``, ``!=``, ``<``, ``>``, ``<=`` and ``>=``),
or ``BETWEEN``, ``IN``, ``ALL``, ``SOME`` and ``ANY``. The values are compared
in sequence, like the words in a dictionary:

- ``X = Y`` is ``TRUE`` if every value is equal, and ``FALSE`` if any of them
  are not equal.
- ``X < Y`` is ``TRUE`` if the first value that is not equal is less, and
  ``FALSE`` if it is greater (or every value is equal).

A ``NULL`` value only makes the result ``UNKNOWN`` when the other values do not
decide it. So ``(1, NULL) < (2, 0)`` is ``TRUE``, but ``(1, NULL) < (1, 5)`` is
``UNKNOWN``. A comparison can be ``UNKNOWN`` also when the rows are known to
be not equal: ``(1, NULL, 3) = (1, 5, 4)`` is ``FALSE``, but
``(1, NULL, 3) < (1, 5, 4)`` is ``UNKNOWN``.

*Examples*

.. code-block:: sql

  (1, 2) = (1, 2)                                     -- TRUE
  (1, 2) < (1, 3)                                     -- TRUE
  ROW(2, 0) > ROW(1, 5)                               -- TRUE
  (1, 2) BETWEEN (1, 1) AND (1, 3)                    -- TRUE
  (1, 2) IN ((3, 4), (1, 2))                          -- TRUE
  (x, y) IN (SELECT a, b FROM t)
  (x, y) = (SELECT a, b FROM t WHERE id = 1)
  (1, CAST(NULL AS INT)) = (1, 2)                     -- UNKNOWN

A subquery with more than one column is a row in the places where you can
compare a row (or in a ``VALUES``), see `Row Subquery`_.

CASE
----

.. code-block:: text

  CASE X WHEN Y1 [ , Y2 ... ] THEN R1 [ WHEN ... THEN R2 ... ] [ ELSE R ] END

  CASE WHEN C1 THEN R1 [ WHEN C2 THEN R2 ... ] [ ELSE R ] END

The first form (a simple ``CASE``) returns the result for the first ``WHEN``
that matches ``X``. ``X`` is only evaluated once. Each ``Y`` is either:

- A value (or a row), which matches if it is equal to ``X``. ``NULL`` is never
  equal to anything, so ``CASE NULL WHEN NULL ...`` does not match.
- The rest of a predicate, with ``X`` as the missing left side. It matches if
  the predicate is ``TRUE``. The predicate is a comparison (such as ``> 5``),
  ``[ NOT ] BETWEEN``, ``[ NOT ] IN``, ``[ NOT ] LIKE``,
  ``[ NOT ] SIMILAR TO``, ``[ NOT ] LIKE_REGEX``, ``IS [ NOT ] NULL``,
  ``IS [ NOT ] DISTINCT FROM``, ``OVERLAPS`` or a quantified comparison (such as
  ``= ANY (SELECT ...)``).

A ``WHEN`` with more than one ``Y`` matches if any of them do. If any ``Y`` is
an ``OVERLAPS`` (so ``X`` is a period, such as ``(start_date, end_date)``), then
every ``Y`` must be.

A ``?`` parameter as ``X`` gets a type that can hold every value it is compared
with, so in ``CASE ? WHEN 1 THEN 'a' WHEN > 2.5 THEN 'b' END`` it is a
``NUMERIC``.

The second form (a searched ``CASE``) returns the result for the first ``WHEN``
condition that is ``TRUE``. Conditions that are ``FALSE`` or ``UNKNOWN`` are
skipped.

If nothing matches, the ``ELSE`` result is returned, or ``NULL`` if there is no
``ELSE``. A result can be ``NULL``, but at least one of them must be something
else. The results must have compatible types, and the ``CASE`` has a type that
can hold any of them, like ``COALESCE``.

You cannot use ``NEXT VALUE FOR`` in a ``CASE`` (or ``NULLIF`` or
``COALESCE``), because the other values decide if it is evaluated.

*Examples*

.. code-block:: sql

  CASE 2 WHEN 1 THEN 10 WHEN 2 THEN 20 ELSE 0 END               -- 20
  CASE 3 WHEN 1 THEN 'one' END                                 -- NULL
  CASE 7 WHEN < 5 THEN 'low' WHEN BETWEEN 5 AND 9 THEN 'mid' END -- 'mid'
  CASE 3 WHEN 1, 2, 3 THEN 'small' ELSE 'big' END              -- 'small'
  CASE name WHEN IS NULL THEN 'unknown' WHEN LIKE 'A%' THEN 'A' END
  CASE x WHEN IS NOT DISTINCT FROM y THEN 'same' ELSE 'different' END
  CASE (start_date, end_date) WHEN OVERLAPS (DATE '2020-01-01', DATE '2020-12-31') THEN '2020' END
  CASE WHEN 5 > 10 THEN 'big' ELSE 'small' END                 -- 'small'

CAST
----

.. code-block:: text

  CAST(X AS type)

  X::type

``CAST`` converts ``X`` to a different type. See :doc:`type-conversion` for
the conversions that are permitted. ``CAST(NULL AS type)`` is a ``NULL`` of that type.

``X::type`` is the PostgreSQL shorthand for ``CAST(X AS type)``. It is a vsql
extension and not standard SQL, flagged with the Feature ID ``V303-01`` (see
:doc:`sql-flagging`). Like PostgreSQL, it only applies to the value just before
it (such as a name, a literal, a function call or anything in parentheses), so
``-1::INT`` is ``-CAST(1 AS INT)``, and ``(1 + 2)::BIGINT`` casts the sum.

*Examples*

.. code-block:: sql

  CAST('12' AS INT)          -- 12
  '12'::INT                  -- 12
  '7.9'::NUMERIC(3, 1)::INT  -- 7

EXISTS
------

.. code-block:: text

  EXISTS ( <query> )

Returns ``TRUE`` if the subquery returns any rows, otherwise ``FALSE``. It is
never ``UNKNOWN``, and the subquery can have any number of columns.

*Examples*

.. code-block:: sql

  EXISTS (SELECT * FROM products WHERE price > 100)
  EXISTS (VALUES 1)                                    -- TRUE
  NOT EXISTS (SELECT * FROM products)

IS NULL
-------

.. code-block:: text

  X IS [ NOT ] NULL
  ( X1 , X2 [ , X3 ... ] ) IS [ NOT ] NULL
  ROW ( X1 [ , X2 ... ] ) IS [ NOT ] NULL

Tests if ``X`` is (or is not) ``NULL``.

For a row, ``IS NULL`` is ``TRUE`` only if every value is ``NULL``, and
``IS NOT NULL`` is ``TRUE`` only if none of the values are ``NULL``. So a row
that contains some ``NULL`` values is neither, and ``NOT (... IS NULL)`` is not
the same as ``... IS NOT NULL``.

*Examples*

.. code-block:: sql

  (1, 2) IS NOT NULL                                   -- TRUE
  (CAST(NULL AS INT), CAST(NULL AS INT)) IS NULL       -- TRUE
  (1, CAST(NULL AS INT)) IS NULL                       -- FALSE
  (1, CAST(NULL AS INT)) IS NOT NULL                   -- FALSE

LIKE
----

.. code-block:: text

  X [ NOT ] LIKE Y [ ESCAPE Z ]

Tests if ``X`` matches the pattern ``Y``, such as to test the prefix or suffix
of a string.

The pattern always matches the full string (not a part of it), and it is
case-sensitive. You can use these characters in ``Y``:

.. list-table::
   :header-rows: 1

   * - Operator
     - Description

   * - ``%``
     - Matches any sequence of zero or more characters.
   * - ``_``
     - Matches any one character.

``ESCAPE`` sets an escape character ``Z``, which must be exactly one character.
Otherwise, it is a ``22019`` error (invalid escape character). In ``Y``, the
escape character and then ``%``, ``_`` or the escape character matches that
character. Any other use of the escape character in ``Y`` is a ``22025`` error
(invalid escape sequence).

A pattern that is made from a column or a parameter needs its ``%``, ``_`` and
escape characters to be escaped, so that they match only themselves.
:ref:`LIKE_ESCAPE <functions-quoting-and-escaping:LIKE_ESCAPE>` does that, such as
``name LIKE LIKE_ESCAPE(prefix) || '%' ESCAPE '\'``.

*Examples*

.. code-block:: sql

  'a' LIKE 'a'                  -- TRUE
  'a' LIKE 'A'                  -- FALSE
  'ab' LIKE 'a_'                -- TRUE
  'abc' LIKE 'a_'               -- FALSE
  'acdeb' LIKE 'a%b'            -- TRUE
  'abc' NOT LIKE 'a%'           -- FALSE
  '100%' LIKE '%!%' ESCAPE '!'  -- TRUE
  '100' LIKE '%!%' ESCAPE '!'   -- FALSE

ILIKE
-----

.. code-block:: text

  X [ NOT ] ILIKE Y [ ESCAPE Z ]

``ILIKE`` is a vsql extension and not standard SQL. The SQL flagger shows the
Feature ID ``V302-01`` for it (see :doc:`sql-flagging`).

It is the same as `LIKE`_ (also ``%``, ``_``, ``ESCAPE`` and ``NULL``), but it
ignores case. Characters are the same if ``UPPER`` or ``LOWER`` makes them the
same (see :doc:`functions-string`). Thus, it uses the full case maps of
Unicode. A character that ``UPPER`` and ``LOWER`` do not change (such as
``ⓐ``) matches only itself.

With a full case map, one character can match more than one character, such as
``ß`` and ``SS``. But the wildcards still work on the characters of ``X``. Thus,
``ß`` is one character for ``_``, and a wildcard cannot match a part of it.

vsql finds the escape character in ``Y`` before it ignores case. Thus, if ``Z``
is ``x``, then ``X`` in ``Y`` is not an escape character.

``ilike`` is not a reserved word, so you can also use it as a name (also as an
alias without ``AS``). It is the operator if it is between two values. But
there are two exceptions:

- A column named ``ADD``, ``CONNECTION``, ``CONSTRAINTS``, ``SCHEMA`` or
  ``SEQUENCE`` on the left of ``ILIKE`` must be in quotes (``"SEQUENCE"``).
- A pattern that starts with a reserved word must be a function that can
  return a character string (such as ``UPPER`` or ``CAST``), or be in
  parentheses.

*Examples*

.. code-block:: sql

  'a' ILIKE 'A'                  -- TRUE
  'a' NOT ILIKE 'A'              -- FALSE
  'ABC' ILIKE 'a_c'              -- TRUE
  'ACDEB' ILIKE 'a%b'            -- TRUE
  'ÉCOLE' ILIKE 'école'          -- TRUE
  'straße' ILIKE 'STRASSE'       -- TRUE
  'ß' ILIKE '_'                  -- TRUE
  'SS' ILIKE '_'                 -- FALSE
  'ß' ILIKE 'S%'                 -- FALSE
  '100%' ILIKE '%!%' ESCAPE '!'  -- TRUE

MATCH
-----

.. code-block:: text

  X MATCH [ UNIQUE ] [ SIMPLE | PARTIAL | FULL ] ( <query> )
  ( X1 , X2 [ , X3 ... ] ) MATCH [ UNIQUE ] [ SIMPLE | PARTIAL | FULL ] ( <query> )

Returns ``TRUE`` if a row of the subquery is equal to ``X``, otherwise
``FALSE``. It is never ``UNKNOWN``. The subquery must have the same number of
columns as ``X``, and you must be able to compare their values. With ``UNIQUE``, exactly
one row of the subquery must be equal. The ``NULL`` values of ``X`` depend on
the match type:

- ``SIMPLE`` (the default) is ``TRUE`` if ``X`` has a ``NULL`` in any column.
- ``PARTIAL`` only compares the columns that are not ``NULL``, and is ``TRUE``
  if every column is ``NULL``.
- ``FULL`` is ``TRUE`` if every column is ``NULL``, and ``FALSE`` if only some
  of them are.

These are the same rules as the ``MATCH`` of a ``FOREIGN KEY`` (see
:doc:`create-table`).

*Examples*

.. code-block:: sql

  (1, 2) MATCH (VALUES ROW(1, 2), ROW(3, 4))                        -- TRUE
  (1, CAST(NULL AS INT)) MATCH (VALUES ROW(5, 6))                   -- TRUE
  (1, CAST(NULL AS INT)) MATCH PARTIAL (VALUES ROW(1, 2))           -- TRUE
  (1, CAST(NULL AS INT)) MATCH FULL (VALUES ROW(1, 2))              -- FALSE
  1 MATCH UNIQUE (VALUES 1, 1)                                      -- FALSE

NEXT VALUE FOR
--------------

.. code-block:: text

  NEXT VALUE FOR X

Returns the next value for a SEQUENCE called ``X``. You can use it in the
select list of a query, or the ``VALUES`` of an :doc:`insert`. You cannot use it
in a ``VALUES`` that is a query. To get only the next value, select it from a
table with one row, such as ``(VALUES 1) AS t``.

In one row, all ``NEXT VALUE FOR`` expressions for the same sequence return the
same value. Each new row gets the next value. ``CURRVAL`` and ``LASTVAL``
return the last value of the session (see :ref:`functions-sequences:CURRVAL`).

You cannot use ``NEXT VALUE FOR`` in a subquery (such as in ``EXISTS`` or a
derived table), or on a side of a ``UNION``, ``EXCEPT`` or ``INTERSECT``. This
is because the query around it sets how many times it is evaluated.

*Examples*

.. code-block:: sql

  CREATE SEQUENCE my_sequence;
  SELECT NEXT VALUE FOR my_sequence FROM (VALUES 1) AS t;
  SELECT NEXT VALUE FOR my_sequence, NEXT VALUE FOR my_sequence FROM (VALUES 1) AS t;
  -- msg: CREATE SEQUENCE 1
  -- COL1: 1
  -- COL1: 2 COL2: 2

Scalar Subquery
---------------

.. code-block:: text

  ( <query> )

You can use a subquery as a value anywhere that you can use an expression. For
example, in a comparison (``x = (SELECT MAX(x) FROM t)``), the select list or
the ``SET`` of an ``UPDATE``. It must have one column. Its value is the value
of that column in its only row. It is ``NULL`` if there are no rows. More than
one row is a ``21000`` error (cardinality violation).

You cannot use a subquery in a ``CHECK`` constraint, or in the argument of an
aggregate function (such as ``MAX``).

Row Subquery
------------

.. code-block:: text

  ( <query> )

You can use a subquery with more than one column as a row:

- in a comparison of rows (``(a, b) = (SELECT x, y FROM t WHERE id = 1)``)
- as a row that you compare with ``BETWEEN``, ``IN``, ``IS DISTINCT FROM``,
  ``IS NULL``, ``ALL``, ``SOME`` or ``ANY``
- as the operand of a ``CASE`` (or a value that it is compared with)
- as a row of a ``VALUES``

It is the values of its only row. If there are no rows,
every value is ``NULL``, and more than one row is a ``21000`` cardinality violation
error.

*Examples*

.. code-block:: sql

  SELECT * FROM t WHERE (a, b) = (SELECT x, y FROM u WHERE id = 1);
  VALUES CASE (SELECT x, y FROM u WHERE id = 1) WHEN (1, 2) THEN 'yes' END;
  VALUES (SELECT x, y FROM u WHERE id = 1), (5, 6);

Correlated Subqueries
---------------------

Any subquery (also in ``EXISTS``, ``UNIQUE``, ``IN``, ``ALL`` and ``SOME``)
can refer to the columns of the queries around it, such as ``t1.x`` in:

.. code-block:: sql

  SELECT * FROM t1 WHERE EXISTS (SELECT * FROM t2 WHERE t2.x = t1.x)

The subquery is evaluated for each row of the outer query. A column name is
found in the innermost query that has it, so ``x`` would be ``t2.x`` above. Use
a correlation name to tell apart the same table, such as
``SELECT * FROM t AS a WHERE EXISTS (SELECT * FROM t AS b WHERE b.x > a.x)``.

In a grouped query (or ``HAVING``), a column of the outer query must be one of
its ``GROUP BY`` columns.

An aggregate function of only outer columns (such as
``SELECT (SELECT MAX(t1.x) FROM t2) FROM t1``) is an aggregate of the outer
query. Thus, the outer query is grouped (like any other aggregate function in
its select list), and the subquery uses the result. It cannot be in the
``WHERE`` or a join condition of the outer query. An aggregate function that
also uses a column of the subquery (such as ``MAX(t2.z + t1.x)``) is an
aggregate of the subquery.

An aggregate function without columns in a ``VALUES`` subquery (such as
``SELECT (VALUES COUNT(*)) FROM t``) is also an aggregate of the query around
the subquery. This is because a ``VALUES`` does not have rows to aggregate.

*Examples*

.. code-block:: sql

  SELECT * FROM products WHERE price = (SELECT MAX(price) FROM products)
  VALUES (SELECT COUNT(*) FROM products) + 1
  VALUES (SELECT x FROM t WHERE x > 100)               -- NULL (no rows)

SIMILAR TO
----------

.. code-block:: text

  X [ NOT ] SIMILAR TO Y [ ESCAPE Z ]

Tests if ``X`` matches the SQL regular expression ``Y``. The pattern of ``Y`` is
a superset of the pattern of ``LIKE``, and is more like a regular expression.
:ref:`regular-expressions:SQL Regular Expressions` gives the syntax of the
pattern, and :doc:`regular-expressions` compares it with ``LIKE_REGEX``.

The pattern always matches the full string (not a part of it), and it is
case-sensitive. Unlike ``LIKE``, the spaces at the end do not have an effect
(the same as ``=``), so ``'a ' SIMILAR TO 'a'`` is true. This also applies to
the spaces that a pattern can match. Thus, ``'a' SIMILAR TO 'a_'`` is true,
because ``_`` can match a space.

The characters ``[ ] ( ) | ^ - + * _ % ? {`` always have a special meaning. A
pattern that uses them in a different way, or that is not complete (such as
``'(a'``), is an invalid regular expression (``2201B``). The repeat counts for
``{m}`` must be at least 1.

``ESCAPE`` sets an escape character ``Z``, which must be exactly one character.
Otherwise, it is a ``22019`` error (invalid escape character). In ``Y``, the
escape character matches the next character, if it is one of the special
characters or the escape character (also inside brackets). Any other use of the
escape character is an error:

.. list-table::
   :header-rows: 1

   * - SQLSTATE
     - Cause

   * - ``2201B``
     - The escape character is not a special character (invalid regular
       expression).

   * - ``2200C``
     - The escape character is a special character (invalid use of escape
       character).

   * - ``2200B``
     - The escape character is ``:``, and the pattern has a class such as
       ``[:ALPHA:]`` (escape character conflict).

A pattern that is made from a column or a parameter needs its special characters
and escape characters to be escaped. Otherwise, a value such as ``C++`` is an
invalid regular expression (``2201B``), and a ``%`` matches too much.
:ref:`SIMILAR_ESCAPE <functions-quoting-and-escaping:SIMILAR_ESCAPE>` does that, such as
``name SIMILAR TO '%(' || SIMILAR_ESCAPE(word) || ')%' ESCAPE '\'``.

*Examples*

.. code-block:: sql

  'abc' SIMILAR TO 'abc'                                           -- TRUE
  'abc' SIMILAR TO '_b_'                                           -- TRUE
  'abc' SIMILAR TO '_A_'                                           -- FALSE
  'abc' SIMILAR TO '%(b|d)%'                                       -- TRUE
  'abc' SIMILAR TO '(b|c)%'                                        -- FALSE
  'AbcAbcdefgefg12efgefg12' SIMILAR TO '((Ab)?c)+d((efg)+(12))+'   -- TRUE
  'aaaaaab11111xy' SIMILAR TO 'a{6}_[0-9]{5}(x|y){2}'              -- TRUE
  '1+2' SIMILAR TO '[0-9]!+[0-9]' ESCAPE '!'                       -- TRUE
  '$0.87' SIMILAR TO '$[0-9]+(.[0-9][0-9])?'                       -- TRUE
  'abab' SIMILAR TO '%a%b'                                         -- TRUE
  'A1' SIMILAR TO '[[:UPPER:]][^a-z]'                              -- TRUE

LIKE_REGEX
----------

.. code-block:: text

  X [ NOT ] LIKE_REGEX Y [ FLAG Z ]

Tests if the XQuery regular expression ``Y`` matches a part of ``X``, the same
as ``fn:matches`` in XQuery. Unlike ``SIMILAR TO``, it is true when only a part
of ``X`` matches. Thus, ``'banana' LIKE_REGEX 'an'`` is true, and ``'^an'``
anchors the match to the start of ``X``. The syntax of the regular expression is
the same as for the regex functions (see
:ref:`regular-expressions:XQuery Regular Expressions`).

``FLAG`` is a string of XQuery option flags (see
:ref:`regular-expressions:Flags`).

A pattern that is not a valid XQuery pattern is a ``2201S`` error. A flag that
is not an XQuery option flag is a ``2201T`` error. A ``NULL`` value, pattern or
flag makes the result ``UNKNOWN``.

*Examples*

.. code-block:: sql

  'banana' LIKE_REGEX 'an'                  -- TRUE
  'banana' LIKE_REGEX '^an'                 -- FALSE
  'BANANA' LIKE_REGEX 'an' FLAG 'i'         -- TRUE
  'abc' NOT LIKE_REGEX '[0-9]'              -- TRUE

UNIQUE
------

.. code-block:: text

  UNIQUE [ NULLS [ NOT ] DISTINCT ] ( <query> )

Returns ``TRUE`` if no two rows of the subquery are equal, otherwise ``FALSE``.
It is never ``UNKNOWN``, and the subquery can have any number of columns. Values
are equal when ``=`` is ``TRUE`` for them, so ``1.5`` and ``1.50`` are the same.
A row that contains a ``NULL`` is never equal to a different row
(``NULLS DISTINCT``). The SQL standard lets each database choose this when it
is not specified. It is ``TRUE`` when there are no rows.

With ``NULLS NOT DISTINCT``, a ``NULL`` is equal to a different ``NULL``. Thus,
rows with ``NULL`` in the same columns (and the same other values) are equal.
``NULLS DISTINCT`` is the same as no ``NULLS`` clause.

*Examples*

.. code-block:: sql

  UNIQUE (SELECT email FROM customers)
  UNIQUE NULLS NOT DISTINCT (VALUES CAST(NULL AS INT), CAST(NULL AS INT)) -- FALSE
  UNIQUE (VALUES ROW(1, 'a'), ROW(1, 'b'))             -- TRUE
  UNIQUE (VALUES 1, 1)                                 -- FALSE
  UNIQUE (VALUES CAST(NULL AS INT), CAST(NULL AS INT)) -- TRUE
  NOT UNIQUE (SELECT * FROM products)
