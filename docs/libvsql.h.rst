.. scripts/generate-libvsql-docs.vsh makes this file from
.. libvsql/libvsql.h. Do not edit it.

libvsql.h
=========

This page shows each routine, type and constant of ``libvsql.h``, the header
of libvsql (see :doc:`language-c`).

.. contents::

.. highlight:: c

libvsql.h declares the SQL/CLI (ISO/IEC 9075-3) routines that libvsql
implements. libvsql is the shared library that lets you use vsql from C (and
from all languages that can call C functions). The types and codes are the
types and codes from Annex A, "Typical header files". The codes are also in
the tables of ISO/IEC 9075-3:2003, 5.14, Other tables associated with CLI.
The list of the routines that libvsql does not implement yet is in
https://vsql.readthedocs.io/en/latest/sql-compliance-9075-3.html#cli-routines

This header is C99, and also works with C++11.

:Project:  https://github.com/elliotchance/vsql
:Releases: https://github.com/elliotchance/vsql/releases
:Docs:     https://vsql.readthedocs.io/en/latest/language-c.html
:Issues:   https://github.com/elliotchance/vsql/issues

A complete program (it does not examine errors, see :c:func:`SQLGetDiagRec`)::

  #include <stdio.h>

  #include "libvsql.h"

  int main(void) {
    SQLHDBC dbc;
    SQLHSTMT stmt;
    SQLDOUBLE x;

    VSQLConnect(&dbc, ":memory:");
    VSQLExecDirect(dbc, "CREATE TABLE foo (x DOUBLE PRECISION)", NULL);
    VSQLExecDirect(dbc, "INSERT INTO foo (x) VALUES (1.23)", NULL);

    VSQLExecDirect(dbc, "SELECT * FROM foo", &stmt);
    while (SQLFetch(stmt) == SQL_SUCCESS) {
      SQLGetData(stmt, 1, SQL_DOUBLE, &x, 0, NULL);
      printf("%g\n", x);
    }
    SQLFreeHandle(SQL_HANDLE_STMT, stmt);
    VSQLDisconnect(dbc);

    return 0;
  }

The file example.c is a program that uses only the SQL/CLI routines.

From the folder of a release, build it with (on Windows, use gcc from MinGW,
-Lbin instead of -Llib and leave out the -rpath):

.. code-block:: sh

  cc example.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o example

Threads
-------

All threads can call the routines, also threads that libvsql did not make
(such as the threads of a Go program). libvsql initializes itself when it
loads, so threads can make their first calls at the same time. Any thread can
load it, and that thread can exit while the others use it.

Each environment (:c:macro:`SQL_HANDLE_ENV`) is its own SQL-agent. Its routines run one
at a time, and it has its own current connection. Thus, a connection in one
environment can have an active transaction while you use a connection in
another environment. A routine that waits for a lock does not stop the other
environments when they commit. Use an environment for each thread (or each
connection) that you use at the same time as the others. :c:func:`SQLCancel` is the
exception: it does not wait for the routine that runs on the statement.

Connections to the same file share a lock, so you can use them at the same
time.

Data types
----------

The table shows each vsql data type, its DataType from :c:func:`SQLDescribeCol`, and
the TargetTypes that :c:func:`SQLGetData` can retrieve it as:

.. list-table::
   :widths: auto

   * - Data type
     - DataType
     - TargetTypes
   * - SMALLINT
     - :c:macro:`SQL_SMALLINT`
     - numbers, :c:macro:`SQL_CHAR`
   * - INTEGER
     - :c:macro:`SQL_INTEGER`
     - numbers, :c:macro:`SQL_CHAR`
   * - BIGINT
     - :c:macro:`SQL_BIGINT`
     - numbers, :c:macro:`SQL_CHAR`
   * - REAL
     - :c:macro:`SQL_REAL`
     - numbers, :c:macro:`SQL_CHAR`
   * - DOUBLE PRECISION, FLOAT
     - :c:macro:`SQL_DOUBLE`
     - numbers, :c:macro:`SQL_CHAR`
   * - DECIMAL
     - :c:macro:`SQL_DECIMAL`
     - numbers, :c:macro:`SQL_CHAR`
   * - NUMERIC
     - :c:macro:`SQL_NUMERIC`
     - numbers, :c:macro:`SQL_CHAR`
   * - DECFLOAT
     - :c:macro:`SQL_DECFLOAT`
     - numbers, :c:macro:`SQL_CHAR`
   * - BINARY
     - :c:macro:`SQL_BINARY`
     - binary strings
   * - BINARY VARYING
     - :c:macro:`SQL_VARBINARY`
     - binary strings
   * - BINARY LARGE OBJECT
     - :c:macro:`SQL_BLOB`
     - binary strings
   * - CHARACTER
     - :c:macro:`SQL_CHAR`
     - :c:macro:`SQL_CHAR`
   * - CHARACTER VARYING
     - :c:macro:`SQL_VARCHAR`
     - :c:macro:`SQL_CHAR`
   * - CHARACTER LARGE OBJECT
     - :c:macro:`SQL_CLOB`
     - :c:macro:`SQL_CHAR`, :c:macro:`SQL_CLOB`
   * - BOOLEAN
     - :c:macro:`SQL_BOOLEAN`
     - :c:macro:`SQL_CHAR`
   * - DATE
     - :c:macro:`SQL_TYPE_DATE`
     - :c:macro:`SQL_CHAR`
   * - TIME
     - :c:macro:`SQL_TYPE_TIME`
     - :c:macro:`SQL_CHAR`
   * - TIME WITH TIME ZONE
     - :c:macro:`SQL_TYPE_TIME_WITH_TIMEZONE`
     - :c:macro:`SQL_CHAR`
   * - TIMESTAMP
     - :c:macro:`SQL_TYPE_TIMESTAMP`
     - :c:macro:`SQL_CHAR`
   * - TIMESTAMP WITH TIME ZONE
     - :c:macro:`SQL_TYPE_TIMESTAMP_WITH_TIMEZONE`
     - :c:macro:`SQL_CHAR`
   * - INTERVAL ...
     - :c:macro:`SQL_INTERVAL_YEAR`, ...
     - :c:macro:`SQL_CHAR`
   * - JSON
     - :c:macro:`SQL_JSON`
     - (none yet)

An interval is retrieved as its literal, such as
"INTERVAL '1-02' YEAR(2) TO MONTH", and bound from a literal or a string such
as "1-2". :c:macro:`SQL_CLOB` is the same as :c:macro:`SQL_CHAR`.

"binary strings" is :c:macro:`SQL_BINARY`, :c:macro:`SQL_VARBINARY` or :c:macro:`SQL_BLOB`. The value is its
octets in an array of unsigned char (without a null terminator), and its
length in octets (a value of BufferLength octets, or the StrLen_or_Ind of
:c:func:`SQLBindParameter`). You cannot retrieve a binary string as (or bind it from)
a different C type, and you cannot retrieve a different value as a binary
string (07006).

"numbers" is :c:macro:`SQL_SMALLINT`, :c:macro:`SQL_INTEGER`, :c:macro:`SQL_BIGINT`, :c:macro:`SQL_REAL` or :c:macro:`SQL_DOUBLE`
(a value out of range is 22003). :c:macro:`SQL_DEFAULT` retrieves a column as its own
type, so it only works for the types that have a C type (SMALLINT, INTEGER,
BIGINT, REAL, DOUBLE PRECISION, CHARACTER, CHARACTER LARGE OBJECT, BINARY,
BINARY VARYING and BINARY LARGE OBJECT), otherwise it is 07002.


Types
-----

The standard makes :c:type:`SQLINTEGER` a C long, but a long is 64 bits on macOS and
Linux and 32 bits on Windows. These have the same width on every platform
instead (the same as ODBC), so a binding from another language (such as Go)
does not depend on the platform.

.. c:type:: SQLCHAR

   .. code-block:: c

      typedef unsigned char SQLCHAR;


.. c:type:: SQLSMALLINT

   .. code-block:: c

      typedef int16_t SQLSMALLINT;


.. c:type:: SQLINTEGER

   .. code-block:: c

      typedef int32_t SQLINTEGER;


.. c:type:: SQLREAL

   .. code-block:: c

      typedef float SQLREAL;


.. c:type:: SQLDOUBLE

   .. code-block:: c

      typedef double SQLDOUBLE;


.. c:type:: SQLPOINTER

   .. code-block:: c

      typedef void *SQLPOINTER;



.. c:type:: SQLBIGINT

   .. code-block:: c

      typedef int64_t SQLBIGINT;



.. c:type:: SQLRETURN

   .. code-block:: c

      typedef SQLSMALLINT SQLRETURN;


Handles are integers that identify an allocated resource.

.. c:type:: SQLHENV

   .. code-block:: c

      typedef SQLINTEGER SQLHENV;


.. c:type:: SQLHDBC

   .. code-block:: c

      typedef SQLINTEGER SQLHDBC;


.. c:type:: SQLHSTMT

   .. code-block:: c

      typedef SQLINTEGER SQLHSTMT;


.. c:type:: SQLHDESC

   .. code-block:: c

      typedef SQLINTEGER SQLHDESC;


Constants
---------

Special length/indicator values
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

.. c:macro:: SQL_NULL_DATA

   ``(-1)``: the value is NULL


.. c:macro:: SQL_NTS

   ``(-3)``: a null terminated string


.. c:macro:: SQL_DATA_AT_EXEC

   ``(-2)``: given with :c:func:`SQLPutData`


Return codes
~~~~~~~~~~~~

.. c:macro:: SQL_SUCCESS

   ``0``: completed


.. c:macro:: SQL_SUCCESS_WITH_INFO

   ``1``: completed with a warning


.. c:macro:: SQL_NEED_DATA

   ``99``: see :c:func:`SQLParamData`


.. c:macro:: SQL_NO_DATA

   ``100``: no more rows or records


.. c:macro:: SQL_ERROR

   ``(-1)``: failed, see :c:func:`SQLGetDiagRec`


.. c:macro:: SQL_INVALID_HANDLE

   ``(-2)``: not an allocated handle


Handle types
~~~~~~~~~~~~

.. c:macro:: SQL_HANDLE_ENV

   ``1``: an environment


.. c:macro:: SQL_HANDLE_DBC

   ``2``: a connection


.. c:macro:: SQL_HANDLE_STMT

   ``3``: a statement


.. c:macro:: SQL_HANDLE_DESC

   ``4``: a descriptor


.. c:macro:: SQL_NULL_HANDLE

   ``0L``: no handle


Data type codes
~~~~~~~~~~~~~~~

.. c:macro:: SQL_CHAR

   ``1``: CHARACTER, or a C string


.. c:macro:: SQL_NUMERIC

   ``2``: NUMERIC


.. c:macro:: SQL_DECIMAL

   ``3``: DECIMAL


.. c:macro:: SQL_INTEGER

   ``4``: INTEGER, or :c:type:`SQLINTEGER`


.. c:macro:: SQL_SMALLINT

   ``5``: SMALLINT, or :c:type:`SQLSMALLINT`


.. c:macro:: SQL_FLOAT

   ``6``: FLOAT, see :c:macro:`SQL_DOUBLE`


.. c:macro:: SQL_REAL

   ``7``: REAL, or :c:type:`SQLREAL`


.. c:macro:: SQL_DOUBLE

   ``8``: DOUBLE PRECISION, :c:type:`SQLDOUBLE`


.. c:macro:: SQL_DATETIME

   ``9``: any datetime type


.. c:macro:: SQL_INTERVAL

   ``10``: any interval type


.. c:macro:: SQL_VARCHAR

   ``12``: CHARACTER VARYING


.. c:macro:: SQL_BOOLEAN

   ``16``: BOOLEAN


.. c:macro:: SQL_BIGINT

   ``25``: BIGINT, or :c:type:`SQLBIGINT`


.. c:macro:: SQL_DECFLOAT

   ``26``: DECFLOAT (not in SQL/CLI 2003, see Part 2, Table 30)


.. c:macro:: SQL_BLOB

   ``30``: BINARY LARGE OBJECT, or an array of unsigned char


.. c:macro:: SQL_CLOB

   ``40``: CHARACTER LARGE OBJECT, or a C string


Binary type codes
~~~~~~~~~~~~~~~~~

BINARY and BINARY VARYING are not in SQL/CLI 2003, so these are their codes
in dynamic SQL (Part 2, Table 30). The C data type of each is an array of
unsigned char, with a length in octets.

.. c:macro:: SQL_BINARY

   ``60``: BINARY


.. c:macro:: SQL_VARBINARY

   ``61``: BINARY VARYING


JSON type code
~~~~~~~~~~~~~~

JSON is not in SQL/CLI 2003, so this is its code in dynamic SQL (Part 2,
Table 30). It has no C data type, so a JSON value cannot be retrieved or
bound yet.

.. c:macro:: SQL_JSON

   ``65``: JSON


Locator types
~~~~~~~~~~~~~

The LocatorType of :c:func:`SQLGetLength`, :c:func:`SQLGetPosition` and :c:func:`SQLGetSubString`.

.. c:macro:: SQL_BLOB_LOCATOR

   ``31``: BINARY LARGE OBJECT LOCATOR


.. c:macro:: SQL_CLOB_LOCATOR

   ``41``: CHARACTER LARGE OBJECT LOCATOR


Datetime interval codes
~~~~~~~~~~~~~~~~~~~~~~~

The SQL_DESC_DATETIME_INTERVAL_CODEs of :c:macro:`SQL_DATETIME`.

.. c:macro:: SQL_CODE_DATE

   ``1``: DATE


.. c:macro:: SQL_CODE_TIME

   ``2``: TIME


.. c:macro:: SQL_CODE_TIMESTAMP

   ``3``: TIMESTAMP


.. c:macro:: SQL_CODE_TIME_ZONE

   ``4``: TIME WITH TIME ZONE


.. c:macro:: SQL_CODE_TIMESTAMP_ZONE

   ``5``: TIMESTAMP WITH TIME ZONE


Concise codes of datetime types
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

.. c:macro:: SQL_TYPE_DATE

   ``91``: DATE


.. c:macro:: SQL_TYPE_TIME

   ``92``: TIME


.. c:macro:: SQL_TYPE_TIMESTAMP

   ``93``: TIMESTAMP


.. c:macro:: SQL_TYPE_TIME_WITH_TIMEZONE

   ``94``: TIME WITH TIME ZONE


.. c:macro:: SQL_TYPE_TIMESTAMP_WITH_TIMEZONE

   ``95``: TIMESTAMP WITH TIME ZONE


Interval codes
~~~~~~~~~~~~~~

The SQL_DESC_DATETIME_INTERVAL_CODEs of :c:macro:`SQL_INTERVAL`.

.. c:macro:: SQL_CODE_YEAR

   ``1``: YEAR


.. c:macro:: SQL_CODE_MONTH

   ``2``: MONTH


.. c:macro:: SQL_CODE_DAY

   ``3``: DAY


.. c:macro:: SQL_CODE_HOUR

   ``4``: HOUR


.. c:macro:: SQL_CODE_MINUTE

   ``5``: MINUTE


.. c:macro:: SQL_CODE_SECOND

   ``6``: SECOND


.. c:macro:: SQL_CODE_YEAR_TO_MONTH

   ``7``: YEAR TO MONTH


.. c:macro:: SQL_CODE_DAY_TO_HOUR

   ``8``: DAY TO HOUR


.. c:macro:: SQL_CODE_DAY_TO_MINUTE

   ``9``: DAY TO MINUTE


.. c:macro:: SQL_CODE_DAY_TO_SECOND

   ``10``: DAY TO SECOND


.. c:macro:: SQL_CODE_HOUR_TO_MINUTE

   ``11``: HOUR TO MINUTE


.. c:macro:: SQL_CODE_HOUR_TO_SECOND

   ``12``: HOUR TO SECOND


.. c:macro:: SQL_CODE_MINUTE_TO_SECOND

   ``13``: MINUTE TO SECOND


Concise codes of interval types
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

The DATA_TYPE of :c:func:`SQLDescribeCol` (and the ParameterType of :c:func:`SQLBindParameter`).

.. c:macro:: SQL_INTERVAL_YEAR

   ``101``: INTERVAL YEAR


.. c:macro:: SQL_INTERVAL_MONTH

   ``102``: INTERVAL MONTH


.. c:macro:: SQL_INTERVAL_DAY

   ``103``: INTERVAL DAY


.. c:macro:: SQL_INTERVAL_HOUR

   ``104``: INTERVAL HOUR


.. c:macro:: SQL_INTERVAL_MINUTE

   ``105``: INTERVAL MINUTE


.. c:macro:: SQL_INTERVAL_SECOND

   ``106``: INTERVAL SECOND


.. c:macro:: SQL_INTERVAL_YEAR_TO_MONTH

   ``107``: INTERVAL YEAR TO MONTH


.. c:macro:: SQL_INTERVAL_DAY_TO_HOUR

   ``108``: INTERVAL DAY TO HOUR


.. c:macro:: SQL_INTERVAL_DAY_TO_MINUTE

   ``109``: INTERVAL DAY TO MINUTE


.. c:macro:: SQL_INTERVAL_DAY_TO_SECOND

   ``110``: INTERVAL DAY TO SECOND


.. c:macro:: SQL_INTERVAL_HOUR_TO_MINUTE

   ``111``: INTERVAL HOUR TO MINUTE


.. c:macro:: SQL_INTERVAL_HOUR_TO_SECOND

   ``112``: INTERVAL HOUR TO SECOND


.. c:macro:: SQL_INTERVAL_MINUTE_TO_SECOND

   ``113``: INTERVAL MINUTE TO SECOND


Special target types
~~~~~~~~~~~~~~~~~~~~

Special TargetType values for :c:func:`SQLGetData`.

.. c:macro:: SQL_ARD_TYPE

   ``(-99)``: the type in the ARD


.. c:macro:: SQL_DEFAULT

   ``99``: the type of the column


Diagnostic header fields
~~~~~~~~~~~~~~~~~~~~~~~~

The header fields for :c:func:`SQLGetDiagField`.

.. c:macro:: SQL_DIAG_RETURNCODE

   ``1``: the return code


.. c:macro:: SQL_DIAG_NUMBER

   ``2``: the number of records


.. c:macro:: SQL_DIAG_ROW_COUNT

   ``3``: see :c:func:`SQLRowCount`


.. c:macro:: SQL_DIAG_DYNAMIC_FUNCTION

   ``7``: the statement executed


.. c:macro:: SQL_DIAG_DYNAMIC_FUNCTION_CODE

   ``12``: the code of the statement


.. c:macro:: SQL_DIAG_MORE

   ``13``: 1 if a condition was dropped


.. c:macro:: SQL_DIAG_TRANSACTIONS_COMMITTED

   ``34``: transactions committed


.. c:macro:: SQL_DIAG_TRANSACTIONS_ROLLED_BACK

   ``35``: transactions rolled back


.. c:macro:: SQL_DIAG_TRANSACTION_ACTIVE

   ``36``: 1 if one is active


Diagnostic record fields
~~~~~~~~~~~~~~~~~~~~~~~~

The record fields for :c:func:`SQLGetDiagField`.

.. c:macro:: SQL_DIAG_SQLSTATE

   ``4``: the SQLSTATE


.. c:macro:: SQL_DIAG_NATIVE_CODE

   ``5``: always 0


.. c:macro:: SQL_DIAG_MESSAGE_TEXT

   ``6``: the message


.. c:macro:: SQL_DIAG_CLASS_ORIGIN

   ``8``: who defined the class


.. c:macro:: SQL_DIAG_SUBCLASS_ORIGIN

   ``9``: and the subclass


.. c:macro:: SQL_DIAG_CONNECTION_NAME

   ``10``: the ServerName


.. c:macro:: SQL_DIAG_SERVER_NAME

   ``11``: the ServerName


.. c:macro:: SQL_DIAG_CONDITION_NUMBER

   ``14``: the record number


.. c:macro:: SQL_DIAG_CONSTRAINT_CATALOG

   ``15``: the violated constraint


.. c:macro:: SQL_DIAG_CONSTRAINT_SCHEMA

   ``16``: its schema


.. c:macro:: SQL_DIAG_CONSTRAINT_NAME

   ``17``: its name


.. c:macro:: SQL_DIAG_CATALOG_NAME

   ``18``: the table's catalog


.. c:macro:: SQL_DIAG_SCHEMA_NAME

   ``19``: its schema


.. c:macro:: SQL_DIAG_TABLE_NAME

   ``20``: the table


.. c:macro:: SQL_DIAG_COLUMN_NAME

   ``21``: for 42703


.. c:macro:: SQL_DIAG_CURSOR_NAME

   ``22``: for 24000


.. c:macro:: SQL_DIAG_MESSAGE_LENGTH

   ``23``: in characters


.. c:macro:: SQL_DIAG_MESSAGE_OCTET_LENGTH

   ``24``: in octets


.. c:macro:: SQL_DIAG_CONDITION_IDENTIFIER

   ``25``: always ""


.. c:macro:: SQL_DIAG_PARAMETER_NAME

   ``26``: always ""


.. c:macro:: SQL_DIAG_ROUTINE_CATALOG

   ``27``: always ""


.. c:macro:: SQL_DIAG_ROUTINE_SCHEMA

   ``28``: always ""


.. c:macro:: SQL_DIAG_ROUTINE_NAME

   ``29``: always ""


.. c:macro:: SQL_DIAG_SPECIFIC_NAME

   ``30``: always ""


.. c:macro:: SQL_DIAG_TRIGGER_CATALOG

   ``31``: always ""


.. c:macro:: SQL_DIAG_TRIGGER_SCHEMA

   ``32``: always ""


.. c:macro:: SQL_DIAG_TRIGGER_NAME

   ``33``: always ""


.. c:macro:: SQL_DIAG_PARAMETER_MODE

   ``37``: always ""


.. c:macro:: SQL_DIAG_PARAMETER_ORDINAL_POSITION

   ``38``: always 0


.. c:macro:: SQL_DIAG_ROW_NUMBER

   ``(-1248)``: the row, or 0


.. c:macro:: SQL_DIAG_COLUMN_NUMBER

   ``(-1247)``: the column, or 0


Dynamic function codes
~~~~~~~~~~~~~~~~~~~~~~

The SQL_DIAG_DYNAMIC_FUNCTION_CODEs. The other statements have the codes from
ISO/IEC 9075-2: ALTER SEQUENCE (134), COMMIT WORK (11), CREATE SEQUENCE
(133), DROP SEQUENCE (135), ROLLBACK WORK (62) and START TRANSACTION (111).
EXPLAIN is -1.

.. c:macro:: SQL_DIAG_UNKNOWN_STATEMENT

   ``0``: no statement


.. c:macro:: SQL_DIAG_ALTER_TABLE

   ``4``: ALTER TABLE


.. c:macro:: SQL_DIAG_DELETE_WHERE

   ``19``: DELETE


.. c:macro:: SQL_DIAG_DROP_SCHEMA

   ``31``: DROP SCHEMA


.. c:macro:: SQL_DIAG_DROP_TABLE

   ``32``: DROP TABLE


.. c:macro:: SQL_DIAG_INSERT

   ``50``: INSERT


.. c:macro:: SQL_DIAG_CREATE_SCHEMA

   ``64``: CREATE SCHEMA


.. c:macro:: SQL_DIAG_SET_CATALOG

   ``66``: SET CATALOG


.. c:macro:: SQL_DIAG_SET_SCHEMA

   ``74``: SET SCHEMA


.. c:macro:: SQL_DIAG_CREATE_TABLE

   ``77``: CREATE TABLE


.. c:macro:: SQL_DIAG_UPDATE_WHERE

   ``82``: UPDATE


.. c:macro:: SQL_DIAG_SELECT_CURSOR

   ``85``: a query


Boolean values
~~~~~~~~~~~~~~

.. c:macro:: SQL_FALSE

   ``0``: false


.. c:macro:: SQL_TRUE

   ``1``: true


Environment attributes
~~~~~~~~~~~~~~~~~~~~~~

.. c:macro:: SQL_ATTR_OUTPUT_NTS

   ``10001``: add null terminators to strings


Connection attributes
~~~~~~~~~~~~~~~~~~~~~

.. c:macro:: SQL_ATTR_AUTO_IPD

   ``10001``: always :c:macro:`SQL_TRUE`


.. c:macro:: SQL_ATTR_SAVEPOINT_NAME

   ``10027``: a savepoint for :c:func:`SQLEndTran`


