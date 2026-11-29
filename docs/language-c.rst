C/C++
=====

C and C++ programs use libvsql, a shared library that provides the routines of
the SQL/CLI (ISO/IEC 9075-3, the "Call-Level Interface"). Since it's a C
library, it can also be used from any other language that can call C
functions.

A C program can also have its SQL embedded in its source, or written in
SQL-client modules:

.. toctree::
   :maxdepth: 1

   embedded-sql-c.rst
   sql-client-modules.rst

.. contents::

Install/Update
--------------

The release (see :doc:`install`) has the library in ``lib/``
(``libvsql.dylib`` on macOS, ``libvsql.so`` on Linux) or, on Windows, in
``bin/`` next to ``vsql.exe`` (``libvsql.dll``). Its header is
``include/libvsql.h``, and there's an example (``example.c``) in the top
folder. ``bin/``, ``include/`` and ``lib/`` are the usual layout of an install
prefix, so the folder can be copied into one, such as ``/usr/local``.

To build it from C for another platform, or without V, use the amalgamation
(see :ref:`install:Amalgamation`) and run ``make libvsql``.

To build it from the repository instead, run ``make libvsql``. That creates
``bin/libvsql.dylib`` (or ``bin/libvsql.so`` or ``bin/libvsql.dll``), and the
header is ``libvsql/libvsql.h``.

Routines
--------

Each routine is documented in
`libvsql.h <https://github.com/elliotchance/vsql/blob/main/libvsql/libvsql.h>`_,
which is C99 and also works with C++. The routines that are supported so far
are listed in :doc:`sql-compliance-9075-3`.

The integer types have the same width on every platform: ``SQLSMALLINT`` is
16 bits (``int16_t``), ``SQLINTEGER`` (and the handle types) is 32 bits
(``int32_t``) and ``SQLBIGINT`` is 64 bits (``int64_t``). The standard makes
``SQLINTEGER`` a C ``long``, but that's 64 bits on macOS and Linux and 32 bits
on Windows. A binding from another language can use these widths directly.

When the ``SQL_ATTR_OUTPUT_NTS`` environment attribute is ``SQL_FALSE``
(strings that are returned aren't null terminated), a routine that returns a
string accepts a buffer length of ``0``: nothing is copied, the length is still
returned, and a value that isn't empty is ``01004`` (string data, right
truncation). So a program can ask for the length first. The standard makes a
buffer length that isn't greater than zero ``HY090``, which it still is with
null termination (the default). A null pointer for the string is still
``HY009``, unless ``libvsql.h`` says the routine allows one.

The length of a bound parameter (``StrLen_or_Ind`` of ``SQLBindParameter``) of a
character string or a binary string must be greater than zero or ``SQL_NTS``,
otherwise it's ``07001`` (ISO/IEC 9075-3:2003, 5.13, Description of CLI item
descriptor areas, Syntax Rules, 12.c.i.3 and 12.c.i.4). So a length of ``0``
isn't an empty string: an empty character string is ``SQL_NTS`` with a value of
``""``, and an empty binary string is ``SQL_NTS`` with a first octet of
``0x00`` (``SQL_NTS`` for a binary string is the octets before the first
``0x00``).

A parameter bound with ``SQLBindParameter`` is cast to its ``ParameterType``,
and then to the type of the dynamic parameter (see :doc:`prepared-statements`),
such as the type of the column in ``INSERT INTO t (s) VALUES (?)``. Like any
``CAST``, a character or binary string that's too long is cut to the length of
the type with a warning (``SQL_SUCCESS_WITH_INFO`` and ``01004``, string data,
right truncation). That happens before the value is stored, so it isn't the
error (``22001``) of a store assignment, which is what the same value as a
literal would be (ISO/IEC 9075-3:2003, 5.6, General Rules, 4.p and ISO/IEC
9075-2:2023, 20.11, General Rules, 6.c.ii.2.B).

Threads
-------

The routines can be called from any thread, including threads that weren't
created by libvsql (such as the threads of a Go program). libvsql initializes
itself when it's loaded, so threads can make their first calls at the same time.
Any thread can load it, and that thread can exit while the others use it.

Each environment (``SQL_HANDLE_ENV``) is its own SQL-agent. Its routines run one
at a time, and it has its own current connection. So a connection in one
environment can have an active transaction while a connection in another
environment is used, and a routine that waits for a lock doesn't stop the other
environments from committing. Use an environment for each thread (or each
connection) that's used at the same time as the others.

