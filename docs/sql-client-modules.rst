.. vernacular: checked

SQL-Client Modules
==================

A C program can call the routines of libvsql (see :doc:`language-c`). It can
also have its SQL in an SQL-client module (ISO/IEC 9075-2, Clause 13, Feature
B112 "Module language C"). Each ``PROCEDURE`` in the module has one SQL
statement. ``vsql module`` compiles the module into a C header and a C source
file. Each procedure becomes a C function that executes its statement with
libvsql.

.. contents::

Example
-------

This is ``libvsql/module/example.mod``:

.. literalinclude:: ../libvsql/module/example.mod
   :language: sql

To compile it, use:

.. code-block:: sh

   vsql module example.mod

This makes ``example.h`` and ``example.c`` in the same folder. The header
declares a function for each procedure:

.. code-block:: c

   void open_database(char SQLSTATE[6], char file[404]);
   void create_items(char SQLSTATE[6]);
   void add_item(char SQLSTATE[6], long *id, char name[84], double *price, short *price_indicator);
   void change_prices(char SQLSTATE[6], double *factor);
   void get_item(char SQLSTATE[6], long *id, char name[84], double *price, short *price_indicator);
   void rows_changed(char SQLSTATE[6], long *rows);
   void error_message(char SQLSTATE[6], char message[804]);
   void commit_work(char SQLSTATE[6]);
   void close_database(char SQLSTATE[6]);

A program includes the header and calls the functions. After each call, it
examines the ``SQLSTATE`` (``"00000"`` is success, see :doc:`sqlstate`). This
is ``libvsql/module/example_main.c``:

.. literalinclude:: ../libvsql/module/example_main.c
   :language: c

Compile the generated source with the program, and link them with libvsql.
This is the same as for all programs that use libvsql (C99, or C++ with ``c++
-x c++``):

.. code-block:: sh

   cc example.c example_main.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o example
   ./example

From the root of the repository, ``make module-example`` compiles the module
and the program, and runs the program.

Modules
-------

A module starts with:

.. code-block:: text

   MODULE [ <name> ] [ NAMES ARE <character set> ]
   LANGUAGE C
   { SCHEMA <schema name> [ AUTHORIZATION <name> ] | AUTHORIZATION <name> }

The schema is the default schema of the statements in the module. Without
``SCHEMA``, it is the schema with the same name as the ``AUTHORIZATION``. The
schema must exist when the program makes its first SQL-connection. The reason
is that each SQL-connection starts with a ``SET SCHEMA`` (see
`Multiple Modules`_). For the default schema, use ``SCHEMA "PUBLIC"``.