.. c:macro:: SQL_ATTR_AUTOCOMMIT

   ``102``: see :c:func:`SQLSetConnectAttr`


Connection options
~~~~~~~~~~~~~~~~~~

Connection attributes for vsql's connection options, see :c:func:`SQLSetConnectAttr`.
Each is an :c:type:`SQLINTEGER`.

.. c:macro:: SQL_ATTR_VSQL_LOCK_TIMEOUT

   ``11100``: milliseconds, 5000


.. c:macro:: SQL_ATTR_VSQL_CREATE_INDEX_TIMEOUT

   ``11101``: milliseconds, 60000


.. c:macro:: SQL_ATTR_VSQL_ISOLATION_LEVEL

   ``11102``: :c:macro:`SQL_TRANSACTION_SERIALIZABLE`


.. c:macro:: SQL_ATTR_VSQL_CACHE_SIZE

   ``11103``: pages, 500


.. c:macro:: SQL_ATTR_VSQL_PAGE_SIZE

   ``11104``: octets, 16384


.. c:macro:: SQL_ATTR_VSQL_FULL_FSYNC

   ``11105``: :c:macro:`SQL_FALSE`


Autocommit values
~~~~~~~~~~~~~~~~~

The values of :c:macro:`SQL_ATTR_AUTOCOMMIT`.

.. c:macro:: SQL_AUTOCOMMIT_OFF

   ``0``: the default


.. c:macro:: SQL_AUTOCOMMIT_ON

   ``1``: commit each statement


Completion types
~~~~~~~~~~~~~~~~

The CompletionType of :c:func:`SQLEndTran`.

.. c:macro:: SQL_COMMIT

   ``0``: commit


.. c:macro:: SQL_ROLLBACK

   ``1``: roll back


.. c:macro:: SQL_SAVEPOINT_NAME_ROLLBACK

   ``2``: roll back to a savepoint


.. c:macro:: SQL_SAVEPOINT_NAME_RELEASE

   ``4``: destroy a savepoint


.. c:macro:: SQL_COMMIT_AND_CHAIN

   ``6``: commit and start another


.. c:macro:: SQL_ROLLBACK_AND_CHAIN

   ``7``: roll back and start another


Access modes
~~~~~~~~~~~~

The AccessMode of :c:func:`SQLStartTran`.

.. c:macro:: SQL_TRANSACTION_READ_ONLY

   ``0x00000001L``: only read


.. c:macro:: SQL_TRANSACTION_READ_WRITE

   ``0x00000002L``: read and write


Isolation levels
~~~~~~~~~~~~~~~~

The IsolationLevel of :c:func:`SQLStartTran`.

.. c:macro:: SQL_TRANSACTION_READ_UNCOMMITTED

   ``0x00000001L``: READ COMMITTED


.. c:macro:: SQL_TRANSACTION_READ_COMMITTED

   ``0x00000002L``: READ COMMITTED


.. c:macro:: SQL_TRANSACTION_REPEATABLE_READ

   ``0x00000004L``: SERIALIZABLE


.. c:macro:: SQL_TRANSACTION_SERIALIZABLE

   ``0x00000008L``: SERIALIZABLE


Session information types
~~~~~~~~~~~~~~~~~~~~~~~~~

The InfoType of :c:func:`SQLGetSessionInfo`.

.. c:macro:: SQL_CURRENT_USER

   ``47``: CURRENT_USER


.. c:macro:: SQL_CURRENT_DEFAULT_TRANSFORM_GROUP

   ``20004``: the default transform group


.. c:macro:: SQL_CURRENT_PATH

   ``20005``: CURRENT_PATH


.. c:macro:: SQL_CURRENT_ROLE

   ``20006``: CURRENT_ROLE


.. c:macro:: SQL_SESSION_USER

   ``20007``: SESSION_USER


.. c:macro:: SQL_SYSTEM_USER

   ``20008``: SYSTEM_USER


Catalog routine values
~~~~~~~~~~~~~~~~~~~~~~

Special values for the catalog routines.

.. c:macro:: SQL_ALL_CATALOGS

   ``"%"``: every catalog (:c:func:`SQLTables`)


.. c:macro:: SQL_ALL_SCHEMAS

   ``"%"``: every schema (:c:func:`SQLTables`)


.. c:macro:: SQL_ALL_TABLE_TYPES

   ``"%"``: every table type (:c:func:`SQLTables`)


.. c:macro:: SQL_ALL_TYPES

   ``0``: every data type (:c:func:`SQLGetTypeInfo`)


Foreign key rules
~~~~~~~~~~~~~~~~~

The UPDATE_RULE and DELETE_RULE of :c:func:`SQLForeignKeys`.

.. c:macro:: SQL_CASCADE

   ``0``: CASCADE


.. c:macro:: SQL_RESTRICT

   ``1``: RESTRICT


.. c:macro:: SQL_SET_NULL

   ``2``: SET NULL


.. c:macro:: SQL_NO_ACTION

   ``3``: NO ACTION


.. c:macro:: SQL_SET_DEFAULT

   ``4``: SET DEFAULT


Foreign key deferrability
~~~~~~~~~~~~~~~~~~~~~~~~~

The DEFERABILITY of :c:func:`SQLForeignKeys`.

.. c:macro:: SQL_INITIALLY_DEFERRED

   ``5``: DEFERRABLE INITIALLY DEFERRED


.. c:macro:: SQL_INITIALLY_IMMEDIATE

   ``6``: DEFERRABLE INITIALLY IMMEDIATE


.. c:macro:: SQL_NOT_DEFERRABLE

   ``7``: NOT DEFERRABLE


Special column values
~~~~~~~~~~~~~~~~~~~~~

The IdentifierType, Scope and PSEUDO_COLUMN of :c:func:`SQLSpecialColumns`.

.. c:macro:: SQL_BEST_ROWID

   ``1``: the columns that identify a row


.. c:macro:: SQL_SCOPE_CURROW

   ``0``: valid for the current row


.. c:macro:: SQL_SCOPE_TRANSACTION

   ``1``: valid for the transaction


.. c:macro:: SQL_SCOPE_SESSION

   ``2``: valid for the session


.. c:macro:: SQL_PC_UNKNOWN

   ``0``: not used


.. c:macro:: SQL_PC_NOT_PSEUDO

   ``1``: a real column


.. c:macro:: SQL_PC_PSEUDO

   ``2``: not used


Information types
~~~~~~~~~~~~~~~~~

The InfoType of :c:func:`SQLGetInfo`.

.. c:macro:: SQL_MAXIMUM_DRIVER_CONNECTIONS

   ``0``: SMALLINT, 0 (no limit)


.. c:macro:: SQL_MAXIMUM_CONCURRENT_ACTIVITIES

   ``1``: SMALLINT, 0 (no limit)


.. c:macro:: SQL_DATA_SOURCE_NAME

   ``2``: the ServerName


.. c:macro:: SQL_FETCH_DIRECTION

   ``8``: INTEGER, ``SQL_FD_FETCH_*``


.. c:macro:: SQL_SERVER_NAME

   ``13``: the ServerName


.. c:macro:: SQL_SEARCH_PATTERN_ESCAPE

   ``14``: "\\"


.. c:macro:: SQL_DBMS_NAME

   ``17``: "vsql"


.. c:macro:: SQL_DBMS_VERSION

   ``18``: "01.02.0003"


.. c:macro:: SQL_CURSOR_COMMIT_BEHAVIOR

   ``23``: SMALLINT, ``SQL_CB_*``


.. c:macro:: SQL_DATA_SOURCE_READ_ONLY

   ``25``: "N"


.. c:macro:: SQL_DEFAULT_TRANSACTION_ISOLATION

   ``26``: INTEGER, ``SQL_TRANSACTION_*``


.. c:macro:: SQL_IDENTIFIER_CASE

   ``28``: SMALLINT, ``SQL_IC_*``


.. c:macro:: SQL_MAXIMUM_COLUMN_NAME_LENGTH

   ``30``: SMALLINT, 128


.. c:macro:: SQL_MAXIMUM_CURSOR_NAME_LENGTH

   ``31``: SMALLINT, 128


.. c:macro:: SQL_MAXIMUM_SCHEMA_NAME_LENGTH

   ``32``: SMALLINT, 128


.. c:macro:: SQL_MAXIMUM_CATALOG_NAME_LENGTH

   ``34``: SMALLINT, 128


.. c:macro:: SQL_MAXIMUM_TABLE_NAME_LENGTH

   ``35``: SMALLINT, 128


.. c:macro:: SQL_SCROLL_CONCURRENCY

   ``43``: INTEGER, ``SQL_SCCO_*``


.. c:macro:: SQL_TRANSACTION_CAPABLE

   ``46``: SMALLINT, ``SQL_TC_*``


.. c:macro:: SQL_USER_NAME

   ``47``: "" (no users)


.. c:macro:: SQL_TRANSACTION_ISOLATION_OPTION

   ``72``: INTEGER, ``SQL_TRANSACTION_*``


.. c:macro:: SQL_INTEGRITY

   ``73``: "Y"


.. c:macro:: SQL_GETDATA_EXTENSIONS

   ``81``: INTEGER, ``SQL_GD_*``


.. c:macro:: SQL_NULL_COLLATION

   ``85``: SMALLINT, ``SQL_NC_*``


.. c:macro:: SQL_ALTER_TABLE

   ``86``: INTEGER, ``SQL_AT_*``


.. c:macro:: SQL_ORDER_BY_COLUMNS_IN_SELECT

   ``90``: "N"


.. c:macro:: SQL_SPECIAL_CHARACTERS

   ``94``: ""


.. c:macro:: SQL_MAXIMUM_COLUMNS_IN_GROUP_BY

   ``97``: SMALLINT, 0 (no limit)


.. c:macro:: SQL_MAXIMUM_COLUMNS_IN_ORDER_BY

   ``99``: SMALLINT, 0 (no limit)


.. c:macro:: SQL_MAXIMUM_COLUMNS_IN_SELECT

   ``100``: SMALLINT, 0 (no limit)


.. c:macro:: SQL_MAXIMUM_COLUMNS_IN_TABLE

   ``101``: SMALLINT, 1600


.. c:macro:: SQL_MAXIMUM_TABLES_IN_SELECT

   ``106``: SMALLINT, 0 (no limit)


.. c:macro:: SQL_MAXIMUM_USER_NAME_LENGTH

   ``107``: SMALLINT, 0 (no limit)


.. c:macro:: SQL_OUTER_JOIN_CAPABILITIES

   ``115``: INTEGER, ``SQL_OUTER_JOIN_*``


.. c:macro:: SQL_CURSOR_SENSITIVITY

   ``10001``: INTEGER, :c:macro:`SQL_INSENSITIVE`


.. c:macro:: SQL_DESCRIBE_PARAMETER

   ``10002``: "N"


.. c:macro:: SQL_CATALOG_NAME

   ``10003``: "Y"


.. c:macro:: SQL_COLLATING_SEQUENCE

   ``10004``: "UCS_BASIC"


.. c:macro:: SQL_MAXIMUM_IDENTIFIER_LENGTH

   ``10005``: SMALLINT, 128


.. c:macro:: SQL_VSQL_BUILD_VERSION

   ``11000``: "v1.2.3", "" if not a release


.. c:macro:: SQL_VSQL_BUILD_COMMIT

   ``11001``: git commit, "" if not a release


.. c:macro:: SQL_VSQL_BUILD_DATE

   ``11002``: "2026-11-12" (UTC)


.. c:macro:: SQL_VSQL_BUILD_V_VERSION

   ``11003``: "0.5.2"


.. c:macro:: SQL_VSQL_BUILD_V_COMMIT

   ``11004``: "5634a1f"


.. c:macro:: SQL_VSQL_BUILD_C_COMPILER

   ``11005``: "clang"


.. c:macro:: SQL_VSQL_OPERATING_SYSTEM

   ``11006``: "macos"


.. c:macro:: SQL_VSQL_MACHINE

   ``11007``: "arm64"


.. c:macro:: SQL_VSQL_FILE_READ_VERSION

   ``11008``: SMALLINT, 0 for :memory:


.. c:macro:: SQL_VSQL_FILE_WRITE_VERSION

   ``11009``: SMALLINT, 0 for :memory:


.. c:macro:: SQL_MAXIMUM_STMT_OCTETS

   ``20000``: SMALLINT, 0 (no limit)


.. c:macro:: SQL_MAXIMUM_STMT_OCTETS_DATA

   ``20001``: SMALLINT, 0 (no limit)


.. c:macro:: SQL_MAXIMUM_STMT_OCTETS_SCHEMA

   ``20002``: SMALLINT, 0 (no limit)


Information values
~~~~~~~~~~~~~~~~~~

The values that :c:func:`SQLGetInfo` returns.

.. c:macro:: SQL_AT_ADD_COLUMN

   ``0x00000001L``: ADD COLUMN


.. c:macro:: SQL_AT_DROP_COLUMN

   ``0x00000002L``: DROP COLUMN


.. c:macro:: SQL_AT_ALTER_COLUMN

   ``0x00000004L``: ALTER COLUMN


.. c:macro:: SQL_AT_ADD_CONSTRAINT

   ``0x00000008L``: ADD CONSTRAINT


.. c:macro:: SQL_AT_DROP_CONSTRAINT

   ``0x00000010L``: DROP CONSTRAINT


.. c:macro:: SQL_CB_DELETE

   ``0``: cursors are deleted


.. c:macro:: SQL_CB_CLOSE

   ``1``: cursors are closed


.. c:macro:: SQL_CB_PRESERVE

   ``2``: cursors stay open


.. c:macro:: SQL_FD_FETCH_NEXT

   ``0x00000001L``: :c:macro:`SQL_FETCH_NEXT`


.. c:macro:: SQL_FD_FETCH_FIRST

   ``0x00000002L``: :c:macro:`SQL_FETCH_FIRST`


.. c:macro:: SQL_FD_FETCH_LAST

   ``0x00000004L``: :c:macro:`SQL_FETCH_LAST`


.. c:macro:: SQL_FD_FETCH_PRIOR

   ``0x00000008L``: :c:macro:`SQL_FETCH_PRIOR`


.. c:macro:: SQL_FD_FETCH_ABSOLUTE

   ``0x00000010L``: :c:macro:`SQL_FETCH_ABSOLUTE`


.. c:macro:: SQL_FD_FETCH_RELATIVE

   ``0x00000020L``: :c:macro:`SQL_FETCH_RELATIVE`


.. c:macro:: SQL_GD_ANY_COLUMN

   ``0x00000001L``: any unbound column


.. c:macro:: SQL_GD_ANY_ORDER

   ``0x00000002L``: columns in any order


.. c:macro:: SQL_IC_UPPER

   ``1``: upper case


.. c:macro:: SQL_IC_LOWER

   ``2``: lower case


.. c:macro:: SQL_IC_SENSITIVE

   ``3``: case sensitive


.. c:macro:: SQL_IC_MIXED

   ``4``: mixed case


.. c:macro:: SQL_NC_HIGH

   ``1``: NULLs sort high


.. c:macro:: SQL_NC_LOW

   ``2``: NULLs sort low


.. c:macro:: SQL_OUTER_JOIN_LEFT

   ``0x00000001L``: LEFT JOIN


.. c:macro:: SQL_OUTER_JOIN_RIGHT

   ``0x00000002L``: RIGHT JOIN


.. c:macro:: SQL_OUTER_JOIN_FULL

   ``0x00000004L``: FULL JOIN


.. c:macro:: SQL_OUTER_JOIN_NESTED

   ``0x00000008L``: nested joins


.. c:macro:: SQL_OUTER_JOIN_NOT_ORDERED

   ``0x00000010L``: ON columns in any order


.. c:macro:: SQL_OUTER_JOIN_INNER

   ``0x00000020L``: inner table in an INNER JOIN


.. c:macro:: SQL_OUTER_JOIN_ALL_COMPARISON_OPS

   ``0x00000040L``: any comparison in ON


.. c:macro:: SQL_SCCO_READ_ONLY

   ``0x00000001L``: read only


.. c:macro:: SQL_SCCO_LOCK

   ``0x00000002L``: locking


.. c:macro:: SQL_SCCO_OPT_ROWVER

   ``0x00000004L``: row versions


.. c:macro:: SQL_SCCO_OPT_VALUES

   ``0x00000008L``: values


.. c:macro:: SQL_TC_NONE

   ``0``: no transactions


.. c:macro:: SQL_TC_DML

   ``1``: DML only


.. c:macro:: SQL_TC_ALL

   ``2``: DML and DDL


.. c:macro:: SQL_TC_DDL_COMMIT

   ``3``: DDL commits


.. c:macro:: SQL_TC_DDL_IGNORE

   ``4``: DDL is ignored


Function identifiers
~~~~~~~~~~~~~~~~~~~~

The FunctionId of :c:func:`SQLGetFunctions`.

.. c:macro:: SQL_API_SQLALLOCCONNECT

   ``1``: supported


.. c:macro:: SQL_API_SQLALLOCENV

   ``2``: supported


.. c:macro:: SQL_API_SQLALLOCHANDLE

   ``1001``: supported


.. c:macro:: SQL_API_SQLALLOCSTMT

   ``3``: supported


.. c:macro:: SQL_API_SQLBINDCOL

   ``4``: supported


.. c:macro:: SQL_API_SQLBINDPARAMETER

   ``72``: supported


.. c:macro:: SQL_API_SQLCANCEL

   ``5``: supported


.. c:macro:: SQL_API_SQLCLOSECURSOR

   ``1003``: supported


.. c:macro:: SQL_API_SQLCOLATTRIBUTE

   ``6``: supported


.. c:macro:: SQL_API_SQLCOLUMNPRIVILEGES

   ``56``: not supported


.. c:macro:: SQL_API_SQLCOLUMNS

   ``40``: supported


.. c:macro:: SQL_API_SQLCONNECT

   ``7``: supported


.. c:macro:: SQL_API_SQLCOPYDESC

   ``1004``: supported


.. c:macro:: SQL_API_SQLDATASOURCES

   ``57``: supported


.. c:macro:: SQL_API_SQLDESCRIBECOL

   ``8``: supported


.. c:macro:: SQL_API_SQLDISCONNECT

   ``9``: supported


.. c:macro:: SQL_API_SQLENDTRAN

   ``1005``: supported


.. c:macro:: SQL_API_SQLERROR

   ``10``: supported


.. c:macro:: SQL_API_SQLEXECDIRECT

   ``11``: supported


.. c:macro:: SQL_API_SQLEXECUTE

   ``12``: supported


.. c:macro:: SQL_API_SQLFETCH

   ``13``: supported


.. c:macro:: SQL_API_SQLFETCHSCROLL

   ``1021``: supported


.. c:macro:: SQL_API_SQLFOREIGNKEYS

   ``60``: supported


.. c:macro:: SQL_API_SQLFREECONNECT

   ``14``: supported


.. c:macro:: SQL_API_SQLFREEENV

   ``15``: supported


.. c:macro:: SQL_API_SQLFREEHANDLE

   ``1006``: supported


.. c:macro:: SQL_API_SQLFREESTMT

   ``16``: supported


.. c:macro:: SQL_API_SQLGETCONNECTATTR

   ``1007``: supported


.. c:macro:: SQL_API_SQLGETCURSORNAME

   ``17``: supported


.. c:macro:: SQL_API_SQLGETDATA

   ``43``: supported


.. c:macro:: SQL_API_SQLGETDESCFIELD

   ``1008``: supported


.. c:macro:: SQL_API_SQLGETDESCREC

   ``1009``: supported


.. c:macro:: SQL_API_SQLGETDIAGFIELD

   ``1010``: supported


.. c:macro:: SQL_API_SQLGETDIAGREC

   ``1011``: supported


.. c:macro:: SQL_API_SQLGETENVATTR

   ``1012``: supported


.. c:macro:: SQL_API_SQLGETFEATUREINFO

   ``1027``: supported


.. c:macro:: SQL_API_SQLGETFUNCTIONS

   ``44``: supported


.. c:macro:: SQL_API_SQLGETINFO

   ``45``: supported


.. c:macro:: SQL_API_SQLGETLENGTH

   ``1022``: not supported


.. c:macro:: SQL_API_SQLGETPARAMDATA

   ``1025``: not supported


.. c:macro:: SQL_API_SQLGETPOSITION

   ``1023``: not supported


.. c:macro:: SQL_API_SQLGETSESSIONINFO

   ``1028``: not supported


.. c:macro:: SQL_API_SQLGETSTMTATTR

   ``1014``: supported


.. c:macro:: SQL_API_SQLGETSUBSTRING

   ``1024``: not supported


.. c:macro:: SQL_API_SQLGETTYPEINFO

   ``47``: supported


.. c:macro:: SQL_API_SQLMORERESULTS

   ``61``: supported


.. c:macro:: SQL_API_SQLNEXTRESULT

   ``73``: supported


.. c:macro:: SQL_API_SQLNUMRESULTCOLS

   ``18``: supported


.. c:macro:: SQL_API_SQLPARAMDATA

   ``48``: supported


.. c:macro:: SQL_API_SQLPREPARE

   ``19``: supported


.. c:macro:: SQL_API_SQLPRIMARYKEYS

   ``65``: supported


.. c:macro:: SQL_API_SQLPUTDATA

   ``49``: supported


.. c:macro:: SQL_API_SQLROWCOUNT

   ``20``: supported


.. c:macro:: SQL_API_SQLSETCONNECTATTR

   ``1016``: supported


.. c:macro:: SQL_API_SQLSETCURSORNAME

   ``21``: supported


.. c:macro:: SQL_API_SQLSETDESCFIELD

   ``1017``: supported


.. c:macro:: SQL_API_SQLSETDESCREC

   ``1018``: supported


.. c:macro:: SQL_API_SQLSETENVATTR

   ``1019``: supported


.. c:macro:: SQL_API_SQLSETSTMTATTR

   ``1020``: supported


.. c:macro:: SQL_API_SQLSPECIALCOLUMNS

   ``52``: supported


.. c:macro:: SQL_API_SQLSTARTTRAN

   ``74``: supported


.. c:macro:: SQL_API_SQLTABLEPRIVILEGES

   ``70``: not supported


.. c:macro:: SQL_API_SQLTABLES

   ``54``: supported


Parameter modes
~~~~~~~~~~~~~~~

The InputOutputMode of :c:func:`SQLBindParameter`.

.. c:macro:: SQL_PARAM_MODE_IN

   ``1``: an input parameter


.. c:macro:: SQL_PARAM_MODE_INOUT

   ``2``: the same as an input parameter


.. c:macro:: SQL_PARAM_MODE_OUT

   ``4``: not supported


Fetch orientations
~~~~~~~~~~~~~~~~~~

The FetchOrientation of :c:func:`SQLFetchScroll`.

.. c:macro:: SQL_FETCH_NEXT

   ``1``: the next rowset


.. c:macro:: SQL_FETCH_FIRST

   ``2``: the first rowset


.. c:macro:: SQL_FETCH_LAST

   ``3``: the last rowset


.. c:macro:: SQL_FETCH_PRIOR

   ``4``: the rowset before


.. c:macro:: SQL_FETCH_ABSOLUTE

   ``5``: from the first (or last) row


.. c:macro:: SQL_FETCH_RELATIVE

   ``6``: from the first row of the rowset


Row status values
~~~~~~~~~~~~~~~~~

The status of each row of a rowset (:c:macro:`SQL_DESC_ARRAY_STATUS_POINTER`).

.. c:macro:: SQL_ROW_SUCCESS

   ``0``: fetched


.. c:macro:: SQL_ROW_NO_ROW

   ``3``: there is not a row


.. c:macro:: SQL_ROW_ERROR

   ``5``: an error stopped the fetch


.. c:macro:: SQL_ROW_SUCCESS_WITH_INFO

   ``6``: fetched with a warning


Statement attributes
~~~~~~~~~~~~~~~~~~~~

.. c:macro:: SQL_ATTR_CURSOR_HOLDABLE

   ``(-3)``: :c:macro:`SQL_HOLDABLE` (the default)


.. c:macro:: SQL_ATTR_CURSOR_SENSITIVITY

   ``(-2)``: :c:macro:`SQL_ASENSITIVE` (the default)


.. c:macro:: SQL_ATTR_CURSOR_SCROLLABLE

   ``(-1)``: :c:macro:`SQL_NONSCROLLABLE` (the default)


.. c:macro:: SQL_ATTR_APP_ROW_DESC

   ``10010``: the current ARD