``SQLCancel`` is the exception: it doesn't wait for the routine that's running
on the statement. If that routine is executing a statement (such as with
``SQLExecDirect``), the statement stops soon after, even when it's waiting for
another connection's transaction to finish, and the routine returns
``SQL_ERROR`` with ``HY008`` (operation canceled). The statement has no effect,
and the transaction it's in continues.

Connections to the same file share a lock, so they can be used at the same
time.

Transactions
------------

A transaction can span more than one connection of an environment: while one
connection has a transaction, the first statement on another one starts a part
of it there, with the same access mode and isolation level (unless ``SET LOCAL
TRANSACTION`` changes them first, see :doc:`set-transaction`). ``SQLEndTran``
with any of those connections (or with the environment) ends every part. A
commit checks the deferred constraints of every part first, and if any of them
fail, every part is rolled back. Committing more than one database isn't
atomic, though: if committing one of them fails after that (such as because of
a disk error), the ones before it stay committed. ``SQLStartTran`` with a
connection while the transaction is active on another one is ``25001``.

A statement that fails with a transaction rollback (class ``40``, such as a
``40001`` serialization failure) rolls back the whole transaction straight
away. ``SQLEndTran`` with ``SQL_COMMIT`` (or ``SQL_COMMIT_AND_CHAIN``) after it
fails with the same SQLSTATE, rather than succeeding without committing
anything. ``SQL_ROLLBACK`` succeeds, and so does starting another transaction.

``SQLStartTran`` with a connection (``SQL_HANDLE_DBC``) starts its transaction
straight away. With an environment (``SQL_HANDLE_ENV``), it starts a transaction
that isn't in any connection yet (it's ``25001`` if one of them already has a
transaction). The first connection that executes a statement takes it, and the
other connections can't be used until it's ended with ``SQLEndTran``. Until
then, any connection can be used, ``SQLEndTran`` doesn't end it (none of the
connections has a transaction to end), and another ``SQLStartTran`` (for the
environment or one of its connections) replaces it.

``SAVEPOINT`` and ``RELEASE SAVEPOINT`` are executed like any other statement,
but ``ROLLBACK TO SAVEPOINT`` is a ``ROLLBACK``, so ``SQLExecDirect`` and
``SQLPrepare`` refuse it (``42000``), as the standard requires. It's
``SQLEndTran`` with the savepoint in the ``SQL_ATTR_SAVEPOINT_NAME`` connection
attribute instead (see :doc:`savepoint`):

.. code-block:: c

   SQLExecDirect(stmt, (SQLCHAR *)"SAVEPOINT a", SQL_NTS);
   SQLSetConnectAttr(dbc, SQL_ATTR_SAVEPOINT_NAME, (SQLPOINTER) "a", SQL_NTS);
   SQLEndTran(SQL_HANDLE_DBC, dbc, SQL_SAVEPOINT_NAME_ROLLBACK);

Autocommit
----------

By default, the first statement starts a transaction that lasts until
``SQLEndTran``, as the standard requires. Setting the ``SQL_ATTR_AUTOCOMMIT``
connection attribute to ``SQL_AUTOCOMMIT_ON`` commits each statement instead
(this isn't in the standard, and it's the same as in ODBC):

.. code-block:: c

   SQLSetConnectAttr(dbc, SQL_ATTR_AUTOCOMMIT,
                     &(SQLINTEGER){SQL_AUTOCOMMIT_ON}, 0);

- A statement that isn't a query is committed when it finishes, and it's
  rolled back if it fails.
- A query is committed when its cursor is closed (by ``SQLCloseCursor``,
  ``SQLFreeStmt``, ``SQLFreeHandle`` or ``SQLMoreResults``), once no other
  cursor of the connection is open.
- A transaction started by ``SQLStartTran`` lasts until ``SQLEndTran``. Its
  ``DIAGNOSTICS SIZE`` is the one of a ``SET TRANSACTION`` before it, if there
  was one.
- Turning it on commits the active transaction, if there is one.

Connection Options
------------------