``NAMES ARE`` gives the character set of the module (Feature F461 "Named
character sets"). The name can be ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT`` or
``SQL_IDENTIFIER``. The default is ``UTF8``. It is the character set of each
character string literal in the module that has no introducer.

All of these
character sets use UTF-8. With ``SQL_CHARACTER``, such a literal can have only
the characters of ``SQL_CHARACTER`` (see :doc:`text`). Other characters cause
the error ``22021`` when you compile the module. A different name causes
``2C000`` (invalid character set name).

Each procedure is:

.. code-block:: text

   PROCEDURE <name> ( <parameter> [, <parameter> ]... ) ;
     <statement> ;

The name of the procedure and the name of each parameter are also their names
in C. Thus, each name is a regular identifier (not a delimited identifier), and
it stays as you write it. One of the parameters must be ``SQLSTATE``. The
procedure sets it to the SQLSTATE of the statement. The other parameters are
``:name <data type>``, and the statement uses them as ``:name``. Each one has
this C type:

.. list-table::
  :header-rows: 1

  * - SQL data type
    - C data type

  * - ``CHARACTER(L)``
    - ``char name[(L + 1) * 4]``

  * - ``CHARACTER VARYING(L)``
    - ``char name[(L + 1) * 4]``

  * - ``BINARY(L)``
    - ``char name[L]``

  * - ``BINARY VARYING(L)``
    - ``void *name`` (see below)

  * - ``CHARACTER LARGE OBJECT(L)``
    - ``void *name`` (see below)

  * - ``BINARY LARGE OBJECT(L)``
    - ``void *name`` (see below)

  * - ``SMALLINT``
    - ``short *name``

  * - ``INTEGER``
    - ``long *name``

  * - ``BIGINT``
    - ``long long *name``

  * - ``REAL``
    - ``float *name``

  * - ``DOUBLE PRECISION``
    - ``double *name``

  * - ``BOOLEAN``
    - ``long *name`` (0 is FALSE)

A ``long`` can be wider than an ``INTEGER``, which is always 32 bits. A value
that is out of the range of ``INTEGER`` causes the ``SQLSTATE`` ``22003``.

The other data types (such as ``NUMERIC`` and ``DATE``) have no C type. The
length of a string is in characters, and a character is up to 4 bytes (in
UTF-8). Thus, a ``CHARACTER(L)`` or ``CHARACTER VARYING(L)`` can hold all
values of L characters, followed by the null character. A value of more than L
characters is cut to its first L characters. A string must end with a null
character in its length. If not, the ``SQLSTATE`` is ``22024`` (unterminated C
string).

A binary string is a number of octets, without a null character. A
``BINARY(L)`` is all of its L octets. If a value has fewer octets, ``X'00'``
octets fill the remaining length. A ``BINARY VARYING(L)`` is a pointer to a
struct that has its length in octets and its octets (``name`` is the name of
the parameter):

.. code-block:: c

   struct {
     long name_reserved;
     unsigned long name_length;
     char name_data[L];
   } name;

A value of more than L octets is cut to its first L octets. This causes the
warning ``01004``, and sets the indicator parameter to the length of the value
in octets. You cannot assign a binary string to, or from, a different data
type.

A ``BINARY LARGE OBJECT(L)`` (or ``BLOB(L)``) is the same as a ``BINARY
VARYING(L)``. A ``CHARACTER LARGE OBJECT(L)`` (or ``CLOB(L)``) is the same
type of struct, but its length is in characters.

Its data has ``L * 4`` octets,
without a null character. Thus, it can hold all values of L characters. A value
of more than L characters is cut to its first L characters. This causes the
warning ``01004``, and sets the indicator parameter to the length of the value
in characters. The length of a large object must be a number, without ``K``,
``M`` or ``G``. There are no locators.

The national character set is also UTF-8. Thus, these types are the same as
their ``CHARACTER`` types:

- ``NATIONAL CHARACTER(L)`` (or ``NCHAR(L)``) is ``CHARACTER(L)``.
- ``NATIONAL CHARACTER VARYING(L)`` (or ``NCHAR VARYING(L)``) is
  ``CHARACTER VARYING(L)``.
- ``NATIONAL CHARACTER LARGE OBJECT(L)`` (or ``NCLOB(L)``) is ``CHARACTER
  LARGE OBJECT(L)``.

A character parameter can also have a ``CHARACTER SET`` clause after its data
type (Feature F461 "Named character sets"), such as ``:a CHARACTER(5)
CHARACTER SET UTF8``. The name can be ``UTF8``, ``SQL_CHARACTER``, ``SQL_TEXT``
or ``SQL_IDENTIFIER``. The clause does not change the C type. A different name
causes ``2C000`` (invalid character set name).

A parameter can be NULL with an indicator parameter (a ``SMALLINT``,
``INTEGER`` or ``BIGINT``). Write it after the parameter, as ``:name INDICATOR
:indicator`` (or only ``:name :indicator``). When the indicator is negative,
the value is NULL. If the parameter is all of the value of a column in an
``INSERT`` or ``UPDATE``, the indicator must be ``-1`` for NULL. A value less
than ``-1`` causes ``22010`` (invalid indicator parameter value).

Statements
----------

A statement can be each statement that vsql has, but not a query (``SELECT``
or ``VALUES``). To get one row, use ``SELECT ... INTO``. To get each row, use a
cursor (see `Cursors`_). A statement can also be one of these connection
statements:

- ``CONNECT TO <server> [ AS <name> ] [ USER <user> ]`` or ``CONNECT TO
  DEFAULT``. The server is the path to a database file (or ``:memory:``). Each
  value is a string, or a ``CHARACTER`` or ``CHARACTER VARYING`` parameter.
  Without ``AS``, the name is the server. Thus, the server must also be a
  valid name. If not, the ``SQLSTATE`` is ``2E000``.
- ``SET CONNECTION <name>`` or ``SET CONNECTION DEFAULT``.
- ``DISCONNECT <name>``, ``DISCONNECT DEFAULT``, ``DISCONNECT CURRENT`` or
  ``DISCONNECT ALL``.

``SELECT ... INTO`` (ISO/IEC 9075-2, 14.7, Feature E111 "Single row SELECT
statement") is a ``SELECT`` with ``INTO`` and a parameter for each column,
before the ``FROM``:

.. code-block:: text

   SELECT [ DISTINCT | ALL ] <select list>
   INTO <parameter> [, <parameter> ]...
   FROM ... [ WHERE ... ] [ GROUP BY ... ] [ HAVING ... ]

Each parameter is ``:name``, with an optional indicator parameter (``:name
INDICATOR :indicator`` or ``:name :indicator``). The statement sets it to the
value of its column. The statement cannot have ``UNION``, ``EXCEPT``,
``INTERSECT``, ``ORDER BY``, ``OFFSET`` or ``FETCH``. The ``SQLSTATE`` is one
of these:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - When

  * - ``00000``
    - There is one row.

  * - ``02000`` (no data)
    - There are no rows. The parameters do not change.

  * - ``21000`` (cardinality violation)
    - There is more than one row.

  * - ``22002`` (null value, no indicator parameter)
    - A value is NULL, and its parameter has no indicator parameter. An
      indicator parameter gets ``-1`` for a NULL value, and ``0`` for other
      values.

  * - ``01004`` (string data, right truncation)
    - A string is too long for its parameter. The statement cuts the string,
      and sets its indicator (if there is one) to the length in characters of
      all of the string.

  * - ``22022`` (indicator overflow)
    - That length is too large for the indicator parameter.

  * - ``07002``
    - The number of columns is not the number of parameters. Without an
      asterisk (``*``) in the select list, this is an error when you compile
      the module.

A ``CHARACTER(L)`` or ``CHARACTER VARYING(L)`` parameter gets spaces at its
end, to a length of L characters. Thus, ``'abc'`` in a ``VARCHAR(5)``
parameter is the C string ``"abc  "``. This applies to each string that goes
back to C, such as with ``FETCH``, ``GET DESCRIPTOR`` or ``GET DIAGNOSTICS``.

Cursors
-------

Declare a cursor (ISO/IEC 9075-2, 14.1, Feature E121 "Basic cursor support")
in the module, before the procedures that use it:

.. code-block:: text

   DECLARE <cursor name> CURSOR [ WITH HOLD | WITHOUT HOLD ] FOR <query>
     [ FOR READ ONLY | FOR UPDATE [ OF <column name> [, <column name> ]... ] ] ;

One procedure, and only one, must open the cursor. The query can use the
parameters of that procedure. The procedures use the cursor with these
statements (see :doc:`cursors`):

.. code-block:: text

   OPEN <cursor name>
   FETCH [ [ NEXT ] FROM ] <cursor name> INTO <parameter> [, <parameter> ]...
   CLOSE <cursor name>
   DELETE FROM <table name> [ [ AS ] <correlation name> ] WHERE CURRENT OF <cursor name>
   UPDATE <table name> [ [ AS ] <correlation name> ] SET ... WHERE CURRENT OF <cursor name>

``FETCH`` moves to the next row and sets the parameters to its values, the same
as ``SELECT ... INTO``. After the last row, the ``SQLSTATE`` is ``02000`` (no
data). A cursor that is not open causes ``24000`` (invalid cursor state). An
``OPEN`` of a cursor that is open also causes ``24000``.

Each SQL-connection
has its own cursors. A ``COMMIT`` closes each cursor that is not ``WITH
HOLD``, and a ``ROLLBACK`` closes all of them. ``FOR READ ONLY`` and ``FOR
UPDATE`` set if you can update with the cursor, and which columns a positioned
``UPDATE`` can set. This is the same as for all cursors.

.. code-block:: sql

   DECLARE expensive CURSOR FOR
     SELECT name, price FROM products WHERE price > :min;

   PROCEDURE open_expensive (SQLSTATE, :min DOUBLE PRECISION);
     OPEN expensive;

   PROCEDURE next_expensive (SQLSTATE, :name VARCHAR(50), :price DOUBLE PRECISION);
     FETCH expensive INTO :name, :price;

   PROCEDURE discount_expensive (SQLSTATE);
     UPDATE products SET price = price * 0.9 WHERE CURRENT OF expensive;

   PROCEDURE close_expensive (SQLSTATE);
     CLOSE expensive;

``GET DIAGNOSTICS`` (ISO/IEC 9075-2, 23.1, Feature F120 "Get diagnostics
statement") gets data about the last statement that was not ``GET
DIAGNOSTICS``:

.. code-block:: text

   GET DIAGNOSTICS <parameter> = <item> [, <parameter> = <item> ]...
   GET DIAGNOSTICS CONDITION <number> <parameter> = <item> [, <parameter> = <item> ]...

The first form gets data about the statement:

.. list-table::
  :header-rows: 1

  * - Item
    - Value

  * - ``NUMBER``
    - The number of conditions (``0`` for success).

  * - ``MORE``
    - ``Y`` if the statement raised more conditions than the
      ``DIAGNOSTICS SIZE``, or ``N`` if not.

  * - ``COMMAND_FUNCTION``
    - The statement, such as ``INSERT`` or ``UPDATE WHERE``.

  * - ``COMMAND_FUNCTION_CODE``
    - The code of the statement, such as ``50`` for ``INSERT``.

  * - ``DYNAMIC_FUNCTION``
    - The statement that ``EXECUTE`` or ``EXECUTE IMMEDIATE`` executed (see
      `Dynamic SQL`_). ``DYNAMIC_FUNCTION_CODE`` is its code. For other
      statements, it is empty, and the code is ``0``.

  * - ``ROW_COUNT``
    - The number of rows that the statement inserted, updated or deleted.

  * - ``TRANSACTIONS_COMMITTED``
    - ``1`` if the statement committed a transaction, or ``0`` if not.

  * - ``TRANSACTIONS_ROLLED_BACK``
    - ``1`` if the statement rolled back a transaction, or ``0`` if not.

  * - ``TRANSACTION_ACTIVE``
    - ``1`` if there is a transaction now, or ``0`` if not.

The second form gets data about a condition (an error or a warning). The number
is from ``1`` to ``NUMBER``. It is an integer, or a ``SMALLINT``, ``INTEGER``
or ``BIGINT`` parameter. Condition ``1`` is the one in the ``SQLSTATE`` of the
statement. A different number causes ``35000`` (invalid condition number).

.. list-table::
  :header-rows: 1

  * - Item
    - Value

  * - ``RETURNED_SQLSTATE``
    - The SQLSTATE of the condition.

  * - ``MESSAGE_TEXT``
    - The message.

  * - ``MESSAGE_LENGTH``
    - The length of the message in characters.

  * - ``MESSAGE_OCTET_LENGTH``
    - The length of the message in bytes.

  * - ``CONDITION_NUMBER``
    - The number of the condition.

  * - ``CLASS_ORIGIN``
    - ``ISO 9075`` if the SQL standard defines the first two characters of
      the SQLSTATE, or ``vsql`` if not.

  * - ``SUBCLASS_ORIGIN``
    - The same as ``CLASS_ORIGIN``, for the last three characters.

  * - ``CONNECTION_NAME``
    - The name of the SQL-connection (``DEFAULT`` for the default
      SQL-connection).

  * - ``SERVER_NAME``
    - The server of the SQL-connection.

  * - ``CONSTRAINT_NAME``
    - The constraint that the statement violated (for an SQLSTATE that
      starts with ``23``, or for ``40002``).

  * - ``CONSTRAINT_SCHEMA``
    - The schema of the constraint.

  * - ``CONSTRAINT_CATALOG``
    - The catalog of the constraint.

  * - ``CURSOR_NAME``
    - The cursor (for an SQLSTATE of ``01001`` or ``24000``).

  * - ``TABLE_NAME``
    - One of these, or empty:
      
      - The table of the violated constraint (for an SQLSTATE that starts
        with ``23``, or for ``40002``).
      - The table that does not exist (for ``42P01``).
      - The table that does not have the column (for ``42703``, if vsql
        looked for the column in one table).

  * - ``SCHEMA_NAME``
    - The schema of the table.

  * - ``CATALOG_NAME``
    - The catalog of the table.

  * - ``COLUMN_NAME``
    - The column that does not exist (for ``42703``).

The other condition items (``PARAMETER_MODE``, ``PARAMETER_NAME``,
``PARAMETER_ORDINAL_POSITION``, ``ROUTINE_CATALOG``, ``ROUTINE_NAME``,
``ROUTINE_SCHEMA``, ``SPECIFIC_NAME``, ``TRIGGER_CATALOG``, ``TRIGGER_NAME``
and ``TRIGGER_SCHEMA``) are always empty (or ``0``).

Outside of a module, ``DIAGNOSTICS`` and the other diagnostics functions give
the same items (see :doc:`functions-diagnostics`).

Put a number in a ``SMALLINT``, ``INTEGER`` or ``BIGINT`` parameter, and a
string in a ``CHARACTER`` or ``CHARACTER VARYING`` parameter. If a string is
too long, the statement cuts it, and the ``SQLSTATE`` is ``01004``. vsql does
not have ``GET DIAGNOSTICS ... = ALL``.

If the first statement is not a connection statement, it connects to
``DEFAULT``, which is a new in-memory database. Each SQL-connection has its own
transaction. The first statement (or ``START TRANSACTION``) starts it, and
``COMMIT`` or ``ROLLBACK`` ends it. ``SET TRANSACTION`` does not start a
transaction, also in ``EXECUTE IMMEDIATE`` or a prepared statement. The
transaction uses the access mode, isolation level and ``DIAGNOSTICS SIZE`` of a
``START TRANSACTION``.

A transaction can include more than one SQL-connection, the same as for the
SQL/CLI (see :c:func:`SQLEndTran`). Thus, you can use a connection statement
while there is a transaction. But you cannot disconnect a connection that has
a transaction (``25001``).

When the program exits, each SQL-connection disconnects, and a transaction that
is not committed is rolled back.

Dynamic SQL
-----------

Dynamic SQL (ISO/IEC 9075-2, Clause 20, Feature B031 "Basic dynamic SQL") runs
a statement that the program gets when it runs. The statement is a string, or a
``CHARACTER`` or ``CHARACTER VARYING`` parameter. It has a ``?`` for each value
that the program gives when it executes the statement:

.. code-block:: text

   EXECUTE IMMEDIATE <statement>
   PREPARE <statement name> FROM <statement>
   EXECUTE <statement name> [ INTO <targets> ] [ USING <values> ]
   DEALLOCATE PREPARE <statement name>

``EXECUTE IMMEDIATE`` executes a statement that has no ``?`` and is not a
query. If not, the ``SQLSTATE`` is ``42000``. ``PREPARE`` checks a statement
and keeps it with a name, so that you can execute it many times. It replaces a
statement with the same name. The name is in the module, which must have a
``PREPARE`` for each name that it uses.

``<values>`` is a parameter for each ``?``, and ``<targets>`` is a parameter
for each column of a query. A parameter can have an indicator parameter, the
same as for ``SELECT ... INTO``. Each of the two can also be ``SQL DESCRIPTOR
<descriptor name>`` (see below).

You can execute a query only with ``INTO``, and only when it is a ``SELECT``
that ``SELECT ... INTO`` can have. If not, the ``SQLSTATE`` is ``07007`` or
``07003``. The results are the same as for ``SELECT ... INTO``. These are the
other errors:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``26000`` (invalid SQL statement name)
    - This SQL-connection did not prepare the statement.

  * - ``07001``
    - The number of ``<values>`` is not the number of ``?``.

  * - ``07004``
    - There is a ``?``, but there is no ``USING``.

  * - ``07002``
    - The number of ``<targets>`` is not the number of columns.

  * - ``24000`` (invalid cursor state)
    - ``PREPARE`` or ``DEALLOCATE PREPARE`` while a cursor for the statement is
      open.

A prepared statement cannot be ``START TRANSACTION``, ``COMMIT`` or
``ROLLBACK`` (they cause ``42000``). Use these statements in a procedure.

.. code-block:: sql

   PROCEDURE prepare_find (SQLSTATE, :sql VARCHAR(200));
     PREPARE find FROM :sql;

   PROCEDURE find_one (SQLSTATE, :id INTEGER, :name VARCHAR(50));
     EXECUTE find INTO :name USING :id;

.. code-block:: c

   strcpy(sql, "SELECT name FROM products WHERE id = ?");
   prepare_find(sqlstate, sql);
   id = 3;
   find_one(sqlstate, &id, name);

You can also declare a cursor for a prepared query. The ``OPEN`` gives the
values for each ``?``, and the ``FETCH`` puts the row into the targets (the
only direction is ``NEXT``):

.. code-block:: text

   DECLARE <cursor name> CURSOR [ WITH HOLD | WITHOUT HOLD ] FOR <statement name> ;

   OPEN <cursor name> [ USING <values> ]
   FETCH [ [ NEXT ] FROM ] <cursor name> INTO <targets>

``CLOSE``, ``DELETE ... WHERE CURRENT OF`` and ``UPDATE ... WHERE CURRENT OF``
are the same as for other cursors. The ``OPEN`` prepares the statement again.
Thus, if the program prepares the statement again (or deallocates it) after
the ``OPEN``, the cursor does not change. A statement that is not a query
causes ``07005``. Zero or more procedures can open a cursor of this type.

An SQL descriptor area describes the values of a statement, or the columns of
a query. Its name is an identifier, or a string with ``LOCAL`` (the default)
or ``GLOBAL``. A ``LOCAL`` name is only in the module. A ``GLOBAL`` name is in
all modules (see `Multiple Modules`_):

.. code-block:: text

   ALLOCATE [ SQL ] DESCRIPTOR <descriptor name> [ WITH MAX <occurrences> ]
   DEALLOCATE [ SQL ] DESCRIPTOR <descriptor name>
   DESCRIBE [ OUTPUT ] <statement name> USING [ SQL ] DESCRIPTOR <descriptor name>
   DESCRIBE INPUT <statement name> USING [ SQL ] DESCRIPTOR <descriptor name>
   GET [ SQL ] DESCRIPTOR <descriptor name> <parameter> = <header item> [, ...]
   GET [ SQL ] DESCRIPTOR <descriptor name> VALUE <n> <parameter> = <item> [, ...]
   SET [ SQL ] DESCRIPTOR <descriptor name> COUNT = <value>
   SET [ SQL ] DESCRIPTOR <descriptor name> VALUE <n> <item> = <value> [, ...]

It has up to ``<occurrences>`` items (``100`` by default, and at most
``32767``). ``DESCRIBE`` sets ``COUNT`` to the number of columns of a query
(``0`` for other statements). It describes each column in an item, with items
such as ``TYPE`` (a code, such as ``4`` for ``INTEGER``), ``LENGTH``,
``PRECISION``, ``SCALE``, ``NAME`` and ``NULLABLE``. ``DYNAMIC_FUNCTION`` and
``DYNAMIC_FUNCTION_CODE`` are the statement. If there are more columns than
items, the ``SQLSTATE`` is ``01005``, and ``DESCRIBE`` sets only ``COUNT``.

``KEY_TYPE`` tells which key of the table the columns include:

- ``1``: the columns include the ``PRIMARY KEY``.
- ``2``: the columns include only a ``UNIQUE`` key whose columns are ``NOT
  NULL``.
- ``0``: the columns do not include a key.

The ``KEY_MEMBER`` of each column of that key is ``1``. vsql knows the key only
for a query of one table that is not grouped. Thus, there is no key for a
join, a derived table, ``GROUP BY``, an aggregate function or ``UNION``.

``DESCRIBE INPUT`` describes the ``?`` of the statement, in the order that
they are in the statement. ``COUNT`` is the number of ``?``. Each item has the
type that ``PREPARE`` gave to the ``?``. For example, the ``?`` of ``x > ?`` is
an ``INTEGER`` when ``x`` is an ``INTEGER``. Each ``?`` is ``NULLABLE``, has an
empty ``NAME`` and has a ``KEY_MEMBER`` of ``0``. Thus, ``DESCRIBE INPUT`` is
an easy way to set the items for ``USING SQL DESCRIPTOR``.

The same as for
``DESCRIBE``, if there are more ``?`` than items, the ``SQLSTATE`` is
``01005``, and ``DESCRIBE INPUT`` sets only ``COUNT``.

``USING SQL DESCRIPTOR`` gives the value of each ``?`` from the ``DATA`` of the
first ``COUNT`` items. If ``INDICATOR`` is negative, the value is ``NULL``.
``INTO SQL DESCRIPTOR`` sets the ``DATA``, ``INDICATOR``, ``RETURNED_LENGTH``
and ``RETURNED_OCTET_LENGTH`` of each item from a column, as its ``TYPE``.
Thus, you can set the items with ``DESCRIBE`` or with ``SET DESCRIPTOR``. A
change of ``TYPE`` resets the other parts of the item. Thus, ``SET
DESCRIPTOR`` always sets the parts in the order of the standard, in all orders
that you write them in.

``DATA`` must be the same type as its parameter. If not, the ``SQLSTATE`` is
``22005``. These are the types of ``DATA``:

- ``SMALLINT``, ``INTEGER``, ``BIGINT``, ``REAL``, ``DOUBLE PRECISION`` (which
  is also a ``FLOAT``) or ``BOOLEAN``.
- ``CHARACTER(L)`` or ``BINARY(L)``, with a ``LENGTH`` of ``L``.
- ``CHARACTER VARYING(L)``, ``CHARACTER LARGE OBJECT(L)``, ``BINARY
  VARYING(L)`` or ``BINARY LARGE OBJECT(L)``, with a ``LENGTH`` of ``L`` (or
  less, to get a value).
- A ``CHARACTER`` or ``CHARACTER VARYING`` string, for the types that have no
  C type: ``NUMERIC``, ``DECIMAL``, ``DECFLOAT``, ``DATE``, ``TIME``,
  ``TIMESTAMP`` and ``INTERVAL``.

Some types have these codes and items:

.. list-table::
  :header-rows: 1

  * - Type
    - ``TYPE``
    - Other items

  * - ``BINARY``
    - ``60``
    - ``LENGTH`` is in octets.

  * - ``BINARY VARYING``
    - ``61``
    - ``LENGTH`` is in octets.

  * - ``BINARY LARGE OBJECT``
    - ``30``
    - ``LENGTH`` is in octets.

  * - ``CHARACTER LARGE OBJECT``
    - ``40``
    - ``LENGTH`` is in characters.

  * - ``DECFLOAT``
    - ``26``
    - ``PRECISION`` is ``16`` or ``34``.

  * - ``INTERVAL``
    - ``10``
    - ``DATETIME_INTERVAL_CODE`` is ``1`` (``YEAR``) to ``13`` (``MINUTE TO
      SECOND``). ``DATETIME_INTERVAL_PRECISION`` is the leading field
      precision (``1`` to ``8``). ``PRECISION`` is the fractional seconds
      precision.

A change of ``TYPE`` sets these defaults:

- The ``LENGTH`` of a string or binary string is ``1``.
- The ``PRECISION`` of a ``DECFLOAT`` is ``34``.
- The ``DATETIME_INTERVAL_PRECISION`` of an ``INTERVAL`` is ``2``.

A change of ``DATETIME_INTERVAL_CODE`` sets ``DATETIME_INTERVAL_PRECISION`` to
``2``. It also sets ``PRECISION`` to ``6`` if the interval ends with
``SECOND``, or to ``0`` if not.

The ``DATA`` of an ``INTERVAL`` is its literal, such as ``INTERVAL '1-02'
YEAR(2) TO MONTH``. You can set it to a literal, or to a string such as
``'1-2'``. A ``NULL`` value without ``INDICATOR`` causes ``22002``. These are
the other errors:

.. list-table::
  :header-rows: 1

  * - SQLSTATE
    - Cause

  * - ``33000`` (invalid SQL descriptor name)
    - The SQL descriptor area does not exist in this SQL-connection, or it
      exists already.

  * - ``07009`` (invalid descriptor index)
    - ``<n>`` is more than ``<occurrences>``. If ``<n>`` is more than
      ``COUNT``, ``GET DESCRIPTOR`` causes ``02000`` (no data).

  * - ``07008`` (invalid descriptor count)
    - ``COUNT`` is more than ``<occurrences>``.

  * - ``07001`` or ``07002``
    - ``COUNT`` is not the number of ``?`` (or columns), an item does not
      have a valid type, or an item of ``USING`` does not have ``DATA``.

  * - ``0700E`` (invalid LEVEL value)
    - ``LEVEL`` is not ``0``. vsql does not have the types (such as ``ROW``)
      that have more than one level.

  * - ``0700F`` (invalid DATETIME_INTERVAL_CODE)
    - The ``DATETIME_INTERVAL_CODE`` is not valid for the ``TYPE``. It must
      be ``1`` to ``5`` for a ``TYPE`` of ``9`` (datetime), and ``1`` to
      ``13`` for a ``TYPE`` of ``10`` (interval). Other types cannot have it.

.. code-block:: sql

   PROCEDURE describe_find (SQLSTATE);
     DESCRIBE find USING SQL DESCRIPTOR columns;

   PROCEDURE column_type (SQLSTATE, :n INTEGER, :type INTEGER, :name VARCHAR(128));
     GET DESCRIPTOR columns VALUE :n :type = TYPE, :name = NAME;

Each SQL-connection has its own SQL descriptor areas, the same as for the
prepared statements. Each dynamic SQL statement starts an SQL-transaction, the
same as other statements. A name cannot be a parameter at this time.

Multiple Modules
----------------

A program can link more than one module (ISO/IEC 9075-2, 13.1, Feature F181
"Multiple module support"). You compile each module separately. The modules
share the SQL-connections, their transactions and the diagnostics area:

.. code-block:: sh

   vsql module items.mod
   vsql module orders.mod
   cc items.c orders.c main.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o main

Thus:

- A ``CONNECT`` in one module is the current SQL-connection of the other
  modules.
- A ``COMMIT`` in one module commits the changes of all modules.
- ``GET DIAGNOSTICS`` gets data about the last statement of all modules.

The statements of each module use the schema of that module. A ``SET SCHEMA``
stays only until a statement of a different module uses the same
SQL-connection.

Each module has its own cursors. But two cursors that are open in the same
SQL-connection cannot have the same name, also in different modules. The
procedures of all modules are C functions in the same program. Thus, they must
have different names. The same version of vsql must compile all of the modules.
If not, the modules do not share anything.