.. c:macro:: SQL_ATTR_APP_PARAM_DESC

   ``10011``: the current APD


.. c:macro:: SQL_ATTR_IMP_ROW_DESC

   ``10012``: the IRD (read only)


.. c:macro:: SQL_ATTR_IMP_PARAM_DESC

   ``10013``: the IPD (read only)


.. c:macro:: SQL_ATTR_METADATA_ID

   ``10014``: :c:macro:`SQL_FALSE` (the default)


.. c:macro:: SQL_ATTR_CURRENT_OF_POSITION

   ``10027``: the row of the rowset


.. c:macro:: SQL_ATTR_NEST_DESCRIPTOR

   ``10029``: :c:macro:`SQL_FALSE` (the default)


Cursor attribute values
~~~~~~~~~~~~~~~~~~~~~~~

The values of the cursor statement attributes.

.. c:macro:: SQL_NONSCROLLABLE

   ``0``: only :c:macro:`SQL_FETCH_NEXT`


.. c:macro:: SQL_SCROLLABLE

   ``1``: any fetch orientation


.. c:macro:: SQL_ASENSITIVE

   ``0``: may see changes (but does not)


.. c:macro:: SQL_INSENSITIVE

   ``1``: does not see changes


.. c:macro:: SQL_SENSITIVE

   ``2``: not supported


.. c:macro:: SQL_NONHOLDABLE

   ``0``: closed by a commit


.. c:macro:: SQL_HOLDABLE

   ``1``: stays open after a commit


Descriptor header fields
~~~~~~~~~~~~~~~~~~~~~~~~

.. c:macro:: SQL_DESC_ARRAY_SIZE

   ``20``: the number of rows


.. c:macro:: SQL_DESC_ARRAY_STATUS_POINTER

   ``21``: :c:type:`SQLINTEGER`\ [] row statuses


.. c:macro:: SQL_DESC_ROWS_PROCESSED_POINTER

   ``34``: ``SQLINTEGER *`` rows fetched


.. c:macro:: SQL_DESC_COUNT

   ``1001``: the number of records


.. c:macro:: SQL_DESC_KEY_TYPE

   ``1029``


.. c:macro:: SQL_DESC_DYNAMIC_FUNCTION

   ``1031``: the statement


.. c:macro:: SQL_DESC_DYNAMIC_FUNCTION_CODE

   ``1032``: the code of the statement


.. c:macro:: SQL_DESC_TOP_LEVEL_COUNT

   ``1044``: the number of columns


.. c:macro:: SQL_DESC_ALLOC_TYPE

   ``1099``: :c:macro:`SQL_DESC_ALLOC_AUTO` or USER


Descriptor record fields
~~~~~~~~~~~~~~~~~~~~~~~~

.. c:macro:: SQL_DESC_DATETIME_INTERVAL_PRECISION

   ``26``: :c:type:`SQLINTEGER` leading precision


.. c:macro:: SQL_DESC_TYPE

   ``1002``: the data type


.. c:macro:: SQL_DESC_LENGTH

   ``1003``: in characters


.. c:macro:: SQL_DESC_OCTET_LENGTH_POINTER

   ``1004``: ``SQLINTEGER *`` length


.. c:macro:: SQL_DESC_PRECISION

   ``1005``: the precision


.. c:macro:: SQL_DESC_SCALE

   ``1006``: the scale


.. c:macro:: SQL_DESC_DATETIME_INTERVAL_CODE

   ``1007``: such as :c:macro:`SQL_CODE_DATE`


.. c:macro:: SQL_DESC_NULLABLE

   ``1008``: :c:macro:`SQL_NULLABLE`


.. c:macro:: SQL_DESC_INDICATOR_POINTER

   ``1009``: ``SQLINTEGER *`` indicator


.. c:macro:: SQL_DESC_DATA_POINTER

   ``1010``: the value


.. c:macro:: SQL_DESC_NAME

   ``1011``: the name of the column


.. c:macro:: SQL_DESC_UNNAMED

   ``1012``: :c:macro:`SQL_UNNAMED` or :c:macro:`SQL_NAMED`


.. c:macro:: SQL_DESC_OCTET_LENGTH

   ``1013``: the length in octets


.. c:macro:: SQL_DESC_COLLATION_CATALOG

   ``1015``: always ""


.. c:macro:: SQL_DESC_COLLATION_SCHEMA

   ``1016``: always ""


.. c:macro:: SQL_DESC_COLLATION_NAME

   ``1017``: always ""


.. c:macro:: SQL_DESC_CHARACTER_SET_CATALOG

   ``1018``: the current catalog


.. c:macro:: SQL_DESC_CHARACTER_SET_SCHEMA

   ``1019``: "INFORMATION_SCHEMA"


.. c:macro:: SQL_DESC_CHARACTER_SET_NAME

   ``1020``: "UTF8"


.. c:macro:: SQL_DESC_PARAMETER_MODE

   ``1021``: :c:macro:`SQL_PARAM_MODE_IN`


.. c:macro:: SQL_DESC_PARAMETER_ORDINAL_POSITION

   ``1022``: not used


.. c:macro:: SQL_DESC_PARAMETER_SPECIFIC_CATALOG

   ``1023``: not used


.. c:macro:: SQL_DESC_PARAMETER_SPECIFIC_SCHEMA

   ``1024``: not used


.. c:macro:: SQL_DESC_PARAMETER_SPECIFIC_NAME

   ``1025``: not used


.. c:macro:: SQL_DESC_UDT_CATALOG

   ``1026``: not used


.. c:macro:: SQL_DESC_UDT_SCHEMA

   ``1027``: not used


.. c:macro:: SQL_DESC_UDT_NAME

   ``1028``: not used


.. c:macro:: SQL_DESC_KEY_MEMBER

   ``1030``


.. c:macro:: SQL_DESC_SCOPE_CATALOG

   ``1033``: not used


.. c:macro:: SQL_DESC_SCOPE_SCHEMA

   ``1034``: not used


.. c:macro:: SQL_DESC_SCOPE_NAME

   ``1035``: not used


.. c:macro:: SQL_DESC_SPECIFIC_TYPE_CATALOG

   ``1036``: not used


.. c:macro:: SQL_DESC_SPECIFIC_TYPE_SCHEMA

   ``1037``: not used


.. c:macro:: SQL_DESC_SPECIFIC_TYPE_NAME

   ``1038``: not used


.. c:macro:: SQL_DESC_CURRENT_TRANSFORM_GROUP

   ``1039``: not used


.. c:macro:: SQL_DESC_CARDINALITY

   ``1040``: not used


.. c:macro:: SQL_DESC_DEGREE

   ``1041``: not used


.. c:macro:: SQL_DESC_LEVEL

   ``1042``: always 0


.. c:macro:: SQL_DESC_RETURNED_CARDINALITY_POINTER

   ``1043``: not used


.. c:macro:: SQL_DESC_USER_DEFINED_TYPE_CODE

   ``1045``: not used


Other descriptor values
~~~~~~~~~~~~~~~~~~~~~~~

.. c:macro:: SQL_DESC_ALLOC_AUTO

   ``1``: allocated with a statement


.. c:macro:: SQL_DESC_ALLOC_USER

   ``2``: allocated with :c:func:`SQLAllocHandle`


.. c:macro:: SQL_NAMED

   ``0``: the column has a name


.. c:macro:: SQL_UNNAMED

   ``1``: the column does not have a name


Free statement options
~~~~~~~~~~~~~~~~~~~~~~

The Option of :c:func:`SQLFreeStmt` (and their ODBC names).

.. c:macro:: SQL_CLOSE_CURSOR

   ``0``: close the cursor


.. c:macro:: SQL_FREE_HANDLE

   ``1``: free the statement


.. c:macro:: SQL_UNBIND_COLUMNS

   ``2``: unbind every column


.. c:macro:: SQL_UNBIND_PARAMETERS

   ``3``: unbind every parameter


.. c:macro:: SQL_REALLOCATE

   ``4``: forget the statement


.. c:macro:: SQL_CLOSE

   ``0``: :c:macro:`SQL_CLOSE_CURSOR`


.. c:macro:: SQL_DROP

   ``1``: :c:macro:`SQL_FREE_HANDLE`


.. c:macro:: SQL_UNBIND

   ``2``: :c:macro:`SQL_UNBIND_COLUMNS`


.. c:macro:: SQL_RESET_PARAMS

   ``3``: :c:macro:`SQL_UNBIND_PARAMETERS`


Nullability
~~~~~~~~~~~

.. c:macro:: SQL_NO_NULLS

   ``0``: the column is never NULL


.. c:macro:: SQL_NULLABLE

   ``1``: the column may be NULL


SQL and VSQL routines
---------------------

The routines that start with SQL are those of the SQL/CLI. The most common of
them also have a short form that starts with VSQL, which selects the defaults
that most programs need. The description of each VSQL routine is after its
SQL/CLI routine, and shows the equivalent calls:

.. list-table::
   :widths: auto

   * - VSQL routine
     - SQL/CLI
     - What the VSQL routine does for you
   * - :c:func:`VSQLConnect`
     - :c:func:`SQLConnect`
     - Allocates the environment and the connection, and sets :c:macro:`SQL_AUTOCOMMIT_ON`
   * - :c:func:`VSQLDisconnect`
     - :c:func:`SQLDisconnect`
     - Frees the connection and the environment
   * - :c:func:`VSQLExecDirect`
     - :c:func:`SQLExecDirect`
     - Allocates the statement, and can free it
   * - :c:func:`VSQLExecute`
     - :c:func:`SQLExecute`
     - Allocates the statement, prepares it and binds its parameters
   * - :c:func:`VSQLGetData`
     - :c:func:`SQLGetData`
     - Allocates the statement, executes it, fetches the first row and frees the statement

The two types of routine use the same handles. Thus, you can use a VSQL routine
where its defaults are correct, and the SQL/CLI for all other work. For example,
:c:func:`SQLStartTran` starts a transaction on a connection from :c:func:`VSQLConnect`, and
:c:func:`VSQLExecDirect` also works on a connection from :c:func:`SQLConnect`.

Connections
-----------

Open and close a database, set the attributes of a connection, and use
transactions.

Connecting
~~~~~~~~~~

A connection is in an environment, which you allocate first (see
:c:func:`SQLAllocHandle`). :c:func:`VSQLConnect` and :c:func:`VSQLDisconnect` do this for you.

Open a connection
^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLConnect(SQLHDBC ConnectionHandle, SQLCHAR *ServerName, SQLSMALLINT NameLength1, SQLCHAR *UserName, SQLSMALLINT NameLength2, SQLCHAR *Authentication, SQLSMALLINT NameLength3)

   :c:func:`SQLConnect` opens a database. ServerName is the path to the database file, or
   ":memory:" for an in-memory database. An empty ServerName (or a null pointer,
   or "DEFAULT") connects to a new in-memory database. UserName and
   Authentication are not used. Each length is in octets, or :c:macro:`SQL_NTS` for a null
   terminated string.

   The new connection becomes the current connection. When you use a statement,
   descriptor or connection of a different connection, that connection becomes
   the current connection. Each connection is a different database, and a
   transaction can include more than one connection. While the current
   connection has an active transaction, a statement on a different connection
   starts a branch of the transaction there. :c:func:`SQLEndTran` with any of these
   connections ends all of the branches.

   For example::

     SQLConnect(dbc, (SQLCHAR *)"test.vsql", SQL_NTS, NULL, 0, NULL, 0);

.. c:function:: SQLRETURN VSQLConnect(SQLHDBC *ConnectionHandle, const char *ServerName)

   :c:func:`VSQLConnect` is a short form of these calls::

     SQLINTEGER on = SQL_AUTOCOMMIT_ON;

     SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env);
     SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc);
     SQLSetConnectAttr(dbc, SQL_ATTR_AUTOCOMMIT, &on, 0);
     SQLConnect(dbc, (SQLCHAR *)"test.vsql", SQL_NTS, NULL, 0, NULL, 0);

   For example::

     VSQLConnect(&dbc, "test.vsql");

   If it returns :c:macro:`SQL_ERROR`, :c:func:`SQLGetDiagRec` has the error of the connection. In that
   case, you must also free the connection with :c:func:`VSQLDisconnect`.

Close a connection
^^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLDisconnect(SQLHDBC ConnectionHandle)

   :c:func:`SQLDisconnect` closes the database and frees the statements of the connection.
   You must commit or roll back the transaction with :c:func:`SQLEndTran` first. Then, you
   can free the connection, or connect it again.

   For example::

     SQLDisconnect(dbc);
     SQLFreeHandle(SQL_HANDLE_DBC, dbc);

.. c:function:: SQLRETURN VSQLDisconnect(SQLHDBC ConnectionHandle)

   :c:func:`VSQLDisconnect` is a short form of these calls::

     SQLDisconnect(dbc);
     SQLFreeHandle(SQL_HANDLE_DBC, dbc);
     SQLFreeHandle(SQL_HANDLE_ENV, env);

   For example::

     VSQLDisconnect(dbc);

   It frees the environment only if :c:func:`VSQLConnect` allocated it. If :c:func:`SQLDisconnect`
   returns :c:macro:`SQL_ERROR` (such as 25001, when a transaction from :c:func:`SQLStartTran` is
   active), :c:func:`VSQLDisconnect` does too, and the connection stays open.

Find databases
^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLDataSources(SQLHENV EnvironmentHandle, SQLSMALLINT Direction, SQLCHAR *ServerName, SQLSMALLINT BufferLength1, SQLSMALLINT *NameLength1, SQLCHAR *Description, SQLSMALLINT BufferLength2, SQLSMALLINT *NameLength2)

   :c:func:`SQLDataSources` returns the ServerNames that :c:func:`SQLConnect` accepts without a
   file path: "DEFAULT" and ":memory:" (both are new in-memory databases).
   Direction is :c:macro:`SQL_FETCH_FIRST` or :c:macro:`SQL_FETCH_NEXT`, and :c:macro:`SQL_NO_DATA` is returned
   after the last one.

   For example::

     SQLCHAR name[129], description[256];

     SQLDataSources(env, SQL_FETCH_FIRST, name, sizeof(name), NULL,
                    description, sizeof(description), NULL);

Attributes of connections and environments
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLSetConnectAttr(SQLHDBC ConnectionHandle, SQLINTEGER Attribute, SQLPOINTER Value, SQLINTEGER StringLength)

   :c:func:`SQLSetConnectAttr` sets an attribute of a connection:

   .. list-table::
      :widths: auto

      * - Attribute
        - Value
      * - :c:macro:`SQL_ATTR_SAVEPOINT_NAME`
        - a string of StringLength octets, or :c:macro:`SQL_NTS`
      * - :c:macro:`SQL_ATTR_AUTOCOMMIT`
        - :c:type:`SQLINTEGER`, :c:macro:`SQL_AUTOCOMMIT_OFF` or :c:macro:`SQL_AUTOCOMMIT_ON`

   :c:macro:`SQL_ATTR_AUTOCOMMIT` is not in the standard (it is the same as in ODBC). With
   the default (:c:macro:`SQL_AUTOCOMMIT_OFF`), the first statement starts a transaction
   that continues until :c:func:`SQLEndTran`.

   With :c:macro:`SQL_AUTOCOMMIT_ON`, vsql commits a transaction that a statement started,
   when the statement is complete and no cursor of the connection is open. Thus,
   vsql commits a query when you close its cursor (with :c:func:`SQLCloseCursor`,
   :c:func:`SQLFreeStmt`, :c:func:`SQLFreeHandle` or :c:func:`SQLMoreResults`). vsql rolls back a statement
   that fails. vsql does not commit a transaction that :c:func:`SQLStartTran` started
   until :c:func:`SQLEndTran`. When you set :c:macro:`SQL_AUTOCOMMIT_ON`, vsql commits the active
   transaction, if there is one.

   The ``SQL_ATTR_VSQL_*`` attributes are also not in the standard. They are the
   options that :c:func:`SQLConnect` uses to open the connection. Thus, you can set them
   only before :c:func:`SQLConnect` (or after :c:func:`SQLDisconnect`), otherwise it is HY011. Each
   is an :c:type:`SQLINTEGER` (an invalid value is HY024):

   .. list-table::
      :widths: auto

      * - Attribute
        - Value
      * - :c:macro:`SQL_ATTR_VSQL_LOCK_TIMEOUT`
        - how long (in milliseconds) a SERIALIZABLE transaction (also a statement outside of a transaction) waits for another connection's SERIALIZABLE transaction to finish, before it fails with 40001. 0 does not wait.
      * - :c:macro:`SQL_ATTR_VSQL_CREATE_INDEX_TIMEOUT`
        - how long (in milliseconds) CREATE INDEX waits for transactions that changed the table, before 55P03.
      * - :c:macro:`SQL_ATTR_VSQL_ISOLATION_LEVEL`
        - the isolation level (one of the :c:func:`SQLStartTran` IsolationLevels) of a transaction that is not given one by :c:func:`SQLStartTran`, START TRANSACTION or SET TRANSACTION.
      * - :c:macro:`SQL_ATTR_VSQL_CACHE_SIZE`
        - the number of pages of the file that are kept in memory (0 for none).
      * - :c:macro:`SQL_ATTR_VSQL_PAGE_SIZE`
        - the size of a page (17 to 65535 octets), only for :memory: and a new file.
      * - :c:macro:`SQL_ATTR_VSQL_FULL_FSYNC`
        - :c:macro:`SQL_TRUE` to sync with F_FULLFSYNC on macOS (it does nothing elsewhere), so that commits survive a power failure.

   For example::

     SQLINTEGER timeout = 0;
     SQLSetConnectAttr(dbc, SQL_ATTR_VSQL_LOCK_TIMEOUT, &timeout, 0);
     SQLConnect(dbc, (SQLCHAR *)"test.vsql", SQL_NTS, NULL, 0, NULL, 0);

.. c:function:: SQLRETURN SQLGetConnectAttr(SQLHDBC ConnectionHandle, SQLINTEGER Attribute, SQLPOINTER Value, SQLINTEGER BufferLength, SQLINTEGER *StringLength)

   :c:func:`SQLGetConnectAttr` reads an attribute of a connection:

   .. list-table::
      :widths: auto

      * - Attribute
        - Value
      * - :c:macro:`SQL_ATTR_AUTO_IPD`
        - :c:type:`SQLINTEGER`, always :c:macro:`SQL_TRUE`
      * - :c:macro:`SQL_ATTR_SAVEPOINT_NAME`
        - string, see :c:func:`SQLGetData` for :c:macro:`SQL_CHAR`
      * - :c:macro:`SQL_ATTR_AUTOCOMMIT`
        - :c:type:`SQLINTEGER`, :c:macro:`SQL_AUTOCOMMIT_OFF` or :c:macro:`SQL_AUTOCOMMIT_ON`
      * - ``SQL_ATTR_VSQL_*``
        - :c:type:`SQLINTEGER`, see :c:func:`SQLSetConnectAttr`

   BufferLength and StringLength are only used for a string.

.. c:function:: SQLRETURN SQLSetEnvAttr(SQLHENV EnvironmentHandle, SQLINTEGER Attribute, SQLPOINTER Value, SQLINTEGER StringLength)

   :c:func:`SQLSetEnvAttr` sets an attribute of an environment, before it has connections.
   The only attribute is :c:macro:`SQL_ATTR_OUTPUT_NTS`. With :c:macro:`SQL_TRUE` (the default), each
   string that a routine returns is a null terminated string. :c:macro:`SQL_FALSE` does not
   add the null terminator. Value points to an :c:type:`SQLINTEGER`, and StringLength is
   not used.

   With :c:macro:`SQL_FALSE`, a routine that returns a string accepts a buffer length of 0.
   The routine copies nothing, but it returns the length, and a value that is
   not empty is 01004 (string data, right truncation). Thus, a program can get
   the length first. The standard makes a buffer length that is not greater than
   zero HY090, which it is with a null terminator. A null pointer for the string
   is still HY009, if the routine does not permit it.

   For example::

     SQLINTEGER nts = SQL_FALSE;

     SQLSetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, &nts, 0);

.. c:function:: SQLRETURN SQLGetEnvAttr(SQLHENV EnvironmentHandle, SQLINTEGER Attribute, SQLPOINTER Value, SQLINTEGER BufferLength, SQLINTEGER *StringLength)

   :c:func:`SQLGetEnvAttr` reads an attribute of an environment. The only one is
   :c:macro:`SQL_ATTR_OUTPUT_NTS` (an :c:type:`SQLINTEGER`), see :c:func:`SQLSetEnvAttr`. BufferLength and
   StringLength are not used.

   For example::

     SQLINTEGER nts;

     SQLGetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, &nts, 0, NULL);

Transactions
~~~~~~~~~~~~

With :c:macro:`SQL_AUTOCOMMIT_ON` (the default of :c:func:`VSQLConnect`), each statement commits when
it is complete, if you do not use :c:func:`SQLStartTran`. With :c:macro:`SQL_AUTOCOMMIT_OFF` (the
default of :c:func:`SQLConnect`), the first statement starts a transaction that continues
until :c:func:`SQLEndTran`.

.. c:function:: SQLRETURN SQLStartTran(SQLSMALLINT HandleType, SQLINTEGER Handle, SQLINTEGER AccessMode, SQLINTEGER IsolationLevel)

   :c:func:`SQLStartTran` starts a transaction for a connection (:c:macro:`SQL_HANDLE_DBC`), which
   becomes the current connection (see :c:func:`SQLConnect`). For an environment
   (:c:macro:`SQL_HANDLE_ENV`), the transaction starts in the first of its connections that
   executes a statement (it is 25001 if one of them already has a transaction).
   :c:func:`SQLExecDirect` also starts a transaction when there is no transaction. But some
   statements do not start one, such as SET SCHEMA.
   :c:macro:`SQL_TRANSACTION_READ_UNCOMMITTED` must be :c:macro:`SQL_TRANSACTION_READ_ONLY`, otherwise
   it is 42601. The DIAGNOSTICS SIZE of the transaction is the value that a SET
   TRANSACTION before it set, if there was one.

   After a connection takes the transaction of an environment, you cannot use
   the other connections until :c:func:`SQLEndTran` ends it. Before that, you can use any
   of the connections. :c:func:`SQLEndTran` does not end the transaction then (none of the
   connections has a transaction to end), and a different :c:func:`SQLStartTran` (for the
   environment or one of its connections) replaces it. :c:func:`SQLStartTran` with a
   connection while the transaction is active on a different connection is
   25001.

   For example::

     SQLStartTran(SQL_HANDLE_DBC, dbc, SQL_TRANSACTION_READ_WRITE,
                  SQL_TRANSACTION_READ_COMMITTED);

.. c:function:: SQLRETURN SQLEndTran(SQLSMALLINT HandleType, SQLINTEGER Handle, SQLSMALLINT CompletionType)

   :c:func:`SQLEndTran` commits (:c:macro:`SQL_COMMIT`) or rolls back (:c:macro:`SQL_ROLLBACK`) the transaction
   of a connection (:c:macro:`SQL_HANDLE_DBC`), or of all of the connections of an
   environment (:c:macro:`SQL_HANDLE_ENV`). :c:macro:`SQL_COMMIT_AND_CHAIN` and :c:macro:`SQL_ROLLBACK_AND_CHAIN`
   also start a new transaction. A rollback closes all of the cursors of the
   connection. A commit closes only the cursors that are not holdable (see
   :c:macro:`SQL_ATTR_CURSOR_HOLDABLE`).

   A transaction can include more than one connection of an environment. While
   one connection has a transaction, the first statement on a different
   connection starts a part of the transaction there. The part has the same
   access mode and isolation level (if SET LOCAL TRANSACTION does not change
   them first). :c:func:`SQLEndTran` with any of these connections (or with the
   environment) ends all of the parts.

   A commit examines the deferred constraints of all of the parts first. If one
   of them fails, :c:func:`SQLEndTran` rolls back all of the parts. But a commit of more
   than one database is not atomic. If the commit of one database fails after
   that (such as because of a disk error), the databases before it stay
   committed.

   A statement that fails with a transaction rollback (class 40, such as a 40001
   serialization failure) immediately rolls back the whole transaction. Then,
   :c:macro:`SQL_COMMIT` (or :c:macro:`SQL_COMMIT_AND_CHAIN`) fails with the same SQLSTATE. It does
   not succeed without a commit. :c:macro:`SQL_ROLLBACK` succeeds, and you can start a
   different transaction.

   :c:macro:`SQL_SAVEPOINT_NAME_ROLLBACK` and :c:macro:`SQL_SAVEPOINT_NAME_RELEASE` use the savepoint
   in :c:macro:`SQL_ATTR_SAVEPOINT_NAME`, of a connection (:c:macro:`SQL_HANDLE_DBC`) only. If the
   savepoint does not exist, it is 3B001. :c:func:`SQLExecDirect` with SAVEPOINT makes a
   savepoint. A rollback closes all of the cursors of the connection that are
   not holdable. This is the only way to roll back to a savepoint, because
   :c:func:`SQLExecDirect` cannot execute ROLLBACK TO SAVEPOINT (42000).

   For example::

     SQLExecDirect(stmt, (SQLCHAR *)"SAVEPOINT a", SQL_NTS);
     SQLSetConnectAttr(dbc, SQL_ATTR_SAVEPOINT_NAME, (SQLPOINTER) "a", SQL_NTS);
     SQLEndTran(SQL_HANDLE_DBC, dbc, SQL_SAVEPOINT_NAME_ROLLBACK);

     SQLExecDirect(stmt, (SQLCHAR *)"INSERT INTO foo (x) VALUES (1.23)",
                   SQL_NTS);
     SQLEndTran(SQL_HANDLE_DBC, dbc, SQL_COMMIT);