The options of a connection (see :doc:`transactions` for the isolation level
and lock timeout) are ``SQLINTEGER`` connection attributes, which aren't in the
standard. They're the options that ``SQLConnect`` opens the connection with, so
they can only be set before ``SQLConnect`` (or after ``SQLDisconnect``),
otherwise it's ``HY011``. An invalid value is ``HY024``.

.. code-block:: c

   SQLSetConnectAttr(dbc, SQL_ATTR_VSQL_LOCK_TIMEOUT, &(SQLINTEGER){0}, 0);
   SQLConnect(dbc, (SQLCHAR *)"test.vsql", SQL_NTS, NULL, 0, NULL, 0);

====================================== ======================================================
Attribute                              Value
====================================== ======================================================
``SQL_ATTR_VSQL_LOCK_TIMEOUT``         How long a ``SERIALIZABLE`` transaction (including a
                                       statement outside of a transaction) waits for another
                                       connection's ``SERIALIZABLE`` transaction to finish,
                                       before ``40001``, in milliseconds (``5000``). ``0``
                                       doesn't wait.
``SQL_ATTR_VSQL_CREATE_INDEX_TIMEOUT`` How long ``CREATE INDEX`` waits for the transactions
                                       that changed the table, before ``55P03``, in
                                       milliseconds (``60000``).
``SQL_ATTR_VSQL_ISOLATION_LEVEL``      The isolation level of a transaction that isn't given
                                       one by ``SQLStartTran``, ``START TRANSACTION`` or
                                       ``SET TRANSACTION``, one of the ``SQLStartTran``
                                       isolation levels (``SQL_TRANSACTION_SERIALIZABLE``).
``SQL_ATTR_VSQL_CACHE_SIZE``           The number of pages of the file that are kept in
                                       memory (``2000``). ``0`` keeps none.
``SQL_ATTR_VSQL_PAGE_SIZE``            The size of a page, from ``17`` to ``65535`` octets
                                       (``4096``). It's only used for ``:memory:`` and a new
                                       file.
``SQL_ATTR_VSQL_FULL_FSYNC``           ``SQL_TRUE`` to sync the file with ``F_FULLFSYNC`` on
                                       macOS, so that commits survive a power failure (it
                                       does nothing on other systems), or ``SQL_FALSE``
                                       (the default).
====================================== ======================================================

Custom Functions
----------------

A C function can be registered as an SQL function with
``VSQLCreateFunction``, which isn't part of the standard (so it starts with
``VSQL``). It's the same as a custom function in V (see
:ref:`v-api:Custom Functions`), so the prototype, how the function is chosen
for its arguments, and the errors for a prototype that isn't valid
(``42601``) or a function that already exists (``42723``) are the same. A
function is registered on a connection after ``SQLConnect``, and lasts until
``SQLDisconnect``.

The macros in ``libvsql.h`` (see `Custom Function Macros`_) keep a function
short:

.. code-block:: c

   #include <math.h>

   /* no_pennies rounds an amount to 0.05. */
   static VSQL_FUNCTION(no_pennies) {
     VSQL_ARG_DOUBLE_PRECISION(1, amount);

     if (amount_is_null) {
       VSQL_RETURN_NULL();
     }
     if (amount < 0) {
       VSQL_RETURN_ERROR("22003", "amount is negative");
     }

     VSQL_RETURN_DOUBLE_PRECISION(round(amount / 0.05) * 0.05);
   }

Then, after ``SQLConnect``:

.. code-block:: c

   VSQL_CREATE_FUNCTION(dbc, "no_pennies(amount DOUBLE PRECISION) DOUBLE PRECISION",
                        no_pennies);

   SQLExecDirect(stmt, (SQLCHAR *)"SELECT name, no_pennies(price) FROM products", SQL_NTS);

With the products of the V example, the query returns ``6.00``, ``3.45`` and
``1.25``, and ``VALUES no_pennies(-1.0)`` fails with ``22003: amount is
negative``.

Custom Function Routines
^^^^^^^^^^^^^^^^^^^^^^^^

Each time the SQL function is called (even when an argument is ``NULL``), the
C function is called with:

- ``Call``, a ``VSQLHFUNC`` handle for the call. It's only valid until the C
  function returns.
- ``ArgumentCount``, the number of arguments.
- ``UserData``, the pointer that was given to ``VSQLCreateFunction``, such as a
  struct with the function's state.

It uses these routines with ``Call`` (which the macros call for it):

