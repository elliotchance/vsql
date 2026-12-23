.. vernacular: checked

Prepared Statements
===================

.. contents::

A prepared statement is parsed and validated one time, but not executed. Then
you can execute it many times with different values for its dynamic parameters
(each ``?`` in the statement).

The name of a dynamic parameter is its position in the statement: the first
``?`` is ``?1``, the second is ``?2``, and so on. Each execution must give a
value for every dynamic parameter.

In V, the ``Connection`` has a ``prepare()`` function. ``query()`` executes the
statement that it returns (see :ref:`language-v:Prepared Statements`):

.. code-block:: v

   mut stmt := db.prepare('SELECT * FROM people WHERE first_name = ?')!

   for name in ['Bob', 'Jane'] {
   	result := stmt.query({
   		'?1': vsql.new_varchar_value(name)
   	})!

   	for row in result {
   		println(row.get_string('FIRST_NAME')!)
   	}
   }

A connection also keeps a maximum of 256 of the statements that it parsed
(each with a maximum of 4096 bytes). It prefers the statements that run again.
Thus, ``prepare()`` and ``query()`` do not parse the same text again. Only the
result of the parse is kept. A statement is still planned each time that it is
executed, so it always uses the current tables and indexes. Thus, a statement
that runs many times is faster with dynamic parameters than with literal
values, which make each text different.

A prepared statement can also say which features outside of Core SQL it uses,
see :doc:`sql-flagging`.

The tables and columns that a query, ``INSERT``, ``UPDATE``, ``DELETE`` or
``DECLARE CURSOR`` uses must exist when it is prepared. Otherwise,
``prepare()`` returns the error (such as ``42P01`` for a table that does not
exist), also if the statement would not touch rows. A schema statement (such as
``CREATE TABLE``) is checked only when it is executed. Thus, you can prepare a
statement that uses the table that it creates only after it was executed.

The names are found again each time that the statement is executed. Thus, if a
table is dropped, the prepared statement returns an error until the table is
created again. Other errors (such as data types that do not match) are returned
only when the statement is executed, because they can depend on the values of
its dynamic parameters.

``parse()`` returns a statement that is only parsed, so its names are resolved
only when it is executed (``query()`` on the ``Connection`` does this).

A statement can have many dynamic parameters. This is also what
the :doc:`C library <language-c>` uses for ``SQLPrepare`` and ``SQLBindParameter``:

.. code-block:: v

   mut stmt := db.prepare('INSERT INTO people (first_name, age) VALUES (?, ?)')!

   stmt.query({
   	'?1': vsql.new_varchar_value('Bob')
   	'?2': vsql.new_integer_value(42)
   })!

A missing value is an error ``42P02``.

Numbered Parameters
-------------------

You can also write a dynamic parameter as ``$n``, as in PostgreSQL, where
``$1`` is ``?1``, ``$2`` is ``?2``, and so on. Unlike ``?``, you can use the
same ``$n`` more than one time, and each one is the same value:

.. code-block:: v
   :force:

   mut stmt := db.prepare('UPDATE settings SET enabled = $2 WHERE shop = $1 OR parent = $1')!

   stmt.query({
   	'?1': vsql.new_varchar_value('herb')
   	'?2': vsql.new_boolean_value(true)
   })!

Its data type comes from where it is first used, the same as a ``?`` (see
`Data Types`_). ``$n`` is not standard SQL, so the SQL flagger shows
``V304-01`` for it (see :doc:`sql-flagging`). A statement cannot use both ``?`` and ``$n`` (a
``42601`` error), and ``n`` must be from 1 to 65535. There can be gaps, such as
a statement with only ``$2``, but it still needs a value for ``?1``.

You cannot use a dynamic parameter where SQL permits only a literal, such as
the row count of ``OFFSET`` and ``FETCH FIRST``.

Data Types
----------

When the statement is prepared, the data type of each dynamic parameter comes
from where it is used. Its value is cast to that type (like a ``CAST``). For
example:

- ``x = ?``, ``x IN (?, ?)`` and ``x BETWEEN ? AND ?`` have the type of ``x``.
- ``INSERT INTO t (x) VALUES (?)`` and ``UPDATE t SET x = ?`` have the type of
  the column ``x``.
- ``CAST(? AS INTEGER)`` is an ``INTEGER``.
- ``x + ?`` (or ``-``, ``*``, ``/``) has the type of ``x``.
- ``x || ?``, ``x LIKE ?``, the argument of ``CHAR_LENGTH`` (or ``LENGTH``)
  and the value of ``SET SCHEMA ?``, ``SET CATALOG ?`` and ``SET NAMES ?`` are
  a ``CHARACTER VARYING``.
- An operand of ``AND``, ``OR`` and ``NOT``, and a ``WHERE`` or ``HAVING``, is
  a ``BOOLEAN``.
- A value in a ``VALUES``, ``CASE``, ``COALESCE`` or ``NULLIF`` has the type of
  the other values.
- The argument of a function has the type of its parameter, if it is the only
  function with that name and number of arguments.

So ``'42'`` can be the value for ``x = ?`` when ``x`` is an ``INTEGER``, and a
value that cannot be cast (such as ``'abc'``) is an error. A value of a type
that can never be cast to that type (such as a ``DOUBLE PRECISION`` for a
``DATE``) is a restricted data type attribute violation (``07006``).

Like any ``CAST``, a character or binary string that is too long for the type is
cut to its length with a warning (``01004``, string data, right truncation)
(ISO/IEC 9075-2:2023, 20.11, General Rules, 6.c.ii.2.B and 6.13, General
Rules, 11 to 13). Thus:

- A value for ``INSERT INTO t (x) VALUES (?)`` that is too long for ``x`` is
  cut before it is stored. The same value as a literal is the ``22001`` error
  of a store assignment.
- ``x = ?`` compares only the start of a value that is too long.

``dynamic_parameter_type()`` returns the type of a dynamic parameter:

.. code-block:: v

   mut stmt := db.prepare('SELECT * FROM people WHERE age > ?')!
   println(stmt.dynamic_parameter_type(1)?) // INTEGER

If vsql cannot find the type of a dynamic parameter, it is a syntax error
(``42601``) when the statement is prepared. Examples are ``VALUES ?``,
``SELECT ?``, ``ABS(?)`` and the two dynamic parameters in ``? + ?``. To give
it a type, use a ``CAST``, such as ``SELECT CAST(? AS INTEGER)``.

Only a query, ``INSERT``, ``UPDATE``, ``DELETE``, ``SET SCHEMA``,
``SET CATALOG`` and ``SET NAMES`` are checked like this when they are prepared.
A dynamic parameter in any other statement has the data type of its value. This
is also true for a statement that vsql cannot check yet (such as one from
``parse()`` that uses a table that does not exist yet).