Statements
----------

Execute SQL on a connection, and read its results.

Executing statements
~~~~~~~~~~~~~~~~~~~~

:c:func:`SQLExecDirect` executes a statement one time. :c:func:`SQLPrepare` and :c:func:`SQLExecute` can
execute the same statement many times, with different values for its
parameters.

Execute a statement
^^^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLExecDirect(SQLHSTMT StatementHandle, SQLCHAR *StatementText, SQLINTEGER TextLength)

   :c:func:`SQLExecDirect` executes an SQL statement. TextLength is the length in octets,
   or :c:macro:`SQL_NTS` for a null terminated string. A query opens a cursor. Read the
   rows with :c:func:`SQLFetch`, and close the cursor with :c:func:`SQLCloseCursor` before you
   execute a different statement.

   If there is no transaction, :c:func:`SQLExecDirect` starts one. You must end it with
   :c:func:`SQLEndTran`, thus :c:func:`SQLExecDirect` cannot execute START TRANSACTION, COMMIT and
   ROLLBACK (42000). That includes ROLLBACK TO SAVEPOINT, which is also a
   ROLLBACK. Use :c:func:`SQLEndTran` with :c:macro:`SQL_SAVEPOINT_NAME_ROLLBACK` and the savepoint
   in :c:macro:`SQL_ATTR_SAVEPOINT_NAME` instead. :c:func:`SQLExecDirect` can execute SAVEPOINT and
   RELEASE SAVEPOINT.

   A "--" comment is also not permitted (42000). A DELETE, INSERT or UPDATE that
   does not change rows returns :c:macro:`SQL_NO_DATA` (with no status record).

   For example::

     SQLExecDirect(stmt, (SQLCHAR *)"CREATE TABLE foo (x DOUBLE PRECISION)",
                   SQL_NTS);
     SQLExecDirect(stmt, (SQLCHAR *)"INSERT INTO foo (x) VALUES (1.23)",
                   SQL_NTS);

.. c:function:: SQLRETURN VSQLExecDirect(SQLHDBC ConnectionHandle, const char *StatementText, SQLHSTMT *StatementHandle)

   :c:func:`VSQLExecDirect` is a short form of these calls::

     SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt);
     SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);

   For example::

     VSQLExecDirect(dbc, "SELECT * FROM foo", &stmt);

   You must free the statement with :c:func:`SQLFreeHandle`. If you do not need it, use NULL,
   and :c:func:`VSQLExecDirect` frees it::

     VSQLExecDirect(dbc, "INSERT INTO foo (x) VALUES (1.23)", NULL);

   After :c:macro:`SQL_ERROR`, there is no statement to free, and the handle is
   :c:macro:`SQL_NULL_HANDLE`. :c:func:`SQLGetDiagRec` has the errors and warnings of the connection, not
   those of the statement. :c:func:`SQLCancel` cannot stop the statement while :c:func:`VSQLExecDirect`
   runs, because you do not have its handle yet.

Execute a statement with parameters
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLPrepare(SQLHSTMT StatementHandle, SQLCHAR *StatementText, SQLINTEGER TextLength)

   :c:func:`SQLPrepare` prepares a statement, so that :c:func:`SQLExecute` can execute it (one or
   more times). It may have dynamic parameters ("?"), see :c:func:`SQLBindParameter`.
   :c:func:`SQLPrepare` returns a syntax error, but :c:func:`SQLExecute` returns the other errors
   (such as a table that does not exist). The same statements are permitted as
   for :c:func:`SQLExecDirect`.

   vsql finds the type of each dynamic parameter from where you use it, such as
   the type of x in "x = ?" (see "Prepared Statements" in the docs). If vsql
   cannot find the type (such as in "? + ?"), it is a syntax error. The IPD
   (:c:macro:`SQL_ATTR_IMP_PARAM_DESC`) has a record for each dynamic parameter, with its
   type, so :c:macro:`SQL_DESC_COUNT` is the number of parameters. :c:func:`SQLBindParameter`
   replaces the record. A parameter keeps its record when vsql cannot find its
   type until the statement executes (such as when its table does not exist
   yet).

.. c:function:: SQLRETURN SQLBindParameter(SQLHSTMT StatementHandle, SQLSMALLINT ParameterNumber, SQLSMALLINT InputOutputMode, SQLSMALLINT ValueType, SQLSMALLINT ParameterType, SQLINTEGER ColumnSize, SQLSMALLINT DecimalDigits, SQLPOINTER ParameterValue, SQLINTEGER BufferLength, SQLINTEGER *StrLen_or_Ind)

   :c:func:`SQLBindParameter` binds a dynamic parameter ("?", the first parameter is 1)
   of a statement. ParameterType (such as :c:macro:`SQL_VARCHAR` or :c:macro:`SQL_TYPE_DATE`) is its
   SQL data type. ColumnSize is the length of a string, or the precision of a
   number (and DecimalDigits is its scale), or the fractional seconds of a
   datetime (0 to 6). When the statement executes, ParameterValue (of ValueType,
   see :c:func:`SQLGetData`) is cast to that type, and then to the type of the dynamic
   parameter (see :c:func:`SQLPrepare`).

   For a ``SQL_INTERVAL_*`` ParameterType, ColumnSize is the length in
   characters of the whole value as you write it. It is the sum of:

   - The digits of the leading field.
   - The other fields with their separators (3 for each of "-MM", " HH" and
     ":MM", so 9 for " HH:MM:SS").
   - The fractional seconds (DecimalDigits, and 1 for the period).
   - 1 if the value starts with a sign.

   For example, ColumnSize is 7 for "1000-02" (:c:macro:`SQL_INTERVAL_YEAR_TO_MONTH`), and
   8 for "-1000-02". The leading field precision is the remainder of ColumnSize,
   and it can be at most 8. Thus, ColumnSize can be any value from the length of
   the value up to the length of the largest value of the type. That is 11 for
   YEAR(8) TO MONTH or 24 for DAY(8) TO SECOND(6), and 1 more if the value has a
   sign.

   A smaller ColumnSize is 22006 and a larger one (or 0) is 07001. :c:func:`SQLExecute`
   returns these errors, because :c:func:`SQLBindParameter` always succeeds.
   :c:func:`SQLDescribeCol` gives the largest length with a sign (12 and 25 here). You can
   give this length to :c:func:`SQLBindParameter` for a value with a sign, or 1 less for a
   value without a sign.

   Like any CAST, a character or binary string that is too long for either type
   is cut to its length with a warning (:c:macro:`SQL_SUCCESS_WITH_INFO` and 01004, string
   data, right truncation). The type of a dynamic parameter in "INSERT INTO t
   (s) VALUES (?)" is the type of the column s. Thus, vsql cuts a value that is
   too long for s before it stores the value. The same value as a literal is the
   error (22001) of a store assignment instead. The rules are in:

   - ISO/IEC 9075-3:2003, 5.6, General Rules, 4.p
   - ISO/IEC 9075-2:2023, 20.11, General Rules, 6.c.ii.2.B
   - ISO/IEC 9075-2:2023, 6.13, General Rules, 11 to 13

   StrLen_or_Ind is the length in octets of a character string or a binary
   string. It must be greater than zero or :c:macro:`SQL_NTS`, otherwise it is 07001
   (ISO/IEC 9075-3:2003, 5.13, Syntax Rules, 12.c.i.3 and 12.c.i.4). :c:macro:`SQL_NTS` is
   a null terminated string, which for a binary string is the octets before the
   first X'00'. Thus, an empty string is :c:macro:`SQL_NTS` and an empty value, not a
   length of 0.

   StrLen_or_Ind can also be :c:macro:`SQL_NULL_DATA` for a NULL, or :c:macro:`SQL_DATA_AT_EXEC` to
   give the value with :c:func:`SQLParamData` and :c:func:`SQLPutData`. BufferLength is the size of
   ParameterValue. InputOutputMode must be :c:macro:`SQL_PARAM_MODE_IN` (or
   :c:macro:`SQL_PARAM_MODE_INOUT`, which is the same).

   For example::

     SQLINTEGER x = 123;

     SQLPrepare(stmt, (SQLCHAR *)"INSERT INTO foo (x) VALUES (?)", SQL_NTS);
     SQLBindParameter(stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER, SQL_INTEGER, 0,
                      0, &x, sizeof(x), NULL);
     SQLExecute(stmt);

.. c:function:: SQLRETURN SQLExecute(SQLHSTMT StatementHandle)

   :c:func:`SQLExecute` executes the statement that :c:func:`SQLPrepare` prepared, the same as
   :c:func:`SQLExecDirect`. You can execute it again. It returns :c:macro:`SQL_NEED_DATA` if a
   parameter is :c:macro:`SQL_DATA_AT_EXEC`, see :c:func:`SQLParamData`.

.. c:function:: SQLRETURN VSQLExecute(SQLHDBC ConnectionHandle, const char *StatementText, SQLINTEGER ParameterCount, const char *const *Parameters, SQLHSTMT *StatementHandle)

   :c:func:`VSQLExecute` is a short form of these calls, with a :c:func:`SQLBindParameter` for each
   parameter::

     SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt);
     SQLPrepare(stmt, (SQLCHAR *)"INSERT INTO foo (x, y) VALUES (?, ?)", SQL_NTS);
     SQLBindParameter(stmt, 1, ...);
     SQLBindParameter(stmt, 2, ...);
     SQLExecute(stmt);

   For example::

     const char *params[] = {"1.23", NULL};

     VSQLExecute(dbc, "INSERT INTO foo (x, y) VALUES (?, ?)", 2, params, NULL);

   Parameters has ParameterCount null terminated strings, and a null pointer is
   NULL. vsql casts each string to the type of its parameter. If ParameterCount is
   not the number of parameters in the statement, it is 07001. A string cannot be
   the value of a binary string parameter. You can free the strings after
   :c:func:`VSQLExecute` returns.

   StatementHandle and the diagnostics are the same as for :c:func:`VSQLExecDirect`.

Give the values of parameters later
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLParamData(SQLHSTMT StatementHandle, SQLPOINTER *Value)

   :c:func:`SQLParamData` gives the value of each :c:macro:`SQL_DATA_AT_EXEC` parameter, after
   :c:func:`SQLExecute` (or :c:func:`SQLExecDirect`) returns :c:macro:`SQL_NEED_DATA`. It sets Value to the
   ParameterValue of the next parameter and returns :c:macro:`SQL_NEED_DATA`. Then, give
   the value with :c:func:`SQLPutData`. After the last parameter, :c:func:`SQLParamData` executes
   the statement.

   :c:func:`SQLParamData` (or :c:func:`SQLPutData`) can fail before the statement executes, such as
   when it cannot cast a value to the type of its parameter. Then, the statement
   continues to wait for its parameters. Thus, all other routines on the
   statement fail with HY010 until you call :c:func:`SQLCancel`. A failure when the
   statement executes (after the last parameter) ends the statement.

   For example::

     SQLPOINTER p;
     SQLINTEGER at_exec = SQL_DATA_AT_EXEC;

     SQLBindParameter(stmt, 1, SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR, 100,
                      0, NULL, 0, &at_exec);
     if (SQLExecute(stmt) == SQL_NEED_DATA) {
       while (SQLParamData(stmt, &p) == SQL_NEED_DATA) {
         SQLPutData(stmt, (SQLPOINTER) "hello ", SQL_NTS);
         SQLPutData(stmt, (SQLPOINTER) "world", SQL_NTS);
       }
     }

.. c:function:: SQLRETURN SQLPutData(SQLHSTMT StatementHandle, SQLPOINTER Data, SQLINTEGER StrLen_or_Ind)

   :c:func:`SQLPutData` gives the value of the :c:macro:`SQL_DATA_AT_EXEC` parameter, see
   :c:func:`SQLParamData`. StrLen_or_Ind is the length of a string (or :c:macro:`SQL_NTS`), or
   :c:macro:`SQL_NULL_DATA`. To give a string in pieces, call :c:func:`SQLPutData` again.

.. c:function:: SQLRETURN SQLGetParamData(SQLHSTMT StatementHandle, SQLSMALLINT ParameterNumber, SQLSMALLINT TargetType, SQLPOINTER TargetValue, SQLINTEGER BufferLength, SQLINTEGER *StrLen_or_Ind)

   :c:func:`SQLGetParamData` would read the value of a dynamic output parameter of a
   CALL statement. vsql does not have procedures (or :c:macro:`SQL_PARAM_MODE_OUT`), so it
   always returns :c:macro:`SQL_ERROR` with SQLSTATE HY010 (function sequence error).

Control a statement
^^^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLRowCount(SQLHSTMT StatementHandle, SQLINTEGER *RowCount)

   :c:func:`SQLRowCount` sets RowCount to the number of rows that the last executed
   statement inserted, updated or deleted, or 0 for all other statements.

   For example::

     SQLINTEGER rows;

     SQLExecDirect(stmt, (SQLCHAR *)"DELETE FROM foo", SQL_NTS);
     SQLRowCount(stmt, &rows);

.. c:function:: SQLRETURN SQLCancel(SQLHSTMT StatementHandle)

   :c:func:`SQLCancel` cancels a routine that runs on the statement on another thread,
   and does not wait for it. The routine can execute a statement (such as with
   :c:func:`SQLExecDirect`). Then, the statement stops soon after, also when it waits for
   the transaction of a different connection to finish. The routine returns
   :c:macro:`SQL_ERROR` with HY008 (operation canceled). The statement has no effect, and
   its transaction continues.

   Otherwise, :c:func:`SQLCancel` clears the diagnostics of the statement. It also ends a
   statement that waits for the values of its :c:macro:`SQL_DATA_AT_EXEC` parameters (see
   :c:func:`SQLParamData`).

.. c:function:: SQLRETURN SQLSetStmtAttr(SQLHSTMT StatementHandle, SQLINTEGER Attribute, SQLPOINTER Value, SQLINTEGER StringLength)

   :c:func:`SQLSetStmtAttr` sets an attribute of a statement. Value points to an
   :c:type:`SQLINTEGER` (or an :c:type:`SQLHDESC`), and StringLength is not used. The attributes
   are:

   .. list-table::
      :widths: auto

      * - Attribute
        - Value
      * - :c:macro:`SQL_ATTR_APP_ROW_DESC`
        - a descriptor from :c:func:`SQLAllocHandle`, or the statement's own one
      * - :c:macro:`SQL_ATTR_APP_PARAM_DESC`
        - a descriptor from :c:func:`SQLAllocHandle`, or the statement's own one
      * - :c:macro:`SQL_ATTR_CURSOR_SCROLLABLE`
        - :c:macro:`SQL_NONSCROLLABLE` or :c:macro:`SQL_SCROLLABLE`
      * - :c:macro:`SQL_ATTR_CURSOR_SENSITIVITY`
        - :c:macro:`SQL_ASENSITIVE` or :c:macro:`SQL_INSENSITIVE`
      * - :c:macro:`SQL_ATTR_CURSOR_HOLDABLE`
        - :c:macro:`SQL_NONHOLDABLE` or :c:macro:`SQL_HOLDABLE`
      * - :c:macro:`SQL_ATTR_METADATA_ID`
        - :c:macro:`SQL_FALSE` or :c:macro:`SQL_TRUE`
      * - :c:macro:`SQL_ATTR_NEST_DESCRIPTOR`
        - :c:macro:`SQL_FALSE` or :c:macro:`SQL_TRUE`
      * - :c:macro:`SQL_ATTR_CURRENT_OF_POSITION`
        - the row of the rowset

   You cannot change the cursor attributes while a cursor is open. Each cursor
   is a copy of the result, so you cannot open a :c:macro:`SQL_SENSITIVE` cursor (36001).

   For example::

     SQLINTEGER holdable = SQL_NONHOLDABLE;

     SQLSetStmtAttr(stmt, SQL_ATTR_CURSOR_HOLDABLE, &holdable, 0);

.. c:function:: SQLRETURN SQLGetStmtAttr(SQLHSTMT StatementHandle, SQLINTEGER Attribute, SQLPOINTER Value, SQLINTEGER BufferLength, SQLINTEGER *StringLength)

   :c:func:`SQLGetStmtAttr` reads an attribute of a statement (an :c:type:`SQLINTEGER`), such as
   :c:macro:`SQL_ATTR_IMP_ROW_DESC` (see :c:func:`SQLGetDescField`) or :c:macro:`SQL_ATTR_CURSOR_SCROLLABLE`.
   BufferLength and StringLength are not used.

Reading results
~~~~~~~~~~~~~~~

Execute a query, and then use :c:func:`SQLFetch` and :c:func:`SQLGetData` for each row. Free the
statement or close its cursor after the last row.

Read a value
^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLGetData(SQLHSTMT StatementHandle, SQLSMALLINT ColumnNumber, SQLSMALLINT TargetType, SQLPOINTER TargetValue, SQLINTEGER BufferLength, SQLINTEGER *StrLen_or_Ind)

   :c:func:`SQLGetData` reads a column of the fetched row (the first column is 1), and
   converts it to TargetType:

   .. list-table::
      :widths: auto

      * - TargetType
        - C type
      * - :c:macro:`SQL_CHAR`
        - char[BufferLength], a null terminated string
      * - :c:macro:`SQL_SMALLINT`
        - :c:type:`SQLSMALLINT`
      * - :c:macro:`SQL_INTEGER`
        - :c:type:`SQLINTEGER`
      * - :c:macro:`SQL_BIGINT`
        - :c:type:`SQLBIGINT`
      * - :c:macro:`SQL_REAL`
        - :c:type:`SQLREAL`
      * - :c:macro:`SQL_DOUBLE`
        - :c:type:`SQLDOUBLE`
      * - :c:macro:`SQL_DEFAULT`
        - the type of the column
      * - :c:macro:`SQL_ARD_TYPE`
        - the :c:macro:`SQL_DESC_TYPE` of the column in the ARD

   :c:func:`SQLGetData` sets the :c:macro:`SQL_DESC_TYPE` of the column in the ARD (if the ARD has a
   record for the column) to TargetType. :c:func:`SQLGetData` cannot read a column that is
   bound in the ARD (07009).

   :c:func:`SQLGetData` uses BufferLength only for :c:macro:`SQL_CHAR`. It sets StrLen_or_Ind to
   :c:macro:`SQL_NULL_DATA` for a NULL value. Thus, StrLen_or_Ind can be a null pointer
   only when the value is not NULL. Otherwise, :c:func:`SQLGetData` sets it to the length
   of the string that is not read yet (or 0 for a number). A string that does
   not fit returns :c:macro:`SQL_SUCCESS_WITH_INFO`. Then, the next :c:func:`SQLGetData` call for the
   same column reads the next piece.

   For example::

     char buf[6];
     SQLINTEGER ind;

     SQLExecDirect(stmt, (SQLCHAR *)"VALUES 'hello world'", SQL_NTS);
     SQLFetch(stmt);
     SQLGetData(stmt, 1, SQL_CHAR, buf, sizeof(buf), &ind);
     SQLGetData(stmt, 1, SQL_CHAR, buf, sizeof(buf), &ind);
     SQLGetData(stmt, 1, SQL_CHAR, buf, sizeof(buf), &ind);

   The first call returns :c:macro:`SQL_SUCCESS_WITH_INFO` with "hello" (ind is 11), the
   second returns :c:macro:`SQL_SUCCESS_WITH_INFO` with " worl" (ind is 6), and the third
   returns :c:macro:`SQL_SUCCESS` with "d" (ind is 1).

.. c:function:: SQLRETURN VSQLGetData(SQLHDBC ConnectionHandle, const char *StatementText, SQLSMALLINT TargetType, SQLPOINTER TargetValue, SQLINTEGER BufferLength, SQLINTEGER *StrLen_or_Ind)

   :c:func:`VSQLGetData` is a short form of these calls, for the first column of the first
   row of a query::

     SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt);
     SQLExecDirect(stmt, (SQLCHAR *)"SELECT COUNT(*) FROM foo", SQL_NTS);
     SQLFetch(stmt);
     SQLGetData(stmt, 1, SQL_INTEGER, &count, 0, NULL);
     SQLFreeHandle(SQL_HANDLE_STMT, stmt);

   For example::

     VSQLGetData(dbc, "SELECT COUNT(*) FROM foo", SQL_INTEGER, &count, 0, NULL);

   It returns :c:macro:`SQL_NO_DATA` if there are no rows. There is no next call for a string
   that does not fit, so StrLen_or_Ind is the length of the whole string. A
   statement that is not a query executes, and then returns :c:macro:`SQL_ERROR` (24000).
   :c:func:`SQLGetDiagRec` has the errors of the connection.

Move to a row
^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLFetch(SQLHSTMT StatementHandle)

   :c:func:`SQLFetch` moves the cursor to the next row. Read the row with :c:func:`SQLGetData` (or
   in the columns that you bound with :c:func:`SQLBindCol`). It returns :c:macro:`SQL_NO_DATA` after
   the last row.

   With an :c:macro:`SQL_DESC_ARRAY_SIZE` greater than 1 in the ARD, it fetches a rowset of
   that many rows into the bound arrays. It sets the
   :c:macro:`SQL_DESC_ROWS_PROCESSED_POINTER` of the IRD to the number of fetched rows. It
   sets the :c:macro:`SQL_DESC_ARRAY_STATUS_POINTER` of the IRD (an :c:type:`SQLINTEGER` array) to
   the status of each row, such as :c:macro:`SQL_ROW_SUCCESS` or :c:macro:`SQL_ROW_NO_ROW`. If
   :c:func:`SQLFetch` cannot fetch a row (such as a number that is out of range), the row
   is :c:macro:`SQL_ROW_ERROR` and :c:func:`SQLFetch` returns :c:macro:`SQL_SUCCESS_WITH_INFO` (or :c:macro:`SQL_ERROR` if
   it fetched no rows). The diagnostics of the row have the :c:macro:`SQL_DIAG_ROW_NUMBER`
   and :c:macro:`SQL_DIAG_COLUMN_NUMBER`.

   For example::

     SQLRETURN rc;
     SQLDOUBLE x;

     SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
     while ((rc = SQLFetch(stmt)) == SQL_SUCCESS) {
       SQLGetData(stmt, 1, SQL_DOUBLE, &x, 0, NULL);
     }

.. c:function:: SQLRETURN SQLFetchScroll(SQLHSTMT StatementHandle, SQLSMALLINT FetchOrientation, SQLINTEGER FetchOffset)

   :c:func:`SQLFetchScroll` moves the cursor to a rowset (see :c:macro:`SQL_FETCH_NEXT` and the
   others). Anything other than :c:macro:`SQL_FETCH_NEXT` needs :c:macro:`SQL_ATTR_CURSOR_SCROLLABLE`
   to be :c:macro:`SQL_SCROLLABLE`. It returns :c:macro:`SQL_NO_DATA` when there is no rowset there.