- ``VSQLGetArgument(Call, ArgumentNumber, TargetType, TargetValue,
  BufferLength, StrLen_or_Ind)`` gets an argument (from 1), converted to
  ``TargetType`` in the same way as ``SQLGetData`` converts a column.
  ``SQL_DEFAULT`` is the type of the parameter. ``StrLen_or_Ind`` is set to
  ``SQL_NULL_DATA`` for a ``NULL`` (it can only be ``NULL`` if the argument
  isn't, otherwise it's ``22002``). A string that doesn't fit in
  ``BufferLength`` is truncated with ``SQL_SUCCESS_WITH_INFO``, and
  ``StrLen_or_Ind`` is its whole length, so it can be got again with a larger
  buffer.
- ``VSQLSetResult(Call, ValueType, Value, StrLen_or_Ind)`` sets the result,
  which is cast to the return type in the same way as a parameter of
  ``SQLBindParameter``. ``StrLen_or_Ind`` is the length of a string (or
  ``SQL_NTS``), or ``SQL_NULL_DATA`` for ``NULL``. The result is ``NULL`` if
  it's never set.
- ``VSQLSetError(Call, Sqlstate, MessageText, TextLength)`` sets the exception
  condition that the statement fails with. The SQLSTATE is 5 digits or upper
  case letters, and can't start with ``00``, ``01`` or ``02`` (which aren't
  errors), otherwise it's ``HY024``.

The C function returns ``SQL_SUCCESS``, or ``SQL_ERROR`` to make the statement
fail. The error is the one from ``VSQLSetError``, or from the last of these
routines that failed (such as ``07009`` for an argument that doesn't exist),
or ``38000`` (external routine exception) if there isn't one. The statement's
diagnostics have its SQLSTATE and message, as for any other error.

The C function is called on the thread that's executing the statement, while
it's still executing. So it must not call any other routine with a handle of
the same environment (including a different connection or statement), which
would wait forever for the statement to finish.

Without the macros, ``no_pennies`` is:

.. code-block:: c

   SQLRETURN no_pennies(VSQLHFUNC Call, SQLSMALLINT ArgumentCount,
                        SQLPOINTER UserData) {
     SQLDOUBLE amount;
     SQLINTEGER ind;

     (void)ArgumentCount;
     (void)UserData;
     if (VSQLGetArgument(Call, 1, SQL_DOUBLE, &amount, 0, &ind) != SQL_SUCCESS) {
       return SQL_ERROR;
     }
     if (ind == SQL_NULL_DATA) {
       return SQL_SUCCESS; /* the result is NULL */
     }
     if (amount < 0) {
       VSQLSetError(Call, (SQLCHAR *)"22003", (SQLCHAR *)"amount is negative",
                    SQL_NTS);
       return SQL_ERROR;
     }

     amount = round(amount / 0.05) * 0.05;
     return VSQLSetResult(Call, SQL_DOUBLE, &amount, 0);
   }

   VSQLCreateFunction(dbc,
                      (SQLCHAR *)"no_pennies(amount DOUBLE PRECISION) DOUBLE PRECISION",
                      SQL_NTS, no_pennies, NULL);

Custom Function Macros
^^^^^^^^^^^^^^^^^^^^^^

``VSQL_FUNCTION(Name)`` declares a function called ``Name`` with the
parameters ``Call``, ``ArgumentCount`` and ``UserData``. They're marked as
maybe unused, so there are no ``-Wunused-parameter`` warnings for the ones
that aren't used. It can be ``static``, or not if the function is registered
from another file.

``VSQL_CREATE_FUNCTION(ConnectionHandle, Prototype, Function)`` is
``VSQLCreateFunction`` with a null terminated prototype and no ``UserData``.

The other macros can only be used in a ``VSQL_FUNCTION``, since they use its
``Call``. They're named after the SQL types, and each one uses the simplest C
type for its SQL type, which won't change. If a better C type is added for an
SQL type, it will be a new macro.

Each ``VSQL_ARG_`` macro declares a variable called ``X`` (the name that's given
to it), gets argument ``N`` (from 1) into it, and declares ``X_is_null``, which
is ``1`` if the argument is ``NULL``, otherwise ``0``. A ``NULL`` argument
leaves ``X`` as ``0`` (or an empty string), so ``X_is_null`` only needs to be
checked when ``NULL`` matters, and it's fine not to use it. The argument is
converted from the type of the parameter, so a macro doesn't have to match the
parameter exactly (such as ``VSQL_ARG_DOUBLE_PRECISION`` for an ``INTEGER``
parameter, or ``VSQL_ARG_VARCHAR`` for any type that can be cast to a string).
If the argument can't be got (such as an argument number that doesn't exist,
or a value that can't be converted), the C function returns ``SQL_ERROR``, so
the statement fails with that error. They declare variables, so each name can
only be used once, and they can't be the only statement of an ``if`` without
braces.

The strings (the exact numbers, character strings, binary strings and
datetimes) are arrays on the stack, which also declare ``SQLINTEGER X_len``,
the length of the value in octets (not including the null terminator). A value
that doesn't fit is an error ``22001`` (string data, right truncation), rather
than being cut short. Call ``VSQLGetArgument`` directly for a value that's too
big for the stack, or has no maximum length.

.. list-table::
   :header-rows: 1

   * - Macro
     - Declares
   * - ``VSQL_ARG_SMALLINT(N, X)``
     - ``SQLSMALLINT X``
   * - ``VSQL_ARG_INTEGER(N, X)``
     - ``SQLINTEGER X``
   * - ``VSQL_ARG_BIGINT(N, X)``
     - ``SQLBIGINT X``
   * - ``VSQL_ARG_REAL(N, X)``
     - ``SQLREAL X``
   * - ``VSQL_ARG_DOUBLE_PRECISION(N, X)``
     - ``SQLDOUBLE X``
   * - ``VSQL_ARG_DECIMAL(N, X, Precision)``

       ``VSQL_ARG_NUMERIC(N, X, Precision)``
     - ``char X[Precision + 3]``, such as ``"-123.45"``
   * - ``VSQL_ARG_DECFLOAT(N, X)``
     - ``char X[64]``, such as ``"1.5"``
   * - ``VSQL_ARG_BOOLEAN(N, X)``
     - ``SQLSMALLINT X``, which is ``1`` for ``TRUE`` and ``0`` for ``FALSE``
       (``UNKNOWN`` is ``NULL``)
   * - ``VSQL_ARG_CHARACTER(N, X, Length)``

       ``VSQL_ARG_VARCHAR(N, X, Length)``

       ``VSQL_ARG_CLOB(N, X, Length)``
     - ``char X[(Length + 1) * 4]``
   * - ``VSQL_ARG_BINARY(N, X, Length)``

       ``VSQL_ARG_VARBINARY(N, X, Length)``

       ``VSQL_ARG_BLOB(N, X, Length)``
     - ``unsigned char X[Length]``
   * - ``VSQL_ARG_DATE(N, X)``
     - ``char X[32]``, such as ``"2026-11-28"``
   * - ``VSQL_ARG_TIME(N, X)``
     - ``char X[48]``, such as ``"10:20:30.5"``
   * - ``VSQL_ARG_TIME_WITH_TIME_ZONE(N, X)``
     - ``char X[48]``, such as ``"10:20:30+05:30"``
   * - ``VSQL_ARG_TIMESTAMP(N, X)``
     - ``char X[64]``, such as ``"2026-11-28 10:20:30.123456"``
   * - ``VSQL_ARG_TIMESTAMP_WITH_TIME_ZONE(N, X)``
     - ``char X[64]``, such as ``"2026-11-28 10:20:30-08:00"``

- ``Precision`` is the precision of the ``DECIMAL`` or ``NUMERIC`` parameter,
  and the array has room for that many digits, a sign, a decimal point and the
  null terminator.
- A character string is null terminated (unless the ``SQL_ATTR_OUTPUT_NTS``
  environment attribute is ``SQL_FALSE``), and ``Length`` is the length of the
  parameter in characters. A character is up to 4 octets in UTF-8, so the
  array has room for ``Length`` characters of 4 octets and the null terminator,
  which is (L+1)×k in the standard (ISO/IEC 9075-3:2003, 5.15, SQL/CLI data
  type correspondences, Table 45). A ``CHARACTER`` value keeps the spaces it's
  padded with.
- A binary string isn't null terminated, since it can have ``0x00`` octets, so
  use ``X_len`` for its length. ``Length`` is the length of the parameter in
  octets.
- A datetime is its value without the literal around it (``"2026-11-28"``
  rather than ``"DATE '2026-11-28'"``). ``WITH TIME ZONE`` values end with
  their time zone.
- A ``BOOLEAN`` is a ``SQLSMALLINT``, since Table 45 makes it a ``short``
  (libvsql's other routines only get a ``BOOLEAN`` as a string, ``TRUE`` or
  ``FALSE``).
- There are no macros for an ``INTERVAL`` yet, since a prototype can't have an
  interval type
  (`#1929 <https://github.com/elliotchance/vsql/issues/1929>`_).

Each ``VSQL_RETURN_`` macro returns from the C function, after it sets the
result or the error. The value is cast to the return type of the function, in
the same way as a parameter of ``SQLBindParameter``, so it doesn't have to be
the same type (such as ``VSQL_RETURN_VARCHAR("2026-11-28")`` from a function
that returns a ``DATE``, or ``VSQL_RETURN_DOUBLE_PRECISION`` from one that
returns a ``NUMERIC(5,2)``):

.. list-table::
   :header-rows: 1

   * - Macro
     - Returns
   * - ``VSQL_RETURN_SMALLINT(Value)``
     - ``Value`` as an ``SQLSMALLINT``
   * - ``VSQL_RETURN_INTEGER(Value)``
     - ``Value`` as an ``SQLINTEGER``
   * - ``VSQL_RETURN_BIGINT(Value)``
     - ``Value`` as an ``SQLBIGINT``
   * - ``VSQL_RETURN_REAL(Value)``
     - ``Value`` as an ``SQLREAL``
   * - ``VSQL_RETURN_DOUBLE_PRECISION(Value)``
     - ``Value`` as an ``SQLDOUBLE``
   * - ``VSQL_RETURN_DECIMAL(Value)``

       ``VSQL_RETURN_NUMERIC(Value)``

       ``VSQL_RETURN_DECFLOAT(Value)``
     - ``Value``, a null terminated string, such as ``"-123.45"``
   * - ``VSQL_RETURN_BOOLEAN(Value)``
     - ``TRUE`` if ``Value`` isn't ``0``, otherwise ``FALSE``
   * - ``VSQL_RETURN_CHARACTER(Value)``

       ``VSQL_RETURN_VARCHAR(Value)``

       ``VSQL_RETURN_CLOB(Value)``
     - ``Value``, a null terminated string
   * - ``VSQL_RETURN_BINARY(Value, Length)``

       ``VSQL_RETURN_VARBINARY(Value, Length)``

       ``VSQL_RETURN_BLOB(Value, Length)``
     - ``Length`` octets from ``Value``
   * - ``VSQL_RETURN_DATE(Value)``

       ``VSQL_RETURN_TIME(Value)``

       ``VSQL_RETURN_TIME_WITH_TIME_ZONE(Value)``

       ``VSQL_RETURN_TIMESTAMP(Value)``

       ``VSQL_RETURN_TIMESTAMP_WITH_TIME_ZONE(Value)``
     - ``Value``, a null terminated string, such as ``"2026-11-28"`` or
       ``"2026-11-28 10:20:30"``
   * - ``VSQL_RETURN_NULL()``
     - ``NULL``
   * - ``VSQL_RETURN_ERROR(Sqlstate, Message)``
     - ``SQL_ERROR``, so the statement fails with the SQLSTATE and message (null
       terminated strings)

For anything the macros don't cover, such as getting an argument into a field
of a struct, call the routines directly, which can be mixed with the macros.

Virtual Tables
--------------

A C function can provide the rows of a virtual table with
``VSQLCreateVirtualTable``, which isn't part of the standard either. It's the
same as a virtual table in V (see :ref:`v-api:Virtual Tables`), so the
``CREATE TABLE`` (where only the names and types are used), the errors for one
that isn't valid (``42601``), a table that already exists (``42P07``) or a
table in ``INFORMATION_SCHEMA`` (``42501``), and when the rows are read are the
same. A virtual table is registered on a connection after ``SQLConnect``, and
lasts until ``SQLDisconnect``.

With the macros (see `Virtual Table Macros`_), the table of the V example is:

.. code-block:: c

   static VSQL_TABLE(foo) {
     VSQL_COLUMN_INTEGER(1, 1);
     VSQL_COLUMN_VARCHAR(2, "hi");
     VSQL_ADD_ROW();

     VSQL_COLUMN_INTEGER(1, 2);
     VSQL_COLUMN_VARCHAR(2, "there");
     VSQL_ADD_ROW();

     VSQL_END_TABLE();
   }

Then, after ``SQLConnect``:

.. code-block:: c

   VSQL_CREATE_VIRTUAL_TABLE(dbc, "CREATE TABLE foo ( \"num\" INT, word VARCHAR (32) )",
                             foo);

   SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);