.. c:function:: SQLRETURN SQLBindCol(SQLHSTMT StatementHandle, SQLSMALLINT ColumnNumber, SQLSMALLINT TargetType, SQLPOINTER TargetValue, SQLINTEGER BufferLength, SQLINTEGER *StrLen_or_Ind)

   :c:func:`SQLBindCol` binds a column (the first column is 1), so that :c:func:`SQLFetch` and
   :c:func:`SQLFetchScroll` set TargetValue (of TargetType, see :c:func:`SQLGetData`) and
   StrLen_or_Ind. With a :c:macro:`SQL_DESC_ARRAY_SIZE` (in the ARD) greater than 1, they
   are arrays with an element for each row of the rowset. A null TargetValue
   unbinds the column. BufferLength must be greater than 0.

Describe the columns
^^^^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLNumResultCols(SQLHSTMT StatementHandle, SQLSMALLINT *ColumnCount)

   :c:func:`SQLNumResultCols` sets ColumnCount to the number of columns of the cursor, or
   0 for a statement that is not a query.

   For example::

     SQLSMALLINT columns;

     SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
     SQLNumResultCols(stmt, &columns);

.. c:function:: SQLRETURN SQLDescribeCol(SQLHSTMT StatementHandle, SQLSMALLINT ColumnNumber, SQLCHAR *ColumnName, SQLSMALLINT BufferLength, SQLSMALLINT *NameLength, SQLSMALLINT *DataType, SQLINTEGER *ColumnSize, SQLSMALLINT *DecimalDigits, SQLSMALLINT *Nullable)

   :c:func:`SQLDescribeCol` describes a column of the cursor (the first column is 1). The
   name is a null terminated string. If the name is longer than BufferLength -
   1, :c:func:`SQLDescribeCol` truncates it (:c:macro:`SQL_SUCCESS_WITH_INFO`). NameLength may be a
   null pointer, otherwise :c:func:`SQLDescribeCol` sets it to the length of the whole
   name.

   DataType is one of the data type codes (such as :c:macro:`SQL_DOUBLE`, or :c:macro:`SQL_TYPE_DATE`
   for a DATE). ColumnSize is the maximum length in octets of a string (4 for
   each character), or the number of decimal digits of a number. For a datetime
   or interval, it is the length of the largest value, with a sign (see
   :c:func:`SQLBindParameter`). DecimalDigits is the scale of a DECIMAL or NUMERIC, or the
   fractional seconds of a datetime. Nullable is :c:macro:`SQL_NO_NULLS` or :c:macro:`SQL_NULLABLE`.
   These values come from the IRD, see :c:func:`SQLGetDescField`.

   For example::

     SQLCHAR name[128];
     SQLSMALLINT type, digits, nullable;
     SQLINTEGER size;

     SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
     SQLDescribeCol(stmt, 1, name, sizeof(name), NULL, &type, &size, &digits,
                    &nullable);

.. c:function:: SQLRETURN SQLColAttribute(SQLHSTMT StatementHandle, SQLSMALLINT ColumnNumber, SQLSMALLINT FieldIdentifier, SQLCHAR *CharacterAttribute, SQLSMALLINT BufferLength, SQLSMALLINT *StringLength, SQLINTEGER *NumericAttribute)

   :c:func:`SQLColAttribute` reads a field of the IRD (see :c:func:`SQLGetDescField`) for a column
   of the executed statement (the first column is 1). CharacterAttribute
   receives a string field (such as :c:macro:`SQL_DESC_NAME`, see :c:func:`SQLGetData` for :c:macro:`SQL_CHAR`),
   and NumericAttribute receives all other fields. :c:macro:`SQL_DESC_TYPE` is the same as
   the DataType of :c:func:`SQLDescribeCol` (such as :c:macro:`SQL_TYPE_DATE`). It returns
   :c:macro:`SQL_NO_DATA` for a column after the last column.

   For example::

     SQLINTEGER nullable;

     SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
     SQLColAttribute(stmt, 1, SQL_DESC_NULLABLE, NULL, 0, NULL, &nullable);

Cursors and result sets
^^^^^^^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLCloseCursor(SQLHSTMT StatementHandle)

   :c:func:`SQLCloseCursor` closes the cursor that :c:func:`SQLExecDirect` opened, so that you can
   use the statement to execute a different statement.

   For example::

     SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
     SQLFetch(stmt);
     SQLCloseCursor(stmt);
     SQLExecDirect(stmt, (SQLCHAR *)"DROP TABLE foo", SQL_NTS);

.. c:function:: SQLRETURN SQLSetCursorName(SQLHSTMT StatementHandle, SQLCHAR *CursorName, SQLSMALLINT NameLength)

   :c:func:`SQLSetCursorName` names the statement's cursor. The name is an identifier
   (that does not start with SQL_CUR or SQLCUR), and two statements of a
   connection cannot have the same name. Another statement of the connection
   can change the current row of the cursor (the CURRENT OF POSITION row of the
   rowset) with a positioned DELETE or UPDATE::

     SQLSetCursorName(stmt, (SQLCHAR *)"c", SQL_NTS);
     SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM t", SQL_NTS);
     SQLFetch(stmt);
     SQLExecDirect(stmt2, (SQLCHAR *)"DELETE FROM t WHERE CURRENT OF c",
                   SQL_NTS);

   The cursor must be open at that time. You can execute a statement that
   :c:func:`SQLPrepare` prepared again while the same statement opens the cursor again.
   But the prepared statement stops when the cursor closes (when you prepare or
   execute a different statement on stmt, or free stmt).

.. c:function:: SQLRETURN SQLGetCursorName(SQLHSTMT StatementHandle, SQLCHAR *CursorName, SQLSMALLINT BufferLength, SQLSMALLINT *NameLength)

   :c:func:`SQLGetCursorName` reads the name of the statement's cursor (see
   :c:func:`SQLGetData` for :c:macro:`SQL_CHAR`). A statement that does not have one is given a
   unique name that starts with "SQL_CUR".

.. c:function:: SQLRETURN SQLMoreResults(SQLHSTMT StatementHandle)

   :c:func:`SQLMoreResults` closes the cursor, and moves to the next result set of the
   executed statement. There is only ever one, so it returns :c:macro:`SQL_NO_DATA` (with
   SQLSTATE 02001).

.. c:function:: SQLRETURN SQLNextResult(SQLHSTMT StatementHandle1, SQLHSTMT StatementHandle2)

   :c:func:`SQLNextResult` opens the next result set of StatementHandle1 on
   StatementHandle2. There is only ever one result set, so it returns
   :c:macro:`SQL_NO_DATA` (with SQLSTATE 02001).

Descriptors
~~~~~~~~~~~

A descriptor has the details of the columns or parameters of a statement. Most
programs do not need them, because the other routines set them.

.. c:function:: SQLRETURN SQLGetDescField(SQLHDESC DescriptorHandle, SQLSMALLINT RecordNumber, SQLSMALLINT FieldIdentifier, SQLPOINTER Value, SQLINTEGER BufferLength, SQLINTEGER *StringLength)

   :c:func:`SQLGetDescField` reads a field of a descriptor. A header field (such as
   :c:macro:`SQL_DESC_COUNT`) ignores RecordNumber, and a record field (such as
   :c:macro:`SQL_DESC_TYPE`) reads the record numbered from 1. It returns :c:macro:`SQL_NO_DATA` if
   there is not a record with that number.

   Value is an :c:type:`SQLSMALLINT`, an :c:type:`SQLINTEGER`, a pointer or a string (see :c:func:`SQLGetData`
   for :c:macro:`SQL_CHAR`), as the field tells. A field that was never set is HY091. A
   field that :c:func:`SQLGetDescField` cannot read from that type of descriptor is also
   HY091. You can read an IRD only after a statement executes.

   Each statement has four descriptors, which are its attributes:

   .. list-table::
      :widths: auto

      * - Attribute
        - Descriptor
      * - :c:macro:`SQL_ATTR_APP_ROW_DESC`
        - the ARD, which binds the columns
      * - :c:macro:`SQL_ATTR_APP_PARAM_DESC`
        - the APD, which binds the parameters
      * - :c:macro:`SQL_ATTR_IMP_ROW_DESC`
        - the IRD, which describes the columns
      * - :c:macro:`SQL_ATTR_IMP_PARAM_DESC`
        - the IPD, which describes the parameters

   For example::

     SQLHDESC ird;
     SQLSMALLINT type;

     SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
     SQLGetStmtAttr(stmt, SQL_ATTR_IMP_ROW_DESC, &ird, 0, NULL);
     SQLGetDescField(ird, 1, SQL_DESC_TYPE, &type, 0, NULL);

.. c:function:: SQLRETURN SQLSetDescField(SQLHDESC DescriptorHandle, SQLSMALLINT RecordNumber, SQLSMALLINT FieldIdentifier, SQLPOINTER Value, SQLINTEGER BufferLength)

   :c:func:`SQLSetDescField` sets a field of a descriptor (see :c:func:`SQLGetDescField`). A record
   field adds records up to RecordNumber. Value points to an :c:type:`SQLSMALLINT` or
   :c:type:`SQLINTEGER` field, a pointer field is Value itself, and a string is
   BufferLength octets (or :c:macro:`SQL_NTS`). When you set :c:macro:`SQL_DESC_TYPE`, :c:func:`SQLSetDescField`
   resets the length, precision and scale for the type. It also resets
   :c:macro:`SQL_DESC_DATA_POINTER` (which must have a C type, otherwise it is HY021). You
   cannot set the fields of an IRD (HY091).

   For example::

     SQLHDESC ard;
     SQLDOUBLE x;
     SQLSMALLINT type = SQL_DOUBLE;

     SQLGetStmtAttr(stmt, SQL_ATTR_APP_ROW_DESC, &ard, 0, NULL);
     SQLSetDescField(ard, 1, SQL_DESC_TYPE, &type, 0);
     SQLSetDescField(ard, 1, SQL_DESC_DATA_POINTER, &x, 0);

.. c:function:: SQLRETURN SQLGetDescRec(SQLHDESC DescriptorHandle, SQLSMALLINT RecordNumber, SQLCHAR *Name, SQLSMALLINT BufferLength, SQLSMALLINT *NameLength, SQLSMALLINT *Type, SQLSMALLINT *SubType, SQLINTEGER *Length, SQLSMALLINT *Precision, SQLSMALLINT *Scale, SQLSMALLINT *Nullable)

   :c:func:`SQLGetDescRec` reads the :c:macro:`SQL_DESC_NAME`, :c:macro:`SQL_DESC_TYPE`,
   :c:macro:`SQL_DESC_DATETIME_INTERVAL_CODE` (SubType), :c:macro:`SQL_DESC_OCTET_LENGTH` (Length),
   :c:macro:`SQL_DESC_PRECISION`, :c:macro:`SQL_DESC_SCALE` and :c:macro:`SQL_DESC_NULLABLE` fields of a record
   of a descriptor (the first record is 1). Each of them may be a null pointer.
   It returns :c:macro:`SQL_NO_DATA` if there is not a record with that number.

.. c:function:: SQLRETURN SQLSetDescRec(SQLHDESC DescriptorHandle, SQLSMALLINT RecordNumber, SQLSMALLINT Type, SQLSMALLINT SubType, SQLINTEGER Length, SQLSMALLINT Precision, SQLSMALLINT Scale, SQLPOINTER Data, SQLINTEGER *StringLength, SQLINTEGER *Indicator)

   :c:func:`SQLSetDescRec` sets the :c:macro:`SQL_DESC_TYPE`, :c:macro:`SQL_DESC_DATETIME_INTERVAL_CODE`
   (SubType), :c:macro:`SQL_DESC_PRECISION`, :c:macro:`SQL_DESC_SCALE`, :c:macro:`SQL_DESC_DATA_POINTER` (Data),
   :c:macro:`SQL_DESC_OCTET_LENGTH_POINTER` (StringLength) and :c:macro:`SQL_DESC_INDICATOR_POINTER`
   (Indicator) fields of a record (the first record is 1). Length is the
   :c:macro:`SQL_DESC_LENGTH` of an IPD, and the :c:macro:`SQL_DESC_OCTET_LENGTH` of the other
   descriptors. :c:func:`SQLSetDescRec` sets StringLength and Indicator only if they are
   not null pointers.

   You cannot change an IRD. The standard names this condition ("cannot modify
   an implementation row descriptor") but does not give it a SQLSTATE, so it is
   HY016, the same as ODBC.

.. c:function:: SQLRETURN SQLCopyDesc(SQLHDESC SourceDescHandle, SQLHDESC TargetDescHandle)

   :c:func:`SQLCopyDesc` replaces the fields and records of TargetDescHandle with those of
   SourceDescHandle (except for :c:macro:`SQL_DESC_ALLOC_TYPE`). The target cannot be an
   IRD (HY016, see :c:func:`SQLSetDescRec`).

Large object locators
~~~~~~~~~~~~~~~~~~~~~

These routines are part of the SQL/CLI, but they always return an error.

.. c:function:: SQLRETURN SQLGetLength(SQLHSTMT StatementHandle, SQLSMALLINT LocatorType, SQLINTEGER Locator, SQLINTEGER *StringLength, SQLINTEGER *IndicatorValue)

   :c:func:`SQLGetLength` would read the length of the value of a large object locator.

   The SQL/CLI does not have large object locators (only a custom function can
   get one, see :c:func:`VSQLCreateFunction`), so :c:func:`SQLGetLength` always returns
   :c:macro:`SQL_ERROR`. The SQLSTATE is HY010 (function sequence error) if the statement
   was prepared or executed. It is HY024 (invalid attribute value) if
   LocatorType is not :c:macro:`SQL_BLOB_LOCATOR` or :c:macro:`SQL_CLOB_LOCATOR`. Otherwise, it is
   0F001 (invalid locator specification).

.. c:function:: SQLRETURN SQLGetPosition(SQLHSTMT StatementHandle, SQLSMALLINT LocatorType, SQLINTEGER SourceLocator, SQLINTEGER SearchLocator, SQLCHAR *SearchLiteral, SQLINTEGER SearchLiteralLength, SQLINTEGER FromPosition, SQLINTEGER *LocatedAt, SQLINTEGER *IndicatorValue)

   :c:func:`SQLGetPosition` would find a string in the value of a large object locator.

   The SQL/CLI does not have large object locators (only a custom function can
   get one, see :c:func:`VSQLCreateFunction`), so :c:func:`SQLGetPosition` always returns
   :c:macro:`SQL_ERROR`. The SQLSTATE is HY010 (function sequence error) if the statement
   was prepared or executed. It is HY092 (invalid attribute identifier) if
   LocatorType is not :c:macro:`SQL_BLOB_LOCATOR` or :c:macro:`SQL_CLOB_LOCATOR`. Otherwise, it is
   0F001 (invalid locator specification).

.. c:function:: SQLRETURN SQLGetSubString(SQLHSTMT StatementHandle, SQLSMALLINT LocatorType, SQLINTEGER SourceLocator, SQLINTEGER FromPosition, SQLINTEGER ForLength, SQLSMALLINT TargetType, SQLPOINTER TargetValue, SQLINTEGER BufferLength, SQLINTEGER *StringLength, SQLINTEGER *IndicatorValue)

   :c:func:`SQLGetSubString` would read part of the value of a large object locator.

   The SQL/CLI does not have large object locators (only a custom function can
   get one, see :c:func:`VSQLCreateFunction`), so :c:func:`SQLGetSubString` always returns
   :c:macro:`SQL_ERROR`. The SQLSTATE is HY010 (function sequence error) if the statement
   was prepared or executed. It is HY024 (invalid attribute value) if
   LocatorType is not :c:macro:`SQL_BLOB_LOCATOR` or :c:macro:`SQL_CLOB_LOCATOR`. Otherwise, it is
   0F001 (invalid locator specification).

Handles and errors
------------------

Each environment, connection, statement and descriptor has a handle. A handle
also has the errors and warnings of the last routine that used it.

Allocating handles
~~~~~~~~~~~~~~~~~~

The VSQL routines allocate the handles that they need. With the SQL/CLI, you
allocate and free each handle.

Allocate a handle
^^^^^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLAllocHandle(SQLSMALLINT HandleType, SQLINTEGER InputHandle, SQLINTEGER *OutputHandle)

   :c:func:`SQLAllocHandle` allocates an environment (:c:macro:`SQL_HANDLE_ENV`), a connection
   (:c:macro:`SQL_HANDLE_DBC`) for an environment, or a statement (:c:macro:`SQL_HANDLE_STMT`) or
   descriptor (:c:macro:`SQL_HANDLE_DESC`, see :c:func:`SQLGetDescField`) for an established
   connection. InputHandle is :c:macro:`SQL_NULL_HANDLE` for an environment, otherwise it
   is the environment or connection to allocate it for. You must free each
   handle with :c:func:`SQLFreeHandle`.

   For example::

     SQLHENV env;
     SQLHDBC dbc;
     SQLHSTMT stmt;

     SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env);
     SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc);
     SQLConnect(dbc, (SQLCHAR *)"test.vsql", SQL_NTS, NULL, 0, NULL, 0);
     SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt);

.. c:function:: SQLRETURN SQLAllocEnv(SQLHENV *EnvironmentHandle)

   :c:func:`SQLAllocEnv` is the same as :c:func:`SQLAllocHandle`\ (:c:macro:`SQL_HANDLE_ENV`, :c:macro:`SQL_NULL_HANDLE`,
   EnvironmentHandle).

.. c:function:: SQLRETURN SQLAllocConnect(SQLHENV EnvironmentHandle, SQLHDBC *ConnectionHandle)

   :c:func:`SQLAllocConnect` is the same as :c:func:`SQLAllocHandle`\ (:c:macro:`SQL_HANDLE_DBC`,
   EnvironmentHandle, ConnectionHandle).

.. c:function:: SQLRETURN SQLAllocStmt(SQLHDBC ConnectionHandle, SQLHSTMT *StatementHandle)

   :c:func:`SQLAllocStmt` is the same as :c:func:`SQLAllocHandle`\ (:c:macro:`SQL_HANDLE_STMT`,
   ConnectionHandle, StatementHandle).

Free a handle
^^^^^^^^^^^^^

.. c:function:: SQLRETURN SQLFreeHandle(SQLSMALLINT HandleType, SQLINTEGER Handle)

   :c:func:`SQLFreeHandle` frees a handle from :c:func:`SQLAllocHandle`. You must disconnect a
   connection first, and you can free an environment only after its connections.
   When you free a statement, it closes its cursor.

   For example::

     SQLFreeHandle(SQL_HANDLE_STMT, stmt);
     SQLDisconnect(dbc);
     SQLFreeHandle(SQL_HANDLE_DBC, dbc);
     SQLFreeHandle(SQL_HANDLE_ENV, env);

.. c:function:: SQLRETURN SQLFreeEnv(SQLHENV EnvironmentHandle)

   :c:func:`SQLFreeEnv` is the same as :c:func:`SQLFreeHandle`\ (:c:macro:`SQL_HANDLE_ENV`, EnvironmentHandle).

.. c:function:: SQLRETURN SQLFreeConnect(SQLHDBC ConnectionHandle)

   :c:func:`SQLFreeConnect` is the same as :c:func:`SQLFreeHandle`\ (:c:macro:`SQL_HANDLE_DBC`,
   ConnectionHandle).

.. c:function:: SQLRETURN SQLFreeStmt(SQLHSTMT StatementHandle, SQLSMALLINT Option)

   :c:func:`SQLFreeStmt` does one of the following, as Option tells it:

   .. list-table::
      :widths: auto

      * - Option
        - What it does
      * - :c:macro:`SQL_CLOSE_CURSOR`
        - closes the cursor, if there is one
      * - :c:macro:`SQL_FREE_HANDLE`
        - the same as :c:func:`SQLFreeHandle`\ (:c:macro:`SQL_HANDLE_STMT`, ...)
      * - :c:macro:`SQL_UNBIND_COLUMNS`
        - unbinds every column
      * - :c:macro:`SQL_UNBIND_PARAMETERS`
        - unbinds every parameter
      * - :c:macro:`SQL_REALLOCATE`
        - closes the cursor and forgets the statement

   For example::

     SQLFreeStmt(stmt, SQL_CLOSE_CURSOR);

Errors and warnings
~~~~~~~~~~~~~~~~~~~

Each routine puts its errors and warnings in the diagnostics of the handle that
you give it. That is the statement for :c:func:`SQLExecDirect`, but the connection for
:c:func:`VSQLExecDirect`, :c:func:`VSQLExecute` and :c:func:`VSQLGetData`.

.. c:function:: SQLRETURN SQLGetDiagRec(SQLSMALLINT HandleType, SQLINTEGER Handle, SQLSMALLINT RecordNumber, SQLCHAR *Sqlstate, SQLINTEGER *NativeError, SQLCHAR *MessageText, SQLSMALLINT BufferLength, SQLSMALLINT *TextLength)

   :c:func:`SQLGetDiagRec` reads a diagnostic record (the first record is 1) for the last
   routine that you called with the handle. It returns :c:macro:`SQL_NO_DATA` when there
   are no more records. Sqlstate needs room for 6 octets. The message is a null
   terminated string, which :c:func:`SQLGetDiagRec` truncates to fit in BufferLength.
   Sqlstate, NativeError, MessageText and TextLength may each be a null pointer.

   For example::

     SQLCHAR sqlstate[6], msg[256];

     if (SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM bar", SQL_NTS) ==
         SQL_ERROR) {
       SQLGetDiagRec(SQL_HANDLE_STMT, stmt, 1, sqlstate, NULL, msg,
                     sizeof(msg), NULL);
     }

   sqlstate is "42P01" and msg is "no such table: ...".

.. c:function:: SQLRETURN SQLGetDiagField(SQLSMALLINT HandleType, SQLINTEGER Handle, SQLSMALLINT RecordNumber, SQLSMALLINT DiagIdentifier, SQLPOINTER DiagInfo, SQLSMALLINT BufferLength, SQLSMALLINT *StringLength)

   :c:func:`SQLGetDiagField` reads one field of the diagnostics for the last routine that
   you called with a handle (other than :c:func:`SQLError`, :c:func:`SQLGetDiagField` and
   :c:func:`SQLGetDiagRec`). A header field (such as :c:macro:`SQL_DIAG_NUMBER`, the number of
   records) ignores RecordNumber, and a record field (such as :c:macro:`SQL_DIAG_SQLSTATE`)
   reads the record numbered from 1. It returns :c:macro:`SQL_NO_DATA` if there is not a
   record with that number.

   DiagInfo is an :c:type:`SQLSMALLINT` for :c:macro:`SQL_DIAG_RETURNCODE`, an :c:type:`SQLINTEGER` for the
   other numbers, or a null terminated string. :c:func:`SQLGetDiagField` truncates a
   string to fit in BufferLength. StringLength may be a null pointer, otherwise
   :c:func:`SQLGetDiagField` sets it to the length of the whole string. The fields are:

   .. list-table::
      :widths: auto

      * - Header field
        - Value
      * - :c:macro:`SQL_DIAG_NUMBER`
        - the number of records
      * - :c:macro:`SQL_DIAG_RETURNCODE`
        - what the routine returned
      * - :c:macro:`SQL_DIAG_ROW_COUNT`
        - see :c:func:`SQLRowCount` (only for statements)
      * - :c:macro:`SQL_DIAG_DYNAMIC_FUNCTION`
        - such as "INSERT", or "" if the routine did not execute a statement
      * - :c:macro:`SQL_DIAG_DYNAMIC_FUNCTION_CODE`
        - such as :c:macro:`SQL_DIAG_INSERT`, or 0
      * - :c:macro:`SQL_DIAG_TRANSACTIONS_COMMITTED`
        - transactions committed by the routine
      * - :c:macro:`SQL_DIAG_TRANSACTIONS_ROLLED_BACK`
        - transactions rolled back by the routine
      * - :c:macro:`SQL_DIAG_TRANSACTION_ACTIVE`
        - 1 if a transaction is active, or 0
      * - :c:macro:`SQL_DIAG_MORE`
        - 1 if the statement raised more conditions than DIAGNOSTICS SIZE, or 0

   .. list-table::
      :widths: auto

      * - Record field
        - Value
      * - :c:macro:`SQL_DIAG_SQLSTATE`
        - the SQLSTATE
      * - :c:macro:`SQL_DIAG_MESSAGE_TEXT`
        - the message
      * - :c:macro:`SQL_DIAG_MESSAGE_LENGTH`
        - the length of the message in characters
      * - :c:macro:`SQL_DIAG_MESSAGE_OCTET_LENGTH`
        - the length of the message in octets
      * - :c:macro:`SQL_DIAG_CLASS_ORIGIN`
        - "ISO 9075" if the class of the SQLSTATE is from the standard, otherwise "vsql"
      * - :c:macro:`SQL_DIAG_SUBCLASS_ORIGIN`
        - the same, for the subclass
      * - :c:macro:`SQL_DIAG_SERVER_NAME`
        - the ServerName of the connection
      * - :c:macro:`SQL_DIAG_CONNECTION_NAME`
        - the same as :c:macro:`SQL_DIAG_SERVER_NAME`
      * - :c:macro:`SQL_DIAG_CONDITION_NUMBER`
        - the record number
      * - :c:macro:`SQL_DIAG_COLUMN_NUMBER`
        - the column, or 0
      * - :c:macro:`SQL_DIAG_ROW_NUMBER`
        - the row, or 0
      * - :c:macro:`SQL_DIAG_NATIVE_CODE`
        - always 0

   Every other record field is "" (or 0 for
   :c:macro:`SQL_DIAG_PARAMETER_ORDINAL_POSITION`).

   For example::

     SQLINTEGER rows;

     SQLExecDirect(stmt, (SQLCHAR *)"DELETE FROM foo", SQL_NTS);
     SQLGetDiagField(SQL_HANDLE_STMT, stmt, 0, SQL_DIAG_ROW_COUNT, &rows, 0,
                     NULL);