The query returns the rows ``1, hi`` and ``2, there``.

Virtual Table Routines
^^^^^^^^^^^^^^^^^^^^^^

Each time the table is read, the C function is called again and again until it
ends the table, with:

- ``Table``, a ``VSQLHTABLE`` handle for the read. It's only valid until the C
  function returns.
- ``Batch``, the number of the call, from ``0`` for each read. So the rows can
  be provided in batches (such as a page of rows for each call), without
  keeping any state between the calls.
- ``UserData``, the pointer that was given to ``VSQLCreateVirtualTable``.

It uses these routines with ``Table`` (which the macros call for it):

- ``VSQLSetColumn(Table, ColumnNumber, ValueType, Value, StrLen_or_Ind)`` sets
  a column (from 1) of the row that's being built, which is cast to the type of
  the column in the same way as ``VSQLSetResult``. So, unlike in V, a string
  such as ``'12'`` can be set for an ``INTEGER`` column. ``StrLen_or_Ind`` is
  the length of a string (or ``SQL_NTS``), or ``SQL_NULL_DATA`` for ``NULL``. A
  column that isn't set is ``NULL``.
- ``VSQLAddRow(Table)`` adds the row to the table, and starts a new row where
  every column is ``NULL``.
- ``VSQLEndTable(Table)`` ends the table, so the C function isn't called again
  until the table is read again.