.. c:function:: SQLRETURN SQLError(SQLHENV EnvironmentHandle, SQLHDBC ConnectionHandle, SQLHSTMT StatementHandle, SQLCHAR *Sqlstate, SQLINTEGER *NativeError, SQLCHAR *MessageText, SQLSMALLINT BufferLength, SQLSMALLINT *TextLength)

   :c:func:`SQLError` reads the next diagnostic record that it did not read before, for
   the last routine that you called with a handle. It uses StatementHandle if it
   is a statement, otherwise ConnectionHandle if StatementHandle is
   :c:macro:`SQL_NULL_HANDLE`, otherwise EnvironmentHandle if ConnectionHandle is
   :c:macro:`SQL_NULL_HANDLE`. It returns :c:macro:`SQL_NO_DATA` (and Sqlstate is "00000") after the
   last record. The other arguments are the same as :c:func:`SQLGetDiagRec`.

   For example::

     SQLCHAR sqlstate[6], msg[256];

     while (SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE, stmt, sqlstate, NULL,
                     msg, sizeof(msg), NULL) == SQL_SUCCESS) {
       printf("%s %s\n", sqlstate, msg);
     }

Database information
--------------------

Find the tables, columns and privileges of a database, and what vsql supports.

Describing the database
~~~~~~~~~~~~~~~~~~~~~~~

Each of these routines returns a result set, which you read in the same way as
the result of a query.

.. c:function:: SQLRETURN SQLTables(SQLHSTMT StatementHandle, SQLCHAR *CatalogName, SQLSMALLINT NameLength1, SQLCHAR *SchemaName, SQLSMALLINT NameLength2, SQLCHAR *TableName, SQLSMALLINT NameLength3, SQLCHAR *TableType, SQLSMALLINT NameLength4)

   :c:func:`SQLTables` returns a result set that describes tables, from the
   INFORMATION_SCHEMA. Its columns are TABLE_CAT, TABLE_SCHEM, TABLE_NAME,
   TABLE_TYPE ("TABLE", "VIEW" or "SYSTEM TABLE"), REMARKS, SELF_REF_COLUMN,
   REF_GENERATION, UDT_CAT, UDT_SCHEM and UDT_NAME. The name arguments are the
   same as :c:func:`SQLColumns`. TableType is a comma-separated list of types (each type
   can have quotes), or a null pointer for all types. REMARKS is the comment of
   the table (see COMMENT), or NULL.

   :c:macro:`SQL_ALL_CATALOGS` (with no SchemaName or TableName) returns the catalogs,
   :c:macro:`SQL_ALL_SCHEMAS` (with no CatalogName or TableName) returns the schemas, and
   :c:macro:`SQL_ALL_TABLE_TYPES` (with no other names) returns the table types.

   For example::

     SQLTables(stmt, NULL, 0, (SQLCHAR *)"PUBLIC", SQL_NTS, NULL, 0,
               (SQLCHAR *)"TABLE", SQL_NTS);

.. c:function:: SQLRETURN SQLColumns(SQLHSTMT StatementHandle, SQLCHAR *CatalogName, SQLSMALLINT NameLength1, SQLCHAR *SchemaName, SQLSMALLINT NameLength2, SQLCHAR *TableName, SQLSMALLINT NameLength3, SQLCHAR *ColumnName, SQLSMALLINT NameLength4)

   :c:func:`SQLColumns` returns a result set (like a query) that describes the columns of
   tables, from the INFORMATION_SCHEMA. Its columns are TABLE_CAT, TABLE_SCHEM,
   TABLE_NAME, COLUMN_NAME, DATA_TYPE (such as :c:macro:`SQL_INTEGER`), TYPE_NAME,
   COLUMN_SIZE, BUFFER_LENGTH, DECIMAL_DIGITS, NUM_PREC_RADIX, NULLABLE,
   REMARKS, COLUMN_DEF, SQL_DATA_TYPE, SQL_DATETIME_SUB, CHAR_OCTET_LENGTH,
   ORDINAL_POSITION and IS_NULLABLE (and others, see the standard). REMARKS
   is the comment of the column (see COMMENT), or NULL.

   Each name argument is a LIKE pattern (where "\" escapes "%" and "_"). A null
   pointer (or a zero-length string) matches all values. If the
   :c:macro:`SQL_ATTR_METADATA_ID` of the statement is :c:macro:`SQL_TRUE`, they are identifiers
   instead. Then, they cannot be null pointers, and they are case insensitive if
   they do not have quotes.

   For example::

     SQLColumns(stmt, NULL, 0, NULL, 0, (SQLCHAR *)"FOO", SQL_NTS, NULL, 0);
     while (SQLFetch(stmt) == SQL_SUCCESS) {
       SQLGetData(stmt, 4, SQL_CHAR, name, sizeof(name), NULL);
     }

.. c:function:: SQLRETURN SQLPrimaryKeys(SQLHSTMT StatementHandle, SQLCHAR *CatalogName, SQLSMALLINT NameLength1, SQLCHAR *SchemaName, SQLSMALLINT NameLength2, SQLCHAR *TableName, SQLSMALLINT NameLength3)

   :c:func:`SQLPrimaryKeys` returns a result set that describes the columns of the
   PRIMARY KEY of a table (TableName cannot be a null pointer). Its columns are
   TABLE_CAT, TABLE_SCHEM, TABLE_NAME, COLUMN_NAME, ORDINAL_POSITION and
   PK_NAME. The names are not patterns.

.. c:function:: SQLRETURN SQLForeignKeys(SQLHSTMT StatementHandle, SQLCHAR *PKCatalogName, SQLSMALLINT NameLength1, SQLCHAR *PKSchemaName, SQLSMALLINT NameLength2, SQLCHAR *PKTableName, SQLSMALLINT NameLength3, SQLCHAR *FKCatalogName, SQLSMALLINT NameLength4, SQLCHAR *FKSchemaName, SQLSMALLINT NameLength5, SQLCHAR *FKTableName, SQLSMALLINT NameLength6)

   :c:func:`SQLForeignKeys` returns a result set that describes the columns of foreign
   keys, from the INFORMATION_SCHEMA. With a PKTableName, it is the foreign keys
   that reference the PRIMARY KEY of that table. With an FKTableName, it is the
   foreign keys of that table (and the PRIMARY KEY or UNIQUE that each one
   references). The names are not patterns.

   Its columns are UK_TABLE_CAT, UK_TABLE_SCHEM, UK_TABLE_NAME, UK_COLUMN_NAME,
   FK_TABLE_CAT, FK_TABLE_SCHEM, FK_TABLE_NAME, FK_COLUMN_NAME,
   ORDINAL_POSITION, UPDATE_RULE and DELETE_RULE (such as :c:macro:`SQL_CASCADE`),
   FK_NAME, UK_NAME, DEFERABILITY and
   UNIQUE_OR_PRIMARY ("UNIQUE " or "PRIMARY").

.. c:function:: SQLRETURN SQLSpecialColumns(SQLHSTMT StatementHandle, SQLSMALLINT IdentifierType, SQLCHAR *CatalogName, SQLSMALLINT NameLength1, SQLCHAR *SchemaName, SQLSMALLINT NameLength2, SQLCHAR *TableName, SQLSMALLINT NameLength3, SQLSMALLINT Scope, SQLSMALLINT Nullable)

   :c:func:`SQLSpecialColumns` returns a result set that describes the columns that
   identify a row of a table (:c:macro:`SQL_BEST_ROWID`). They are the columns of its
   PRIMARY KEY. If the table has no PRIMARY KEY, they are the columns of the
   UNIQUE constraint that has the fewest columns, all NOT NULL (if two have the
   same number of columns, the first by constraint name). Its columns are SCOPE
   (always :c:macro:`SQL_SCOPE_SESSION`), COLUMN_NAME, DATA_TYPE, TYPE_NAME, COLUMN_SIZE,
   BUFFER_LENGTH, DECIMAL_DIGITS and PSEUDO_COLUMN (always :c:macro:`SQL_PC_NOT_PSEUDO`).
   Scope is the minimum SCOPE, and Nullable is :c:macro:`SQL_NO_NULLS` or :c:macro:`SQL_NULLABLE`
   (the columns are never NULL).

.. c:function:: SQLRETURN SQLGetTypeInfo(SQLHSTMT StatementHandle, SQLSMALLINT DataType)

   :c:func:`SQLGetTypeInfo` returns a result set that describes a data type (such as
   :c:macro:`SQL_VARCHAR`), or each data type (:c:macro:`SQL_ALL_TYPES`). Its columns are TYPE_NAME,
   DATA_TYPE, COLUMN_SIZE, LITERAL_PREFIX, LITERAL_SUFFIX, CREATE_PARAMS,
   NULLABLE, CASE_SENSITIVE, SEARCHABLE, UNSIGNED_ATTRIBUTE, FIXED_PREC_SCALE,
   AUTO_UNIQUE_VALUE, LOCAL_TYPE_NAME, MINIMUM_SCALE, MAXIMUM_SCALE,
   SQL_DATA_TYPE, SQL_DATETIME_SUB, NUM_PREC_RADIX and INTERVAL_PRECISION.

.. c:function:: SQLRETURN SQLTablePrivileges(SQLHSTMT StatementHandle, SQLCHAR *CatalogName, SQLSMALLINT NameLength1, SQLCHAR *SchemaName, SQLSMALLINT NameLength2, SQLCHAR *TableName, SQLSMALLINT NameLength3)

   :c:func:`SQLTablePrivileges` would return a result set that describes the privileges of
   tables.

   vsql does not have privileges, so it always returns :c:macro:`SQL_ERROR`. It examines
   the arguments in the same way as :c:func:`SQLTables` (SQLSTATE 24000, HY009 or HY090).
   Then, it returns SQLSTATE HYC00 (optional feature not implemented).

.. c:function:: SQLRETURN SQLColumnPrivileges(SQLHSTMT StatementHandle, SQLCHAR *CatalogName, SQLSMALLINT NameLength1, SQLCHAR *SchemaName, SQLSMALLINT NameLength2, SQLCHAR *TableName, SQLSMALLINT NameLength3, SQLCHAR *ColumnName, SQLSMALLINT NameLength4)

   :c:func:`SQLColumnPrivileges` would return a result set that describes the privileges
   of columns.

   vsql does not have privileges, so it always returns :c:macro:`SQL_ERROR`. It examines
   the arguments in the same way as :c:func:`SQLColumns` (SQLSTATE 24000, HY009 or HY090).
   Then, it returns SQLSTATE HYC00 (optional feature not implemented).

Information about vsql
~~~~~~~~~~~~~~~~~~~~~~

.. c:function:: SQLRETURN SQLGetInfo(SQLHDBC ConnectionHandle, SQLSMALLINT InfoType, SQLPOINTER InfoValue, SQLSMALLINT BufferLength, SQLSMALLINT *StringLength)

   :c:func:`SQLGetInfo` reads information about the connection and vsql. InfoType is one
   of the :c:func:`SQLGetInfo` InfoTypes, and each one is a string (written like
   :c:func:`SQLGetData`, with BufferLength and StringLength), an :c:type:`SQLSMALLINT` or an
   :c:type:`SQLINTEGER` (see the constants).

   For example::

     SQLCHAR version[64];
     SQLSMALLINT max_name;

     SQLGetInfo(dbc, SQL_DBMS_VERSION, version, sizeof(version), NULL);
     SQLGetInfo(dbc, SQL_MAXIMUM_TABLE_NAME_LENGTH, &max_name, 0, NULL);

.. c:function:: SQLRETURN SQLGetFunctions(SQLHDBC ConnectionHandle, SQLSMALLINT FunctionId, SQLSMALLINT *Supported)

   :c:func:`SQLGetFunctions` sets Supported to 1 if vsql supports a routine (one of the
   ``SQL_API_*`` FunctionIds), otherwise 0.

   For example::

     SQLSMALLINT supported;

     SQLGetFunctions(dbc, SQL_API_SQLFETCHSCROLL, &supported);

.. c:function:: SQLRETURN SQLGetFeatureInfo(SQLHDBC ConnectionHandle, SQLCHAR *FeatureType, SQLSMALLINT FeatureTypeLength, SQLCHAR *FeatureId, SQLSMALLINT FeatureIdLength, SQLCHAR *SubFeatureId, SQLSMALLINT SubFeatureIdLength, SQLSMALLINT *Supported)

   :c:func:`SQLGetFeatureInfo` sets Supported to 1 if vsql supports a feature ("FEATURE"
   with an id such as "E011") or a subfeature ("SUBFEATURE" with "E011" and
   "01"), otherwise 0. An unknown feature, or a "PACKAGE", is HY024. It reads
   the feature from the INFORMATION_SCHEMA.SQL_FEATURES view. See
   https://vsql.readthedocs.io/en/latest/sql-compliance.html

   For example::

     SQLSMALLINT supported;

     SQLGetFeatureInfo(dbc, (SQLCHAR *)"FEATURE", SQL_NTS, (SQLCHAR *)"E011",
                       SQL_NTS, NULL, 0, &supported);

.. c:function:: SQLRETURN SQLGetSessionInfo(SQLHDBC ConnectionHandle, SQLSMALLINT InfoType, SQLPOINTER InfoValue, SQLSMALLINT BufferLength, SQLSMALLINT *StringLength)

   :c:func:`SQLGetSessionInfo` reads the value of a <general value specification>, such as
   CURRENT_USER (:c:macro:`SQL_CURRENT_USER`) or SESSION_USER (:c:macro:`SQL_SESSION_USER`), as a
   string (see :c:func:`SQLGetData` for :c:macro:`SQL_CHAR`). It selects the value with an implicit
   :c:func:`SQLExecDirect`. vsql does not support these values yet, so :c:func:`SQLGetSessionInfo`
   returns :c:macro:`SQL_ERROR` with the syntax error (42601).

Custom functions
----------------

These are not part of the SQL/CLI, so their names start with VSQL instead of
SQL. :c:func:`VSQLCreateFunction` registers a C function as the body of an SQL function
on an established connection, until you disconnect it. CreateFunction is a
CREATE FUNCTION statement (ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>)
whose body is EXTERNAL. It must have LANGUAGE C and NO SQL::

  CREATE FUNCTION <name> ( [ [ <parameter name> ] <data type> [ AS LOCATOR ]
                             [ , ... ] ] )
    RETURNS <data type> [ AS LOCATOR ]
    <routine characteristic>...
    EXTERNAL [ NAME <external routine name> ] [ PARAMETER STYLE SQL ]
    [ EXTERNAL SECURITY { DEFINER | INVOKER | IMPLEMENTATION DEFINED } ]

The <routine characteristic>s can be in any order, and you can give each one
only once:

.. list-table::
   :widths: auto

   * - Characteristic
     - Meaning
   * - LANGUAGE C
     - Required (without it, it is LANGUAGE SQL, which cannot be EXTERNAL).
   * - NO SQL
     - Required, since the C function cannot use the database.
   * - CALLED ON NULL INPUT
     - The default: the C function is called even when an argument is NULL.
   * - RETURNS NULL ON NULL INPUT
     - The C function is not called when any argument is NULL, and the result is NULL.
   * - NOT DETERMINISTIC
     - The default.
   * - PARAMETER STYLE SQL
     - The default.

A function with DETERMINISTIC must always give the same result for the same
arguments (vsql cannot check this). Then a CHECK constraint or a generated
column can call it. If all of the arguments are
constants, vsql does not call it for each row. It uses the result of one call.
vsql also does not call it again in a statement for arguments that an earlier
row had.

You can qualify the name with the VSQL schema, which has all of the
functions. The external routine name is only for the
INFORMATION_SCHEMA.ROUTINES view. If you do not give it, it is the name of
the function. The EXTERNAL SECURITY is the SECURITY_TYPE of the view. If you
do not give it, it is IMPLEMENTATION DEFINED. It has no other effect,
because vsql does not have privileges.

For example (or see Custom function macros for a shorter way)::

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
      return SQL_SUCCESS; // the result is NULL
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
                     (SQLCHAR *)"CREATE FUNCTION no_pennies(amount DOUBLE PRECISION) "
                                "RETURNS DOUBLE PRECISION LANGUAGE C NO SQL EXTERNAL",
                     SQL_NTS, no_pennies, NULL);

A function with the same name and parameter types as a function that already
exists is an error 42723. A statement that is not valid SQL is an error
42601. Examples are a statement without ``LANGUAGE C`` or ``NO SQL``, or
with a characteristic two times. A valid statement that vsql does not
support is an error 0A000. Examples are a different ``LANGUAGE``,
``CONTAINS SQL``, ``READS SQL DATA``, ``MODIFIES SQL DATA``,
``PARAMETER STYLE GENERAL``, ``SPECIFIC``, or a schema
other than ``VSQL``. You cannot run ``CREATE FUNCTION`` as a statement
(0A000), because it has no C function.

A BLOB or CLOB parameter can be AS LOCATOR. Then the C function gets a
locator (an :c:type:`SQLINTEGER`) that identifies the value, not the value. Similarly,
a function that RETURNS a BLOB or CLOB AS LOCATOR sets a locator as its
result, and the result is the value that the locator identifies. A locator
is valid until the transaction ends, or until a rollback to a savepoint
before it. A locator that is not valid is an error 0F001. Only a BLOB or
CLOB can be AS LOCATOR (otherwise, it is an error 42601).

Each time a statement calls the SQL function, vsql calls the C function on
the same thread. It does not call it for RETURNS NULL ON NULL INPUT when an
argument is NULL. The C function gets a :c:type:`VSQLHFUNC` for the call, the number of
arguments, and the UserData that you registered with it. The :c:type:`VSQLHFUNC` is
valid only until the C function returns. The C function can:

- Describe the type of each parameter with :c:func:`VSQLDescribeArgument`.
- Get the arguments with :c:func:`VSQLGetArgument`.
- Set the result with :c:func:`VSQLSetResult` (if it does not, the result is NULL).

Then, it returns :c:macro:`SQL_SUCCESS`. Or it returns :c:macro:`SQL_ERROR`, and the statement
fails with the exception condition from :c:func:`VSQLSetError`, or from a VSQL routine
that failed, or 38000 (external routine exception).

While the C function runs, the statement that called it continues to run.
Thus, the C function must not call a different routine with a handle of the
same SQL-environment. That routine would wait for the statement forever.

.. c:type:: VSQLHFUNC

   .. code-block:: c

      typedef SQLINTEGER VSQLHFUNC;


.. c:type:: VSQLFUNCTION

   .. code-block:: c

      typedef SQLRETURN (*VSQLFUNCTION)(VSQLHFUNC Call, SQLSMALLINT ArgumentCount, SQLPOINTER UserData);



.. c:function:: SQLRETURN VSQLCreateFunction(SQLHDBC ConnectionHandle, SQLCHAR *CreateFunction, SQLSMALLINT CreateFunctionLength, VSQLFUNCTION Function, SQLPOINTER UserData)


.. c:function:: SQLRETURN VSQLDescribeArgument(VSQLHFUNC Call, SQLSMALLINT ArgumentNumber, SQLSMALLINT *DataType, SQLINTEGER *ArgumentSize, SQLSMALLINT *DecimalDigits)

   :c:func:`VSQLDescribeArgument` describes the type of parameter ArgumentNumber (the
   first parameter is 1) of the function, in the same way as :c:func:`SQLDescribeCol`
   describes a column:

   - DataType is the concise type code (such as :c:macro:`SQL_INTEGER` or :c:macro:`SQL_TYPE_DATE`).
     It is :c:macro:`SQL_BLOB_LOCATOR` or :c:macro:`SQL_CLOB_LOCATOR` for a parameter that is AS
     LOCATOR, which is described as an INTEGER.
   - ArgumentSize is its column size (such as the length of a VARCHAR, or the
     precision of a NUMERIC).
   - DecimalDigits is the scale of a NUMERIC or DECIMAL, or the fractional
     seconds precision of a datetime or interval (otherwise 0).

   An ArgumentNumber that the function does not have is an error 07009.

   For example, for a NUMERIC(5, 2) parameter::

     SQLSMALLINT type, digits;
     SQLINTEGER size;
     VSQLDescribeArgument(call, 1, &type, &size, &digits);
     // type is SQL_NUMERIC, size is 5 and digits is 2

.. c:function:: SQLRETURN VSQLGetArgument(VSQLHFUNC Call, SQLSMALLINT ArgumentNumber, SQLSMALLINT TargetType, SQLPOINTER TargetValue, SQLINTEGER BufferLength, SQLINTEGER *StrLen_or_Ind)

   :c:func:`VSQLGetArgument` gets argument ArgumentNumber (the first argument is 1) of the
   call, and converts it to TargetType in the same way as :c:func:`SQLGetData` converts a
   column (:c:macro:`SQL_DEFAULT` is the type of the parameter). It sets StrLen_or_Ind to
   :c:macro:`SQL_NULL_DATA` for a NULL. Thus, StrLen_or_Ind can be a null pointer only if
   the argument is not NULL, otherwise it is 22002. If a string does not fit in
   BufferLength octets, :c:func:`VSQLGetArgument` truncates it and returns
   :c:macro:`SQL_SUCCESS_WITH_INFO`. It sets StrLen_or_Ind to the whole length of the
   string, so you can get it again with a larger buffer. The TargetType of a
   locator can also be its locator type (:c:macro:`SQL_BLOB_LOCATOR` or :c:macro:`SQL_CLOB_LOCATOR`),
   which is the same as :c:macro:`SQL_INTEGER`.

   For example::

     SQLDOUBLE amount;
     SQLINTEGER ind;
     VSQLGetArgument(call, 1, SQL_DOUBLE, &amount, 0, &ind);

.. c:function:: SQLRETURN VSQLSetResult(VSQLHFUNC Call, SQLSMALLINT ValueType, SQLPOINTER Value, SQLINTEGER StrLen_or_Ind)

   :c:func:`VSQLSetResult` sets the result of the call to a value of ValueType. It casts
   the value to the return type of the function, in the same way as a parameter
   of :c:func:`SQLBindParameter`. StrLen_or_Ind is the length of a string in octets (or
   :c:macro:`SQL_NTS`), or :c:macro:`SQL_NULL_DATA` for a NULL (then Value is not used). The other
   types ignore it. If the function RETURNS ... AS LOCATOR, the result is a
   locator. Its ValueType can be :c:macro:`SQL_INTEGER` or the locator type
   (:c:macro:`SQL_BLOB_LOCATOR` or :c:macro:`SQL_CLOB_LOCATOR`).

   For example::

     SQLDOUBLE result = 3.45;
     VSQLSetResult(call, SQL_DOUBLE, &result, 0);

.. c:function:: SQLRETURN VSQLSetError(VSQLHFUNC Call, SQLCHAR *Sqlstate, SQLCHAR *MessageText, SQLSMALLINT TextLength)

   :c:func:`VSQLSetError` sets the exception condition that the statement fails with when
   the C function returns :c:macro:`SQL_ERROR`. Call can also be a :c:type:`VSQLHTABLE` (see
   :c:func:`VSQLCreateVirtualTable`). Sqlstate is 5 digits or upper case letters. It
   cannot be a successful completion, a warning or no data (which start with 00,
   01 or 02), otherwise :c:func:`VSQLSetError` returns :c:macro:`SQL_ERROR` (HY024, invalid attribute
   value).

   For example::

     VSQLSetError(call, (SQLCHAR *)"22003", (SQLCHAR *)"amount is negative", SQL_NTS);
     return SQL_ERROR;

Custom function macros
~~~~~~~~~~~~~~~~~~~~~~

The macros keep a custom function short. :c:macro:`VSQL_FUNCTION`\ (Name) declares a
function with the name Name, and with the parameters Call, ArgumentCount and
UserData. They have the maybe unused attribute, so there are no warnings for
the parameters that a function does not use. Thus, the function does not need
``(void)`` casts. It can be static, or not static if a different file
registers the function.

:c:macro:`VSQL_CREATE_FUNCTION`\ (ConnectionHandle, CreateFunction, Function) is
:c:func:`VSQLCreateFunction` with a CREATE FUNCTION as a null terminated string, and no
UserData.

You can use the other macros only in a :c:macro:`VSQL_FUNCTION`, because they use its
Call. Their names come from the SQL types, and each one uses the simplest C
type for its SQL type, which will not change. If a better C type for an SQL
type becomes available, it will be a new macro.

Each ``VSQL_ARG_*`` macro declares a variable X (the name that you give it),
and gets argument N (the first argument is 1) into it. It also declares
X_is_null, which is 1 if the argument is NULL, otherwise 0. A NULL argument
sets X to 0 (or an empty string). Thus, examine X_is_null only when NULL is
important, and it is not necessary to use it.

The macro converts the argument from the type of the parameter. Thus, a macro
does not have to match the parameter exactly (such as
:c:macro:`VSQL_ARG_DOUBLE_PRECISION` for an INTEGER parameter, or :c:macro:`VSQL_ARG_VARCHAR` for
all types that you can cast to a string). If the macro cannot get the
argument (such as an argument number that does not exist, or a value that it
cannot convert), the C function returns :c:macro:`SQL_ERROR`. Then, the statement fails
with that error. The macros declare variables, so you can use each name only
once. A macro cannot be the only statement of an if without braces.

The strings (the exact numbers, character strings, binary strings and
datetimes) are arrays on the stack. These macros also declare :c:type:`SQLINTEGER`
X_len, the length of the value in octets (without the null terminator). A
value that does not fit is an error 22001 (string data, right truncation).
The macro does not cut it short. Call :c:func:`VSQLGetArgument` directly for a value
that is too big for the stack, or has no maximum length.

.. list-table::
   :widths: auto

   * - Macro
     - Declares
   * - :c:macro:`VSQL_ARG_SMALLINT`\ (N, X)
     - :c:type:`SQLSMALLINT` X
   * - :c:macro:`VSQL_ARG_INTEGER`\ (N, X)
     - :c:type:`SQLINTEGER` X
   * - :c:macro:`VSQL_ARG_BIGINT`\ (N, X)
     - :c:type:`SQLBIGINT` X
   * - :c:macro:`VSQL_ARG_REAL`\ (N, X)
     - :c:type:`SQLREAL` X
   * - :c:macro:`VSQL_ARG_DOUBLE_PRECISION`\ (N, X)
     - :c:type:`SQLDOUBLE` X
   * - :c:macro:`VSQL_ARG_DECIMAL`\ (N, X, Precision)
     - char X[Precision + 3], such as "-123.45"
   * - :c:macro:`VSQL_ARG_NUMERIC`\ (N, X, Precision)
     - char X[Precision + 3], such as "-123.45"
   * - :c:macro:`VSQL_ARG_DECFLOAT`\ (N, X)
     - char X[64], such as "1.5"
   * - :c:macro:`VSQL_ARG_BOOLEAN`\ (N, X)
     - :c:type:`SQLSMALLINT` X, which is 1 for TRUE and 0 for FALSE (UNKNOWN is NULL)
   * - :c:macro:`VSQL_ARG_CHARACTER`\ (N, X, Length)
     - char X[(Length + 1) * 4]
   * - :c:macro:`VSQL_ARG_VARCHAR`\ (N, X, Length)
     - char X[(Length + 1) * 4]
   * - :c:macro:`VSQL_ARG_CLOB`\ (N, X, Length)
     - char X[(Length + 1) * 4]
   * - :c:macro:`VSQL_ARG_BINARY`\ (N, X, Length)
     - unsigned char X[Length]
   * - :c:macro:`VSQL_ARG_VARBINARY`\ (N, X, Length)
     - unsigned char X[Length]
   * - :c:macro:`VSQL_ARG_BLOB`\ (N, X, Length)
     - unsigned char X[Length]
   * - :c:macro:`VSQL_ARG_DATE`\ (N, X)
     - char X[32], such as "2026-11-28"
   * - :c:macro:`VSQL_ARG_TIME`\ (N, X)
     - char X[48], such as "10:20:30.5"
   * - :c:macro:`VSQL_ARG_TIME_WITH_TIME_ZONE`\ (N, X)
     - char X[48], such as "10:20:30+05:30"
   * - :c:macro:`VSQL_ARG_TIMESTAMP`\ (N, X)
     - char X[64], such as "2026-11-28 10:20:30.123456"
   * - :c:macro:`VSQL_ARG_TIMESTAMP_WITH_TIME_ZONE`\ (N, X)
     - char X[64], such as "2026-11-28 10:20:30-08:00"
   * - :c:macro:`VSQL_ARG_INTERVAL`\ (N, X)
     - char X[64], such as "1-02" or "-3 04:05:06.5"

- Precision is the precision of the DECIMAL or NUMERIC parameter. The array
  has room for that many digits, a sign, a decimal point and the null
  terminator.
- A character string is a null terminated string (if the :c:macro:`SQL_ATTR_OUTPUT_NTS`
  environment attribute is not :c:macro:`SQL_FALSE`), and Length is the length of the
  parameter in characters. A character is up to 4 octets in UTF-8. Thus, the
  array has room for Length characters of 4 octets and the null terminator.
  This is (L+1)×k in the standard (ISO/IEC 9075-3:2003, 5.15, SQL/CLI data
  type correspondences, Table 45). A CHARACTER value keeps its pad spaces.
- A binary string does not have a null terminator, because it can have X'00'
  octets. Use X_len for its length. Length is the length of the parameter in
  octets.
- A datetime is its value without the literal around it ("2026-11-28" rather
  than "DATE '2026-11-28'"). WITH TIME ZONE values end with their time zone.
- A BOOLEAN is a :c:type:`SQLSMALLINT`, since Table 45 makes it a short (libvsql's
  other routines only get a BOOLEAN as a string, TRUE or FALSE).
- An interval is its value without the literal around it, in the format
  of its qualifier ("1-02" rather than "INTERVAL '1-02' YEAR(2) TO MONTH").

Each ``VSQL_RETURN_*`` macro returns from the C function, after it sets the
result or the error. The macro casts the value to the return type of the
function, in the same way as a parameter of :c:func:`SQLBindParameter`. Thus, the value
does not have to be the same type (such as :c:macro:`VSQL_RETURN_VARCHAR`\ ("2026-11-28")
from a function that returns a DATE, or :c:macro:`VSQL_RETURN_DOUBLE_PRECISION` from a
function that returns a NUMERIC(5,2)):

.. list-table::
   :widths: auto

   * - Macro
     - Returns
   * - :c:macro:`VSQL_RETURN_SMALLINT`\ (Value)
     - Value as an :c:type:`SQLSMALLINT`
   * - :c:macro:`VSQL_RETURN_INTEGER`\ (Value)
     - Value as an :c:type:`SQLINTEGER`
   * - :c:macro:`VSQL_RETURN_BIGINT`\ (Value)
     - Value as an :c:type:`SQLBIGINT`
   * - :c:macro:`VSQL_RETURN_REAL`\ (Value)
     - Value as an :c:type:`SQLREAL`
   * - :c:macro:`VSQL_RETURN_DOUBLE_PRECISION`\ (Value)
     - Value as an :c:type:`SQLDOUBLE`
   * - :c:macro:`VSQL_RETURN_DECIMAL`\ (Value)
     - Value, a null terminated string, such as "-123.45"
   * - :c:macro:`VSQL_RETURN_NUMERIC`\ (Value)
     - Value, a null terminated string, such as "-123.45"
   * - :c:macro:`VSQL_RETURN_DECFLOAT`\ (Value)
     - Value, a null terminated string, such as "-123.45"
   * - :c:macro:`VSQL_RETURN_BOOLEAN`\ (Value)
     - TRUE if Value is not 0, otherwise FALSE
   * - :c:macro:`VSQL_RETURN_CHARACTER`\ (Value)
     - Value, a null terminated string
   * - :c:macro:`VSQL_RETURN_VARCHAR`\ (Value)
     - Value, a null terminated string
   * - :c:macro:`VSQL_RETURN_CLOB`\ (Value)
     - Value, a null terminated string
   * - :c:macro:`VSQL_RETURN_BINARY`\ (Value, Length)
     - Length octets from Value
   * - :c:macro:`VSQL_RETURN_VARBINARY`\ (Value, Length)
     - Length octets from Value
   * - :c:macro:`VSQL_RETURN_BLOB`\ (Value, Length)
     - Length octets from Value
   * - :c:macro:`VSQL_RETURN_DATE`\ (Value)
     - Value, a null terminated string, such as "2026-11-28"
   * - :c:macro:`VSQL_RETURN_TIME`\ (Value)
     - Value, a null terminated string, such as "10:20:30"
   * - :c:macro:`VSQL_RETURN_TIME_WITH_TIME_ZONE`\ (Value)
     - Value, a null terminated string, such as "10:20:30+05:30"
   * - :c:macro:`VSQL_RETURN_TIMESTAMP`\ (Value)
     - Value, a null terminated string, such as "2026-11-28 10:20:30"
   * - :c:macro:`VSQL_RETURN_TIMESTAMP_WITH_TIME_ZONE`\ (Value)
     - Value, a null terminated string, such as "2026-11-28 10:20:30-08:00"
   * - :c:macro:`VSQL_RETURN_INTERVAL`\ (Value)
     - Value, a null terminated string, such as "1-2" or "INTERVAL '1-2' YEAR TO MONTH"
   * - :c:macro:`VSQL_RETURN_NULL`\ ()
     - NULL
   * - :c:macro:`VSQL_RETURN_ERROR`\ (Sqlstate, Message)
     - :c:macro:`SQL_ERROR`, so the statement fails with the SQLSTATE and message (null terminated strings)

For all other things, such as when you get an argument into a field of a
struct, call the routines directly. You can use the routines together with
the macros.

For example::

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

  VSQL_CREATE_FUNCTION(dbc,
                       "CREATE FUNCTION no_pennies(amount DOUBLE PRECISION) "
                       "RETURNS DOUBLE PRECISION LANGUAGE C NO SQL EXTERNAL",
                       no_pennies);


.. c:macro:: VSQL_FUNCTION(Name)



.. c:macro:: VSQL_CREATE_FUNCTION(ConnectionHandle, CreateFunction, Function)




Numbers.

.. c:macro:: VSQL_ARG_SMALLINT(N, Var)


.. c:macro:: VSQL_ARG_INTEGER(N, Var)


.. c:macro:: VSQL_ARG_BIGINT(N, Var)


.. c:macro:: VSQL_ARG_REAL(N, Var)


.. c:macro:: VSQL_ARG_DOUBLE_PRECISION(N, Var)


Exact numbers are strings, such as "-123.45" (a sign, Precision digits, a
point and a null terminator).

.. c:macro:: VSQL_ARG_DECIMAL(N, Var, Precision)


.. c:macro:: VSQL_ARG_NUMERIC(N, Var, Precision)


.. c:macro:: VSQL_ARG_DECFLOAT(N, Var)


A BOOLEAN is a :c:type:`SQLSMALLINT` that is 1 (TRUE) or 0 (FALSE), and UNKNOWN is
NULL.

.. c:macro:: VSQL_ARG_BOOLEAN(N, Var)


Character strings are null terminated strings, with room for Length
characters of up to 4 octets each (UTF-8).

.. c:macro:: VSQL_ARG_CHARACTER(N, Var, Length)


.. c:macro:: VSQL_ARG_VARCHAR(N, Var, Length)


.. c:macro:: VSQL_ARG_CLOB(N, Var, Length)


Binary strings are Length octets, without a null terminator.

.. c:macro:: VSQL_ARG_BINARY(N, Var, Length)


.. c:macro:: VSQL_ARG_VARBINARY(N, Var, Length)


.. c:macro:: VSQL_ARG_BLOB(N, Var, Length)


Datetimes are strings, such as "2026-11-28". The buffer has room for the
literal that is got first, such as "DATE '2026-11-28'".

.. c:macro:: VSQL_ARG_DATE(N, Var)


.. c:macro:: VSQL_ARG_TIME(N, Var)


.. c:macro:: VSQL_ARG_TIME_WITH_TIME_ZONE(N, Var)


.. c:macro:: VSQL_ARG_TIMESTAMP(N, Var)


.. c:macro:: VSQL_ARG_TIMESTAMP_WITH_TIME_ZONE(N, Var)


An interval is a string, such as "1-02". The buffer has room for the longest
literal, such as "INTERVAL '-99999999 23:59:59.999999' DAY(8) TO SECOND(6)".

.. c:macro:: VSQL_ARG_INTERVAL(N, Var)






.. c:macro:: VSQL_RETURN_SMALLINT(Value)


.. c:macro:: VSQL_RETURN_INTEGER(Value)


.. c:macro:: VSQL_RETURN_BIGINT(Value)


.. c:macro:: VSQL_RETURN_REAL(Value)


.. c:macro:: VSQL_RETURN_DOUBLE_PRECISION(Value)


.. c:macro:: VSQL_RETURN_DECIMAL(Value)


.. c:macro:: VSQL_RETURN_NUMERIC(Value)


.. c:macro:: VSQL_RETURN_DECFLOAT(Value)


.. c:macro:: VSQL_RETURN_BOOLEAN(Value)


.. c:macro:: VSQL_RETURN_CHARACTER(Value)


.. c:macro:: VSQL_RETURN_VARCHAR(Value)


.. c:macro:: VSQL_RETURN_CLOB(Value)


.. c:macro:: VSQL_RETURN_BINARY(Value, Length)


.. c:macro:: VSQL_RETURN_VARBINARY(Value, Length)


.. c:macro:: VSQL_RETURN_BLOB(Value, Length)


.. c:macro:: VSQL_RETURN_DATE(Value)


.. c:macro:: VSQL_RETURN_TIME(Value)


.. c:macro:: VSQL_RETURN_TIME_WITH_TIME_ZONE(Value)


.. c:macro:: VSQL_RETURN_TIMESTAMP(Value)


.. c:macro:: VSQL_RETURN_TIMESTAMP_WITH_TIME_ZONE(Value)


.. c:macro:: VSQL_RETURN_INTERVAL(Value)



.. c:macro:: VSQL_RETURN_NULL()



.. c:macro:: VSQL_RETURN_ERROR(Sqlstate, Message)


Virtual tables
--------------

:c:func:`VSQLCreateVirtualTable` registers a C function that gives the rows of a
virtual table on an established connection, until you disconnect it.
CreateTable is a CREATE VIRTUAL TABLE statement, which has only the name of
the table and the name and type of each column (see
https://vsql.readthedocs.io/en/latest/language-v.html#virtual-tables, which
is the same as a virtual table in V)::

  SQLRETURN produce(VSQLHTABLE Table, SQLINTEGER Batch, SQLPOINTER UserData);

  VSQLCreateVirtualTable(dbc,
                         (SQLCHAR *)"CREATE VIRTUAL TABLE produce (name VARCHAR(50), "
                                    "price NUMERIC(5, 2), organic BOOLEAN, picked DATE)",
                         SQL_NTS, produce, NULL);

All other statements are an error 42601, also a CREATE TABLE, a constraint
(such as NOT NULL or PRIMARY KEY) and a DEFAULT. A table that already exists
is an error 42P07, and a table in INFORMATION_SCHEMA is an error 42501.

Each time a statement reads the table, vsql calls the C function on the same
thread again and again, until it calls :c:func:`VSQLEndTable`. The C function gets:

- A :c:type:`VSQLHTABLE` for the read. It is valid only until the C function returns.
- The number of the call (Batch, from 0 for each read). Thus, the C function
  can give the rows in batches, and it does not have to keep a state between
  the calls.
- The UserData that you registered with it.

The C function sets the columns of a row with :c:func:`VSQLSetColumn`, adds the row
with :c:func:`VSQLAddRow`, and returns :c:macro:`SQL_SUCCESS` (also if it did not add rows). Or it
returns :c:macro:`SQL_ERROR`. Then, the statement that reads the table fails with the
exception condition from :c:func:`VSQLSetError` (which accepts a :c:type:`VSQLHTABLE` and a
:c:type:`VSQLHFUNC`), or from a VSQL routine that failed, or 38000 (external routine
exception).

Like a custom function, it must not call any other routine with a handle of
the same SQL-environment.

.. c:type:: VSQLHTABLE

   .. code-block:: c

      typedef SQLINTEGER VSQLHTABLE;


.. c:type:: VSQLTABLEFUNCTION

   .. code-block:: c

      typedef SQLRETURN (*VSQLTABLEFUNCTION)(VSQLHTABLE Table, SQLINTEGER Batch, SQLPOINTER UserData);



.. c:function:: SQLRETURN VSQLCreateVirtualTable(SQLHDBC ConnectionHandle, SQLCHAR *CreateTable, SQLSMALLINT CreateTableLength, VSQLTABLEFUNCTION Function, SQLPOINTER UserData)


.. c:function:: SQLRETURN VSQLSetColumn(VSQLHTABLE Table, SQLSMALLINT ColumnNumber, SQLSMALLINT ValueType, SQLPOINTER Value, SQLINTEGER StrLen_or_Ind)

   :c:func:`VSQLSetColumn` sets column ColumnNumber (the first column is 1) of the row
   that the C function makes to a value of ValueType. It casts the value to the
   type of the column in the same way as :c:func:`VSQLSetResult`. Thus, unlike in V, you
   can set a string such as '12' for an INTEGER column. A column that you do not
   set is NULL.

   For example::

     SQLINTEGER n = 1;
     VSQLSetColumn(table, 1, SQL_INTEGER, &n, 0);

.. c:function:: SQLRETURN VSQLAddRow(VSQLHTABLE Table)

   :c:func:`VSQLAddRow` adds the row that the C function makes to the table, and starts a
   new row where all of the columns are NULL.

.. c:function:: SQLRETURN VSQLEndTable(VSQLHTABLE Table)

   :c:func:`VSQLEndTable` ends the read, so vsql does not call the C function again until
   a statement reads the table again. vsql uses all of the rows that the C
   function added, also the rows that the same call adds after :c:func:`VSQLEndTable`.

Virtual table macros
~~~~~~~~~~~~~~~~~~~~

:c:macro:`VSQL_TABLE`\ (Name) declares a function with the name Name, and with the
parameters Table, Batch and UserData, which have the maybe unused attribute.
Thus, the function does not need ``(void)`` casts for them.

:c:macro:`VSQL_CREATE_VIRTUAL_TABLE`\ (ConnectionHandle, CreateTable, Function) is
:c:func:`VSQLCreateVirtualTable` with a CREATE VIRTUAL TABLE as a null terminated
string, and no UserData.

You can use the other macros only in a :c:macro:`VSQL_TABLE`, because they use its
Table. If a routine fails, the C function returns :c:macro:`SQL_ERROR`, so the statement
fails with that error.

There is a ``VSQL_COLUMN_*`` macro for each ``VSQL_RETURN_*`` macro (see
Custom function macros), with the same name and C type, other than
:c:macro:`VSQL_RETURN_ERROR`. It sets column N (the first column is 1) to Value:

.. list-table::
   :widths: auto

   * - Macro
     - Sets column N to
   * - :c:macro:`VSQL_COLUMN_SMALLINT`\ (N, Value)
     - Value, a number
   * - :c:macro:`VSQL_COLUMN_INTEGER`\ (N, Value)
     - Value, a number
   * - :c:macro:`VSQL_COLUMN_BIGINT`\ (N, Value)
     - Value, a number
   * - :c:macro:`VSQL_COLUMN_REAL`\ (N, Value)
     - Value, a number
   * - :c:macro:`VSQL_COLUMN_DOUBLE_PRECISION`\ (N, Value)
     - Value, a number
   * - :c:macro:`VSQL_COLUMN_DECIMAL`\ (N, Value)
     - Value, a null terminated string, such as "-123.45"
   * - :c:macro:`VSQL_COLUMN_NUMERIC`\ (N, Value)
     - Value, a null terminated string, such as "-123.45"
   * - :c:macro:`VSQL_COLUMN_DECFLOAT`\ (N, Value)
     - Value, a null terminated string, such as "-123.45"
   * - :c:macro:`VSQL_COLUMN_BOOLEAN`\ (N, Value)
     - TRUE if Value is not 0, otherwise FALSE
   * - :c:macro:`VSQL_COLUMN_CHARACTER`\ (N, Value)
     - Value, a null terminated string
   * - :c:macro:`VSQL_COLUMN_VARCHAR`\ (N, Value)
     - Value, a null terminated string
   * - :c:macro:`VSQL_COLUMN_CLOB`\ (N, Value)
     - Value, a null terminated string
   * - :c:macro:`VSQL_COLUMN_BINARY`\ (N, Value, Length)
     - Length octets from Value
   * - :c:macro:`VSQL_COLUMN_VARBINARY`\ (N, Value, Length)
     - Length octets from Value
   * - :c:macro:`VSQL_COLUMN_BLOB`\ (N, Value, Length)
     - Length octets from Value
   * - :c:macro:`VSQL_COLUMN_DATE`\ (N, Value)
     - Value, a null terminated string, such as "2026-11-28"
   * - :c:macro:`VSQL_COLUMN_TIME`\ (N, Value)
     - Value, a null terminated string, such as "10:20:30"
   * - :c:macro:`VSQL_COLUMN_TIME_WITH_TIME_ZONE`\ (N, Value)
     - Value, a null terminated string, such as "10:20:30+05:30"
   * - :c:macro:`VSQL_COLUMN_TIMESTAMP`\ (N, Value)
     - Value, a null terminated string, such as "2026-11-28 10:20:30"
   * - :c:macro:`VSQL_COLUMN_TIMESTAMP_WITH_TIME_ZONE`\ (N, Value)
     - Value, a null terminated string, such as "2026-11-28 10:20:30-08:00"
   * - :c:macro:`VSQL_COLUMN_INTERVAL`\ (N, Value)
     - Value, a null terminated string, such as "1-2" or "INTERVAL '1-2' YEAR TO MONTH"
   * - :c:macro:`VSQL_COLUMN_NULL`\ (N)
     - NULL

The rest are statements:

.. list-table::
   :widths: auto

   * - Macro
     - Does
   * - :c:macro:`VSQL_ADD_ROW`\ ()
     - Adds the row (:c:func:`VSQLAddRow`).
   * - :c:macro:`VSQL_END_TABLE`\ ()
     - Ends the table (:c:func:`VSQLEndTable`), and returns from the C function.
   * - :c:macro:`VSQL_TABLE_ERROR`\ (Sqlstate, Message)
     - Returns :c:macro:`SQL_ERROR`, so the statement fails with the SQLSTATE and message (null terminated strings).

For example::

  static VSQL_TABLE(produce) {
    VSQL_COLUMN_VARCHAR(1, "Apple");
    VSQL_COLUMN_NUMERIC(2, "0.42");
    VSQL_COLUMN_BOOLEAN(3, 1);
    VSQL_COLUMN_DATE(4, "2026-11-20");
    VSQL_ADD_ROW();

    VSQL_COLUMN_VARCHAR(1, "Banana");
    VSQL_COLUMN_NUMERIC(2, "0.28");
    VSQL_COLUMN_BOOLEAN(3, 0);
    VSQL_COLUMN_DATE(4, "2026-11-25");
    VSQL_ADD_ROW();

    VSQL_COLUMN_VARCHAR(1, "Avocado");
    VSQL_COLUMN_NUMERIC(2, "1.67");
    VSQL_COLUMN_BOOLEAN(3, 1);
    VSQL_COLUMN_NULL(4);
    VSQL_ADD_ROW();

    VSQL_END_TABLE();
  }

  VSQL_CREATE_VIRTUAL_TABLE(dbc,
                            "CREATE VIRTUAL TABLE produce (name VARCHAR(50), price NUMERIC(5, 2), "
                            "organic BOOLEAN, picked DATE)",
                            produce);