- ``VSQLSetError(Table, Sqlstate, MessageText, TextLength)`` is the same as for
  a custom function.

The C function returns ``SQL_SUCCESS`` (even if it didn't add any rows), or
``SQL_ERROR`` to make the statement that reads the table fail, with the error
from ``VSQLSetError``, or from the last of these routines that failed, or
``38000`` (external routine exception). Like a custom function, it must not
call any other routine with a handle of the same environment.

Without the macros, ``foo`` is:

.. code-block:: c

   SQLRETURN foo(VSQLHTABLE Table, SQLINTEGER Batch, SQLPOINTER UserData) {
     static const char *words[] = {"hi", "there"};
     SQLINTEGER i;

     (void)Batch;
     (void)UserData;
     for (i = 0; i < 2; i++) {
       SQLINTEGER num = i + 1;

       if (VSQLSetColumn(Table, 1, SQL_INTEGER, &num, 0) != SQL_SUCCESS ||
           VSQLSetColumn(Table, 2, SQL_CHAR, (SQLPOINTER)words[i], SQL_NTS) !=
               SQL_SUCCESS ||
           VSQLAddRow(Table) != SQL_SUCCESS) {
         return SQL_ERROR;
       }
     }

     return VSQLEndTable(Table);
   }

   VSQLCreateVirtualTable(dbc,
                          (SQLCHAR *)"CREATE TABLE foo ( \"num\" INT, word VARCHAR (32) )",
                          SQL_NTS, foo, NULL);

Virtual Table Macros
^^^^^^^^^^^^^^^^^^^^

``VSQL_TABLE(Name)`` declares a function called ``Name`` with the parameters
``Table``, ``Batch`` and ``UserData``, which are marked as maybe unused.

``VSQL_CREATE_VIRTUAL_TABLE(ConnectionHandle, CreateTable, Function)`` is
``VSQLCreateVirtualTable`` with a null terminated ``CREATE TABLE`` and no
``UserData``.

The other macros can only be used in a ``VSQL_TABLE``, since they use its
``Table``. If a routine fails, the C function returns ``SQL_ERROR``, so the
statement fails with that error.

There's a ``VSQL_COLUMN_`` macro for each ``VSQL_RETURN_`` macro (see
`Custom Function Macros`_), with the same name and C type, which sets column
``N`` (from 1) to ``Value``:

.. list-table::
   :header-rows: 1

   * - Macro
     - Sets column ``N`` to
   * - ``VSQL_COLUMN_SMALLINT(N, Value)``

       ``VSQL_COLUMN_INTEGER(N, Value)``

       ``VSQL_COLUMN_BIGINT(N, Value)``

       ``VSQL_COLUMN_REAL(N, Value)``

       ``VSQL_COLUMN_DOUBLE_PRECISION(N, Value)``
     - ``Value``, a number
   * - ``VSQL_COLUMN_DECIMAL(N, Value)``

       ``VSQL_COLUMN_NUMERIC(N, Value)``

       ``VSQL_COLUMN_DECFLOAT(N, Value)``
     - ``Value``, a null terminated string, such as ``"-123.45"``
   * - ``VSQL_COLUMN_BOOLEAN(N, Value)``
     - ``TRUE`` if ``Value`` isn't ``0``, otherwise ``FALSE``
   * - ``VSQL_COLUMN_CHARACTER(N, Value)``

       ``VSQL_COLUMN_VARCHAR(N, Value)``

       ``VSQL_COLUMN_CLOB(N, Value)``
     - ``Value``, a null terminated string
   * - ``VSQL_COLUMN_BINARY(N, Value, Length)``

       ``VSQL_COLUMN_VARBINARY(N, Value, Length)``

       ``VSQL_COLUMN_BLOB(N, Value, Length)``
     - ``Length`` octets from ``Value``
   * - ``VSQL_COLUMN_DATE(N, Value)``

       ``VSQL_COLUMN_TIME(N, Value)``

       ``VSQL_COLUMN_TIME_WITH_TIME_ZONE(N, Value)``

       ``VSQL_COLUMN_TIMESTAMP(N, Value)``

       ``VSQL_COLUMN_TIMESTAMP_WITH_TIME_ZONE(N, Value)``
     - ``Value``, a null terminated string, such as ``"2026-11-28"`` or
       ``"2026-11-28 10:20:30"``
   * - ``VSQL_COLUMN_NULL(N)``
     - ``NULL``

The rest are statements:

.. list-table::
   :header-rows: 1

   * - Macro
     - Does
   * - ``VSQL_ADD_ROW()``
     - Adds the row (``VSQLAddRow``).
   * - ``VSQL_END_TABLE()``
     - Ends the table (``VSQLEndTable``), and returns from the C function.
   * - ``VSQL_TABLE_ERROR(Sqlstate, Message)``
     - Returns ``SQL_ERROR``, so the statement fails with the SQLSTATE and
       message (null terminated strings).

For a batch, the C function checks ``Batch``:

.. code-block:: c

   /* The numbers from 1 to 1000, 100 for each call. */
   static VSQL_TABLE(thousand) {
     SQLINTEGER i;

     if (Batch == 10) {
       VSQL_END_TABLE();
     }

     for (i = 1; i <= 100; i++) {
       VSQL_COLUMN_INTEGER(1, Batch * 100 + i);
       VSQL_ADD_ROW();
     }

     return SQL_SUCCESS;
   }

Example
-------

``example.c`` is ``examples/simple.v`` (a :doc:`V <language-v>` program),
written against libvsql:

.. literalinclude:: ../libvsql/example.c
   :language: c

From the folder of a release, compile and run it as C with:

.. code-block:: sh

   cc example.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o example
   ./example

Or as C++ with:

.. code-block:: sh

   c++ -x c++ example.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o example
   ./example

The ``-rpath`` is where the program looks for the library when it runs. Leave
it out if the library is installed somewhere the system already looks, such as
``/usr/local/lib``.

On Windows, compile it with MinGW (``gcc``, or ``g++ -x c++``), which links
against the import library ``libvsql.dll.a`` (next to ``libvsql.dll``), and
leave out the ``-rpath``. Windows has no rpath, so the program finds
``libvsql.dll`` in its own folder or on the ``PATH``:

.. code-block:: sh

   gcc example.c -Iinclude -Lbin -lvsql -o bin/example.exe
   bin/example.exe

The release doesn't have an import library (``libvsql.lib``) for MSVC.

Either way, it outputs:

.. code-block:: text

   1.23
   4.56

See Also
--------

- :doc:`sql-client-modules` to write the SQL in an SQL-client module, which
  is compiled into C that calls libvsql.
- :doc:`embedded-sql-c` to write the SQL in the C program itself.