For a batch, the C function checks Batch::

  // The numbers from 1 to 1000, 100 for each call.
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

.. c:macro:: VSQL_TABLE(Name)



.. c:macro:: VSQL_CREATE_VIRTUAL_TABLE(ConnectionHandle, CreateTable, Function)






.. c:macro:: VSQL_COLUMN_SMALLINT(N, Value)


.. c:macro:: VSQL_COLUMN_INTEGER(N, Value)


.. c:macro:: VSQL_COLUMN_BIGINT(N, Value)


.. c:macro:: VSQL_COLUMN_REAL(N, Value)


.. c:macro:: VSQL_COLUMN_DOUBLE_PRECISION(N, Value)


.. c:macro:: VSQL_COLUMN_DECIMAL(N, Value)


.. c:macro:: VSQL_COLUMN_NUMERIC(N, Value)


.. c:macro:: VSQL_COLUMN_DECFLOAT(N, Value)


.. c:macro:: VSQL_COLUMN_BOOLEAN(N, Value)


.. c:macro:: VSQL_COLUMN_CHARACTER(N, Value)


.. c:macro:: VSQL_COLUMN_VARCHAR(N, Value)


.. c:macro:: VSQL_COLUMN_CLOB(N, Value)


.. c:macro:: VSQL_COLUMN_BINARY(N, Value, Length)


.. c:macro:: VSQL_COLUMN_VARBINARY(N, Value, Length)


.. c:macro:: VSQL_COLUMN_BLOB(N, Value, Length)


.. c:macro:: VSQL_COLUMN_DATE(N, Value)


.. c:macro:: VSQL_COLUMN_TIME(N, Value)


.. c:macro:: VSQL_COLUMN_TIME_WITH_TIME_ZONE(N, Value)


.. c:macro:: VSQL_COLUMN_TIMESTAMP(N, Value)


.. c:macro:: VSQL_COLUMN_TIMESTAMP_WITH_TIME_ZONE(N, Value)


.. c:macro:: VSQL_COLUMN_INTERVAL(N, Value)



.. c:macro:: VSQL_COLUMN_NULL(N)



.. c:macro:: VSQL_ADD_ROW()



.. c:macro:: VSQL_END_TABLE()



.. c:macro:: VSQL_TABLE_ERROR(Sqlstate, Message)


Extensions
----------

An extension is C code that adds functions and virtual tables to the
connections of a program. A connection enables the extension, and vsql then
calls the extension to register the objects on that connection. Thus, the
program does not have to register them.

Extension example
~~~~~~~~~~~~~~~~~

This is a full extension, with a function hello() and a virtual table
produce. The amalgamation has it in the file ``greeting.c`` (see
https://vsql.readthedocs.io/en/latest/install.html#amalgamation)::

  #include "libvsql.h"

  static VSQL_FUNCTION(hello) {
    VSQL_RETURN_VARCHAR("hello");
  }

  static VSQL_TABLE(produce) {
    VSQL_COLUMN_INTEGER(1, 42);
    VSQL_ADD_ROW();

    VSQL_END_TABLE();
  }

  VSQL_EXTENSION(greeting) {
    VSQL_EXTENSION_SET(VSQLExtensionVersion, "1.0.0");
    VSQL_EXTENSION_SET(VSQLExtensionDescription,
                       "Adds hello() and the table produce");
  }

  VSQL_EXTENSION_ENABLE(greeting) {
    if (VSQL_CREATE_FUNCTION(
            ConnectionHandle,
            "CREATE FUNCTION hello() RETURNS varchar LANGUAGE C NO SQL EXTERNAL",
            hello) != SQL_SUCCESS) {
      return 1;
    }

    if (VSQL_CREATE_VIRTUAL_TABLE(ConnectionHandle,
                                  "CREATE VIRTUAL TABLE produce (price INTEGER)",
                                  produce) != SQL_SUCCESS) {
      return 1;
    }

    return 0;
  }

An extension has two blocks. :c:macro:`VSQL_EXTENSION` sets the options of the extension,
and :c:macro:`VSQL_EXTENSION_ENABLE` registers its objects on a connection. An extension
that keeps memory for a connection also has a :c:macro:`VSQL_EXTENSION_DISABLE`, which
frees it.

Extension options
~~~~~~~~~~~~~~~~~

:c:macro:`VSQL_EXTENSION` runs one time, when the program loads the extension. There is
no connection then, so it can only set options. Name is the name of the
extension. Each option has a default, so the block can be empty:

.. list-table::
   :widths: auto

   * - Option
     - Default
     - Value
   * - :c:macro:`VSQLExtensionVersion`
     - "0.0.0"
     - The version, which is a semantic version (such as "1.2.3")
   * - :c:macro:`VSQLExtensionDescription`
     - ""
     - What the extension does
   * - :c:macro:`VSQLExtensionEnabledOnConnection`
     - 0
     - 1 enables the extension on each connection when it starts

:c:macro:`VSQL_EXTENSION_GET`\ (Option, Variable) puts the value of an option (or its
default) into a variable. The variable is a ``const char *`` for a string and
an :c:type:`SQLINTEGER` for a number. Both blocks can use it, but only :c:macro:`VSQL_EXTENSION`
can set an option::

  VSQL_EXTENSION_ENABLE(greeting) {
    const char *version;
    VSQL_EXTENSION_GET(VSQLExtensionVersion, version);

    return 0;
  }

The version and the description are only information. SHOW EXTENSIONS and the
view VSQL.EXTENSIONS show the extensions, their options and if each one is
enabled on the connection.

Enable an extension
~~~~~~~~~~~~~~~~~~~

:c:macro:`VSQL_EXTENSION_ENABLE` runs on each connection that enables the extension,
with the handle of the connection (ConnectionHandle). It registers the
objects of the extension with the routines of this header, and returns 0. It
can also use the other routines on the connection, such as :c:func:`SQLExecDirect` to
run a statement.

It runs when the connection starts, if :c:macro:`VSQLExtensionEnabledOnConnection` is 1.
If not, it runs when the connection uses SET EXTENSIONS ENABLE with the name of
the extension::

  SET EXTENSIONS ENABLE 'greeting';
  VALUES hello();

Any other result is an error. When the connection starts, it is 08004, and the
connection is not established. For SET EXTENSIONS, it is 38000, and the
connection does not keep the objects that the extension registered.

:c:func:`VSQLLoadExtension` also enables the extension that it loads. For that routine,
it is an error HY000 and the connection stays established.

Keep state for a connection
~~~~~~~~~~~~~~~~~~~~~~~~~~~

An extension can keep memory for each connection, such as a cache.
:c:macro:`VSQL_EXTENSION_ENABLE` allocates it and puts the pointer into ``*State``.
:c:macro:`VSQL_EXTENSION_DISABLE` gets the same pointer, and frees it. The functions and
virtual tables of the extension can all use it as their UserData::

  struct counter {
    SQLINTEGER calls;
  };

  static VSQL_FUNCTION(next_number) {
    struct counter *c = (struct counter *)UserData;
    VSQL_RETURN_INTEGER(++c->calls);
  }

  VSQL_EXTENSION(counter) {}

  VSQL_EXTENSION_ENABLE(counter) {
    struct counter *c = (struct counter *)calloc(1, sizeof(struct counter));
    if (c == NULL) {
      return 1;
    }
    *State = c;

    return VSQLCreateFunction(
        ConnectionHandle,
        (SQLCHAR *)"CREATE FUNCTION next_number() RETURNS INTEGER "
                   "LANGUAGE C NO SQL EXTERNAL",
        SQL_NTS, next_number, c);
  }

  VSQL_EXTENSION_DISABLE(counter) {
    free(State);
  }

Each connection has its own State, which is NULL when :c:macro:`VSQL_EXTENSION_ENABLE`
starts. :c:macro:`VSQL_EXTENSION_DISABLE` runs one time for each :c:macro:`VSQL_EXTENSION_ENABLE`
that ran:

- It runs when the connection closes, such as with :c:func:`SQLDisconnect`. vsql does
  not call the functions and virtual tables of the connection again. Thus, it
  has no ConnectionHandle.
- It also runs if the :c:macro:`VSQL_EXTENSION_ENABLE` failed, or if a different extension
  stopped the connection. Thus, :c:macro:`VSQL_EXTENSION_ENABLE` does not free ``*State``
  before it returns an error.
- The extension that ran last is the first that it runs for.
- It does not run if the program ends and does not close the connection.

Different connections can run on different threads. Thus, memory that they
share needs a lock.

Build an extension into vsql
~~~~~~~~~~~~~~~~~~~~~~~~~~~~

The Makefile of the amalgamation compiles the C files in ``EXTENSIONS`` into
the vsql command. You need only a C compiler::

  make vsql EXTENSIONS=greeting.c
  echo "SET EXTENSIONS ENABLE 'greeting'; VALUES hello();" | bin/vsql cli :memory:

To use more than one file, put spaces between them, such as
``EXTENSIONS="greeting.c geo.c"``. This can be more than one extension, or
one extension that has more than one file. Before you build with different
``EXTENSIONS``, run ``make clean``.

In the repository, ``make amalgamation`` makes the same files in the folder
``amalgamation``. This needs V.

The vsql command is one of the places that an extension can be in. The source
of the extension is the same for all of them:

.. list-table::
   :widths: auto

   * - Extension is in
     - Build
     - Who has it
   * - The vsql command
     - ``make vsql EXTENSIONS=greeting.c``
     - Each connection of the command
   * - libvsql
     - ``make libvsql EXTENSIONS=greeting.c``
     - Each connection of each program that uses this libvsql
   * - Your program
     - Compile ``greeting.c`` with the other files of the program, and link it with libvsql
     - Each connection of the program

An extension can also be a shared library that your program links.

The program has the extension when it starts, but a connection has the
objects of the extension only when the extension is enabled on it.

Load an extension while the program runs
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

The extensions of the table above are static: they are part of the program.
An extension can also be dynamic. It is a shared library that the program
loads on a connection while it runs, and the source is the same. A connection
that loads an extension also enables it, so it does not need SET EXTENSIONS. The Makefile of the amalgamation builds it, and the vsql command
loads it with -extension on each connection::

  make vsql
  make extension EXTENSIONS=greeting.c
  echo "VALUES hello();" | bin/vsql cli -extension bin/greeting.so :memory:

The file is ``bin/greeting.dylib`` on macOS and ``bin/greeting.dll`` on
Windows. A program loads it with :c:func:`VSQLLoadExtension`. The column LINKAGE of SHOW
EXTENSIONS is DYNAMIC for these extensions and STATIC for the others.

The extension gets the routines of this header from the program that loads
it. Thus, the shared library does not contain vsql. But on Windows, the
extension links against libvsql.dll. Thus, only a program that uses
libvsql.dll can load it there, and not the vsql command.

The objects of an extension stay until the connection closes. vsql does not
know which extension added an object. A statement cannot disable or unload an
extension, and there are no privileges on it.

Extension macros
~~~~~~~~~~~~~~~~

An extension uses these macros:

.. list-table::
   :widths: auto

   * - Macro
     - Does
   * - :c:macro:`VSQL_EXTENSION`
     - Declares and registers an extension, and sets its options.
   * - :c:macro:`VSQL_EXTENSION_SET`
     - Sets an option, in a :c:macro:`VSQL_EXTENSION`.
   * - :c:macro:`VSQL_EXTENSION_GET`
     - Puts the value of an option into a variable.
   * - :c:macro:`VSQL_EXTENSION_ENABLE`
     - Declares the C function that registers the objects of the extension on a connection.
   * - :c:macro:`VSQL_EXTENSION_DISABLE`
     - Declares the C function that frees the State of the extension after the connection closes.
   * - :c:macro:`VSQL_FUNCTION`
     - Declares the C function of an SQL function.
   * - :c:macro:`VSQL_CREATE_FUNCTION`
     - Registers a :c:macro:`VSQL_FUNCTION` on the connection.
   * - ``VSQL_ARG_*``
     - Declares a variable with the value of an argument, in a :c:macro:`VSQL_FUNCTION`. There is one for each SQL type.
   * - ``VSQL_RETURN_*``
     - Returns the result of a :c:macro:`VSQL_FUNCTION`. There is one for each SQL type.
   * - :c:macro:`VSQL_RETURN_NULL`
     - Returns NULL from a :c:macro:`VSQL_FUNCTION`.
   * - :c:macro:`VSQL_RETURN_ERROR`
     - Returns an error from a :c:macro:`VSQL_FUNCTION`.
   * - :c:macro:`VSQL_TABLE`
     - Declares the C function that gives the rows of a virtual table.
   * - :c:macro:`VSQL_CREATE_VIRTUAL_TABLE`
     - Registers a :c:macro:`VSQL_TABLE` on the connection.
   * - ``VSQL_COLUMN_*``
     - Sets a column of the row, in a :c:macro:`VSQL_TABLE`. There is one for each SQL type.
   * - :c:macro:`VSQL_COLUMN_NULL`
     - Sets a column of the row to NULL.
   * - :c:macro:`VSQL_ADD_ROW`
     - Adds the row to the table.
   * - :c:macro:`VSQL_END_TABLE`
     - Ends the table, and returns from the :c:macro:`VSQL_TABLE`.
   * - :c:macro:`VSQL_TABLE_ERROR`
     - Returns an error from a :c:macro:`VSQL_TABLE`.

`Custom function macros`_ shows each ``VSQL_ARG_*`` and ``VSQL_RETURN_*``
macro, and `Virtual table macros`_ shows each ``VSQL_COLUMN_*`` macro.

.. c:struct:: VSQLExtension

   .. code-block:: c

      struct VSQLExtension {
        const char *Name;
        const char *Version;
        const char *Description;
        SQLINTEGER EnabledOnConnection;
        int (*Enable)(const struct VSQLExtension *Extension,
                      SQLINTEGER ConnectionHandle, SQLPOINTER *State);
        void (*Disable)(const struct VSQLExtension *Extension, SQLPOINTER State);
        struct VSQLExtension *Next;
      };

   :c:struct:`VSQLExtension` is an extension, with its options and the C functions of its
   :c:macro:`VSQL_EXTENSION_ENABLE` (Enable) and :c:macro:`VSQL_EXTENSION_DISABLE` (Disable, which can
   be NULL). :c:macro:`VSQL_EXTENSION` declares it, so an extension does not usually use it
   directly. vsql sets Next.

.. c:function:: void VSQLRegisterExtension(struct VSQLExtension *Extension)

   :c:func:`VSQLRegisterExtension` adds an extension to the list of extensions that a
   connection can enable, in the sequence that they registered. While
   :c:func:`VSQLLoadExtension` loads a library, it is the list of that library.
   :c:macro:`VSQL_EXTENSION` calls it, so an extension does not usually call it directly.
   It does not allocate, and it does not need V's runtime, because a constructor
   can run before vsql initializes it.

.. c:function:: SQLRETURN VSQLLoadExtension(SQLHDBC ConnectionHandle, SQLCHAR *Path, SQLSMALLINT PathLength)

   :c:func:`VSQLLoadExtension` loads the shared library Path, and runs each extension in
   it for an established connection. Only this connection has the extensions:
   each connection that needs them loads the same Path. The library loads one
   time for the process, and stays loaded while the process runs.

   It is an error HY000 if the library does not load, if it has no extension
   (or the program already loaded it in a different way), or if a
   :c:macro:`VSQL_EXTENSION_ENABLE` does not return 0. The objects that the extension
   registered before it failed stay on the connection. A connection that is not
   established is an error 08003. A Path that is NULL is an error HY009.

The options of :c:macro:`VSQL_EXTENSION_SET`.

.. c:macro:: VSQLExtensionVersion

   ``1``: a string, "0.0.0"


.. c:macro:: VSQLExtensionDescription

   ``2``: a string, ""


.. c:macro:: VSQLExtensionEnabledOnConnection

   ``3``: 0 or 1, 0


.. c:function:: SQLRETURN VSQLSetExtensionOption(struct VSQLExtension *Extension, SQLINTEGER Option, SQLPOINTER Value)

   :c:func:`VSQLSetExtensionOption` sets an option of the extension. An extension uses it
   with :c:macro:`VSQL_EXTENSION_SET`\ (Option, Value). It does not copy a string, so the
   string must stay valid while the program runs, such as a string literal. It
   returns :c:macro:`SQL_ERROR` for an option that does not exist.

.. c:function:: SQLRETURN VSQLGetExtensionOption(const struct VSQLExtension *Extension, SQLINTEGER Option, SQLPOINTER Value)

   :c:func:`VSQLGetExtensionOption` puts the value of an option of the extension into the
   variable that Value points to. An extension uses it with
   :c:macro:`VSQL_EXTENSION_GET`\ (Option, Variable). The variable is a ``const char *`` for a
   string and an :c:type:`SQLINTEGER` for a number. For an option that does not exist, it
   returns :c:macro:`SQL_ERROR` and does not change the variable.

.. c:macro:: VSQL_EXTENSION_SET(Option, Value)

   :c:macro:`VSQL_EXTENSION_SET` sets an option of the extension, in a :c:macro:`VSQL_EXTENSION`. For
   example::

     VSQL_EXTENSION_SET(VSQLExtensionVersion, "1.0.0");

.. c:macro:: VSQL_EXTENSION_GET(Option, Variable)

   :c:macro:`VSQL_EXTENSION_GET` puts the value of an option (or its default) into a
   variable, in a :c:macro:`VSQL_EXTENSION` or a :c:macro:`VSQL_EXTENSION_ENABLE`. For example::

     const char *version;
     VSQL_EXTENSION_GET(VSQLExtensionVersion, version);

.. c:macro:: VSQL_EXTENSION_ENABLE(Name)

   :c:macro:`VSQL_EXTENSION_ENABLE` declares the C function that registers the objects of an
   extension on a connection. After the macro, write the body of the function,
   which has the parameters ConnectionHandle and State and returns an int (0 if it
   was successful). Name is the same as in the :c:macro:`VSQL_EXTENSION` of the extension.

.. c:macro:: VSQL_EXTENSION(Name)

   :c:macro:`VSQL_EXTENSION` declares an extension, and registers it when the program loads
   the code. Thus, the program does not call anything. After the macro, write
   the block that sets the options, which can be empty. The extension must also
   have a :c:macro:`VSQL_EXTENSION_ENABLE` with the same name.

   Name is the name of the extension. It is part of the names of C symbols (such
   as Name_extension), so it must be a C identifier. For example::

     VSQL_EXTENSION(greeting) {}

     VSQL_EXTENSION_ENABLE(greeting) {
       return 0;
     }

.. c:macro:: VSQL_EXTENSION_DISABLE(Name)

   :c:macro:`VSQL_EXTENSION_DISABLE` declares the C function that frees the State of an
   extension after a connection closes. After the macro, write the body of the
   function, which has the parameter State and returns nothing. Name is the same
   as in the :c:macro:`VSQL_EXTENSION` of the extension, which must be before it in the same
   file. An extension that has nothing to free does not need it.

.. c:function:: void **vsql_module_agent(void)

   :c:func:`vsql_module_agent` is not part of the SQL/CLI. The C that "vsql module" makes
   uses it, so that the SQL-client modules in a program share the same SQL-agent
   (Feature F181, "Multiple module support"). It is a pointer that is NULL until
   the first module sets it.

Testing
-------

These macros test SQL from C, such as the functions and virtual tables of an
extension. Each macro executes a statement and compares the result with the
text that you expect:

.. list-table::
   :widths: auto

   * - Macro
     - Routine
     - Compares
   * - :c:macro:`VSQL_TEST_VALUE`
     - :c:func:`VSQLTestValue`
     - The value of a query with one row and one column
   * - :c:macro:`VSQL_TEST_ROW`
     - :c:func:`VSQLTestRow`
     - The row of a query with one row
   * - :c:macro:`VSQL_TEST_ROWS`
     - :c:func:`VSQLTestRows`
     - All of the rows of a query
   * - :c:macro:`VSQL_TEST_ERROR`
     - :c:func:`VSQLTestError`
     - The SQLSTATE of a statement that fails

Testing example
~~~~~~~~~~~~~~~

This is a full test of the extension in `Extension example`_. It does not need
a test suite::

  #include "libvsql.h"

  int main(void) {
    SQLHDBC dbc;

    VSQLConnect(&dbc, ":memory:");
    VSQLExecDirect(dbc, "SET EXTENSIONS ENABLE 'greeting'", NULL);

    VSQL_TEST_VALUE(dbc, "VALUES hello()", "hello");
    VSQL_TEST_ROWS(dbc, "SELECT price FROM produce", "PRICE: 42");

    VSQLDisconnect(dbc);
    return 0;
  }

Compile it with the extension, and link it with libvsql::

  cc greeting_test.c greeting.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib"

Use a test suite
~~~~~~~~~~~~~~~~

All of the macros use :c:macro:`VSQL_TEST_EQUAL` to compare two strings. Define it before
you include this header, and your test suite does each comparison. For example,
for utest.h::

  #define VSQL_TEST_EQUAL(Actual, Expected, StatementText) \
    EXPECT_STREQ_MSG(Actual, Expected, StatementText)
  #include "libvsql.h"

Or for Unity::

  #define VSQL_TEST_EQUAL(Actual, Expected, StatementText) \
    TEST_ASSERT_EQUAL_STRING_MESSAGE(Expected, Actual, StatementText)
  #include "libvsql.h"

Text of a result
~~~~~~~~~~~~~~~~

A row has the name and the value of each column, such as "X: 1 Y: a". NULL is
the text "NULL". If a statement fails, the text is the error, such as
"error 42P01: no such table: ...". Thus, the test fails and shows the reason.

The connection keeps the text. It is valid until the next routine of this
section on the same connection, or until the connection closes. Do not free
it.

.. c:macro:: VSQL_TEST_EQUAL(Actual, Expected, StatementText)

   :c:macro:`VSQL_TEST_EQUAL` compares two strings for the other macros. It must use Actual
   only one time, because Actual executes the statement. If you do not define it,
   a difference shows the two strings and the statement, and exits with the
   status 1.

.. c:function:: const char *VSQLTestValue(SQLHDBC ConnectionHandle, const char *StatementText)

   :c:func:`VSQLTestValue` executes a statement and returns the value of a query that
   has one row and one column. If not, the text is the number of rows and columns.

.. c:macro:: VSQL_TEST_VALUE(ConnectionHandle, StatementText, Expected)

   :c:macro:`VSQL_TEST_VALUE` compares the text of :c:func:`VSQLTestValue` with Expected. For example::

     VSQL_TEST_VALUE(dbc, "VALUES hello()", "hello");

.. c:function:: const char *VSQLTestRow(SQLHDBC ConnectionHandle, const char *StatementText)

   :c:func:`VSQLTestRow` executes a statement and returns the row of a query that has
   one row, such as "X: 1 Y: a". If not, the text is the number of rows.

.. c:macro:: VSQL_TEST_ROW(ConnectionHandle, StatementText, Expected)

   :c:macro:`VSQL_TEST_ROW` compares the text of :c:func:`VSQLTestRow` with Expected. For example::

     VSQL_TEST_ROW(dbc, "SELECT x, y FROM t WHERE x = 1", "X: 1 Y: a");

.. c:function:: const char *VSQLTestRows(SQLHDBC ConnectionHandle, const char *StatementText)

   :c:func:`VSQLTestRows` executes a statement and returns a line for each row. The
   text is empty for a query with no rows, and for a statement that is not a
   query.

.. c:macro:: VSQL_TEST_ROWS(ConnectionHandle, StatementText, Expected)

   :c:macro:`VSQL_TEST_ROWS` compares the text of :c:func:`VSQLTestRows` with Expected. For example::

     VSQL_TEST_ROWS(dbc, "SELECT x FROM t ORDER BY x",
                    "X: 1\n"
                    "X: 2");

.. c:function:: const char *VSQLTestError(SQLHDBC ConnectionHandle, const char *StatementText)

   :c:func:`VSQLTestError` executes a statement and returns the SQLSTATE of its error.
   If the statement does not fail, the text is "00000". :c:func:`SQLGetDiagRec` has the
   message of the error.

.. c:macro:: VSQL_TEST_ERROR(ConnectionHandle, StatementText, Expected)

   :c:macro:`VSQL_TEST_ERROR` compares the text of :c:func:`VSQLTestError` with Expected. For example::

     VSQL_TEST_ERROR(dbc, "SELECT * FROM missing", "42P01");

