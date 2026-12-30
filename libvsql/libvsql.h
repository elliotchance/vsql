/*
 * libvsql.h declares the SQL/CLI (ISO/IEC 9075-3) routines that libvsql
 * implements. libvsql is the shared library that lets you use vsql from C (and
 * from all languages that can call C functions). The types and codes are the
 * types and codes from Annex A, "Typical header files". The codes are also in
 * the tables of ISO/IEC 9075-3:2003, 5.14, Other tables associated with CLI.
 * The list of the routines that libvsql does not implement yet is in
 * https://vsql.readthedocs.io/en/latest/sql-compliance-9075-3.html#cli-routines
 *
 * This header is C99, and also works with C++11.
 *
 * :Project:  https://github.com/elliotchance/vsql
 * :Releases: https://github.com/elliotchance/vsql/releases
 * :Docs:     https://vsql.readthedocs.io/en/latest/language-c.html
 * :Issues:   https://github.com/elliotchance/vsql/issues
 *
 * A complete program (it does not examine errors, see SQLGetDiagRec)::
 *
 *   #include <stdio.h>
 *
 *   #include "libvsql.h"
 *
 *   int main(void) {
 *     SQLHENV env;
 *     SQLHDBC dbc;
 *     SQLHSTMT stmt;
 *     SQLDOUBLE x;
 *
 *     SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env);
 *     SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc);
 *     SQLConnect(dbc, (SQLCHAR *)":memory:", SQL_NTS, NULL, 0, NULL, 0);
 *     SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt);
 *
 *     SQLExecDirect(stmt, (SQLCHAR *)"CREATE TABLE foo (x DOUBLE PRECISION)",
 *                   SQL_NTS);
 *     SQLExecDirect(stmt, (SQLCHAR *)"INSERT INTO foo (x) VALUES (1.23)",
 *                   SQL_NTS);
 *     SQLEndTran(SQL_HANDLE_DBC, dbc, SQL_COMMIT);
 *
 *     SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
 *     while (SQLFetch(stmt) == SQL_SUCCESS) {
 *       SQLGetData(stmt, 1, SQL_DOUBLE, &x, 0, NULL);
 *       printf("%g\n", x);
 *     }
 *     SQLCloseCursor(stmt);
 *     SQLEndTran(SQL_HANDLE_DBC, dbc, SQL_COMMIT);
 *
 *     SQLFreeHandle(SQL_HANDLE_STMT, stmt);
 *     SQLDisconnect(dbc);
 *     SQLFreeHandle(SQL_HANDLE_DBC, dbc);
 *     SQLFreeHandle(SQL_HANDLE_ENV, env);
 *
 *     return 0;
 *   }
 *
 * From the folder of a release, build it with (on Windows, use gcc from MinGW,
 * -Lbin instead of -Llib and leave out the -rpath):
 *
 * .. code-block:: sh
 *
 *   cc example.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib" -o example
 *
 * Threads
 * -------
 *
 * All threads can call the routines, also threads that libvsql did not make
 * (such as the threads of a Go program). libvsql initializes itself when it
 * loads, so threads can make their first calls at the same time. Any thread can
 * load it, and that thread can exit while the others use it.
 *
 * Each environment (SQL_HANDLE_ENV) is its own SQL-agent. Its routines run one
 * at a time, and it has its own current connection. Thus, a connection in one
 * environment can have an active transaction while you use a connection in
 * another environment. A routine that waits for a lock does not stop the other
 * environments when they commit. Use an environment for each thread (or each
 * connection) that you use at the same time as the others. SQLCancel is the
 * exception: it does not wait for the routine that runs on the statement.
 *
 * Connections to the same file share a lock, so you can use them at the same
 * time.
 *
 * Data types
 * ----------
 *
 * The table shows each vsql data type, its DataType from SQLDescribeCol, and
 * the TargetTypes that SQLGetData can retrieve it as:
 *
 * ======================== ================================ ==================
 * Data type                DataType                         TargetTypes
 * ======================== ================================ ==================
 * SMALLINT                 SQL_SMALLINT                     numbers, SQL_CHAR
 * INTEGER                  SQL_INTEGER                      numbers, SQL_CHAR
 * BIGINT                   SQL_BIGINT                       numbers, SQL_CHAR
 * REAL                     SQL_REAL                         numbers, SQL_CHAR
 * DOUBLE PRECISION, FLOAT  SQL_DOUBLE                       numbers, SQL_CHAR
 * DECIMAL                  SQL_DECIMAL                      numbers, SQL_CHAR
 * NUMERIC                  SQL_NUMERIC                      numbers, SQL_CHAR
 * DECFLOAT                 SQL_DECFLOAT                     numbers, SQL_CHAR
 * BINARY                   SQL_BINARY                       binary strings
 * BINARY VARYING           SQL_VARBINARY                    binary strings
 * BINARY LARGE OBJECT      SQL_BLOB                         binary strings
 * CHARACTER                SQL_CHAR                         SQL_CHAR
 * CHARACTER VARYING        SQL_VARCHAR                      SQL_CHAR
 * CHARACTER LARGE OBJECT   SQL_CLOB                         SQL_CHAR, SQL_CLOB
 * BOOLEAN                  SQL_BOOLEAN                      SQL_CHAR
 * DATE                     SQL_TYPE_DATE                    SQL_CHAR
 * TIME                     SQL_TYPE_TIME                    SQL_CHAR
 * TIME WITH TIME ZONE      SQL_TYPE_TIME_WITH_TIMEZONE      SQL_CHAR
 * TIMESTAMP                SQL_TYPE_TIMESTAMP               SQL_CHAR
 * TIMESTAMP WITH TIME ZONE SQL_TYPE_TIMESTAMP_WITH_TIMEZONE SQL_CHAR
 * INTERVAL ...             SQL_INTERVAL_YEAR, ...           SQL_CHAR
 * JSON                     SQL_JSON                         (none yet)
 * ======================== ================================ ==================
 *
 * An interval is retrieved as its literal, such as
 * "INTERVAL '1-02' YEAR(2) TO MONTH", and bound from a literal or a string such
 * as "1-2". SQL_CLOB is the same as SQL_CHAR.
 *
 * "binary strings" is SQL_BINARY, SQL_VARBINARY or SQL_BLOB. The value is its
 * octets in an array of unsigned char (without a null terminator), and its
 * length in octets (a value of BufferLength octets, or the StrLen_or_Ind of
 * SQLBindParameter). You cannot retrieve a binary string as (or bind it from)
 * a different C type, and you cannot retrieve a different value as a binary
 * string (07006).
 *
 * "numbers" is SQL_SMALLINT, SQL_INTEGER, SQL_BIGINT, SQL_REAL or SQL_DOUBLE
 * (a value out of range is 22003). SQL_DEFAULT retrieves a column as its own
 * type, so it only works for the types that have a C type (SMALLINT, INTEGER,
 * BIGINT, REAL, DOUBLE PRECISION, CHARACTER, CHARACTER LARGE OBJECT, BINARY,
 * BINARY VARYING and BINARY LARGE OBJECT), otherwise it is 07002.
 */

#ifndef LIBVSQL_H
#define LIBVSQL_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Types
 * -----
 *
 * The standard makes SQLINTEGER a C long, but a long is 64 bits on macOS and
 * Linux and 32 bits on Windows. These have the same width on every platform
 * instead (the same as ODBC), so a binding from another language (such as Go)
 * does not depend on the platform.
 */
typedef unsigned char SQLCHAR;
typedef int16_t SQLSMALLINT;
typedef int32_t SQLINTEGER;
typedef float SQLREAL;
typedef double SQLDOUBLE;
typedef void *SQLPOINTER;

typedef int64_t SQLBIGINT;

typedef SQLSMALLINT SQLRETURN;

/* Handles are integers that identify an allocated resource. */
typedef SQLINTEGER SQLHENV;
typedef SQLINTEGER SQLHDBC;
typedef SQLINTEGER SQLHSTMT;
typedef SQLINTEGER SQLHDESC;

/*
 * Constants
 * ---------
 */

/*
 * Special length/indicator values
 * ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
 */
#define SQL_NULL_DATA    (-1) /* the value is NULL */
#define SQL_NTS          (-3) /* a null terminated string */
#define SQL_DATA_AT_EXEC (-2) /* given with SQLPutData */

/*
 * Return codes
 * ~~~~~~~~~~~~
 */
#define SQL_SUCCESS           0    /* completed */
#define SQL_SUCCESS_WITH_INFO 1    /* completed with a warning */
#define SQL_NEED_DATA         99   /* see SQLParamData */
#define SQL_NO_DATA           100  /* no more rows or records */
#define SQL_ERROR             (-1) /* failed, see SQLGetDiagRec */
#define SQL_INVALID_HANDLE    (-2) /* not an allocated handle */

/*
 * VSQLReturnName returns the name of the constant for a return code, such as
 * "SQL_NO_DATA" for 100. All other values are "(unknown)". The string is
 * static, so do not free it. For example::
 *
 *   printf("%s", VSQLReturnName(SQLFetch(stmt)));
 */
const char *VSQLReturnName(SQLRETURN ReturnCode);

/*
 * Handle types
 * ~~~~~~~~~~~~
 */
#define SQL_HANDLE_ENV  1  /* an environment */
#define SQL_HANDLE_DBC  2  /* a connection */
#define SQL_HANDLE_STMT 3  /* a statement */
#define SQL_HANDLE_DESC 4  /* a descriptor */
#define SQL_NULL_HANDLE 0L /* no handle */

/*
 * Data type codes
 * ~~~~~~~~~~~~~~~
 */
#define SQL_CHAR     1  /* CHARACTER, or a C string */
#define SQL_NUMERIC  2  /* NUMERIC */
#define SQL_DECIMAL  3  /* DECIMAL */
#define SQL_INTEGER  4  /* INTEGER, or SQLINTEGER */
#define SQL_SMALLINT 5  /* SMALLINT, or SQLSMALLINT */
#define SQL_FLOAT    6  /* FLOAT, see SQL_DOUBLE */
#define SQL_REAL     7  /* REAL, or SQLREAL */
#define SQL_DOUBLE   8  /* DOUBLE PRECISION, SQLDOUBLE */
#define SQL_DATETIME 9  /* any datetime type */
#define SQL_INTERVAL 10 /* any interval type */
#define SQL_VARCHAR  12 /* CHARACTER VARYING */
#define SQL_BOOLEAN  16 /* BOOLEAN */
#define SQL_BIGINT   25 /* BIGINT, or SQLBIGINT */
#define SQL_DECFLOAT 26 /* DECFLOAT (not in SQL/CLI 2003, see Part 2, Table 30) */
#define SQL_BLOB     30 /* BINARY LARGE OBJECT, or an array of unsigned char */
#define SQL_CLOB     40 /* CHARACTER LARGE OBJECT, or a C string */

/*
 * Binary type codes
 * ~~~~~~~~~~~~~~~~~
 *
 * BINARY and BINARY VARYING are not in SQL/CLI 2003, so these are their codes
 * in dynamic SQL (Part 2, Table 30). The C data type of each is an array of
 * unsigned char, with a length in octets.
 */
#define SQL_BINARY    60 /* BINARY */
#define SQL_VARBINARY 61 /* BINARY VARYING */

/*
 * JSON type code
 * ~~~~~~~~~~~~~~
 *
 * JSON is not in SQL/CLI 2003, so this is its code in dynamic SQL (Part 2,
 * Table 30). It has no C data type, so a JSON value cannot be retrieved or
 * bound yet.
 */
#define SQL_JSON 65 /* JSON */

/*
 * Locator types
 * ~~~~~~~~~~~~~
 *
 * The LocatorType of SQLGetLength, SQLGetPosition and SQLGetSubString.
 */
#define SQL_BLOB_LOCATOR 31 /* BINARY LARGE OBJECT LOCATOR */
#define SQL_CLOB_LOCATOR 41 /* CHARACTER LARGE OBJECT LOCATOR */

/*
 * Datetime interval codes
 * ~~~~~~~~~~~~~~~~~~~~~~~
 *
 * The SQL_DESC_DATETIME_INTERVAL_CODEs of SQL_DATETIME.
 */
#define SQL_CODE_DATE           1 /* DATE */
#define SQL_CODE_TIME           2 /* TIME */
#define SQL_CODE_TIMESTAMP      3 /* TIMESTAMP */
#define SQL_CODE_TIME_ZONE      4 /* TIME WITH TIME ZONE */
#define SQL_CODE_TIMESTAMP_ZONE 5 /* TIMESTAMP WITH TIME ZONE */

/*
 * Concise codes of datetime types
 * ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
 */
#define SQL_TYPE_DATE                    91 /* DATE */
#define SQL_TYPE_TIME                    92 /* TIME */
#define SQL_TYPE_TIMESTAMP               93 /* TIMESTAMP */
#define SQL_TYPE_TIME_WITH_TIMEZONE      94 /* TIME WITH TIME ZONE */
#define SQL_TYPE_TIMESTAMP_WITH_TIMEZONE 95 /* TIMESTAMP WITH TIME ZONE */

/*
 * Interval codes
 * ~~~~~~~~~~~~~~
 *
 * The SQL_DESC_DATETIME_INTERVAL_CODEs of SQL_INTERVAL.
 */
#define SQL_CODE_YEAR                 1  /* YEAR */
#define SQL_CODE_MONTH                2  /* MONTH */
#define SQL_CODE_DAY                  3  /* DAY */
#define SQL_CODE_HOUR                 4  /* HOUR */
#define SQL_CODE_MINUTE               5  /* MINUTE */
#define SQL_CODE_SECOND               6  /* SECOND */
#define SQL_CODE_YEAR_TO_MONTH        7  /* YEAR TO MONTH */
#define SQL_CODE_DAY_TO_HOUR          8  /* DAY TO HOUR */
#define SQL_CODE_DAY_TO_MINUTE        9  /* DAY TO MINUTE */
#define SQL_CODE_DAY_TO_SECOND        10 /* DAY TO SECOND */
#define SQL_CODE_HOUR_TO_MINUTE       11 /* HOUR TO MINUTE */
#define SQL_CODE_HOUR_TO_SECOND       12 /* HOUR TO SECOND */
#define SQL_CODE_MINUTE_TO_SECOND     13 /* MINUTE TO SECOND */

/*
 * Concise codes of interval types
 * ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
 *
 * The DATA_TYPE of SQLDescribeCol (and the ParameterType of SQLBindParameter).
 */
#define SQL_INTERVAL_YEAR             101 /* INTERVAL YEAR */
#define SQL_INTERVAL_MONTH            102 /* INTERVAL MONTH */
#define SQL_INTERVAL_DAY              103 /* INTERVAL DAY */
#define SQL_INTERVAL_HOUR             104 /* INTERVAL HOUR */
#define SQL_INTERVAL_MINUTE           105 /* INTERVAL MINUTE */
#define SQL_INTERVAL_SECOND           106 /* INTERVAL SECOND */
#define SQL_INTERVAL_YEAR_TO_MONTH    107 /* INTERVAL YEAR TO MONTH */
#define SQL_INTERVAL_DAY_TO_HOUR      108 /* INTERVAL DAY TO HOUR */
#define SQL_INTERVAL_DAY_TO_MINUTE    109 /* INTERVAL DAY TO MINUTE */
#define SQL_INTERVAL_DAY_TO_SECOND    110 /* INTERVAL DAY TO SECOND */
#define SQL_INTERVAL_HOUR_TO_MINUTE   111 /* INTERVAL HOUR TO MINUTE */
#define SQL_INTERVAL_HOUR_TO_SECOND   112 /* INTERVAL HOUR TO SECOND */
#define SQL_INTERVAL_MINUTE_TO_SECOND 113 /* INTERVAL MINUTE TO SECOND */

/*
 * Special target types
 * ~~~~~~~~~~~~~~~~~~~~
 *
 * Special TargetType values for SQLGetData.
 */
#define SQL_ARD_TYPE (-99) /* the type in the ARD */
#define SQL_DEFAULT  99    /* the type of the column */

/*
 * Diagnostic header fields
 * ~~~~~~~~~~~~~~~~~~~~~~~~
 *
 * The header fields for SQLGetDiagField.
 */
#define SQL_DIAG_RETURNCODE               1  /* the return code */
#define SQL_DIAG_NUMBER                   2  /* the number of records */
#define SQL_DIAG_ROW_COUNT                3  /* see SQLRowCount */
#define SQL_DIAG_DYNAMIC_FUNCTION         7  /* the statement executed */
#define SQL_DIAG_DYNAMIC_FUNCTION_CODE    12 /* the code of the statement */
#define SQL_DIAG_MORE                     13 /* 1 if a condition was dropped */
#define SQL_DIAG_TRANSACTIONS_COMMITTED   34 /* transactions committed */
#define SQL_DIAG_TRANSACTIONS_ROLLED_BACK 35 /* transactions rolled back */
#define SQL_DIAG_TRANSACTION_ACTIVE       36 /* 1 if one is active */

/*
 * Diagnostic record fields
 * ~~~~~~~~~~~~~~~~~~~~~~~~
 *
 * The record fields for SQLGetDiagField.
 */
#define SQL_DIAG_SQLSTATE                   4       /* the SQLSTATE */
#define SQL_DIAG_NATIVE_CODE                5       /* always 0 */
#define SQL_DIAG_MESSAGE_TEXT               6       /* the message */
#define SQL_DIAG_CLASS_ORIGIN               8       /* who defined the class */
#define SQL_DIAG_SUBCLASS_ORIGIN            9       /* and the subclass */
#define SQL_DIAG_CONNECTION_NAME            10      /* the ServerName */
#define SQL_DIAG_SERVER_NAME                11      /* the ServerName */
#define SQL_DIAG_CONDITION_NUMBER           14      /* the record number */
#define SQL_DIAG_CONSTRAINT_CATALOG         15      /* the violated constraint */
#define SQL_DIAG_CONSTRAINT_SCHEMA          16      /* its schema */
#define SQL_DIAG_CONSTRAINT_NAME            17      /* its name */
#define SQL_DIAG_CATALOG_NAME               18      /* the table's catalog */
#define SQL_DIAG_SCHEMA_NAME                19      /* its schema */
#define SQL_DIAG_TABLE_NAME                 20      /* the table */
#define SQL_DIAG_COLUMN_NAME                21      /* for 42703 */
#define SQL_DIAG_CURSOR_NAME                22      /* for 24000 */
#define SQL_DIAG_MESSAGE_LENGTH             23      /* in characters */
#define SQL_DIAG_MESSAGE_OCTET_LENGTH       24      /* in octets */
#define SQL_DIAG_CONDITION_IDENTIFIER       25      /* always "" */
#define SQL_DIAG_PARAMETER_NAME             26      /* always "" */
#define SQL_DIAG_ROUTINE_CATALOG            27      /* always "" */
#define SQL_DIAG_ROUTINE_SCHEMA             28      /* always "" */
#define SQL_DIAG_ROUTINE_NAME               29      /* always "" */
#define SQL_DIAG_SPECIFIC_NAME              30      /* always "" */
#define SQL_DIAG_TRIGGER_CATALOG            31      /* always "" */
#define SQL_DIAG_TRIGGER_SCHEMA             32      /* always "" */
#define SQL_DIAG_TRIGGER_NAME               33      /* always "" */
#define SQL_DIAG_PARAMETER_MODE             37      /* always "" */
#define SQL_DIAG_PARAMETER_ORDINAL_POSITION 38      /* always 0 */
#define SQL_DIAG_ROW_NUMBER                 (-1248) /* the row, or 0 */
#define SQL_DIAG_COLUMN_NUMBER              (-1247) /* the column, or 0 */

/*
 * Dynamic function codes
 * ~~~~~~~~~~~~~~~~~~~~~~
 *
 * The SQL_DIAG_DYNAMIC_FUNCTION_CODEs. The other statements have the codes from
 * ISO/IEC 9075-2: ALTER SEQUENCE (134), COMMIT WORK (11), CREATE SEQUENCE
 * (133), DROP SEQUENCE (135), ROLLBACK WORK (62) and START TRANSACTION (111).
 * EXPLAIN is -1.
 */
#define SQL_DIAG_UNKNOWN_STATEMENT 0  /* no statement */
#define SQL_DIAG_ALTER_TABLE       4  /* ALTER TABLE */
#define SQL_DIAG_DELETE_WHERE      19 /* DELETE */
#define SQL_DIAG_DROP_SCHEMA       31 /* DROP SCHEMA */
#define SQL_DIAG_DROP_TABLE        32 /* DROP TABLE */
#define SQL_DIAG_INSERT            50 /* INSERT */
#define SQL_DIAG_CREATE_SCHEMA     64 /* CREATE SCHEMA */
#define SQL_DIAG_SET_CATALOG       66 /* SET CATALOG */
#define SQL_DIAG_SET_SCHEMA        74 /* SET SCHEMA */
#define SQL_DIAG_CREATE_TABLE      77 /* CREATE TABLE */
#define SQL_DIAG_UPDATE_WHERE      82 /* UPDATE */
#define SQL_DIAG_SELECT_CURSOR     85 /* a query */

/*
 * Boolean values
 * ~~~~~~~~~~~~~~
 */
#define SQL_FALSE 0 /* false */
#define SQL_TRUE  1 /* true */

/*
 * Environment attributes
 * ~~~~~~~~~~~~~~~~~~~~~~
 */
#define SQL_ATTR_OUTPUT_NTS 10001 /* add null terminators to strings */

/*
 * Connection attributes
 * ~~~~~~~~~~~~~~~~~~~~~
 */
#define SQL_ATTR_AUTO_IPD       10001 /* always SQL_TRUE */
#define SQL_ATTR_SAVEPOINT_NAME 10027 /* a savepoint for SQLEndTran */
#define SQL_ATTR_AUTOCOMMIT     102   /* see SQLSetConnectAttr */

/*
 * Connection options
 * ~~~~~~~~~~~~~~~~~~
 *
 * Connection attributes for vsql's connection options, see SQLSetConnectAttr.
 * Each is an SQLINTEGER.
 */
#define SQL_ATTR_VSQL_LOCK_TIMEOUT         11100 /* milliseconds, 5000 */
#define SQL_ATTR_VSQL_CREATE_INDEX_TIMEOUT 11101 /* milliseconds, 60000 */
#define SQL_ATTR_VSQL_ISOLATION_LEVEL      11102 /* SQL_TRANSACTION_SERIALIZABLE */
#define SQL_ATTR_VSQL_CACHE_SIZE           11103 /* pages, 500 */
#define SQL_ATTR_VSQL_PAGE_SIZE            11104 /* octets, 16384 */
#define SQL_ATTR_VSQL_FULL_FSYNC           11105 /* SQL_FALSE */

/*
 * Autocommit values
 * ~~~~~~~~~~~~~~~~~
 *
 * The values of SQL_ATTR_AUTOCOMMIT.
 */
#define SQL_AUTOCOMMIT_OFF 0 /* the default */
#define SQL_AUTOCOMMIT_ON  1 /* commit each statement */

/*
 * Completion types
 * ~~~~~~~~~~~~~~~~
 *
 * The CompletionType of SQLEndTran.
 */
#define SQL_COMMIT                  0 /* commit */
#define SQL_ROLLBACK                1 /* roll back */
#define SQL_SAVEPOINT_NAME_ROLLBACK 2 /* roll back to a savepoint */
#define SQL_SAVEPOINT_NAME_RELEASE  4 /* destroy a savepoint */
#define SQL_COMMIT_AND_CHAIN        6 /* commit and start another */
#define SQL_ROLLBACK_AND_CHAIN      7 /* roll back and start another */

/*
 * Access modes
 * ~~~~~~~~~~~~
 *
 * The AccessMode of SQLStartTran.
 */
#define SQL_TRANSACTION_READ_ONLY  0x00000001L /* only read */
#define SQL_TRANSACTION_READ_WRITE 0x00000002L /* read and write */

/*
 * Isolation levels
 * ~~~~~~~~~~~~~~~~
 *
 * The IsolationLevel of SQLStartTran.
 */
#define SQL_TRANSACTION_READ_UNCOMMITTED 0x00000001L /* READ COMMITTED */
#define SQL_TRANSACTION_READ_COMMITTED   0x00000002L /* READ COMMITTED */
#define SQL_TRANSACTION_REPEATABLE_READ  0x00000004L /* SERIALIZABLE */
#define SQL_TRANSACTION_SERIALIZABLE     0x00000008L /* SERIALIZABLE */

/*
 * Session information types
 * ~~~~~~~~~~~~~~~~~~~~~~~~~
 *
 * The InfoType of SQLGetSessionInfo.
 */
#define SQL_CURRENT_USER                    47    /* CURRENT_USER */
#define SQL_CURRENT_DEFAULT_TRANSFORM_GROUP 20004 /* the default transform group */
#define SQL_CURRENT_PATH                    20005 /* CURRENT_PATH */
#define SQL_CURRENT_ROLE                    20006 /* CURRENT_ROLE */
#define SQL_SESSION_USER                    20007 /* SESSION_USER */
#define SQL_SYSTEM_USER                     20008 /* SYSTEM_USER */

/*
 * Catalog routine values
 * ~~~~~~~~~~~~~~~~~~~~~~
 *
 * Special values for the catalog routines.
 */
#define SQL_ALL_CATALOGS    "%" /* every catalog (SQLTables) */
#define SQL_ALL_SCHEMAS     "%" /* every schema (SQLTables) */
#define SQL_ALL_TABLE_TYPES "%" /* every table type (SQLTables) */
#define SQL_ALL_TYPES       0   /* every data type (SQLGetTypeInfo) */

/*
 * Foreign key rules
 * ~~~~~~~~~~~~~~~~~
 *
 * The UPDATE_RULE and DELETE_RULE of SQLForeignKeys.
 */
#define SQL_CASCADE     0 /* CASCADE */
#define SQL_RESTRICT    1 /* RESTRICT */
#define SQL_SET_NULL    2 /* SET NULL */
#define SQL_NO_ACTION   3 /* NO ACTION */
#define SQL_SET_DEFAULT 4 /* SET DEFAULT */

/*
 * Foreign key deferrability
 * ~~~~~~~~~~~~~~~~~~~~~~~~~
 *
 * The DEFERABILITY of SQLForeignKeys.
 */
#define SQL_INITIALLY_DEFERRED  5 /* DEFERRABLE INITIALLY DEFERRED */
#define SQL_INITIALLY_IMMEDIATE 6 /* DEFERRABLE INITIALLY IMMEDIATE */
#define SQL_NOT_DEFERRABLE      7 /* NOT DEFERRABLE */

/*
 * Special column values
 * ~~~~~~~~~~~~~~~~~~~~~
 *
 * The IdentifierType, Scope and PSEUDO_COLUMN of SQLSpecialColumns.
 */
#define SQL_BEST_ROWID        1 /* the columns that identify a row */
#define SQL_SCOPE_CURROW      0 /* valid for the current row */
#define SQL_SCOPE_TRANSACTION 1 /* valid for the transaction */
#define SQL_SCOPE_SESSION     2 /* valid for the session */
#define SQL_PC_UNKNOWN        0 /* not used */
#define SQL_PC_NOT_PSEUDO     1 /* a real column */
#define SQL_PC_PSEUDO         2 /* not used */

/*
 * Information types
 * ~~~~~~~~~~~~~~~~~
 *
 * The InfoType of SQLGetInfo.
 */
#define SQL_MAXIMUM_DRIVER_CONNECTIONS    0     /* SMALLINT, 0 (no limit) */
#define SQL_MAXIMUM_CONCURRENT_ACTIVITIES 1     /* SMALLINT, 0 (no limit) */
#define SQL_DATA_SOURCE_NAME              2     /* the ServerName */
#define SQL_FETCH_DIRECTION               8     /* INTEGER, ``SQL_FD_FETCH_*`` */
#define SQL_SERVER_NAME                   13    /* the ServerName */
#define SQL_SEARCH_PATTERN_ESCAPE         14    /* "\\" */
#define SQL_DBMS_NAME                     17    /* "vsql" */
#define SQL_DBMS_VERSION                  18    /* "01.02.0003" */
#define SQL_CURSOR_COMMIT_BEHAVIOR        23    /* SMALLINT, ``SQL_CB_*`` */
#define SQL_DATA_SOURCE_READ_ONLY         25    /* "N" */
#define SQL_DEFAULT_TRANSACTION_ISOLATION 26    /* INTEGER, ``SQL_TRANSACTION_*`` */
#define SQL_IDENTIFIER_CASE               28    /* SMALLINT, ``SQL_IC_*`` */
#define SQL_MAXIMUM_COLUMN_NAME_LENGTH    30    /* SMALLINT, 128 */
#define SQL_MAXIMUM_CURSOR_NAME_LENGTH    31    /* SMALLINT, 128 */
#define SQL_MAXIMUM_SCHEMA_NAME_LENGTH    32    /* SMALLINT, 128 */
#define SQL_MAXIMUM_CATALOG_NAME_LENGTH   34    /* SMALLINT, 128 */
#define SQL_MAXIMUM_TABLE_NAME_LENGTH     35    /* SMALLINT, 128 */
#define SQL_SCROLL_CONCURRENCY            43    /* INTEGER, ``SQL_SCCO_*`` */
#define SQL_TRANSACTION_CAPABLE           46    /* SMALLINT, ``SQL_TC_*`` */
#define SQL_USER_NAME                     47    /* "" (no users) */
#define SQL_TRANSACTION_ISOLATION_OPTION  72    /* INTEGER, ``SQL_TRANSACTION_*`` */
#define SQL_INTEGRITY                     73    /* "Y" */
#define SQL_GETDATA_EXTENSIONS            81    /* INTEGER, ``SQL_GD_*`` */
#define SQL_NULL_COLLATION                85    /* SMALLINT, ``SQL_NC_*`` */
#define SQL_ALTER_TABLE                   86    /* INTEGER, ``SQL_AT_*`` */
#define SQL_ORDER_BY_COLUMNS_IN_SELECT    90    /* "N" */
#define SQL_SPECIAL_CHARACTERS            94    /* "" */
#define SQL_MAXIMUM_COLUMNS_IN_GROUP_BY   97    /* SMALLINT, 0 (no limit) */
#define SQL_MAXIMUM_COLUMNS_IN_ORDER_BY   99    /* SMALLINT, 0 (no limit) */
#define SQL_MAXIMUM_COLUMNS_IN_SELECT     100   /* SMALLINT, 0 (no limit) */
#define SQL_MAXIMUM_COLUMNS_IN_TABLE      101   /* SMALLINT, 1600 */
#define SQL_MAXIMUM_TABLES_IN_SELECT      106   /* SMALLINT, 0 (no limit) */
#define SQL_MAXIMUM_USER_NAME_LENGTH      107   /* SMALLINT, 0 (no limit) */
#define SQL_OUTER_JOIN_CAPABILITIES       115   /* INTEGER, ``SQL_OUTER_JOIN_*`` */
#define SQL_CURSOR_SENSITIVITY            10001 /* INTEGER, SQL_INSENSITIVE */
#define SQL_DESCRIBE_PARAMETER            10002 /* "N" */
#define SQL_CATALOG_NAME                  10003 /* "Y" */
#define SQL_COLLATING_SEQUENCE            10004 /* "UCS_BASIC" */
#define SQL_MAXIMUM_IDENTIFIER_LENGTH     10005 /* SMALLINT, 128 */
#define SQL_VSQL_BUILD_VERSION            11000 /* "v1.2.3", "" if not a release */
#define SQL_VSQL_BUILD_COMMIT             11001 /* git commit, "" if not a release */
#define SQL_VSQL_BUILD_DATE               11002 /* "2026-11-12" (UTC) */
#define SQL_VSQL_BUILD_V_VERSION          11003 /* "0.5.2" */
#define SQL_VSQL_BUILD_V_COMMIT           11004 /* "5634a1f" */
#define SQL_VSQL_BUILD_C_COMPILER         11005 /* "clang" */
#define SQL_VSQL_OPERATING_SYSTEM         11006 /* "macos" */
#define SQL_VSQL_MACHINE                  11007 /* "arm64" */
#define SQL_VSQL_FILE_READ_VERSION        11008 /* SMALLINT, 0 for :memory: */
#define SQL_VSQL_FILE_WRITE_VERSION       11009 /* SMALLINT, 0 for :memory: */
#define SQL_MAXIMUM_STMT_OCTETS           20000 /* SMALLINT, 0 (no limit) */
#define SQL_MAXIMUM_STMT_OCTETS_DATA      20001 /* SMALLINT, 0 (no limit) */
#define SQL_MAXIMUM_STMT_OCTETS_SCHEMA    20002 /* SMALLINT, 0 (no limit) */

/*
 * Information values
 * ~~~~~~~~~~~~~~~~~~
 *
 * The values that SQLGetInfo returns.
 */
#define SQL_AT_ADD_COLUMN                 0x00000001L /* ADD COLUMN */
#define SQL_AT_DROP_COLUMN                0x00000002L /* DROP COLUMN */
#define SQL_AT_ALTER_COLUMN               0x00000004L /* ALTER COLUMN */
#define SQL_AT_ADD_CONSTRAINT             0x00000008L /* ADD CONSTRAINT */
#define SQL_AT_DROP_CONSTRAINT            0x00000010L /* DROP CONSTRAINT */
#define SQL_CB_DELETE                     0           /* cursors are deleted */
#define SQL_CB_CLOSE                      1           /* cursors are closed */
#define SQL_CB_PRESERVE                   2           /* cursors stay open */
#define SQL_FD_FETCH_NEXT                 0x00000001L /* SQL_FETCH_NEXT */
#define SQL_FD_FETCH_FIRST                0x00000002L /* SQL_FETCH_FIRST */
#define SQL_FD_FETCH_LAST                 0x00000004L /* SQL_FETCH_LAST */
#define SQL_FD_FETCH_PRIOR                0x00000008L /* SQL_FETCH_PRIOR */
#define SQL_FD_FETCH_ABSOLUTE             0x00000010L /* SQL_FETCH_ABSOLUTE */
#define SQL_FD_FETCH_RELATIVE             0x00000020L /* SQL_FETCH_RELATIVE */
#define SQL_GD_ANY_COLUMN                 0x00000001L /* any unbound column */
#define SQL_GD_ANY_ORDER                  0x00000002L /* columns in any order */
#define SQL_IC_UPPER                      1           /* upper case */
#define SQL_IC_LOWER                      2           /* lower case */
#define SQL_IC_SENSITIVE                  3           /* case sensitive */
#define SQL_IC_MIXED                      4           /* mixed case */
#define SQL_NC_HIGH                       1           /* NULLs sort high */
#define SQL_NC_LOW                        2           /* NULLs sort low */
#define SQL_OUTER_JOIN_LEFT               0x00000001L /* LEFT JOIN */
#define SQL_OUTER_JOIN_RIGHT              0x00000002L /* RIGHT JOIN */
#define SQL_OUTER_JOIN_FULL               0x00000004L /* FULL JOIN */
#define SQL_OUTER_JOIN_NESTED             0x00000008L /* nested joins */
#define SQL_OUTER_JOIN_NOT_ORDERED        0x00000010L /* ON columns in any order */
#define SQL_OUTER_JOIN_INNER              0x00000020L /* inner table in an INNER JOIN */
#define SQL_OUTER_JOIN_ALL_COMPARISON_OPS 0x00000040L /* any comparison in ON */
#define SQL_SCCO_READ_ONLY                0x00000001L /* read only */
#define SQL_SCCO_LOCK                     0x00000002L /* locking */
#define SQL_SCCO_OPT_ROWVER               0x00000004L /* row versions */
#define SQL_SCCO_OPT_VALUES               0x00000008L /* values */
#define SQL_TC_NONE                       0           /* no transactions */
#define SQL_TC_DML                        1           /* DML only */
#define SQL_TC_ALL                        2           /* DML and DDL */
#define SQL_TC_DDL_COMMIT                 3           /* DDL commits */
#define SQL_TC_DDL_IGNORE                 4           /* DDL is ignored */

/*
 * Function identifiers
 * ~~~~~~~~~~~~~~~~~~~~
 *
 * The FunctionId of SQLGetFunctions.
 */
#define SQL_API_SQLALLOCCONNECT     1    /* supported */
#define SQL_API_SQLALLOCENV         2    /* supported */
#define SQL_API_SQLALLOCHANDLE      1001 /* supported */
#define SQL_API_SQLALLOCSTMT        3    /* supported */
#define SQL_API_SQLBINDCOL          4    /* supported */
#define SQL_API_SQLBINDPARAMETER    72   /* supported */
#define SQL_API_SQLCANCEL           5    /* supported */
#define SQL_API_SQLCLOSECURSOR      1003 /* supported */
#define SQL_API_SQLCOLATTRIBUTE     6    /* supported */
#define SQL_API_SQLCOLUMNPRIVILEGES 56   /* not supported */
#define SQL_API_SQLCOLUMNS          40   /* supported */
#define SQL_API_SQLCONNECT          7    /* supported */
#define SQL_API_SQLCOPYDESC         1004 /* supported */
#define SQL_API_SQLDATASOURCES      57   /* supported */
#define SQL_API_SQLDESCRIBECOL      8    /* supported */
#define SQL_API_SQLDISCONNECT       9    /* supported */
#define SQL_API_SQLENDTRAN          1005 /* supported */
#define SQL_API_SQLERROR            10   /* supported */
#define SQL_API_SQLEXECDIRECT       11   /* supported */
#define SQL_API_SQLEXECUTE          12   /* supported */
#define SQL_API_SQLFETCH            13   /* supported */
#define SQL_API_SQLFETCHSCROLL      1021 /* supported */
#define SQL_API_SQLFOREIGNKEYS      60   /* supported */
#define SQL_API_SQLFREECONNECT      14   /* supported */
#define SQL_API_SQLFREEENV          15   /* supported */
#define SQL_API_SQLFREEHANDLE       1006 /* supported */
#define SQL_API_SQLFREESTMT         16   /* supported */
#define SQL_API_SQLGETCONNECTATTR   1007 /* supported */
#define SQL_API_SQLGETCURSORNAME    17   /* supported */
#define SQL_API_SQLGETDATA          43   /* supported */
#define SQL_API_SQLGETDESCFIELD     1008 /* supported */
#define SQL_API_SQLGETDESCREC       1009 /* supported */
#define SQL_API_SQLGETDIAGFIELD     1010 /* supported */
#define SQL_API_SQLGETDIAGREC       1011 /* supported */
#define SQL_API_SQLGETENVATTR       1012 /* supported */
#define SQL_API_SQLGETFEATUREINFO   1027 /* supported */
#define SQL_API_SQLGETFUNCTIONS     44   /* supported */
#define SQL_API_SQLGETINFO          45   /* supported */
#define SQL_API_SQLGETLENGTH        1022 /* not supported */
#define SQL_API_SQLGETPARAMDATA     1025 /* not supported */
#define SQL_API_SQLGETPOSITION      1023 /* not supported */
#define SQL_API_SQLGETSESSIONINFO   1028 /* not supported */
#define SQL_API_SQLGETSTMTATTR      1014 /* supported */
#define SQL_API_SQLGETSUBSTRING     1024 /* not supported */
#define SQL_API_SQLGETTYPEINFO      47   /* supported */
#define SQL_API_SQLMORERESULTS      61   /* supported */
#define SQL_API_SQLNEXTRESULT       73   /* supported */
#define SQL_API_SQLNUMRESULTCOLS    18   /* supported */
#define SQL_API_SQLPARAMDATA        48   /* supported */
#define SQL_API_SQLPREPARE          19   /* supported */
#define SQL_API_SQLPRIMARYKEYS      65   /* supported */
#define SQL_API_SQLPUTDATA          49   /* supported */
#define SQL_API_SQLROWCOUNT         20   /* supported */
#define SQL_API_SQLSETCONNECTATTR   1016 /* supported */
#define SQL_API_SQLSETCURSORNAME    21   /* supported */
#define SQL_API_SQLSETDESCFIELD     1017 /* supported */
#define SQL_API_SQLSETDESCREC       1018 /* supported */
#define SQL_API_SQLSETENVATTR       1019 /* supported */
#define SQL_API_SQLSETSTMTATTR      1020 /* supported */
#define SQL_API_SQLSPECIALCOLUMNS   52   /* supported */
#define SQL_API_SQLSTARTTRAN        74   /* supported */
#define SQL_API_SQLTABLEPRIVILEGES  70   /* not supported */
#define SQL_API_SQLTABLES           54   /* supported */

/*
 * Parameter modes
 * ~~~~~~~~~~~~~~~
 *
 * The InputOutputMode of SQLBindParameter.
 */
#define SQL_PARAM_MODE_IN    1 /* an input parameter */
#define SQL_PARAM_MODE_INOUT 2 /* the same as an input parameter */
#define SQL_PARAM_MODE_OUT   4 /* not supported */

/*
 * Fetch orientations
 * ~~~~~~~~~~~~~~~~~~
 *
 * The FetchOrientation of SQLFetchScroll.
 */
#define SQL_FETCH_NEXT     1 /* the next rowset */
#define SQL_FETCH_FIRST    2 /* the first rowset */
#define SQL_FETCH_LAST     3 /* the last rowset */
#define SQL_FETCH_PRIOR    4 /* the rowset before */
#define SQL_FETCH_ABSOLUTE 5 /* from the first (or last) row */
#define SQL_FETCH_RELATIVE 6 /* from the first row of the rowset */

/*
 * Row status values
 * ~~~~~~~~~~~~~~~~~
 *
 * The status of each row of a rowset (SQL_DESC_ARRAY_STATUS_POINTER).
 */
#define SQL_ROW_SUCCESS           0 /* fetched */
#define SQL_ROW_NO_ROW            3 /* there is not a row */
#define SQL_ROW_ERROR             5 /* an error stopped the fetch */
#define SQL_ROW_SUCCESS_WITH_INFO 6 /* fetched with a warning */

/*
 * Statement attributes
 * ~~~~~~~~~~~~~~~~~~~~
 */
#define SQL_ATTR_CURSOR_HOLDABLE     (-3)  /* SQL_HOLDABLE (the default) */
#define SQL_ATTR_CURSOR_SENSITIVITY  (-2)  /* SQL_ASENSITIVE (the default) */
#define SQL_ATTR_CURSOR_SCROLLABLE   (-1)  /* SQL_NONSCROLLABLE (the default) */
#define SQL_ATTR_APP_ROW_DESC        10010 /* the current ARD */
#define SQL_ATTR_APP_PARAM_DESC      10011 /* the current APD */
#define SQL_ATTR_IMP_ROW_DESC        10012 /* the IRD (read only) */
#define SQL_ATTR_IMP_PARAM_DESC      10013 /* the IPD (read only) */
#define SQL_ATTR_METADATA_ID         10014 /* SQL_FALSE (the default) */
#define SQL_ATTR_CURRENT_OF_POSITION 10027 /* the row of the rowset */
#define SQL_ATTR_NEST_DESCRIPTOR     10029 /* SQL_FALSE (the default) */

/*
 * Cursor attribute values
 * ~~~~~~~~~~~~~~~~~~~~~~~
 *
 * The values of the cursor statement attributes.
 */
#define SQL_NONSCROLLABLE 0 /* only SQL_FETCH_NEXT */
#define SQL_SCROLLABLE    1 /* any fetch orientation */
#define SQL_ASENSITIVE    0 /* may see changes (but does not) */
#define SQL_INSENSITIVE   1 /* does not see changes */
#define SQL_SENSITIVE     2 /* not supported */
#define SQL_NONHOLDABLE   0 /* closed by a commit */
#define SQL_HOLDABLE      1 /* stays open after a commit */

/*
 * Descriptor header fields
 * ~~~~~~~~~~~~~~~~~~~~~~~~
 */
#define SQL_DESC_ARRAY_SIZE             20   /* the number of rows */
#define SQL_DESC_ARRAY_STATUS_POINTER   21   /* SQLINTEGER[] row statuses */
#define SQL_DESC_ROWS_PROCESSED_POINTER 34   /* ``SQLINTEGER *`` rows fetched */
#define SQL_DESC_COUNT                  1001 /* the number of records */
#define SQL_DESC_KEY_TYPE               1029
#define SQL_DESC_DYNAMIC_FUNCTION       1031 /* the statement */
#define SQL_DESC_DYNAMIC_FUNCTION_CODE  1032 /* the code of the statement */
#define SQL_DESC_TOP_LEVEL_COUNT        1044 /* the number of columns */
#define SQL_DESC_ALLOC_TYPE             1099 /* SQL_DESC_ALLOC_AUTO or USER */

/*
 * Descriptor record fields
 * ~~~~~~~~~~~~~~~~~~~~~~~~
 */
#define SQL_DESC_DATETIME_INTERVAL_PRECISION  26   /* SQLINTEGER leading precision */
#define SQL_DESC_TYPE                         1002 /* the data type */
#define SQL_DESC_LENGTH                       1003 /* in characters */
#define SQL_DESC_OCTET_LENGTH_POINTER         1004 /* ``SQLINTEGER *`` length */
#define SQL_DESC_PRECISION                    1005 /* the precision */
#define SQL_DESC_SCALE                        1006 /* the scale */
#define SQL_DESC_DATETIME_INTERVAL_CODE       1007 /* such as SQL_CODE_DATE */
#define SQL_DESC_NULLABLE                     1008 /* SQL_NULLABLE */
#define SQL_DESC_INDICATOR_POINTER            1009 /* ``SQLINTEGER *`` indicator */
#define SQL_DESC_DATA_POINTER                 1010 /* the value */
#define SQL_DESC_NAME                         1011 /* the name of the column */
#define SQL_DESC_UNNAMED                      1012 /* SQL_UNNAMED or SQL_NAMED */
#define SQL_DESC_OCTET_LENGTH                 1013 /* the length in octets */
#define SQL_DESC_COLLATION_CATALOG            1015 /* always "" */
#define SQL_DESC_COLLATION_SCHEMA             1016 /* always "" */
#define SQL_DESC_COLLATION_NAME               1017 /* always "" */
#define SQL_DESC_CHARACTER_SET_CATALOG        1018 /* the current catalog */
#define SQL_DESC_CHARACTER_SET_SCHEMA         1019 /* "INFORMATION_SCHEMA" */
#define SQL_DESC_CHARACTER_SET_NAME           1020 /* "UTF8" */
#define SQL_DESC_PARAMETER_MODE               1021 /* SQL_PARAM_MODE_IN */
#define SQL_DESC_PARAMETER_ORDINAL_POSITION   1022 /* not used */
#define SQL_DESC_PARAMETER_SPECIFIC_CATALOG   1023 /* not used */
#define SQL_DESC_PARAMETER_SPECIFIC_SCHEMA    1024 /* not used */
#define SQL_DESC_PARAMETER_SPECIFIC_NAME      1025 /* not used */
#define SQL_DESC_UDT_CATALOG                  1026 /* not used */
#define SQL_DESC_UDT_SCHEMA                   1027 /* not used */
#define SQL_DESC_UDT_NAME                     1028 /* not used */
#define SQL_DESC_KEY_MEMBER                   1030
#define SQL_DESC_SCOPE_CATALOG                1033 /* not used */
#define SQL_DESC_SCOPE_SCHEMA                 1034 /* not used */
#define SQL_DESC_SCOPE_NAME                   1035 /* not used */
#define SQL_DESC_SPECIFIC_TYPE_CATALOG        1036 /* not used */
#define SQL_DESC_SPECIFIC_TYPE_SCHEMA         1037 /* not used */
#define SQL_DESC_SPECIFIC_TYPE_NAME           1038 /* not used */
#define SQL_DESC_CURRENT_TRANSFORM_GROUP      1039 /* not used */
#define SQL_DESC_CARDINALITY                  1040 /* not used */
#define SQL_DESC_DEGREE                       1041 /* not used */
#define SQL_DESC_LEVEL                        1042 /* always 0 */
#define SQL_DESC_RETURNED_CARDINALITY_POINTER 1043 /* not used */
#define SQL_DESC_USER_DEFINED_TYPE_CODE       1045 /* not used */

/*
 * Other descriptor values
 * ~~~~~~~~~~~~~~~~~~~~~~~
 */
#define SQL_DESC_ALLOC_AUTO 1 /* allocated with a statement */
#define SQL_DESC_ALLOC_USER 2 /* allocated with SQLAllocHandle */
#define SQL_NAMED           0 /* the column has a name */
#define SQL_UNNAMED         1 /* the column does not have a name */

/*
 * Free statement options
 * ~~~~~~~~~~~~~~~~~~~~~~
 *
 * The Option of SQLFreeStmt (and their ODBC names).
 */
#define SQL_CLOSE_CURSOR      0 /* close the cursor */
#define SQL_FREE_HANDLE       1 /* free the statement */
#define SQL_UNBIND_COLUMNS    2 /* unbind every column */
#define SQL_UNBIND_PARAMETERS 3 /* unbind every parameter */
#define SQL_REALLOCATE        4 /* forget the statement */
#define SQL_CLOSE             0 /* SQL_CLOSE_CURSOR */
#define SQL_DROP              1 /* SQL_FREE_HANDLE */
#define SQL_UNBIND            2 /* SQL_UNBIND_COLUMNS */
#define SQL_RESET_PARAMS      3 /* SQL_UNBIND_PARAMETERS */

/*
 * Nullability
 * ~~~~~~~~~~~
 */
#define SQL_NO_NULLS 0 /* the column is never NULL */
#define SQL_NULLABLE 1 /* the column may be NULL */

/*
 * Routines
 * --------
 */

/*
 * SQLAllocConnect is the same as SQLAllocHandle(SQL_HANDLE_DBC,
 * EnvironmentHandle, ConnectionHandle).
 */
SQLRETURN SQLAllocConnect(
    SQLHENV  EnvironmentHandle,
    SQLHDBC *ConnectionHandle
);

/*
 * SQLAllocEnv is the same as SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE,
 * EnvironmentHandle).
 */
SQLRETURN SQLAllocEnv(
    SQLHENV *EnvironmentHandle
);

/*
 * SQLAllocHandle allocates an environment (SQL_HANDLE_ENV), a connection
 * (SQL_HANDLE_DBC) for an environment, or a statement (SQL_HANDLE_STMT) or
 * descriptor (SQL_HANDLE_DESC, see SQLGetDescField) for an established
 * connection. InputHandle is SQL_NULL_HANDLE for an environment, otherwise it
 * is the environment or connection to allocate it for. You must free each
 * handle with SQLFreeHandle.
 *
 * For example::
 *
 *   SQLHENV env;
 *   SQLHDBC dbc;
 *   SQLHSTMT stmt;
 *
 *   SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env);
 *   SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc);
 *   SQLConnect(dbc, (SQLCHAR *)"test.vsql", SQL_NTS, NULL, 0, NULL, 0);
 *   SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt);
 */
SQLRETURN SQLAllocHandle(
    SQLSMALLINT  HandleType,
    SQLINTEGER   InputHandle,
    SQLINTEGER  *OutputHandle
);

/*
 * SQLAllocStmt is the same as SQLAllocHandle(SQL_HANDLE_STMT,
 * ConnectionHandle, StatementHandle).
 */
SQLRETURN SQLAllocStmt(
    SQLHDBC   ConnectionHandle,
    SQLHSTMT *StatementHandle
);

/*
 * SQLBindCol binds a column (the first column is 1), so that SQLFetch and
 * SQLFetchScroll set TargetValue (of TargetType, see SQLGetData) and
 * StrLen_or_Ind. With a SQL_DESC_ARRAY_SIZE (in the ARD) greater than 1, they
 * are arrays with an element for each row of the rowset. A null TargetValue
 * unbinds the column. BufferLength must be greater than 0.
 */
SQLRETURN SQLBindCol(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  ColumnNumber,
    SQLSMALLINT  TargetType,
    SQLPOINTER   TargetValue,
    SQLINTEGER   BufferLength,
    SQLINTEGER  *StrLen_or_Ind
);

/*
 * SQLBindParameter binds a dynamic parameter ("?", the first parameter is 1)
 * of a statement. ParameterType (such as SQL_VARCHAR or SQL_TYPE_DATE) is its
 * SQL data type. ColumnSize is the length of a string, or the precision of a
 * number (and DecimalDigits is its scale), or the fractional seconds of a
 * datetime (0 to 6). When the statement executes, ParameterValue (of ValueType,
 * see SQLGetData) is cast to that type, and then to the type of the dynamic
 * parameter (see SQLPrepare).
 *
 * For a ``SQL_INTERVAL_*`` ParameterType, ColumnSize is the length in
 * characters of the whole value as you write it. It is the sum of:
 *
 * - The digits of the leading field.
 * - The other fields with their separators (3 for each of "-MM", " HH" and
 *   ":MM", so 9 for " HH:MM:SS").
 * - The fractional seconds (DecimalDigits, and 1 for the period).
 * - 1 if the value starts with a sign.
 *
 * For example, ColumnSize is 7 for "1000-02" (SQL_INTERVAL_YEAR_TO_MONTH), and
 * 8 for "-1000-02". The leading field precision is the remainder of ColumnSize,
 * and it can be at most 8. Thus, ColumnSize can be any value from the length of
 * the value up to the length of the largest value of the type. That is 11 for
 * YEAR(8) TO MONTH or 24 for DAY(8) TO SECOND(6), and 1 more if the value has a
 * sign.
 *
 * A smaller ColumnSize is 22006 and a larger one (or 0) is 07001. SQLExecute
 * returns these errors, because SQLBindParameter always succeeds.
 * SQLDescribeCol gives the largest length with a sign (12 and 25 here). You can
 * give this length to SQLBindParameter for a value with a sign, or 1 less for a
 * value without a sign.
 *
 * Like any CAST, a character or binary string that is too long for either type
 * is cut to its length with a warning (SQL_SUCCESS_WITH_INFO and 01004, string
 * data, right truncation). The type of a dynamic parameter in "INSERT INTO t
 * (s) VALUES (?)" is the type of the column s. Thus, vsql cuts a value that is
 * too long for s before it stores the value. The same value as a literal is the
 * error (22001) of a store assignment instead. The rules are in:
 *
 * - ISO/IEC 9075-3:2003, 5.6, General Rules, 4.p
 * - ISO/IEC 9075-2:2023, 20.11, General Rules, 6.c.ii.2.B
 * - ISO/IEC 9075-2:2023, 6.13, General Rules, 11 to 13
 *
 * StrLen_or_Ind is the length in octets of a character string or a binary
 * string. It must be greater than zero or SQL_NTS, otherwise it is 07001
 * (ISO/IEC 9075-3:2003, 5.13, Syntax Rules, 12.c.i.3 and 12.c.i.4). SQL_NTS is
 * a null terminated string, which for a binary string is the octets before the
 * first X'00'. Thus, an empty string is SQL_NTS and an empty value, not a
 * length of 0.
 *
 * StrLen_or_Ind can also be SQL_NULL_DATA for a NULL, or SQL_DATA_AT_EXEC to
 * give the value with SQLParamData and SQLPutData. BufferLength is the size of
 * ParameterValue. InputOutputMode must be SQL_PARAM_MODE_IN (or
 * SQL_PARAM_MODE_INOUT, which is the same).
 *
 * For example::
 *
 *   SQLINTEGER x = 123;
 *
 *   SQLPrepare(stmt, (SQLCHAR *)"INSERT INTO foo (x) VALUES (?)", SQL_NTS);
 *   SQLBindParameter(stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER, SQL_INTEGER, 0,
 *                    0, &x, sizeof(x), NULL);
 *   SQLExecute(stmt);
 */
SQLRETURN SQLBindParameter(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  ParameterNumber,
    SQLSMALLINT  InputOutputMode,
    SQLSMALLINT  ValueType,
    SQLSMALLINT  ParameterType,
    SQLINTEGER   ColumnSize,
    SQLSMALLINT  DecimalDigits,
    SQLPOINTER   ParameterValue,
    SQLINTEGER   BufferLength,
    SQLINTEGER  *StrLen_or_Ind
);

/*
 * SQLCancel cancels a routine that runs on the statement on another thread,
 * and does not wait for it. The routine can execute a statement (such as with
 * SQLExecDirect). Then, the statement stops soon after, also when it waits for
 * the transaction of a different connection to finish. The routine returns
 * SQL_ERROR with HY008 (operation canceled). The statement has no effect, and
 * its transaction continues.
 *
 * Otherwise, SQLCancel clears the diagnostics of the statement. It also ends a
 * statement that waits for the values of its SQL_DATA_AT_EXEC parameters (see
 * SQLParamData).
 */
SQLRETURN SQLCancel(
    SQLHSTMT StatementHandle
);

/*
 * SQLCloseCursor closes the cursor that SQLExecDirect opened, so that you can
 * use the statement to execute a different statement.
 *
 * For example::
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
 *   SQLFetch(stmt);
 *   SQLCloseCursor(stmt);
 *   SQLExecDirect(stmt, (SQLCHAR *)"DROP TABLE foo", SQL_NTS);
 */
SQLRETURN SQLCloseCursor(
    SQLHSTMT StatementHandle
);

/*
 * SQLColAttribute reads a field of the IRD (see SQLGetDescField) for a column
 * of the executed statement (the first column is 1). CharacterAttribute
 * receives a string field (such as SQL_DESC_NAME, see SQLGetData for SQL_CHAR),
 * and NumericAttribute receives all other fields. SQL_DESC_TYPE is the same as
 * the DataType of SQLDescribeCol (such as SQL_TYPE_DATE). It returns
 * SQL_NO_DATA for a column after the last column.
 *
 * For example::
 *
 *   SQLINTEGER nullable;
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
 *   SQLColAttribute(stmt, 1, SQL_DESC_NULLABLE, NULL, 0, NULL, &nullable);
 */
SQLRETURN SQLColAttribute(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  ColumnNumber,
    SQLSMALLINT  FieldIdentifier,
    SQLCHAR     *CharacterAttribute,
    SQLSMALLINT  BufferLength,
    SQLSMALLINT *StringLength,
    SQLINTEGER  *NumericAttribute
);

/*
 * SQLColumnPrivileges would return a result set that describes the privileges
 * of columns.
 *
 * vsql does not have privileges, so it always returns SQL_ERROR. It examines
 * the arguments in the same way as SQLColumns (SQLSTATE 24000, HY009 or HY090).
 * Then, it returns SQLSTATE HYC00 (optional feature not implemented).
 */
SQLRETURN SQLColumnPrivileges(
    SQLHSTMT     StatementHandle,
    SQLCHAR     *CatalogName,
    SQLSMALLINT  NameLength1,
    SQLCHAR     *SchemaName,
    SQLSMALLINT  NameLength2,
    SQLCHAR     *TableName,
    SQLSMALLINT  NameLength3,
    SQLCHAR     *ColumnName,
    SQLSMALLINT  NameLength4
);

/*
 * SQLColumns returns a result set (like a query) that describes the columns of
 * tables, from the INFORMATION_SCHEMA. Its columns are TABLE_CAT, TABLE_SCHEM,
 * TABLE_NAME, COLUMN_NAME, DATA_TYPE (such as SQL_INTEGER), TYPE_NAME,
 * COLUMN_SIZE, BUFFER_LENGTH, DECIMAL_DIGITS, NUM_PREC_RADIX, NULLABLE,
 * REMARKS, COLUMN_DEF, SQL_DATA_TYPE, SQL_DATETIME_SUB, CHAR_OCTET_LENGTH,
 * ORDINAL_POSITION and IS_NULLABLE (and others, see the standard). REMARKS
 * is the comment of the column (see COMMENT), or NULL.
 *
 * Each name argument is a LIKE pattern (where "\" escapes "%" and "_"). A null
 * pointer (or a zero-length string) matches all values. If the
 * SQL_ATTR_METADATA_ID of the statement is SQL_TRUE, they are identifiers
 * instead. Then, they cannot be null pointers, and they are case insensitive if
 * they do not have quotes.
 *
 * For example::
 *
 *   SQLColumns(stmt, NULL, 0, NULL, 0, (SQLCHAR *)"FOO", SQL_NTS, NULL, 0);
 *   while (SQLFetch(stmt) == SQL_SUCCESS) {
 *     SQLGetData(stmt, 4, SQL_CHAR, name, sizeof(name), NULL);
 *   }
 */
SQLRETURN SQLColumns(
    SQLHSTMT     StatementHandle,
    SQLCHAR     *CatalogName,
    SQLSMALLINT  NameLength1,
    SQLCHAR     *SchemaName,
    SQLSMALLINT  NameLength2,
    SQLCHAR     *TableName,
    SQLSMALLINT  NameLength3,
    SQLCHAR     *ColumnName,
    SQLSMALLINT  NameLength4
);

/*
 * SQLConnect opens a database. ServerName is the path to the database file, or
 * ":memory:" for an in-memory database. An empty ServerName (or a null pointer,
 * or "DEFAULT") connects to a new in-memory database. UserName and
 * Authentication are not used. Each length is in octets, or SQL_NTS for a null
 * terminated string.
 *
 * The new connection becomes the current connection. When you use a statement,
 * descriptor or connection of a different connection, that connection becomes
 * the current connection. Each connection is a different database, and a
 * transaction can include more than one connection. While the current
 * connection has an active transaction, a statement on a different connection
 * starts a branch of the transaction there. SQLEndTran with any of these
 * connections ends all of the branches.
 *
 * For example::
 *
 *   SQLConnect(dbc, (SQLCHAR *)"test.vsql", SQL_NTS, NULL, 0, NULL, 0);
 */
SQLRETURN SQLConnect(
    SQLHDBC      ConnectionHandle,
    SQLCHAR     *ServerName,
    SQLSMALLINT  NameLength1,
    SQLCHAR     *UserName,
    SQLSMALLINT  NameLength2,
    SQLCHAR     *Authentication,
    SQLSMALLINT  NameLength3
);

/*
 * SQLCopyDesc replaces the fields and records of TargetDescHandle with those of
 * SourceDescHandle (except for SQL_DESC_ALLOC_TYPE). The target cannot be an
 * IRD (HY016, see SQLSetDescRec).
 */
SQLRETURN SQLCopyDesc(
    SQLHDESC SourceDescHandle,
    SQLHDESC TargetDescHandle
);

/*
 * SQLDataSources returns the ServerNames that SQLConnect accepts without a
 * file path: "DEFAULT" and ":memory:" (both are new in-memory databases).
 * Direction is SQL_FETCH_FIRST or SQL_FETCH_NEXT, and SQL_NO_DATA is returned
 * after the last one.
 *
 * For example::
 *
 *   SQLCHAR name[129], description[256];
 *
 *   SQLDataSources(env, SQL_FETCH_FIRST, name, sizeof(name), NULL,
 *                  description, sizeof(description), NULL);
 */
SQLRETURN SQLDataSources(
    SQLHENV      EnvironmentHandle,
    SQLSMALLINT  Direction,
    SQLCHAR     *ServerName,
    SQLSMALLINT  BufferLength1,
    SQLSMALLINT *NameLength1,
    SQLCHAR     *Description,
    SQLSMALLINT  BufferLength2,
    SQLSMALLINT *NameLength2
);

/*
 * SQLDescribeCol describes a column of the cursor (the first column is 1). The
 * name is a null terminated string. If the name is longer than BufferLength -
 * 1, SQLDescribeCol truncates it (SQL_SUCCESS_WITH_INFO). NameLength may be a
 * null pointer, otherwise SQLDescribeCol sets it to the length of the whole
 * name.
 *
 * DataType is one of the data type codes (such as SQL_DOUBLE, or SQL_TYPE_DATE
 * for a DATE). ColumnSize is the maximum length in octets of a string (4 for
 * each character), or the number of decimal digits of a number. For a datetime
 * or interval, it is the length of the largest value, with a sign (see
 * SQLBindParameter). DecimalDigits is the scale of a DECIMAL or NUMERIC, or the
 * fractional seconds of a datetime. Nullable is SQL_NO_NULLS or SQL_NULLABLE.
 * These values come from the IRD, see SQLGetDescField.
 *
 * For example::
 *
 *   SQLCHAR name[128];
 *   SQLSMALLINT type, digits, nullable;
 *   SQLINTEGER size;
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
 *   SQLDescribeCol(stmt, 1, name, sizeof(name), NULL, &type, &size, &digits,
 *                  &nullable);
 */
SQLRETURN SQLDescribeCol(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  ColumnNumber,
    SQLCHAR     *ColumnName,
    SQLSMALLINT  BufferLength,
    SQLSMALLINT *NameLength,
    SQLSMALLINT *DataType,
    SQLINTEGER  *ColumnSize,
    SQLSMALLINT *DecimalDigits,
    SQLSMALLINT *Nullable
);

/*
 * SQLDisconnect closes the database and frees the statements of the connection.
 * You must commit or roll back the transaction with SQLEndTran first. Then, you
 * can free the connection, or connect it again.
 *
 * For example::
 *
 *   SQLDisconnect(dbc);
 *   SQLFreeHandle(SQL_HANDLE_DBC, dbc);
 */
SQLRETURN SQLDisconnect(
    SQLHDBC ConnectionHandle
);

/*
 * SQLEndTran commits (SQL_COMMIT) or rolls back (SQL_ROLLBACK) the transaction
 * of a connection (SQL_HANDLE_DBC), or of all of the connections of an
 * environment (SQL_HANDLE_ENV). SQL_COMMIT_AND_CHAIN and SQL_ROLLBACK_AND_CHAIN
 * also start a new transaction. A rollback closes all of the cursors of the
 * connection. A commit closes only the cursors that are not holdable (see
 * SQL_ATTR_CURSOR_HOLDABLE).
 *
 * A transaction can include more than one connection of an environment. While
 * one connection has a transaction, the first statement on a different
 * connection starts a part of the transaction there. The part has the same
 * access mode and isolation level (if SET LOCAL TRANSACTION does not change
 * them first). SQLEndTran with any of these connections (or with the
 * environment) ends all of the parts.
 *
 * A commit examines the deferred constraints of all of the parts first. If one
 * of them fails, SQLEndTran rolls back all of the parts. But a commit of more
 * than one database is not atomic. If the commit of one database fails after
 * that (such as because of a disk error), the databases before it stay
 * committed.
 *
 * A statement that fails with a transaction rollback (class 40, such as a 40001
 * serialization failure) immediately rolls back the whole transaction. Then,
 * SQL_COMMIT (or SQL_COMMIT_AND_CHAIN) fails with the same SQLSTATE. It does
 * not succeed without a commit. SQL_ROLLBACK succeeds, and you can start a
 * different transaction.
 *
 * SQL_SAVEPOINT_NAME_ROLLBACK and SQL_SAVEPOINT_NAME_RELEASE use the savepoint
 * in SQL_ATTR_SAVEPOINT_NAME, of a connection (SQL_HANDLE_DBC) only. If the
 * savepoint does not exist, it is 3B001. SQLExecDirect with SAVEPOINT makes a
 * savepoint. A rollback closes all of the cursors of the connection that are
 * not holdable. This is the only way to roll back to a savepoint, because
 * SQLExecDirect cannot execute ROLLBACK TO SAVEPOINT (42000).
 *
 * For example::
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"SAVEPOINT a", SQL_NTS);
 *   SQLSetConnectAttr(dbc, SQL_ATTR_SAVEPOINT_NAME, (SQLPOINTER) "a", SQL_NTS);
 *   SQLEndTran(SQL_HANDLE_DBC, dbc, SQL_SAVEPOINT_NAME_ROLLBACK);
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"INSERT INTO foo (x) VALUES (1.23)",
 *                 SQL_NTS);
 *   SQLEndTran(SQL_HANDLE_DBC, dbc, SQL_COMMIT);
 */
SQLRETURN SQLEndTran(
    SQLSMALLINT HandleType,
    SQLINTEGER  Handle,
    SQLSMALLINT CompletionType
);

/*
 * SQLError reads the next diagnostic record that it did not read before, for
 * the last routine that you called with a handle. It uses StatementHandle if it
 * is a statement, otherwise ConnectionHandle if StatementHandle is
 * SQL_NULL_HANDLE, otherwise EnvironmentHandle if ConnectionHandle is
 * SQL_NULL_HANDLE. It returns SQL_NO_DATA (and Sqlstate is "00000") after the
 * last record. The other arguments are the same as SQLGetDiagRec.
 *
 * For example::
 *
 *   SQLCHAR sqlstate[6], msg[256];
 *
 *   while (SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE, stmt, sqlstate, NULL,
 *                   msg, sizeof(msg), NULL) == SQL_SUCCESS) {
 *     printf("%s %s\n", sqlstate, msg);
 *   }
 */
SQLRETURN SQLError(
    SQLHENV      EnvironmentHandle,
    SQLHDBC      ConnectionHandle,
    SQLHSTMT     StatementHandle,
    SQLCHAR     *Sqlstate,
    SQLINTEGER  *NativeError,
    SQLCHAR     *MessageText,
    SQLSMALLINT  BufferLength,
    SQLSMALLINT *TextLength
);

/*
 * SQLExecDirect executes an SQL statement. TextLength is the length in octets,
 * or SQL_NTS for a null terminated string. A query opens a cursor. Read the
 * rows with SQLFetch, and close the cursor with SQLCloseCursor before you
 * execute a different statement.
 *
 * If there is no transaction, SQLExecDirect starts one. You must end it with
 * SQLEndTran, thus SQLExecDirect cannot execute START TRANSACTION, COMMIT and
 * ROLLBACK (42000). That includes ROLLBACK TO SAVEPOINT, which is also a
 * ROLLBACK. Use SQLEndTran with SQL_SAVEPOINT_NAME_ROLLBACK and the savepoint
 * in SQL_ATTR_SAVEPOINT_NAME instead. SQLExecDirect can execute SAVEPOINT and
 * RELEASE SAVEPOINT.
 *
 * A "--" comment is also not permitted (42000). A DELETE, INSERT or UPDATE that
 * does not change rows returns SQL_NO_DATA (with no status record).
 *
 * For example::
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"CREATE TABLE foo (x DOUBLE PRECISION)",
 *                 SQL_NTS);
 *   SQLExecDirect(stmt, (SQLCHAR *)"INSERT INTO foo (x) VALUES (1.23)",
 *                 SQL_NTS);
 */
SQLRETURN SQLExecDirect(
    SQLHSTMT    StatementHandle,
    SQLCHAR    *StatementText,
    SQLINTEGER  TextLength
);

/*
 * SQLExecute executes the statement that SQLPrepare prepared, the same as
 * SQLExecDirect. You can execute it again. It returns SQL_NEED_DATA if a
 * parameter is SQL_DATA_AT_EXEC, see SQLParamData.
 */
SQLRETURN SQLExecute(
    SQLHSTMT StatementHandle
);

/*
 * SQLFetch moves the cursor to the next row. Read the row with SQLGetData (or
 * in the columns that you bound with SQLBindCol). It returns SQL_NO_DATA after
 * the last row.
 *
 * With an SQL_DESC_ARRAY_SIZE greater than 1 in the ARD, it fetches a rowset of
 * that many rows into the bound arrays. It sets the
 * SQL_DESC_ROWS_PROCESSED_POINTER of the IRD to the number of fetched rows. It
 * sets the SQL_DESC_ARRAY_STATUS_POINTER of the IRD (an SQLINTEGER array) to
 * the status of each row, such as SQL_ROW_SUCCESS or SQL_ROW_NO_ROW. If
 * SQLFetch cannot fetch a row (such as a number that is out of range), the row
 * is SQL_ROW_ERROR and SQLFetch returns SQL_SUCCESS_WITH_INFO (or SQL_ERROR if
 * it fetched no rows). The diagnostics of the row have the SQL_DIAG_ROW_NUMBER
 * and SQL_DIAG_COLUMN_NUMBER.
 *
 * For example::
 *
 *   SQLRETURN rc;
 *   SQLDOUBLE x;
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
 *   while ((rc = SQLFetch(stmt)) == SQL_SUCCESS) {
 *     SQLGetData(stmt, 1, SQL_DOUBLE, &x, 0, NULL);
 *   }
 */
SQLRETURN SQLFetch(
    SQLHSTMT StatementHandle
);

/*
 * SQLFetchScroll moves the cursor to a rowset (see SQL_FETCH_NEXT and the
 * others). Anything other than SQL_FETCH_NEXT needs SQL_ATTR_CURSOR_SCROLLABLE
 * to be SQL_SCROLLABLE. It returns SQL_NO_DATA when there is no rowset there.
 */
SQLRETURN SQLFetchScroll(
    SQLHSTMT    StatementHandle,
    SQLSMALLINT FetchOrientation,
    SQLINTEGER  FetchOffset
);

/*
 * SQLForeignKeys returns a result set that describes the columns of foreign
 * keys, from the INFORMATION_SCHEMA. With a PKTableName, it is the foreign keys
 * that reference the PRIMARY KEY of that table. With an FKTableName, it is the
 * foreign keys of that table (and the PRIMARY KEY or UNIQUE that each one
 * references). The names are not patterns.
 *
 * Its columns are UK_TABLE_CAT, UK_TABLE_SCHEM, UK_TABLE_NAME, UK_COLUMN_NAME,
 * FK_TABLE_CAT, FK_TABLE_SCHEM, FK_TABLE_NAME, FK_COLUMN_NAME,
 * ORDINAL_POSITION, UPDATE_RULE and DELETE_RULE (such as SQL_CASCADE),
 * FK_NAME, UK_NAME, DEFERABILITY and
 * UNIQUE_OR_PRIMARY ("UNIQUE " or "PRIMARY").
 */
SQLRETURN SQLForeignKeys(
    SQLHSTMT     StatementHandle,
    SQLCHAR     *PKCatalogName,
    SQLSMALLINT  NameLength1,
    SQLCHAR     *PKSchemaName,
    SQLSMALLINT  NameLength2,
    SQLCHAR     *PKTableName,
    SQLSMALLINT  NameLength3,
    SQLCHAR     *FKCatalogName,
    SQLSMALLINT  NameLength4,
    SQLCHAR     *FKSchemaName,
    SQLSMALLINT  NameLength5,
    SQLCHAR     *FKTableName,
    SQLSMALLINT  NameLength6
);

/*
 * SQLFreeConnect is the same as SQLFreeHandle(SQL_HANDLE_DBC,
 * ConnectionHandle).
 */
SQLRETURN SQLFreeConnect(
    SQLHDBC ConnectionHandle
);

/*
 * SQLFreeEnv is the same as SQLFreeHandle(SQL_HANDLE_ENV, EnvironmentHandle).
 */
SQLRETURN SQLFreeEnv(
    SQLHENV EnvironmentHandle
);

/*
 * SQLFreeHandle frees a handle from SQLAllocHandle. You must disconnect a
 * connection first, and you can free an environment only after its connections.
 * When you free a statement, it closes its cursor.
 *
 * For example::
 *
 *   SQLFreeHandle(SQL_HANDLE_STMT, stmt);
 *   SQLDisconnect(dbc);
 *   SQLFreeHandle(SQL_HANDLE_DBC, dbc);
 *   SQLFreeHandle(SQL_HANDLE_ENV, env);
 */
SQLRETURN SQLFreeHandle(
    SQLSMALLINT HandleType,
    SQLINTEGER  Handle
);

/*
 * SQLFreeStmt does one of the following, as Option tells it:
 *
 * =====================  ===============================================
 * Option                 What it does
 * =====================  ===============================================
 * SQL_CLOSE_CURSOR       closes the cursor, if there is one
 * SQL_FREE_HANDLE        the same as SQLFreeHandle(SQL_HANDLE_STMT, ...)
 * SQL_UNBIND_COLUMNS     unbinds every column
 * SQL_UNBIND_PARAMETERS  unbinds every parameter
 * SQL_REALLOCATE         closes the cursor and forgets the statement
 * =====================  ===============================================
 *
 * For example::
 *
 *   SQLFreeStmt(stmt, SQL_CLOSE_CURSOR);
 */
SQLRETURN SQLFreeStmt(
    SQLHSTMT    StatementHandle,
    SQLSMALLINT Option
);

/*
 * SQLGetConnectAttr reads an attribute of a connection:
 *
 * =======================  ===================================================
 * Attribute                Value
 * =======================  ===================================================
 * SQL_ATTR_AUTO_IPD        SQLINTEGER, always SQL_TRUE
 * SQL_ATTR_SAVEPOINT_NAME  string, see SQLGetData for SQL_CHAR
 * SQL_ATTR_AUTOCOMMIT      SQLINTEGER, SQL_AUTOCOMMIT_OFF or SQL_AUTOCOMMIT_ON
 * ``SQL_ATTR_VSQL_*``      SQLINTEGER, see SQLSetConnectAttr
 * =======================  ===================================================
 *
 * BufferLength and StringLength are only used for a string.
 */
SQLRETURN SQLGetConnectAttr(
    SQLHDBC     ConnectionHandle,
    SQLINTEGER  Attribute,
    SQLPOINTER  Value,
    SQLINTEGER  BufferLength,
    SQLINTEGER *StringLength
);

/*
 * SQLGetCursorName reads the name of the statement's cursor (see
 * SQLGetData for SQL_CHAR). A statement that does not have one is given a
 * unique name that starts with "SQL_CUR".
 */
SQLRETURN SQLGetCursorName(
    SQLHSTMT     StatementHandle,
    SQLCHAR     *CursorName,
    SQLSMALLINT  BufferLength,
    SQLSMALLINT *NameLength
);

/*
 * SQLGetData reads a column of the fetched row (the first column is 1), and
 * converts it to TargetType:
 *
 * ============  ==========================================
 * TargetType    C type
 * ============  ==========================================
 * SQL_CHAR      char[BufferLength], a null terminated string
 * SQL_SMALLINT  SQLSMALLINT
 * SQL_INTEGER   SQLINTEGER
 * SQL_BIGINT    SQLBIGINT
 * SQL_REAL      SQLREAL
 * SQL_DOUBLE    SQLDOUBLE
 * SQL_DEFAULT   the type of the column
 * SQL_ARD_TYPE  the SQL_DESC_TYPE of the column in the ARD
 * ============  ==========================================
 *
 * SQLGetData sets the SQL_DESC_TYPE of the column in the ARD (if the ARD has a
 * record for the column) to TargetType. SQLGetData cannot read a column that is
 * bound in the ARD (07009).
 *
 * SQLGetData uses BufferLength only for SQL_CHAR. It sets StrLen_or_Ind to
 * SQL_NULL_DATA for a NULL value. Thus, StrLen_or_Ind can be a null pointer
 * only when the value is not NULL. Otherwise, SQLGetData sets it to the length
 * of the string that is not read yet (or 0 for a number). A string that does
 * not fit returns SQL_SUCCESS_WITH_INFO. Then, the next SQLGetData call for the
 * same column reads the next piece.
 *
 * For example::
 *
 *   char buf[6];
 *   SQLINTEGER ind;
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"VALUES 'hello world'", SQL_NTS);
 *   SQLFetch(stmt);
 *   SQLGetData(stmt, 1, SQL_CHAR, buf, sizeof(buf), &ind);
 *   SQLGetData(stmt, 1, SQL_CHAR, buf, sizeof(buf), &ind);
 *   SQLGetData(stmt, 1, SQL_CHAR, buf, sizeof(buf), &ind);
 *
 * The first call returns SQL_SUCCESS_WITH_INFO with "hello" (ind is 11), the
 * second returns SQL_SUCCESS_WITH_INFO with " worl" (ind is 6), and the third
 * returns SQL_SUCCESS with "d" (ind is 1).
 */
SQLRETURN SQLGetData(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  ColumnNumber,
    SQLSMALLINT  TargetType,
    SQLPOINTER   TargetValue,
    SQLINTEGER   BufferLength,
    SQLINTEGER  *StrLen_or_Ind
);

/*
 * SQLGetDescField reads a field of a descriptor. A header field (such as
 * SQL_DESC_COUNT) ignores RecordNumber, and a record field (such as
 * SQL_DESC_TYPE) reads the record numbered from 1. It returns SQL_NO_DATA if
 * there is not a record with that number.
 *
 * Value is an SQLSMALLINT, an SQLINTEGER, a pointer or a string (see SQLGetData
 * for SQL_CHAR), as the field tells. A field that was never set is HY091. A
 * field that SQLGetDescField cannot read from that type of descriptor is also
 * HY091. You can read an IRD only after a statement executes.
 *
 * Each statement has four descriptors, which are its attributes:
 *
 * =======================  =======================================
 * Attribute                Descriptor
 * =======================  =======================================
 * SQL_ATTR_APP_ROW_DESC    the ARD, which binds the columns
 * SQL_ATTR_APP_PARAM_DESC  the APD, which binds the parameters
 * SQL_ATTR_IMP_ROW_DESC    the IRD, which describes the columns
 * SQL_ATTR_IMP_PARAM_DESC  the IPD, which describes the parameters
 * =======================  =======================================
 *
 * For example::
 *
 *   SQLHDESC ird;
 *   SQLSMALLINT type;
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
 *   SQLGetStmtAttr(stmt, SQL_ATTR_IMP_ROW_DESC, &ird, 0, NULL);
 *   SQLGetDescField(ird, 1, SQL_DESC_TYPE, &type, 0, NULL);
 */
SQLRETURN SQLGetDescField(
    SQLHDESC     DescriptorHandle,
    SQLSMALLINT  RecordNumber,
    SQLSMALLINT  FieldIdentifier,
    SQLPOINTER   Value,
    SQLINTEGER   BufferLength,
    SQLINTEGER  *StringLength
);

/*
 * SQLGetDescRec reads the SQL_DESC_NAME, SQL_DESC_TYPE,
 * SQL_DESC_DATETIME_INTERVAL_CODE (SubType), SQL_DESC_OCTET_LENGTH (Length),
 * SQL_DESC_PRECISION, SQL_DESC_SCALE and SQL_DESC_NULLABLE fields of a record
 * of a descriptor (the first record is 1). Each of them may be a null pointer.
 * It returns SQL_NO_DATA if there is not a record with that number.
 */
SQLRETURN SQLGetDescRec(
    SQLHDESC     DescriptorHandle,
    SQLSMALLINT  RecordNumber,
    SQLCHAR     *Name,
    SQLSMALLINT  BufferLength,
    SQLSMALLINT *NameLength,
    SQLSMALLINT *Type,
    SQLSMALLINT *SubType,
    SQLINTEGER  *Length,
    SQLSMALLINT *Precision,
    SQLSMALLINT *Scale,
    SQLSMALLINT *Nullable
);

/*
 * SQLGetDiagField reads one field of the diagnostics for the last routine that
 * you called with a handle (other than SQLError, SQLGetDiagField and
 * SQLGetDiagRec). A header field (such as SQL_DIAG_NUMBER, the number of
 * records) ignores RecordNumber, and a record field (such as SQL_DIAG_SQLSTATE)
 * reads the record numbered from 1. It returns SQL_NO_DATA if there is not a
 * record with that number.
 *
 * DiagInfo is an SQLSMALLINT for SQL_DIAG_RETURNCODE, an SQLINTEGER for the
 * other numbers, or a null terminated string. SQLGetDiagField truncates a
 * string to fit in BufferLength. StringLength may be a null pointer, otherwise
 * SQLGetDiagField sets it to the length of the whole string. The fields are:
 *
 * =================================  =========================================
 * Header field                       Value
 * =================================  =========================================
 * SQL_DIAG_NUMBER                    the number of records
 * SQL_DIAG_RETURNCODE                what the routine returned
 * SQL_DIAG_ROW_COUNT                 see SQLRowCount (only for statements)
 * SQL_DIAG_DYNAMIC_FUNCTION          such as "INSERT", or "" if the routine
 *                                    did not execute a statement
 * SQL_DIAG_DYNAMIC_FUNCTION_CODE     such as SQL_DIAG_INSERT, or 0
 * SQL_DIAG_TRANSACTIONS_COMMITTED    transactions committed by the routine
 * SQL_DIAG_TRANSACTIONS_ROLLED_BACK  transactions rolled back by the routine
 * SQL_DIAG_TRANSACTION_ACTIVE        1 if a transaction is active, or 0
 * SQL_DIAG_MORE                      1 if the statement raised more conditions
 *                                    than DIAGNOSTICS SIZE, or 0
 * =================================  =========================================
 *
 * =============================  ==========================================
 * Record field                   Value
 * =============================  ==========================================
 * SQL_DIAG_SQLSTATE              the SQLSTATE
 * SQL_DIAG_MESSAGE_TEXT          the message
 * SQL_DIAG_MESSAGE_LENGTH        the length of the message in characters
 * SQL_DIAG_MESSAGE_OCTET_LENGTH  the length of the message in octets
 * SQL_DIAG_CLASS_ORIGIN          "ISO 9075" if the class of the SQLSTATE is
 *                                from the standard, otherwise "vsql"
 * SQL_DIAG_SUBCLASS_ORIGIN       the same, for the subclass
 * SQL_DIAG_SERVER_NAME           the ServerName of the connection
 * SQL_DIAG_CONNECTION_NAME       the same as SQL_DIAG_SERVER_NAME
 * SQL_DIAG_CONDITION_NUMBER      the record number
 * SQL_DIAG_COLUMN_NUMBER         the column, or 0
 * SQL_DIAG_ROW_NUMBER            the row, or 0
 * SQL_DIAG_NATIVE_CODE           always 0
 * =============================  ==========================================
 *
 * Every other record field is "" (or 0 for
 * SQL_DIAG_PARAMETER_ORDINAL_POSITION).
 *
 * For example::
 *
 *   SQLINTEGER rows;
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"DELETE FROM foo", SQL_NTS);
 *   SQLGetDiagField(SQL_HANDLE_STMT, stmt, 0, SQL_DIAG_ROW_COUNT, &rows, 0,
 *                   NULL);
 */
SQLRETURN SQLGetDiagField(
    SQLSMALLINT  HandleType,
    SQLINTEGER   Handle,
    SQLSMALLINT  RecordNumber,
    SQLSMALLINT  DiagIdentifier,
    SQLPOINTER   DiagInfo,
    SQLSMALLINT  BufferLength,
    SQLSMALLINT *StringLength
);

/*
 * SQLGetDiagRec reads a diagnostic record (the first record is 1) for the last
 * routine that you called with the handle. It returns SQL_NO_DATA when there
 * are no more records. Sqlstate needs room for 6 octets. The message is a null
 * terminated string, which SQLGetDiagRec truncates to fit in BufferLength.
 * Sqlstate, NativeError, MessageText and TextLength may each be a null pointer.
 *
 * For example::
 *
 *   SQLCHAR sqlstate[6], msg[256];
 *
 *   if (SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM bar", SQL_NTS) ==
 *       SQL_ERROR) {
 *     SQLGetDiagRec(SQL_HANDLE_STMT, stmt, 1, sqlstate, NULL, msg,
 *                   sizeof(msg), NULL);
 *   }
 *
 * sqlstate is "42P01" and msg is "no such table: ...".
 */
SQLRETURN SQLGetDiagRec(
    SQLSMALLINT  HandleType,
    SQLINTEGER   Handle,
    SQLSMALLINT  RecordNumber,
    SQLCHAR     *Sqlstate,
    SQLINTEGER  *NativeError,
    SQLCHAR     *MessageText,
    SQLSMALLINT  BufferLength,
    SQLSMALLINT *TextLength
);

/*
 * SQLGetEnvAttr reads an attribute of an environment. The only one is
 * SQL_ATTR_OUTPUT_NTS (an SQLINTEGER), see SQLSetEnvAttr. BufferLength and
 * StringLength are not used.
 *
 * For example::
 *
 *   SQLINTEGER nts;
 *
 *   SQLGetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, &nts, 0, NULL);
 */
SQLRETURN SQLGetEnvAttr(
    SQLHENV     EnvironmentHandle,
    SQLINTEGER  Attribute,
    SQLPOINTER  Value,
    SQLINTEGER  BufferLength,
    SQLINTEGER *StringLength
);

/*
 * SQLGetFeatureInfo sets Supported to 1 if vsql supports a feature ("FEATURE"
 * with an id such as "E011") or a subfeature ("SUBFEATURE" with "E011" and
 * "01"), otherwise 0. An unknown feature, or a "PACKAGE", is HY024. It reads
 * the feature from the INFORMATION_SCHEMA.SQL_FEATURES view. See
 * https://vsql.readthedocs.io/en/latest/sql-compliance.html
 *
 * For example::
 *
 *   SQLSMALLINT supported;
 *
 *   SQLGetFeatureInfo(dbc, (SQLCHAR *)"FEATURE", SQL_NTS, (SQLCHAR *)"E011",
 *                     SQL_NTS, NULL, 0, &supported);
 */
SQLRETURN SQLGetFeatureInfo(
    SQLHDBC      ConnectionHandle,
    SQLCHAR     *FeatureType,
    SQLSMALLINT  FeatureTypeLength,
    SQLCHAR     *FeatureId,
    SQLSMALLINT  FeatureIdLength,
    SQLCHAR     *SubFeatureId,
    SQLSMALLINT  SubFeatureIdLength,
    SQLSMALLINT *Supported
);

/*
 * SQLGetFunctions sets Supported to 1 if vsql supports a routine (one of the
 * ``SQL_API_*`` FunctionIds), otherwise 0.
 *
 * For example::
 *
 *   SQLSMALLINT supported;
 *
 *   SQLGetFunctions(dbc, SQL_API_SQLFETCHSCROLL, &supported);
 */
SQLRETURN SQLGetFunctions(
    SQLHDBC      ConnectionHandle,
    SQLSMALLINT  FunctionId,
    SQLSMALLINT *Supported
);

/*
 * SQLGetInfo reads information about the connection and vsql. InfoType is one
 * of the SQLGetInfo InfoTypes, and each one is a string (written like
 * SQLGetData, with BufferLength and StringLength), an SQLSMALLINT or an
 * SQLINTEGER (see the constants).
 *
 * For example::
 *
 *   SQLCHAR version[64];
 *   SQLSMALLINT max_name;
 *
 *   SQLGetInfo(dbc, SQL_DBMS_VERSION, version, sizeof(version), NULL);
 *   SQLGetInfo(dbc, SQL_MAXIMUM_TABLE_NAME_LENGTH, &max_name, 0, NULL);
 */
SQLRETURN SQLGetInfo(
    SQLHDBC      ConnectionHandle,
    SQLSMALLINT  InfoType,
    SQLPOINTER   InfoValue,
    SQLSMALLINT  BufferLength,
    SQLSMALLINT *StringLength
);

/*
 * SQLGetLength would read the length of the value of a large object locator.
 *
 * The SQL/CLI does not have large object locators (only a custom function can
 * get one, see VSQLCreateFunction), so SQLGetLength always returns
 * SQL_ERROR. The SQLSTATE is HY010 (function sequence error) if the statement
 * was prepared or executed. It is HY024 (invalid attribute value) if
 * LocatorType is not SQL_BLOB_LOCATOR or SQL_CLOB_LOCATOR. Otherwise, it is
 * 0F001 (invalid locator specification).
 */
SQLRETURN SQLGetLength(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  LocatorType,
    SQLINTEGER   Locator,
    SQLINTEGER  *StringLength,
    SQLINTEGER  *IndicatorValue
);

/*
 * SQLGetParamData would read the value of a dynamic output parameter of a
 * CALL statement. vsql does not have procedures (or SQL_PARAM_MODE_OUT), so it
 * always returns SQL_ERROR with SQLSTATE HY010 (function sequence error).
 */
SQLRETURN SQLGetParamData(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  ParameterNumber,
    SQLSMALLINT  TargetType,
    SQLPOINTER   TargetValue,
    SQLINTEGER   BufferLength,
    SQLINTEGER  *StrLen_or_Ind
);

/*
 * SQLGetPosition would find a string in the value of a large object locator.
 *
 * The SQL/CLI does not have large object locators (only a custom function can
 * get one, see VSQLCreateFunction), so SQLGetPosition always returns
 * SQL_ERROR. The SQLSTATE is HY010 (function sequence error) if the statement
 * was prepared or executed. It is HY092 (invalid attribute identifier) if
 * LocatorType is not SQL_BLOB_LOCATOR or SQL_CLOB_LOCATOR. Otherwise, it is
 * 0F001 (invalid locator specification).
 */
SQLRETURN SQLGetPosition(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  LocatorType,
    SQLINTEGER   SourceLocator,
    SQLINTEGER   SearchLocator,
    SQLCHAR     *SearchLiteral,
    SQLINTEGER   SearchLiteralLength,
    SQLINTEGER   FromPosition,
    SQLINTEGER  *LocatedAt,
    SQLINTEGER  *IndicatorValue
);

/*
 * SQLGetSessionInfo reads the value of a <general value specification>, such as
 * CURRENT_USER (SQL_CURRENT_USER) or SESSION_USER (SQL_SESSION_USER), as a
 * string (see SQLGetData for SQL_CHAR). It selects the value with an implicit
 * SQLExecDirect. vsql does not support these values yet, so SQLGetSessionInfo
 * returns SQL_ERROR with the syntax error (42601).
 */
SQLRETURN SQLGetSessionInfo(
    SQLHDBC      ConnectionHandle,
    SQLSMALLINT  InfoType,
    SQLPOINTER   InfoValue,
    SQLSMALLINT  BufferLength,
    SQLSMALLINT *StringLength
);

/*
 * SQLGetStmtAttr reads an attribute of a statement (an SQLINTEGER), such as
 * SQL_ATTR_IMP_ROW_DESC (see SQLGetDescField) or SQL_ATTR_CURSOR_SCROLLABLE.
 * BufferLength and StringLength are not used.
 */
SQLRETURN SQLGetStmtAttr(
    SQLHSTMT    StatementHandle,
    SQLINTEGER  Attribute,
    SQLPOINTER  Value,
    SQLINTEGER  BufferLength,
    SQLINTEGER *StringLength
);

/*
 * SQLGetSubString would read part of the value of a large object locator.
 *
 * The SQL/CLI does not have large object locators (only a custom function can
 * get one, see VSQLCreateFunction), so SQLGetSubString always returns
 * SQL_ERROR. The SQLSTATE is HY010 (function sequence error) if the statement
 * was prepared or executed. It is HY024 (invalid attribute value) if
 * LocatorType is not SQL_BLOB_LOCATOR or SQL_CLOB_LOCATOR. Otherwise, it is
 * 0F001 (invalid locator specification).
 */
SQLRETURN SQLGetSubString(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  LocatorType,
    SQLINTEGER   SourceLocator,
    SQLINTEGER   FromPosition,
    SQLINTEGER   ForLength,
    SQLSMALLINT  TargetType,
    SQLPOINTER   TargetValue,
    SQLINTEGER   BufferLength,
    SQLINTEGER  *StringLength,
    SQLINTEGER  *IndicatorValue
);

/*
 * SQLGetTypeInfo returns a result set that describes a data type (such as
 * SQL_VARCHAR), or each data type (SQL_ALL_TYPES). Its columns are TYPE_NAME,
 * DATA_TYPE, COLUMN_SIZE, LITERAL_PREFIX, LITERAL_SUFFIX, CREATE_PARAMS,
 * NULLABLE, CASE_SENSITIVE, SEARCHABLE, UNSIGNED_ATTRIBUTE, FIXED_PREC_SCALE,
 * AUTO_UNIQUE_VALUE, LOCAL_TYPE_NAME, MINIMUM_SCALE, MAXIMUM_SCALE,
 * SQL_DATA_TYPE, SQL_DATETIME_SUB, NUM_PREC_RADIX and INTERVAL_PRECISION.
 */
SQLRETURN SQLGetTypeInfo(
    SQLHSTMT    StatementHandle,
    SQLSMALLINT DataType
);

/*
 * SQLMoreResults closes the cursor, and moves to the next result set of the
 * executed statement. There is only ever one, so it returns SQL_NO_DATA (with
 * SQLSTATE 02001).
 */
SQLRETURN SQLMoreResults(
    SQLHSTMT StatementHandle
);

/*
 * SQLNextResult opens the next result set of StatementHandle1 on
 * StatementHandle2. There is only ever one result set, so it returns
 * SQL_NO_DATA (with SQLSTATE 02001).
 */
SQLRETURN SQLNextResult(
    SQLHSTMT StatementHandle1,
    SQLHSTMT StatementHandle2
);

/*
 * SQLNumResultCols sets ColumnCount to the number of columns of the cursor, or
 * 0 for a statement that is not a query.
 *
 * For example::
 *
 *   SQLSMALLINT columns;
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM foo", SQL_NTS);
 *   SQLNumResultCols(stmt, &columns);
 */
SQLRETURN SQLNumResultCols(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT *ColumnCount
);

/*
 * SQLParamData gives the value of each SQL_DATA_AT_EXEC parameter, after
 * SQLExecute (or SQLExecDirect) returns SQL_NEED_DATA. It sets Value to the
 * ParameterValue of the next parameter and returns SQL_NEED_DATA. Then, give
 * the value with SQLPutData. After the last parameter, SQLParamData executes
 * the statement.
 *
 * SQLParamData (or SQLPutData) can fail before the statement executes, such as
 * when it cannot cast a value to the type of its parameter. Then, the statement
 * continues to wait for its parameters. Thus, all other routines on the
 * statement fail with HY010 until you call SQLCancel. A failure when the
 * statement executes (after the last parameter) ends the statement.
 *
 * For example::
 *
 *   SQLPOINTER p;
 *   SQLINTEGER at_exec = SQL_DATA_AT_EXEC;
 *
 *   SQLBindParameter(stmt, 1, SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR, 100,
 *                    0, NULL, 0, &at_exec);
 *   if (SQLExecute(stmt) == SQL_NEED_DATA) {
 *     while (SQLParamData(stmt, &p) == SQL_NEED_DATA) {
 *       SQLPutData(stmt, (SQLPOINTER) "hello ", SQL_NTS);
 *       SQLPutData(stmt, (SQLPOINTER) "world", SQL_NTS);
 *     }
 *   }
 */
SQLRETURN SQLParamData(
    SQLHSTMT    StatementHandle,
    SQLPOINTER *Value
);

/*
 * SQLPrepare prepares a statement, so that SQLExecute can execute it (one or
 * more times). It may have dynamic parameters ("?"), see SQLBindParameter.
 * SQLPrepare returns a syntax error, but SQLExecute returns the other errors
 * (such as a table that does not exist). The same statements are permitted as
 * for SQLExecDirect.
 *
 * vsql finds the type of each dynamic parameter from where you use it, such as
 * the type of x in "x = ?" (see "Prepared Statements" in the docs). If vsql
 * cannot find the type (such as in "? + ?"), it is a syntax error. The IPD
 * (SQL_ATTR_IMP_PARAM_DESC) has a record for each dynamic parameter, with its
 * type, so SQL_DESC_COUNT is the number of parameters. SQLBindParameter
 * replaces the record. A parameter keeps its record when vsql cannot find its
 * type until the statement executes (such as when its table does not exist
 * yet).
 */
SQLRETURN SQLPrepare(
    SQLHSTMT    StatementHandle,
    SQLCHAR    *StatementText,
    SQLINTEGER  TextLength
);

/*
 * SQLPrimaryKeys returns a result set that describes the columns of the
 * PRIMARY KEY of a table (TableName cannot be a null pointer). Its columns are
 * TABLE_CAT, TABLE_SCHEM, TABLE_NAME, COLUMN_NAME, ORDINAL_POSITION and
 * PK_NAME. The names are not patterns.
 */
SQLRETURN SQLPrimaryKeys(
    SQLHSTMT     StatementHandle,
    SQLCHAR     *CatalogName,
    SQLSMALLINT  NameLength1,
    SQLCHAR     *SchemaName,
    SQLSMALLINT  NameLength2,
    SQLCHAR     *TableName,
    SQLSMALLINT  NameLength3
);

/*
 * SQLPutData gives the value of the SQL_DATA_AT_EXEC parameter, see
 * SQLParamData. StrLen_or_Ind is the length of a string (or SQL_NTS), or
 * SQL_NULL_DATA. To give a string in pieces, call SQLPutData again.
 */
SQLRETURN SQLPutData(
    SQLHSTMT   StatementHandle,
    SQLPOINTER Data,
    SQLINTEGER StrLen_or_Ind
);

/*
 * SQLRowCount sets RowCount to the number of rows that the last executed
 * statement inserted, updated or deleted, or 0 for all other statements.
 *
 * For example::
 *
 *   SQLINTEGER rows;
 *
 *   SQLExecDirect(stmt, (SQLCHAR *)"DELETE FROM foo", SQL_NTS);
 *   SQLRowCount(stmt, &rows);
 */
SQLRETURN SQLRowCount(
    SQLHSTMT    StatementHandle,
    SQLINTEGER *RowCount
);

/*
 * SQLSetConnectAttr sets an attribute of a connection:
 *
 * =======================  ===================================================
 * Attribute                Value
 * =======================  ===================================================
 * SQL_ATTR_SAVEPOINT_NAME  a string of StringLength octets, or SQL_NTS
 * SQL_ATTR_AUTOCOMMIT      SQLINTEGER, SQL_AUTOCOMMIT_OFF or SQL_AUTOCOMMIT_ON
 * =======================  ===================================================
 *
 * SQL_ATTR_AUTOCOMMIT is not in the standard (it is the same as in ODBC). With
 * the default (SQL_AUTOCOMMIT_OFF), the first statement starts a transaction
 * that continues until SQLEndTran.
 *
 * With SQL_AUTOCOMMIT_ON, vsql commits a transaction that a statement started,
 * when the statement is complete and no cursor of the connection is open. Thus,
 * vsql commits a query when you close its cursor (with SQLCloseCursor,
 * SQLFreeStmt, SQLFreeHandle or SQLMoreResults). vsql rolls back a statement
 * that fails. vsql does not commit a transaction that SQLStartTran started
 * until SQLEndTran. When you set SQL_AUTOCOMMIT_ON, vsql commits the active
 * transaction, if there is one.
 *
 * The ``SQL_ATTR_VSQL_*`` attributes are also not in the standard. They are the
 * options that SQLConnect uses to open the connection. Thus, you can set them
 * only before SQLConnect (or after SQLDisconnect), otherwise it is HY011. Each
 * is an SQLINTEGER (an invalid value is HY024):
 *
 * ==================================  =========================================
 * Attribute                           Value
 * ==================================  =========================================
 * SQL_ATTR_VSQL_LOCK_TIMEOUT          how long (in milliseconds) a SERIALIZABLE
 *                                     transaction (also a statement
 *                                     outside of a transaction) waits for
 *                                     another connection's SERIALIZABLE
 *                                     transaction to finish, before it fails
 *                                     with 40001. 0 does not wait.
 * SQL_ATTR_VSQL_CREATE_INDEX_TIMEOUT  how long (in milliseconds) CREATE INDEX
 *                                     waits for transactions that changed the
 *                                     table, before 55P03.
 * SQL_ATTR_VSQL_ISOLATION_LEVEL       the isolation level (one of the
 *                                     SQLStartTran IsolationLevels) of a
 *                                     transaction that is not given one by
 *                                     SQLStartTran, START TRANSACTION or SET
 *                                     TRANSACTION.
 * SQL_ATTR_VSQL_CACHE_SIZE            the number of pages of the file that are
 *                                     kept in memory (0 for none).
 * SQL_ATTR_VSQL_PAGE_SIZE             the size of a page (17 to 65535 octets),
 *                                     only for :memory: and a new file.
 * SQL_ATTR_VSQL_FULL_FSYNC            SQL_TRUE to sync with F_FULLFSYNC on
 *                                     macOS (it does nothing elsewhere), so
 *                                     that commits survive a power failure.
 * ==================================  =========================================
 *
 * For example::
 *
 *   SQLINTEGER timeout = 0;
 *   SQLSetConnectAttr(dbc, SQL_ATTR_VSQL_LOCK_TIMEOUT, &timeout, 0);
 *   SQLConnect(dbc, (SQLCHAR *)"test.vsql", SQL_NTS, NULL, 0, NULL, 0);
 */
SQLRETURN SQLSetConnectAttr(
    SQLHDBC    ConnectionHandle,
    SQLINTEGER Attribute,
    SQLPOINTER Value,
    SQLINTEGER StringLength
);

/*
 * SQLSetCursorName names the statement's cursor. The name is an identifier
 * (that does not start with SQL_CUR or SQLCUR), and two statements of a
 * connection cannot have the same name. Another statement of the connection
 * can change the current row of the cursor (the CURRENT OF POSITION row of the
 * rowset) with a positioned DELETE or UPDATE::
 *
 *   SQLSetCursorName(stmt, (SQLCHAR *)"c", SQL_NTS);
 *   SQLExecDirect(stmt, (SQLCHAR *)"SELECT * FROM t", SQL_NTS);
 *   SQLFetch(stmt);
 *   SQLExecDirect(stmt2, (SQLCHAR *)"DELETE FROM t WHERE CURRENT OF c",
 *                 SQL_NTS);
 *
 * The cursor must be open at that time. You can execute a statement that
 * SQLPrepare prepared again while the same statement opens the cursor again.
 * But the prepared statement stops when the cursor closes (when you prepare or
 * execute a different statement on stmt, or free stmt).
 */
SQLRETURN SQLSetCursorName(
    SQLHSTMT     StatementHandle,
    SQLCHAR     *CursorName,
    SQLSMALLINT  NameLength
);

/*
 * SQLSetDescField sets a field of a descriptor (see SQLGetDescField). A record
 * field adds records up to RecordNumber. Value points to an SQLSMALLINT or
 * SQLINTEGER field, a pointer field is Value itself, and a string is
 * BufferLength octets (or SQL_NTS). When you set SQL_DESC_TYPE, SQLSetDescField
 * resets the length, precision and scale for the type. It also resets
 * SQL_DESC_DATA_POINTER (which must have a C type, otherwise it is HY021). You
 * cannot set the fields of an IRD (HY091).
 *
 * For example::
 *
 *   SQLHDESC ard;
 *   SQLDOUBLE x;
 *   SQLSMALLINT type = SQL_DOUBLE;
 *
 *   SQLGetStmtAttr(stmt, SQL_ATTR_APP_ROW_DESC, &ard, 0, NULL);
 *   SQLSetDescField(ard, 1, SQL_DESC_TYPE, &type, 0);
 *   SQLSetDescField(ard, 1, SQL_DESC_DATA_POINTER, &x, 0);
 */
SQLRETURN SQLSetDescField(
    SQLHDESC    DescriptorHandle,
    SQLSMALLINT RecordNumber,
    SQLSMALLINT FieldIdentifier,
    SQLPOINTER  Value,
    SQLINTEGER  BufferLength
);

/*
 * SQLSetDescRec sets the SQL_DESC_TYPE, SQL_DESC_DATETIME_INTERVAL_CODE
 * (SubType), SQL_DESC_PRECISION, SQL_DESC_SCALE, SQL_DESC_DATA_POINTER (Data),
 * SQL_DESC_OCTET_LENGTH_POINTER (StringLength) and SQL_DESC_INDICATOR_POINTER
 * (Indicator) fields of a record (the first record is 1). Length is the
 * SQL_DESC_LENGTH of an IPD, and the SQL_DESC_OCTET_LENGTH of the other
 * descriptors. SQLSetDescRec sets StringLength and Indicator only if they are
 * not null pointers.
 *
 * You cannot change an IRD. The standard names this condition ("cannot modify
 * an implementation row descriptor") but does not give it a SQLSTATE, so it is
 * HY016, the same as ODBC.
 */
SQLRETURN SQLSetDescRec(
    SQLHDESC     DescriptorHandle,
    SQLSMALLINT  RecordNumber,
    SQLSMALLINT  Type,
    SQLSMALLINT  SubType,
    SQLINTEGER   Length,
    SQLSMALLINT  Precision,
    SQLSMALLINT  Scale,
    SQLPOINTER   Data,
    SQLINTEGER  *StringLength,
    SQLINTEGER  *Indicator
);

/*
 * SQLSetEnvAttr sets an attribute of an environment, before it has connections.
 * The only attribute is SQL_ATTR_OUTPUT_NTS. With SQL_TRUE (the default), each
 * string that a routine returns is a null terminated string. SQL_FALSE does not
 * add the null terminator. Value points to an SQLINTEGER, and StringLength is
 * not used.
 *
 * With SQL_FALSE, a routine that returns a string accepts a buffer length of 0.
 * The routine copies nothing, but it returns the length, and a value that is
 * not empty is 01004 (string data, right truncation). Thus, a program can get
 * the length first. The standard makes a buffer length that is not greater than
 * zero HY090, which it is with a null terminator. A null pointer for the string
 * is still HY009, if the routine does not permit it.
 *
 * For example::
 *
 *   SQLINTEGER nts = SQL_FALSE;
 *
 *   SQLSetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, &nts, 0);
 */
SQLRETURN SQLSetEnvAttr(
    SQLHENV    EnvironmentHandle,
    SQLINTEGER Attribute,
    SQLPOINTER Value,
    SQLINTEGER StringLength
);

/*
 * SQLSetStmtAttr sets an attribute of a statement. Value points to an
 * SQLINTEGER (or an SQLHDESC), and StringLength is not used. The attributes
 * are:
 *
 * ============================  ========================================
 * Attribute                     Value
 * ============================  ========================================
 * SQL_ATTR_APP_ROW_DESC         a descriptor from SQLAllocHandle, or the
 *                               statement's own one
 * SQL_ATTR_APP_PARAM_DESC       a descriptor from SQLAllocHandle, or the
 *                               statement's own one
 * SQL_ATTR_CURSOR_SCROLLABLE    SQL_NONSCROLLABLE or SQL_SCROLLABLE
 * SQL_ATTR_CURSOR_SENSITIVITY   SQL_ASENSITIVE or SQL_INSENSITIVE
 * SQL_ATTR_CURSOR_HOLDABLE      SQL_NONHOLDABLE or SQL_HOLDABLE
 * SQL_ATTR_METADATA_ID          SQL_FALSE or SQL_TRUE
 * SQL_ATTR_NEST_DESCRIPTOR      SQL_FALSE or SQL_TRUE
 * SQL_ATTR_CURRENT_OF_POSITION  the row of the rowset
 * ============================  ========================================
 *
 * You cannot change the cursor attributes while a cursor is open. Each cursor
 * is a copy of the result, so you cannot open a SQL_SENSITIVE cursor (36001).
 *
 * For example::
 *
 *   SQLINTEGER holdable = SQL_NONHOLDABLE;
 *
 *   SQLSetStmtAttr(stmt, SQL_ATTR_CURSOR_HOLDABLE, &holdable, 0);
 */
SQLRETURN SQLSetStmtAttr(
    SQLHSTMT   StatementHandle,
    SQLINTEGER Attribute,
    SQLPOINTER Value,
    SQLINTEGER StringLength
);

/*
 * SQLSpecialColumns returns a result set that describes the columns that
 * identify a row of a table (SQL_BEST_ROWID). They are the columns of its
 * PRIMARY KEY. If the table has no PRIMARY KEY, they are the columns of the
 * UNIQUE constraint that has the fewest columns, all NOT NULL (if two have the
 * same number of columns, the first by constraint name). Its columns are SCOPE
 * (always SQL_SCOPE_SESSION), COLUMN_NAME, DATA_TYPE, TYPE_NAME, COLUMN_SIZE,
 * BUFFER_LENGTH, DECIMAL_DIGITS and PSEUDO_COLUMN (always SQL_PC_NOT_PSEUDO).
 * Scope is the minimum SCOPE, and Nullable is SQL_NO_NULLS or SQL_NULLABLE
 * (the columns are never NULL).
 */
SQLRETURN SQLSpecialColumns(
    SQLHSTMT     StatementHandle,
    SQLSMALLINT  IdentifierType,
    SQLCHAR     *CatalogName,
    SQLSMALLINT  NameLength1,
    SQLCHAR     *SchemaName,
    SQLSMALLINT  NameLength2,
    SQLCHAR     *TableName,
    SQLSMALLINT  NameLength3,
    SQLSMALLINT  Scope,
    SQLSMALLINT  Nullable
);

/*
 * SQLStartTran starts a transaction for a connection (SQL_HANDLE_DBC), which
 * becomes the current connection (see SQLConnect). For an environment
 * (SQL_HANDLE_ENV), the transaction starts in the first of its connections that
 * executes a statement (it is 25001 if one of them already has a transaction).
 * SQLExecDirect also starts a transaction when there is no transaction. But some
 * statements do not start one, such as SET SCHEMA.
 * SQL_TRANSACTION_READ_UNCOMMITTED must be SQL_TRANSACTION_READ_ONLY, otherwise
 * it is 42601. The DIAGNOSTICS SIZE of the transaction is the value that a SET
 * TRANSACTION before it set, if there was one.
 *
 * After a connection takes the transaction of an environment, you cannot use
 * the other connections until SQLEndTran ends it. Before that, you can use any
 * of the connections. SQLEndTran does not end the transaction then (none of the
 * connections has a transaction to end), and a different SQLStartTran (for the
 * environment or one of its connections) replaces it. SQLStartTran with a
 * connection while the transaction is active on a different connection is
 * 25001.
 *
 * For example::
 *
 *   SQLStartTran(SQL_HANDLE_DBC, dbc, SQL_TRANSACTION_READ_WRITE,
 *                SQL_TRANSACTION_READ_COMMITTED);
 */
SQLRETURN SQLStartTran(
    SQLSMALLINT HandleType,
    SQLINTEGER  Handle,
    SQLINTEGER  AccessMode,
    SQLINTEGER  IsolationLevel
);

/*
 * SQLTablePrivileges would return a result set that describes the privileges of
 * tables.
 *
 * vsql does not have privileges, so it always returns SQL_ERROR. It examines
 * the arguments in the same way as SQLTables (SQLSTATE 24000, HY009 or HY090).
 * Then, it returns SQLSTATE HYC00 (optional feature not implemented).
 */
SQLRETURN SQLTablePrivileges(
    SQLHSTMT     StatementHandle,
    SQLCHAR     *CatalogName,
    SQLSMALLINT  NameLength1,
    SQLCHAR     *SchemaName,
    SQLSMALLINT  NameLength2,
    SQLCHAR     *TableName,
    SQLSMALLINT  NameLength3
);

/*
 * SQLTables returns a result set that describes tables, from the
 * INFORMATION_SCHEMA. Its columns are TABLE_CAT, TABLE_SCHEM, TABLE_NAME,
 * TABLE_TYPE ("TABLE", "VIEW" or "SYSTEM TABLE"), REMARKS, SELF_REF_COLUMN,
 * REF_GENERATION, UDT_CAT, UDT_SCHEM and UDT_NAME. The name arguments are the
 * same as SQLColumns. TableType is a comma-separated list of types (each type
 * can have quotes), or a null pointer for all types. REMARKS is the comment of
 * the table (see COMMENT), or NULL.
 *
 * SQL_ALL_CATALOGS (with no SchemaName or TableName) returns the catalogs,
 * SQL_ALL_SCHEMAS (with no CatalogName or TableName) returns the schemas, and
 * SQL_ALL_TABLE_TYPES (with no other names) returns the table types.
 *
 * For example::
 *
 *   SQLTables(stmt, NULL, 0, (SQLCHAR *)"PUBLIC", SQL_NTS, NULL, 0,
 *             (SQLCHAR *)"TABLE", SQL_NTS);
 */
SQLRETURN SQLTables(
    SQLHSTMT     StatementHandle,
    SQLCHAR     *CatalogName,
    SQLSMALLINT  NameLength1,
    SQLCHAR     *SchemaName,
    SQLSMALLINT  NameLength2,
    SQLCHAR     *TableName,
    SQLSMALLINT  NameLength3,
    SQLCHAR     *TableType,
    SQLSMALLINT  NameLength4
);

/*
 * Custom functions
 * ----------------
 *
 * These are not part of the SQL/CLI, so their names start with VSQL instead of
 * SQL. VSQLCreateFunction registers a C function as the body of an SQL function
 * on an established connection, until you disconnect it. CreateFunction is a
 * CREATE FUNCTION statement (ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>)
 * whose body is EXTERNAL. It must have LANGUAGE C and NO SQL::
 *
 *   CREATE FUNCTION <name> ( [ [ <parameter name> ] <data type> [ AS LOCATOR ]
 *                              [ , ... ] ] )
 *     RETURNS <data type> [ AS LOCATOR ]
 *     <routine characteristic>...
 *     EXTERNAL [ NAME <external routine name> ] [ PARAMETER STYLE SQL ]
 *     [ EXTERNAL SECURITY { DEFINER | INVOKER | IMPLEMENTATION DEFINED } ]
 *
 * The <routine characteristic>s can be in any order, and you can give each one
 * only once:
 *
 * ==============================  ===========================================
 * Characteristic                  Meaning
 * ==============================  ===========================================
 * LANGUAGE C                      Required (without it, it is LANGUAGE SQL,
 *                                 which cannot be EXTERNAL).
 * NO SQL                          Required, since the C function cannot use
 *                                 the database.
 * CALLED ON NULL INPUT            The default: the C function is called even
 *                                 when an argument is NULL.
 * RETURNS NULL ON NULL INPUT      The C function is not called when any
 *                                 argument is NULL, and the result is NULL.
 * NOT DETERMINISTIC               The default.
 * PARAMETER STYLE SQL             The default.
 * ==============================  ===========================================
 *
 * A function with DETERMINISTIC must always give the same result for the same
 * arguments (vsql cannot check this). Then a CHECK constraint or a generated
 * column can call it. If all of the arguments are
 * constants, vsql does not call it for each row. It uses the result of one call.
 * vsql also does not call it again in a statement for arguments that an earlier
 * row had.
 *
 * You can qualify the name with the VSQL schema, which has all of the
 * functions. The external routine name is only for the
 * INFORMATION_SCHEMA.ROUTINES view. If you do not give it, it is the name of
 * the function. The EXTERNAL SECURITY is the SECURITY_TYPE of the view. If you
 * do not give it, it is IMPLEMENTATION DEFINED. It has no other effect,
 * because vsql does not have privileges.
 *
 * For example (or see Custom function macros for a shorter way)::
 *
 *   SQLRETURN no_pennies(VSQLHFUNC Call, SQLSMALLINT ArgumentCount,
 *                        SQLPOINTER UserData) {
 *     SQLDOUBLE amount;
 *     SQLINTEGER ind;
 *
 *     (void)ArgumentCount;
 *     (void)UserData;
 *     if (VSQLGetArgument(Call, 1, SQL_DOUBLE, &amount, 0, &ind) != SQL_SUCCESS) {
 *       return SQL_ERROR;
 *     }
 *     if (ind == SQL_NULL_DATA) {
 *       return SQL_SUCCESS; // the result is NULL
 *     }
 *     if (amount < 0) {
 *       VSQLSetError(Call, (SQLCHAR *)"22003", (SQLCHAR *)"amount is negative",
 *                    SQL_NTS);
 *       return SQL_ERROR;
 *     }
 *
 *     amount = round(amount / 0.05) * 0.05;
 *     return VSQLSetResult(Call, SQL_DOUBLE, &amount, 0);
 *   }
 *
 *   VSQLCreateFunction(dbc,
 *                      (SQLCHAR *)"CREATE FUNCTION no_pennies(amount DOUBLE PRECISION) "
 *                                 "RETURNS DOUBLE PRECISION LANGUAGE C NO SQL EXTERNAL",
 *                      SQL_NTS, no_pennies, NULL);
 *
 * A function with the same name and parameter types as a function that already
 * exists is an error 42723. A statement that is not valid SQL is an error
 * 42601. Examples are a statement without ``LANGUAGE C`` or ``NO SQL``, or
 * with a characteristic two times. A valid statement that vsql does not
 * support is an error 0A000. Examples are a different ``LANGUAGE``,
 * ``CONTAINS SQL``, ``READS SQL DATA``, ``MODIFIES SQL DATA``,
 * ``PARAMETER STYLE GENERAL``, ``SPECIFIC``, or a schema
 * other than ``VSQL``. You cannot run ``CREATE FUNCTION`` as a statement
 * (0A000), because it has no C function.
 *
 * A BLOB or CLOB parameter can be AS LOCATOR. Then the C function gets a
 * locator (an SQLINTEGER) that identifies the value, not the value. Similarly,
 * a function that RETURNS a BLOB or CLOB AS LOCATOR sets a locator as its
 * result, and the result is the value that the locator identifies. A locator
 * is valid until the transaction ends, or until a rollback to a savepoint
 * before it. A locator that is not valid is an error 0F001. Only a BLOB or
 * CLOB can be AS LOCATOR (otherwise, it is an error 42601).
 *
 * Each time a statement calls the SQL function, vsql calls the C function on
 * the same thread. It does not call it for RETURNS NULL ON NULL INPUT when an
 * argument is NULL. The C function gets a VSQLHFUNC for the call, the number of
 * arguments, and the UserData that you registered with it. The VSQLHFUNC is
 * valid only until the C function returns. The C function can:
 *
 * - Describe the type of each parameter with VSQLDescribeArgument.
 * - Get the arguments with VSQLGetArgument.
 * - Set the result with VSQLSetResult (if it does not, the result is NULL).
 *
 * Then, it returns SQL_SUCCESS. Or it returns SQL_ERROR, and the statement
 * fails with the exception condition from VSQLSetError, or from a VSQL routine
 * that failed, or 38000 (external routine exception).
 *
 * While the C function runs, the statement that called it continues to run.
 * Thus, the C function must not call a different routine with a handle of the
 * same SQL-environment. That routine would wait for the statement forever.
 */
typedef SQLINTEGER VSQLHFUNC;
typedef SQLRETURN (*VSQLFUNCTION)(
    VSQLHFUNC    Call,
    SQLSMALLINT  ArgumentCount,
    SQLPOINTER   UserData
);

SQLRETURN VSQLCreateFunction(
    SQLHDBC      ConnectionHandle,
    SQLCHAR     *CreateFunction,
    SQLSMALLINT  CreateFunctionLength,
    VSQLFUNCTION Function,
    SQLPOINTER   UserData
);

/*
 * VSQLDescribeArgument describes the type of parameter ArgumentNumber (the
 * first parameter is 1) of the function, in the same way as SQLDescribeCol
 * describes a column:
 *
 * - DataType is the concise type code (such as SQL_INTEGER or SQL_TYPE_DATE).
 *   It is SQL_BLOB_LOCATOR or SQL_CLOB_LOCATOR for a parameter that is AS
 *   LOCATOR, which is described as an INTEGER.
 * - ArgumentSize is its column size (such as the length of a VARCHAR, or the
 *   precision of a NUMERIC).
 * - DecimalDigits is the scale of a NUMERIC or DECIMAL, or the fractional
 *   seconds precision of a datetime or interval (otherwise 0).
 *
 * An ArgumentNumber that the function does not have is an error 07009.
 *
 * For example, for a NUMERIC(5, 2) parameter::
 *
 *   SQLSMALLINT type, digits;
 *   SQLINTEGER size;
 *   VSQLDescribeArgument(call, 1, &type, &size, &digits);
 *   // type is SQL_NUMERIC, size is 5 and digits is 2
 */
SQLRETURN VSQLDescribeArgument(
    VSQLHFUNC     Call,
    SQLSMALLINT   ArgumentNumber,
    SQLSMALLINT  *DataType,
    SQLINTEGER   *ArgumentSize,
    SQLSMALLINT  *DecimalDigits
);

/*
 * VSQLGetArgument gets argument ArgumentNumber (the first argument is 1) of the
 * call, and converts it to TargetType in the same way as SQLGetData converts a
 * column (SQL_DEFAULT is the type of the parameter). It sets StrLen_or_Ind to
 * SQL_NULL_DATA for a NULL. Thus, StrLen_or_Ind can be a null pointer only if
 * the argument is not NULL, otherwise it is 22002. If a string does not fit in
 * BufferLength octets, VSQLGetArgument truncates it and returns
 * SQL_SUCCESS_WITH_INFO. It sets StrLen_or_Ind to the whole length of the
 * string, so you can get it again with a larger buffer. The TargetType of a
 * locator can also be its locator type (SQL_BLOB_LOCATOR or SQL_CLOB_LOCATOR),
 * which is the same as SQL_INTEGER.
 *
 * For example::
 *
 *   SQLDOUBLE amount;
 *   SQLINTEGER ind;
 *   VSQLGetArgument(call, 1, SQL_DOUBLE, &amount, 0, &ind);
 */
SQLRETURN VSQLGetArgument(
    VSQLHFUNC    Call,
    SQLSMALLINT  ArgumentNumber,
    SQLSMALLINT  TargetType,
    SQLPOINTER   TargetValue,
    SQLINTEGER   BufferLength,
    SQLINTEGER  *StrLen_or_Ind
);

/*
 * VSQLSetResult sets the result of the call to a value of ValueType. It casts
 * the value to the return type of the function, in the same way as a parameter
 * of SQLBindParameter. StrLen_or_Ind is the length of a string in octets (or
 * SQL_NTS), or SQL_NULL_DATA for a NULL (then Value is not used). The other
 * types ignore it. If the function RETURNS ... AS LOCATOR, the result is a
 * locator. Its ValueType can be SQL_INTEGER or the locator type
 * (SQL_BLOB_LOCATOR or SQL_CLOB_LOCATOR).
 *
 * For example::
 *
 *   SQLDOUBLE result = 3.45;
 *   VSQLSetResult(call, SQL_DOUBLE, &result, 0);
 */
SQLRETURN VSQLSetResult(
    VSQLHFUNC    Call,
    SQLSMALLINT  ValueType,
    SQLPOINTER   Value,
    SQLINTEGER   StrLen_or_Ind
);

/*
 * VSQLSetError sets the exception condition that the statement fails with when
 * the C function returns SQL_ERROR. Call can also be a VSQLHTABLE (see
 * VSQLCreateVirtualTable). Sqlstate is 5 digits or upper case letters. It
 * cannot be a successful completion, a warning or no data (which start with 00,
 * 01 or 02), otherwise VSQLSetError returns SQL_ERROR (HY024, invalid attribute
 * value).
 *
 * For example::
 *
 *   VSQLSetError(call, (SQLCHAR *)"22003", (SQLCHAR *)"amount is negative", SQL_NTS);
 *   return SQL_ERROR;
 */
SQLRETURN VSQLSetError(
    VSQLHFUNC    Call,
    SQLCHAR     *Sqlstate,
    SQLCHAR     *MessageText,
    SQLSMALLINT  TextLength
);

/*
 * Custom function macros
 * ~~~~~~~~~~~~~~~~~~~~~~
 *
 * The macros keep a custom function short. VSQL_FUNCTION(Name) declares a
 * function with the name Name, and with the parameters Call, ArgumentCount and
 * UserData. They have the maybe unused attribute, so there are no warnings for
 * the parameters that a function does not use. Thus, the function does not need
 * ``(void)`` casts. It can be static, or not static if a different file
 * registers the function.
 *
 * VSQL_CREATE_FUNCTION(ConnectionHandle, CreateFunction, Function) is
 * VSQLCreateFunction with a CREATE FUNCTION as a null terminated string, and no
 * UserData.
 *
 * You can use the other macros only in a VSQL_FUNCTION, because they use its
 * Call. Their names come from the SQL types, and each one uses the simplest C
 * type for its SQL type, which will not change. If a better C type for an SQL
 * type becomes available, it will be a new macro.
 *
 * Each ``VSQL_ARG_*`` macro declares a variable X (the name that you give it),
 * and gets argument N (the first argument is 1) into it. It also declares
 * X_is_null, which is 1 if the argument is NULL, otherwise 0. A NULL argument
 * sets X to 0 (or an empty string). Thus, examine X_is_null only when NULL is
 * important, and it is not necessary to use it.
 *
 * The macro converts the argument from the type of the parameter. Thus, a macro
 * does not have to match the parameter exactly (such as
 * VSQL_ARG_DOUBLE_PRECISION for an INTEGER parameter, or VSQL_ARG_VARCHAR for
 * all types that you can cast to a string). If the macro cannot get the
 * argument (such as an argument number that does not exist, or a value that it
 * cannot convert), the C function returns SQL_ERROR. Then, the statement fails
 * with that error. The macros declare variables, so you can use each name only
 * once. A macro cannot be the only statement of an if without braces.
 *
 * The strings (the exact numbers, character strings, binary strings and
 * datetimes) are arrays on the stack. These macros also declare SQLINTEGER
 * X_len, the length of the value in octets (without the null terminator). A
 * value that does not fit is an error 22001 (string data, right truncation).
 * The macro does not cut it short. Call VSQLGetArgument directly for a value
 * that is too big for the stack, or has no maximum length.
 *
 * =======================================  ====================================
 * Macro                                    Declares
 * =======================================  ====================================
 * VSQL_ARG_SMALLINT(N, X)                  SQLSMALLINT X
 * VSQL_ARG_INTEGER(N, X)                   SQLINTEGER X
 * VSQL_ARG_BIGINT(N, X)                    SQLBIGINT X
 * VSQL_ARG_REAL(N, X)                      SQLREAL X
 * VSQL_ARG_DOUBLE_PRECISION(N, X)          SQLDOUBLE X
 * VSQL_ARG_DECIMAL(N, X, Precision)        char X[Precision + 3], such as
 *                                          "-123.45"
 * VSQL_ARG_NUMERIC(N, X, Precision)        char X[Precision + 3], such as
 *                                          "-123.45"
 * VSQL_ARG_DECFLOAT(N, X)                  char X[64], such as "1.5"
 * VSQL_ARG_BOOLEAN(N, X)                   SQLSMALLINT X, which is 1 for TRUE
 *                                          and 0 for FALSE (UNKNOWN is NULL)
 * VSQL_ARG_CHARACTER(N, X, Length)         char X[(Length + 1) * 4]
 * VSQL_ARG_VARCHAR(N, X, Length)           char X[(Length + 1) * 4]
 * VSQL_ARG_CLOB(N, X, Length)              char X[(Length + 1) * 4]
 * VSQL_ARG_BINARY(N, X, Length)            unsigned char X[Length]
 * VSQL_ARG_VARBINARY(N, X, Length)         unsigned char X[Length]
 * VSQL_ARG_BLOB(N, X, Length)              unsigned char X[Length]
 * VSQL_ARG_DATE(N, X)                      char X[32], such as "2026-11-28"
 * VSQL_ARG_TIME(N, X)                      char X[48], such as "10:20:30.5"
 * VSQL_ARG_TIME_WITH_TIME_ZONE(N, X)       char X[48], such as "10:20:30+05:30"
 * VSQL_ARG_TIMESTAMP(N, X)                 char X[64], such as "2026-11-28
 *                                          10:20:30.123456"
 * VSQL_ARG_TIMESTAMP_WITH_TIME_ZONE(N, X)  char X[64], such as "2026-11-28
 *                                          10:20:30-08:00"
 * VSQL_ARG_INTERVAL(N, X)                  char X[64], such as "1-02" or
 *                                          "-3 04:05:06.5"
 * =======================================  ====================================
 *
 * - Precision is the precision of the DECIMAL or NUMERIC parameter. The array
 *   has room for that many digits, a sign, a decimal point and the null
 *   terminator.
 * - A character string is a null terminated string (if the SQL_ATTR_OUTPUT_NTS
 *   environment attribute is not SQL_FALSE), and Length is the length of the
 *   parameter in characters. A character is up to 4 octets in UTF-8. Thus, the
 *   array has room for Length characters of 4 octets and the null terminator.
 *   This is (L+1)×k in the standard (ISO/IEC 9075-3:2003, 5.15, SQL/CLI data
 *   type correspondences, Table 45). A CHARACTER value keeps its pad spaces.
 * - A binary string does not have a null terminator, because it can have X'00'
 *   octets. Use X_len for its length. Length is the length of the parameter in
 *   octets.
 * - A datetime is its value without the literal around it ("2026-11-28" rather
 *   than "DATE '2026-11-28'"). WITH TIME ZONE values end with their time zone.
 * - A BOOLEAN is a SQLSMALLINT, since Table 45 makes it a short (libvsql's
 *   other routines only get a BOOLEAN as a string, TRUE or FALSE).
 * - An interval is its value without the literal around it, in the format
 *   of its qualifier ("1-02" rather than "INTERVAL '1-02' YEAR(2) TO MONTH").
 *
 * Each ``VSQL_RETURN_*`` macro returns from the C function, after it sets the
 * result or the error. The macro casts the value to the return type of the
 * function, in the same way as a parameter of SQLBindParameter. Thus, the value
 * does not have to be the same type (such as VSQL_RETURN_VARCHAR("2026-11-28")
 * from a function that returns a DATE, or VSQL_RETURN_DOUBLE_PRECISION from a
 * function that returns a NUMERIC(5,2)):
 *
 * ===========================================  ================================
 * Macro                                        Returns
 * ===========================================  ================================
 * VSQL_RETURN_SMALLINT(Value)                  Value as an SQLSMALLINT
 * VSQL_RETURN_INTEGER(Value)                   Value as an SQLINTEGER
 * VSQL_RETURN_BIGINT(Value)                    Value as an SQLBIGINT
 * VSQL_RETURN_REAL(Value)                      Value as an SQLREAL
 * VSQL_RETURN_DOUBLE_PRECISION(Value)          Value as an SQLDOUBLE
 * VSQL_RETURN_DECIMAL(Value)                   Value, a null terminated string,
 *                                              such as "-123.45"
 * VSQL_RETURN_NUMERIC(Value)                   Value, a null terminated string,
 *                                              such as "-123.45"
 * VSQL_RETURN_DECFLOAT(Value)                  Value, a null terminated string,
 *                                              such as "-123.45"
 * VSQL_RETURN_BOOLEAN(Value)                   TRUE if Value is not 0,
 *                                              otherwise FALSE
 * VSQL_RETURN_CHARACTER(Value)                 Value, a null terminated string
 * VSQL_RETURN_VARCHAR(Value)                   Value, a null terminated string
 * VSQL_RETURN_CLOB(Value)                      Value, a null terminated string
 * VSQL_RETURN_BINARY(Value, Length)            Length octets from Value
 * VSQL_RETURN_VARBINARY(Value, Length)         Length octets from Value
 * VSQL_RETURN_BLOB(Value, Length)              Length octets from Value
 * VSQL_RETURN_DATE(Value)                      Value, a null terminated string,
 *                                              such as "2026-11-28"
 * VSQL_RETURN_TIME(Value)                      Value, a null terminated string,
 *                                              such as "10:20:30"
 * VSQL_RETURN_TIME_WITH_TIME_ZONE(Value)       Value, a null terminated string,
 *                                              such as "10:20:30+05:30"
 * VSQL_RETURN_TIMESTAMP(Value)                 Value, a null terminated string,
 *                                              such as "2026-11-28 10:20:30"
 * VSQL_RETURN_TIMESTAMP_WITH_TIME_ZONE(Value)  Value, a null terminated string,
 *                                              such as
 *                                              "2026-11-28 10:20:30-08:00"
 * VSQL_RETURN_INTERVAL(Value)                  Value, a null terminated string,
 *                                              such as "1-2" or
 *                                              "INTERVAL '1-2' YEAR TO MONTH"
 * VSQL_RETURN_NULL()                           NULL
 * VSQL_RETURN_ERROR(Sqlstate, Message)         SQL_ERROR, so the statement
 *                                              fails with the SQLSTATE and
 *                                              message (null terminated
 *                                              strings)
 * ===========================================  ================================
 *
 * For all other things, such as when you get an argument into a field of a
 * struct, call the routines directly. You can use the routines together with
 * the macros.
 *
 * For example::
 *
 *   static VSQL_FUNCTION(no_pennies) {
 *     VSQL_ARG_DOUBLE_PRECISION(1, amount);
 *
 *     if (amount_is_null) {
 *       VSQL_RETURN_NULL();
 *     }
 *     if (amount < 0) {
 *       VSQL_RETURN_ERROR("22003", "amount is negative");
 *     }
 *
 *     VSQL_RETURN_DOUBLE_PRECISION(round(amount / 0.05) * 0.05);
 *   }
 *
 *   VSQL_CREATE_FUNCTION(dbc,
 *                        "CREATE FUNCTION no_pennies(amount DOUBLE PRECISION) "
 *                        "RETURNS DOUBLE PRECISION LANGUAGE C NO SQL EXTERNAL",
 *                        no_pennies);
 */
#if defined(__GNUC__) || defined(__clang__)
#define VSQL_MAYBE_UNUSED __attribute__((unused))
#else
#define VSQL_MAYBE_UNUSED
#endif

#define VSQL_FUNCTION(Name)                                                    \
  SQLRETURN Name(VSQL_MAYBE_UNUSED VSQLHFUNC Call,                             \
                 VSQL_MAYBE_UNUSED SQLSMALLINT ArgumentCount,                  \
                 VSQL_MAYBE_UNUSED SQLPOINTER UserData)

#define VSQL_CREATE_FUNCTION(ConnectionHandle, CreateFunction, Function)        \
  VSQLCreateFunction((ConnectionHandle), (SQLCHAR *)(CreateFunction), SQL_NTS, \
                     (Function), (SQLPOINTER)0)

/* vsql_literal_value_ removes the literal around a datetime or interval
 * string, such as "DATE '2026-11-28'". The value between the quotes stays. */
static inline void vsql_literal_value_(char *Value, SQLINTEGER *Length) {
  SQLINTEGER i, start = -1, end = -1;

  for (i = 0; i < *Length; i++) {
    if (Value[i] == '\'') {
      if (start < 0) {
        start = i + 1;
      } else {
        end = i;
      }
    }
  }
  if (start < 0 || end < start) {
    return;
  }
  for (i = start; i < end; i++) {
    Value[i - start] = Value[i];
  }
  Value[end - start] = 0;
  *Length = end - start;
}

#define VSQL_ARG_NUMBER_(CType, SqlType, N, Var)                               \
  CType Var = 0;                                                               \
  int Var##_is_null = 0;                                                       \
  do {                                                                         \
    SQLINTEGER vsql_ind_;                                                      \
    if (VSQLGetArgument(Call, (N), (SqlType), &Var, 0, &vsql_ind_) !=          \
        SQL_SUCCESS) {                                                         \
      return SQL_ERROR;                                                        \
    }                                                                          \
    Var##_is_null = vsql_ind_ == SQL_NULL_DATA;                                \
    (void)Var##_is_null;                                                       \
  } while (0)

/* VSQL_GET_STRING_ gets argument N into the buffer Var (of Size octets), and
 * sets Var##_len and Var##_is_null. A value that does not fit is 22001. */
#define VSQL_GET_STRING_(CType, SqlType, N, Var, Size)                         \
  CType Var[Size];                                                             \
  SQLINTEGER Var##_len = 0;                                                    \
  int Var##_is_null = 0;                                                       \
  do {                                                                         \
    SQLRETURN vsql_rc_ = VSQLGetArgument(Call, (N), (SqlType), Var,            \
                                         (SQLINTEGER)(Size), &Var##_len);      \
    if (vsql_rc_ == SQL_SUCCESS_WITH_INFO) {                                   \
      VSQLSetError(Call, (SQLCHAR *)"22001",                                   \
                   (SQLCHAR *)"string data, right truncation", SQL_NTS);       \
      return SQL_ERROR;                                                        \
    }                                                                          \
    if (vsql_rc_ != SQL_SUCCESS) {                                             \
      return SQL_ERROR;                                                        \
    }                                                                          \
    if (Var##_len == SQL_NULL_DATA) {                                          \
      Var##_is_null = 1;                                                       \
      Var##_len = 0;                                                           \
      Var[0] = 0;                                                              \
    }                                                                          \
    (void)Var##_is_null;                                                       \
    (void)Var##_len;                                                           \
  } while (0)

/* VSQL_ARG_LITERAL_ gets a datetime or interval as a string without its
 * literal. */
#define VSQL_ARG_LITERAL_(N, Var, Size)                                        \
  VSQL_GET_STRING_(char, SQL_CHAR, N, Var, Size);                              \
  vsql_literal_value_(Var, &Var##_len)

/* Numbers. */
#define VSQL_ARG_SMALLINT(N, Var) VSQL_ARG_NUMBER_(SQLSMALLINT, SQL_SMALLINT, N, Var)
#define VSQL_ARG_INTEGER(N, Var) VSQL_ARG_NUMBER_(SQLINTEGER, SQL_INTEGER, N, Var)
#define VSQL_ARG_BIGINT(N, Var) VSQL_ARG_NUMBER_(SQLBIGINT, SQL_BIGINT, N, Var)
#define VSQL_ARG_REAL(N, Var) VSQL_ARG_NUMBER_(SQLREAL, SQL_REAL, N, Var)
#define VSQL_ARG_DOUBLE_PRECISION(N, Var)                                      \
  VSQL_ARG_NUMBER_(SQLDOUBLE, SQL_DOUBLE, N, Var)

/* Exact numbers are strings, such as "-123.45" (a sign, Precision digits, a
 * point and a null terminator). */
#define VSQL_ARG_DECIMAL(N, Var, Precision)                                    \
  VSQL_GET_STRING_(char, SQL_CHAR, N, Var, (Precision) + 3)
#define VSQL_ARG_NUMERIC(N, Var, Precision)                                    \
  VSQL_GET_STRING_(char, SQL_CHAR, N, Var, (Precision) + 3)
#define VSQL_ARG_DECFLOAT(N, Var) VSQL_GET_STRING_(char, SQL_CHAR, N, Var, 64)

/* A BOOLEAN is a SQLSMALLINT that is 1 (TRUE) or 0 (FALSE), and UNKNOWN is
 * NULL. */
#define VSQL_ARG_BOOLEAN(N, Var)                                               \
  VSQL_GET_STRING_(char, SQL_CHAR, N, Var##_text_, 8);                         \
  SQLSMALLINT Var = Var##_text_[0] == 'T';                                     \
  int Var##_is_null = Var##_text__is_null;                                     \
  (void)Var##_text__len;                                                       \
  (void)Var##_is_null

/* Character strings are null terminated strings, with room for Length
 * characters of up to 4 octets each (UTF-8). */
#define VSQL_ARG_CHARACTER(N, Var, Length)                                     \
  VSQL_GET_STRING_(char, SQL_CHAR, N, Var, ((Length) + 1) * 4)
#define VSQL_ARG_VARCHAR(N, Var, Length)                                       \
  VSQL_GET_STRING_(char, SQL_CHAR, N, Var, ((Length) + 1) * 4)
#define VSQL_ARG_CLOB(N, Var, Length)                                          \
  VSQL_GET_STRING_(char, SQL_CHAR, N, Var, ((Length) + 1) * 4)

/* Binary strings are Length octets, without a null terminator. */
#define VSQL_ARG_BINARY(N, Var, Length)                                        \
  VSQL_GET_STRING_(unsigned char, SQL_BINARY, N, Var, Length)
#define VSQL_ARG_VARBINARY(N, Var, Length)                                     \
  VSQL_GET_STRING_(unsigned char, SQL_BINARY, N, Var, Length)
#define VSQL_ARG_BLOB(N, Var, Length)                                          \
  VSQL_GET_STRING_(unsigned char, SQL_BINARY, N, Var, Length)

/* Datetimes are strings, such as "2026-11-28". The buffer has room for the
 * literal that is got first, such as "DATE '2026-11-28'". */
#define VSQL_ARG_DATE(N, Var) VSQL_ARG_LITERAL_(N, Var, 32)
#define VSQL_ARG_TIME(N, Var) VSQL_ARG_LITERAL_(N, Var, 48)
#define VSQL_ARG_TIME_WITH_TIME_ZONE(N, Var) VSQL_ARG_LITERAL_(N, Var, 48)
#define VSQL_ARG_TIMESTAMP(N, Var) VSQL_ARG_LITERAL_(N, Var, 64)
#define VSQL_ARG_TIMESTAMP_WITH_TIME_ZONE(N, Var) VSQL_ARG_LITERAL_(N, Var, 64)

/* An interval is a string, such as "1-02". The buffer has room for the longest
 * literal, such as "INTERVAL '-99999999 23:59:59.999999' DAY(8) TO SECOND(6)". */
#define VSQL_ARG_INTERVAL(N, Var) VSQL_ARG_LITERAL_(N, Var, 64)

#define VSQL_RETURN_NUMBER_(CType, SqlType, Value)                             \
  do {                                                                         \
    CType vsql_result_ = (Value);                                              \
    return VSQLSetResult(Call, (SqlType), &vsql_result_, 0);                   \
  } while (0)

#define VSQL_RETURN_STRING_(Value)                                             \
  do {                                                                         \
    return VSQLSetResult(Call, SQL_CHAR, (SQLPOINTER)(Value), SQL_NTS);        \
  } while (0)

#define VSQL_RETURN_BINARY_(Value, Length)                                     \
  do {                                                                         \
    return VSQLSetResult(Call, SQL_BINARY, (SQLPOINTER)(Value),                \
                         (SQLINTEGER)(Length));                                \
  } while (0)

#define VSQL_RETURN_SMALLINT(Value) VSQL_RETURN_NUMBER_(SQLSMALLINT, SQL_SMALLINT, Value)
#define VSQL_RETURN_INTEGER(Value) VSQL_RETURN_NUMBER_(SQLINTEGER, SQL_INTEGER, Value)
#define VSQL_RETURN_BIGINT(Value) VSQL_RETURN_NUMBER_(SQLBIGINT, SQL_BIGINT, Value)
#define VSQL_RETURN_REAL(Value) VSQL_RETURN_NUMBER_(SQLREAL, SQL_REAL, Value)
#define VSQL_RETURN_DOUBLE_PRECISION(Value)                                    \
  VSQL_RETURN_NUMBER_(SQLDOUBLE, SQL_DOUBLE, Value)
#define VSQL_RETURN_DECIMAL(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_NUMERIC(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_DECFLOAT(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_BOOLEAN(Value) VSQL_RETURN_STRING_((Value) ? "TRUE" : "FALSE")
#define VSQL_RETURN_CHARACTER(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_VARCHAR(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_CLOB(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_BINARY(Value, Length) VSQL_RETURN_BINARY_(Value, Length)
#define VSQL_RETURN_VARBINARY(Value, Length) VSQL_RETURN_BINARY_(Value, Length)
#define VSQL_RETURN_BLOB(Value, Length) VSQL_RETURN_BINARY_(Value, Length)
#define VSQL_RETURN_DATE(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_TIME(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_TIME_WITH_TIME_ZONE(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_TIMESTAMP(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_TIMESTAMP_WITH_TIME_ZONE(Value) VSQL_RETURN_STRING_(Value)
#define VSQL_RETURN_INTERVAL(Value) VSQL_RETURN_STRING_(Value)

#define VSQL_RETURN_NULL()                                                     \
  do {                                                                         \
    return VSQLSetResult(Call, SQL_INTEGER, (SQLPOINTER)0, SQL_NULL_DATA);     \
  } while (0)

#define VSQL_RETURN_ERROR(Sqlstate, Message)                                   \
  do {                                                                         \
    VSQLSetError(Call, (SQLCHAR *)(Sqlstate), (SQLCHAR *)(Message), SQL_NTS);  \
    return SQL_ERROR;                                                          \
  } while (0)

/*
 * Virtual tables
 * --------------
 *
 * VSQLCreateVirtualTable registers a C function that gives the rows of a
 * virtual table on an established connection, until you disconnect it.
 * CreateTable is a CREATE VIRTUAL TABLE statement, which has only the name of
 * the table and the name and type of each column (see
 * https://vsql.readthedocs.io/en/latest/language-v.html#virtual-tables, which
 * is the same as a virtual table in V)::
 *
 *   SQLRETURN produce(VSQLHTABLE Table, SQLINTEGER Batch, SQLPOINTER UserData);
 *
 *   VSQLCreateVirtualTable(dbc,
 *                          (SQLCHAR *)"CREATE VIRTUAL TABLE produce (name VARCHAR(50), "
 *                                     "price NUMERIC(5, 2), organic BOOLEAN, picked DATE)",
 *                          SQL_NTS, produce, NULL);
 *
 * All other statements are an error 42601, also a CREATE TABLE, a constraint
 * (such as NOT NULL or PRIMARY KEY) and a DEFAULT. A table that already exists
 * is an error 42P07, and a table in INFORMATION_SCHEMA is an error 42501.
 *
 * Each time a statement reads the table, vsql calls the C function on the same
 * thread again and again, until it calls VSQLEndTable. The C function gets:
 *
 * - A VSQLHTABLE for the read. It is valid only until the C function returns.
 * - The number of the call (Batch, from 0 for each read). Thus, the C function
 *   can give the rows in batches, and it does not have to keep a state between
 *   the calls.
 * - The UserData that you registered with it.
 *
 * The C function sets the columns of a row with VSQLSetColumn, adds the row
 * with VSQLAddRow, and returns SQL_SUCCESS (also if it did not add rows). Or it
 * returns SQL_ERROR. Then, the statement that reads the table fails with the
 * exception condition from VSQLSetError (which accepts a VSQLHTABLE and a
 * VSQLHFUNC), or from a VSQL routine that failed, or 38000 (external routine
 * exception).
 *
 * Like a custom function, it must not call any other routine with a handle of
 * the same SQL-environment.
 */
typedef SQLINTEGER VSQLHTABLE;
typedef SQLRETURN (*VSQLTABLEFUNCTION)(
    VSQLHTABLE   Table,
    SQLINTEGER   Batch,
    SQLPOINTER   UserData
);

SQLRETURN VSQLCreateVirtualTable(
    SQLHDBC           ConnectionHandle,
    SQLCHAR          *CreateTable,
    SQLSMALLINT       CreateTableLength,
    VSQLTABLEFUNCTION Function,
    SQLPOINTER        UserData
);

/*
 * VSQLSetColumn sets column ColumnNumber (the first column is 1) of the row
 * that the C function makes to a value of ValueType. It casts the value to the
 * type of the column in the same way as VSQLSetResult. Thus, unlike in V, you
 * can set a string such as '12' for an INTEGER column. A column that you do not
 * set is NULL.
 *
 * For example::
 *
 *   SQLINTEGER n = 1;
 *   VSQLSetColumn(table, 1, SQL_INTEGER, &n, 0);
 */
SQLRETURN VSQLSetColumn(
    VSQLHTABLE   Table,
    SQLSMALLINT  ColumnNumber,
    SQLSMALLINT  ValueType,
    SQLPOINTER   Value,
    SQLINTEGER   StrLen_or_Ind
);

/*
 * VSQLAddRow adds the row that the C function makes to the table, and starts a
 * new row where all of the columns are NULL.
 */
SQLRETURN VSQLAddRow(VSQLHTABLE Table);

/*
 * VSQLEndTable ends the read, so vsql does not call the C function again until
 * a statement reads the table again. vsql uses all of the rows that the C
 * function added, also the rows that the same call adds after VSQLEndTable.
 */
SQLRETURN VSQLEndTable(VSQLHTABLE Table);

/*
 * Virtual table macros
 * ~~~~~~~~~~~~~~~~~~~~
 *
 * VSQL_TABLE(Name) declares a function with the name Name, and with the
 * parameters Table, Batch and UserData, which have the maybe unused attribute.
 * Thus, the function does not need ``(void)`` casts for them.
 *
 * VSQL_CREATE_VIRTUAL_TABLE(ConnectionHandle, CreateTable, Function) is
 * VSQLCreateVirtualTable with a CREATE VIRTUAL TABLE as a null terminated
 * string, and no UserData.
 *
 * You can use the other macros only in a VSQL_TABLE, because they use its
 * Table. If a routine fails, the C function returns SQL_ERROR, so the statement
 * fails with that error.
 *
 * There is a ``VSQL_COLUMN_*`` macro for each ``VSQL_RETURN_*`` macro (see
 * Custom function macros), with the same name and C type, other than
 * VSQL_RETURN_ERROR. It sets column N (the first column is 1) to Value:
 *
 * ==============================================  =============================
 * Macro                                           Sets column N to
 * ==============================================  =============================
 * VSQL_COLUMN_SMALLINT(N, Value)                  Value, a number
 * VSQL_COLUMN_INTEGER(N, Value)                   Value, a number
 * VSQL_COLUMN_BIGINT(N, Value)                    Value, a number
 * VSQL_COLUMN_REAL(N, Value)                      Value, a number
 * VSQL_COLUMN_DOUBLE_PRECISION(N, Value)          Value, a number
 * VSQL_COLUMN_DECIMAL(N, Value)                   Value, a null terminated
 *                                                 string, such as "-123.45"
 * VSQL_COLUMN_NUMERIC(N, Value)                   Value, a null terminated
 *                                                 string, such as "-123.45"
 * VSQL_COLUMN_DECFLOAT(N, Value)                  Value, a null terminated
 *                                                 string, such as "-123.45"
 * VSQL_COLUMN_BOOLEAN(N, Value)                   TRUE if Value is not 0,
 *                                                 otherwise FALSE
 * VSQL_COLUMN_CHARACTER(N, Value)                 Value, a null terminated
 *                                                 string
 * VSQL_COLUMN_VARCHAR(N, Value)                   Value, a null terminated
 *                                                 string
 * VSQL_COLUMN_CLOB(N, Value)                      Value, a null terminated
 *                                                 string
 * VSQL_COLUMN_BINARY(N, Value, Length)            Length octets from Value
 * VSQL_COLUMN_VARBINARY(N, Value, Length)         Length octets from Value
 * VSQL_COLUMN_BLOB(N, Value, Length)              Length octets from Value
 * VSQL_COLUMN_DATE(N, Value)                      Value, a null terminated
 *                                                 string, such as "2026-11-28"
 * VSQL_COLUMN_TIME(N, Value)                      Value, a null terminated
 *                                                 string, such as "10:20:30"
 * VSQL_COLUMN_TIME_WITH_TIME_ZONE(N, Value)       Value, a null terminated
 *                                                 string, such as
 *                                                 "10:20:30+05:30"
 * VSQL_COLUMN_TIMESTAMP(N, Value)                 Value, a null terminated
 *                                                 string, such as
 *                                                 "2026-11-28 10:20:30"
 * VSQL_COLUMN_TIMESTAMP_WITH_TIME_ZONE(N, Value)  Value, a null terminated
 *                                                 string, such as
 *                                                 "2026-11-28 10:20:30-08:00"
 * VSQL_COLUMN_INTERVAL(N, Value)                  Value, a null terminated
 *                                                 string, such as "1-2" or
 *                                                 "INTERVAL '1-2' YEAR TO
 *                                                 MONTH"
 * VSQL_COLUMN_NULL(N)                             NULL
 * ==============================================  =============================
 *
 * The rest are statements:
 *
 * ====================================  =======================================
 * Macro                                 Does
 * ====================================  =======================================
 * VSQL_ADD_ROW()                        Adds the row (VSQLAddRow).
 * VSQL_END_TABLE()                      Ends the table (VSQLEndTable), and
 *                                       returns from the C function.
 * VSQL_TABLE_ERROR(Sqlstate, Message)   Returns SQL_ERROR, so the statement
 *                                       fails with the SQLSTATE and message
 *                                       (null terminated strings).
 * ====================================  =======================================
 *
 * For example::
 *
 *   static VSQL_TABLE(produce) {
 *     VSQL_COLUMN_VARCHAR(1, "Apple");
 *     VSQL_COLUMN_NUMERIC(2, "0.42");
 *     VSQL_COLUMN_BOOLEAN(3, 1);
 *     VSQL_COLUMN_DATE(4, "2026-11-20");
 *     VSQL_ADD_ROW();
 *
 *     VSQL_COLUMN_VARCHAR(1, "Banana");
 *     VSQL_COLUMN_NUMERIC(2, "0.28");
 *     VSQL_COLUMN_BOOLEAN(3, 0);
 *     VSQL_COLUMN_DATE(4, "2026-11-25");
 *     VSQL_ADD_ROW();
 *
 *     VSQL_COLUMN_VARCHAR(1, "Avocado");
 *     VSQL_COLUMN_NUMERIC(2, "1.67");
 *     VSQL_COLUMN_BOOLEAN(3, 1);
 *     VSQL_COLUMN_NULL(4);
 *     VSQL_ADD_ROW();
 *
 *     VSQL_END_TABLE();
 *   }
 *
 *   VSQL_CREATE_VIRTUAL_TABLE(dbc,
 *                             "CREATE VIRTUAL TABLE produce (name VARCHAR(50), price NUMERIC(5, 2), "
 *                             "organic BOOLEAN, picked DATE)",
 *                             produce);
 *
 * For a batch, the C function checks Batch::
 *
 *   // The numbers from 1 to 1000, 100 for each call.
 *   static VSQL_TABLE(thousand) {
 *     SQLINTEGER i;
 *
 *     if (Batch == 10) {
 *       VSQL_END_TABLE();
 *     }
 *
 *     for (i = 1; i <= 100; i++) {
 *       VSQL_COLUMN_INTEGER(1, Batch * 100 + i);
 *       VSQL_ADD_ROW();
 *     }
 *
 *     return SQL_SUCCESS;
 *   }
 */
#define VSQL_TABLE(Name)                                                       \
  SQLRETURN Name(VSQL_MAYBE_UNUSED VSQLHTABLE Table,                           \
                 VSQL_MAYBE_UNUSED SQLINTEGER Batch,                           \
                 VSQL_MAYBE_UNUSED SQLPOINTER UserData)

#define VSQL_CREATE_VIRTUAL_TABLE(ConnectionHandle, CreateTable, Function)   \
  VSQLCreateVirtualTable((ConnectionHandle), (SQLCHAR *)(CreateTable),       \
                         SQL_NTS, (Function), (SQLPOINTER)0)

#define VSQL_COLUMN_NUMBER_(CType, SqlType, N, Value)                          \
  do {                                                                         \
    CType vsql_value_ = (Value);                                               \
    if (VSQLSetColumn(Table, (N), (SqlType), &vsql_value_, 0) !=               \
        SQL_SUCCESS) {                                                         \
      return SQL_ERROR;                                                        \
    }                                                                          \
  } while (0)

#define VSQL_COLUMN_STRING_(N, Value)                                          \
  do {                                                                         \
    if (VSQLSetColumn(Table, (N), SQL_CHAR, (SQLPOINTER)(Value), SQL_NTS) !=   \
        SQL_SUCCESS) {                                                         \
      return SQL_ERROR;                                                        \
    }                                                                          \
  } while (0)

#define VSQL_COLUMN_BINARY_(N, Value, Length)                                  \
  do {                                                                         \
    if (VSQLSetColumn(Table, (N), SQL_BINARY, (SQLPOINTER)(Value),             \
                      (SQLINTEGER)(Length)) != SQL_SUCCESS) {                  \
      return SQL_ERROR;                                                        \
    }                                                                          \
  } while (0)

#define VSQL_COLUMN_SMALLINT(N, Value) VSQL_COLUMN_NUMBER_(SQLSMALLINT, SQL_SMALLINT, N, Value)
#define VSQL_COLUMN_INTEGER(N, Value) VSQL_COLUMN_NUMBER_(SQLINTEGER, SQL_INTEGER, N, Value)
#define VSQL_COLUMN_BIGINT(N, Value) VSQL_COLUMN_NUMBER_(SQLBIGINT, SQL_BIGINT, N, Value)
#define VSQL_COLUMN_REAL(N, Value) VSQL_COLUMN_NUMBER_(SQLREAL, SQL_REAL, N, Value)
#define VSQL_COLUMN_DOUBLE_PRECISION(N, Value)                                 \
  VSQL_COLUMN_NUMBER_(SQLDOUBLE, SQL_DOUBLE, N, Value)
#define VSQL_COLUMN_DECIMAL(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_NUMERIC(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_DECFLOAT(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_BOOLEAN(N, Value)                                          \
  VSQL_COLUMN_STRING_(N, (Value) ? "TRUE" : "FALSE")
#define VSQL_COLUMN_CHARACTER(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_VARCHAR(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_CLOB(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_BINARY(N, Value, Length) VSQL_COLUMN_BINARY_(N, Value, Length)
#define VSQL_COLUMN_VARBINARY(N, Value, Length)                                \
  VSQL_COLUMN_BINARY_(N, Value, Length)
#define VSQL_COLUMN_BLOB(N, Value, Length) VSQL_COLUMN_BINARY_(N, Value, Length)
#define VSQL_COLUMN_DATE(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_TIME(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_TIME_WITH_TIME_ZONE(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_TIMESTAMP(N, Value) VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_TIMESTAMP_WITH_TIME_ZONE(N, Value)                         \
  VSQL_COLUMN_STRING_(N, Value)
#define VSQL_COLUMN_INTERVAL(N, Value) VSQL_COLUMN_STRING_(N, Value)

#define VSQL_COLUMN_NULL(N)                                                    \
  do {                                                                         \
    if (VSQLSetColumn(Table, (N), SQL_INTEGER, (SQLPOINTER)0,                  \
                      SQL_NULL_DATA) != SQL_SUCCESS) {                         \
      return SQL_ERROR;                                                        \
    }                                                                          \
  } while (0)

#define VSQL_ADD_ROW()                                                         \
  do {                                                                         \
    if (VSQLAddRow(Table) != SQL_SUCCESS) {                                    \
      return SQL_ERROR;                                                        \
    }                                                                          \
  } while (0)

#define VSQL_END_TABLE()                                                       \
  do {                                                                         \
    return VSQLEndTable(Table);                                                \
  } while (0)

#define VSQL_TABLE_ERROR(Sqlstate, Message)                                    \
  do {                                                                         \
    VSQLSetError(Table, (SQLCHAR *)(Sqlstate), (SQLCHAR *)(Message), SQL_NTS); \
    return SQL_ERROR;                                                          \
  } while (0)

/*
 * Extensions
 * ----------
 *
 * An extension is C code that adds functions and virtual tables to the
 * connections of a program. A connection enables the extension, and vsql then
 * calls the extension to register the objects on that connection. Thus, the
 * program does not have to register them.
 *
 * Extension example
 * ~~~~~~~~~~~~~~~~~
 *
 * This is a full extension, with a function hello() and a virtual table
 * produce. The amalgamation has it in the file ``greeting.c`` (see
 * https://vsql.readthedocs.io/en/latest/install.html#amalgamation)::
 *
 *   #include "libvsql.h"
 *
 *   static VSQL_FUNCTION(hello) {
 *     VSQL_RETURN_VARCHAR("hello");
 *   }
 *
 *   static VSQL_TABLE(produce) {
 *     VSQL_COLUMN_INTEGER(1, 42);
 *     VSQL_ADD_ROW();
 *
 *     VSQL_END_TABLE();
 *   }
 *
 *   VSQL_EXTENSION(greeting) {
 *     VSQL_EXTENSION_SET(VSQLExtensionVersion, "1.0.0");
 *     VSQL_EXTENSION_SET(VSQLExtensionDescription,
 *                        "Adds hello() and the table produce");
 *   }
 *
 *   VSQL_EXTENSION_ENABLE(greeting) {
 *     if (VSQL_CREATE_FUNCTION(
 *             ConnectionHandle,
 *             "CREATE FUNCTION hello() RETURNS varchar LANGUAGE C NO SQL EXTERNAL",
 *             hello) != SQL_SUCCESS) {
 *       return 1;
 *     }
 *
 *     if (VSQL_CREATE_VIRTUAL_TABLE(ConnectionHandle,
 *                                   "CREATE VIRTUAL TABLE produce (price INTEGER)",
 *                                   produce) != SQL_SUCCESS) {
 *       return 1;
 *     }
 *
 *     return 0;
 *   }
 *
 * An extension has two blocks. VSQL_EXTENSION sets the options of the extension,
 * and VSQL_EXTENSION_ENABLE registers its objects on a connection. An extension
 * that keeps memory for a connection also has a VSQL_EXTENSION_DISABLE, which
 * frees it.
 *
 * Extension options
 * ~~~~~~~~~~~~~~~~~
 *
 * VSQL_EXTENSION runs one time, when the program loads the extension. There is
 * no connection then, so it can only set options. Name is the name of the
 * extension. Each option has a default, so the block can be empty:
 *
 * ================================  =======  ==================================
 * Option                            Default  Value
 * ================================  =======  ==================================
 * VSQLExtensionVersion              "0.0.0"  The version, which is a semantic
 *                                            version (such as "1.2.3")
 * VSQLExtensionDescription          ""       What the extension does
 * VSQLExtensionEnabledOnConnection  0        1 enables the extension on each
 *                                            connection when it starts
 * ================================  =======  ==================================
 *
 * VSQL_EXTENSION_GET(Option, Variable) puts the value of an option (or its
 * default) into a variable. The variable is a ``const char *`` for a string and
 * an SQLINTEGER for a number. Both blocks can use it, but only VSQL_EXTENSION
 * can set an option::
 *
 *   VSQL_EXTENSION_ENABLE(greeting) {
 *     const char *version;
 *     VSQL_EXTENSION_GET(VSQLExtensionVersion, version);
 *
 *     return 0;
 *   }
 *
 * The version and the description are only information. SHOW EXTENSIONS and the
 * view VSQL.EXTENSIONS show the extensions, their options and if each one is
 * enabled on the connection.
 *
 * Enable an extension
 * ~~~~~~~~~~~~~~~~~~~
 *
 * VSQL_EXTENSION_ENABLE runs on each connection that enables the extension,
 * with the handle of the connection (ConnectionHandle). It registers the
 * objects of the extension with the routines of this header, and returns 0. It
 * can also use the other routines on the connection, such as SQLExecDirect to
 * run a statement.
 *
 * It runs when the connection starts, if VSQLExtensionEnabledOnConnection is 1.
 * If not, it runs when the connection uses SET EXTENSIONS ENABLE with the name of
 * the extension::
 *
 *   SET EXTENSIONS ENABLE 'greeting';
 *   VALUES hello();
 *
 * Any other result is an error. When the connection starts, it is 08004, and the
 * connection is not established. For SET EXTENSIONS, it is 38000, and the
 * connection does not keep the objects that the extension registered.
 *
 * VSQLLoadExtension also enables the extension that it loads. For that routine,
 * it is an error HY000 and the connection stays established.
 *
 * The extension can run statements when no transaction is active. vsql then ends
 * their transaction. It commits for 0, and rolls back for any other result. If a
 * transaction is active, the statements are a part of it.
 *
 * Keep state for a connection
 * ~~~~~~~~~~~~~~~~~~~~~~~~~~~
 *
 * An extension can keep memory for each connection, such as a cache.
 * VSQL_EXTENSION_ENABLE allocates it and puts the pointer into ``*State``.
 * VSQL_EXTENSION_DISABLE gets the same pointer, and frees it. The functions and
 * virtual tables of the extension can all use it as their UserData::
 *
 *   struct counter {
 *     SQLINTEGER calls;
 *   };
 *
 *   static VSQL_FUNCTION(next_number) {
 *     struct counter *c = (struct counter *)UserData;
 *     VSQL_RETURN_INTEGER(++c->calls);
 *   }
 *
 *   VSQL_EXTENSION(counter) {}
 *
 *   VSQL_EXTENSION_ENABLE(counter) {
 *     struct counter *c = (struct counter *)calloc(1, sizeof(struct counter));
 *     if (c == NULL) {
 *       return 1;
 *     }
 *     *State = c;
 *
 *     return VSQLCreateFunction(
 *         ConnectionHandle,
 *         (SQLCHAR *)"CREATE FUNCTION next_number() RETURNS INTEGER "
 *                    "LANGUAGE C NO SQL EXTERNAL",
 *         SQL_NTS, next_number, c);
 *   }
 *
 *   VSQL_EXTENSION_DISABLE(counter) {
 *     free(State);
 *   }
 *
 * Each connection has its own State, which is NULL when VSQL_EXTENSION_ENABLE
 * starts. VSQL_EXTENSION_DISABLE runs one time for each VSQL_EXTENSION_ENABLE
 * that ran:
 *
 * - It runs when the connection closes, such as with SQLDisconnect. vsql does
 *   not call the functions and virtual tables of the connection again. Thus, it
 *   has no ConnectionHandle.
 * - It also runs if the VSQL_EXTENSION_ENABLE failed, or if a different extension
 *   stopped the connection. Thus, VSQL_EXTENSION_ENABLE does not free ``*State``
 *   before it returns an error.
 * - The extension that ran last is the first that it runs for.
 * - It does not run if the program ends and does not close the connection.
 *
 * Different connections can run on different threads. Thus, memory that they
 * share needs a lock.
 *
 * Build an extension into vsql
 * ~~~~~~~~~~~~~~~~~~~~~~~~~~~~
 *
 * The Makefile of the amalgamation compiles the C files in ``EXTENSIONS`` into
 * the vsql command. You need only a C compiler::
 *
 *   make vsql EXTENSIONS=greeting.c
 *   echo "SET EXTENSIONS ENABLE 'greeting'; VALUES hello();" | bin/vsql cli :memory:
 *
 * To use more than one file, put spaces between them, such as
 * ``EXTENSIONS="greeting.c geo.c"``. This can be more than one extension, or
 * one extension that has more than one file. Before you build with different
 * ``EXTENSIONS``, run ``make clean``.
 *
 * In the repository, ``make amalgamation`` makes the same files in the folder
 * ``amalgamation``. This needs V.
 *
 * The vsql command is one of the places that an extension can be in. The source
 * of the extension is the same for all of them:
 *
 * ================  ========================================  =================
 * Extension is in   Build                                     Who has it
 * ================  ========================================  =================
 * The vsql command  ``make vsql EXTENSIONS=greeting.c``       Each connection
 *                                                             of the command
 * libvsql           ``make libvsql EXTENSIONS=greeting.c``    Each connection
 *                                                             of each program
 *                                                             that uses this
 *                                                             libvsql
 * Your program      Compile ``greeting.c`` with the other     Each connection
 *                   files of the program, and link it with    of the program
 *                   libvsql
 * ================  ========================================  =================
 *
 * An extension can also be a shared library that your program links.
 *
 * The program has the extension when it starts, but a connection has the
 * objects of the extension only when the extension is enabled on it.
 *
 * Load an extension while the program runs
 * ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
 *
 * The extensions of the table above are static: they are part of the program.
 * An extension can also be dynamic. It is a shared library that the program
 * loads on a connection while it runs, and the source is the same. A connection
 * that loads an extension also enables it, so it does not need SET EXTENSIONS. The Makefile of the amalgamation builds it, and the vsql command
 * loads it with -extension on each connection::
 *
 *   make vsql
 *   make extension EXTENSIONS=greeting.c
 *   echo "VALUES hello();" | bin/vsql cli -extension bin/greeting.so :memory:
 *
 * The file is ``bin/greeting.dylib`` on macOS and ``bin/greeting.dll`` on
 * Windows. A program loads it with VSQLLoadExtension. The column LINKAGE of SHOW
 * EXTENSIONS is DYNAMIC for these extensions and STATIC for the others.
 *
 * The extension gets the routines of this header from the program that loads
 * it. Thus, the shared library does not contain vsql. But on Windows, the
 * extension links against libvsql.dll. Thus, only a program that uses
 * libvsql.dll can load it there, and not the vsql command.
 *
 * The objects of an extension stay until the connection closes. vsql does not
 * know which extension added an object. A statement cannot disable or unload an
 * extension, and there are no privileges on it.
 *
 * Extension macros
 * ~~~~~~~~~~~~~~~~
 *
 * An extension uses these macros:
 *
 * =========================  ==================================================
 * Macro                      Does
 * =========================  ==================================================
 * VSQL_EXTENSION             Declares and registers an extension, and sets its
 *                            options.
 * VSQL_EXTENSION_SET         Sets an option, in a VSQL_EXTENSION.
 * VSQL_EXTENSION_GET         Puts the value of an option into a variable.
 * VSQL_EXTENSION_ENABLE      Declares the C function that registers the objects
 *                            of the extension on a connection.
 * VSQL_EXTENSION_DISABLE     Declares the C function that frees the State of the
 *                            extension after the connection closes.
 * VSQL_FUNCTION              Declares the C function of an SQL function.
 * VSQL_CREATE_FUNCTION       Registers a VSQL_FUNCTION on the connection.
 * ``VSQL_ARG_*``             Declares a variable with the value of an argument,
 *                            in a VSQL_FUNCTION. There is one for each SQL
 *                            type.
 * ``VSQL_RETURN_*``          Returns the result of a VSQL_FUNCTION. There is
 *                            one for each SQL type.
 * VSQL_RETURN_NULL           Returns NULL from a VSQL_FUNCTION.
 * VSQL_RETURN_ERROR          Returns an error from a VSQL_FUNCTION.
 * VSQL_TABLE                 Declares the C function that gives the rows of a
 *                            virtual table.
 * VSQL_CREATE_VIRTUAL_TABLE  Registers a VSQL_TABLE on the connection.
 * ``VSQL_COLUMN_*``          Sets a column of the row, in a VSQL_TABLE. There
 *                            is one for each SQL type.
 * VSQL_COLUMN_NULL           Sets a column of the row to NULL.
 * VSQL_ADD_ROW               Adds the row to the table.
 * VSQL_END_TABLE             Ends the table, and returns from the VSQL_TABLE.
 * VSQL_TABLE_ERROR           Returns an error from a VSQL_TABLE.
 * =========================  ==================================================
 *
 * `Custom function macros`_ shows each ``VSQL_ARG_*`` and ``VSQL_RETURN_*``
 * macro, and `Virtual table macros`_ shows each ``VSQL_COLUMN_*`` macro.
 */

/*
 * VSQLExtension is an extension, with its options and the C functions of its
 * VSQL_EXTENSION_ENABLE (Enable) and VSQL_EXTENSION_DISABLE (Disable, which can
 * be NULL). VSQL_EXTENSION declares it, so an extension does not usually use it
 * directly. vsql sets Next.
 */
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

/*
 * VSQLRegisterExtension adds an extension to the list of extensions that a
 * connection can enable, in the sequence that they registered. While
 * VSQLLoadExtension loads a library, it is the list of that library.
 * VSQL_EXTENSION calls it, so an extension does not usually call it directly.
 * It does not allocate, and it does not need V's runtime, because a constructor
 * can run before vsql initializes it.
 */
void VSQLRegisterExtension(struct VSQLExtension *Extension);

/*
 * VSQLLoadExtension loads the shared library Path, and runs each extension in
 * it for an established connection. Only this connection has the extensions:
 * each connection that needs them loads the same Path. The library loads one
 * time for the process, and stays loaded while the process runs.
 *
 * It is an error HY000 if the library does not load, if it has no extension
 * (or the program already loaded it in a different way), or if a
 * VSQL_EXTENSION_ENABLE does not return 0. The objects that the extension
 * registered before it failed stay on the connection. A connection that is not
 * established is an error 08003. A Path that is NULL is an error HY009.
 */
SQLRETURN VSQLLoadExtension(
    SQLHDBC      ConnectionHandle,
    SQLCHAR     *Path,
    SQLSMALLINT  PathLength);

/* The options of VSQL_EXTENSION_SET. */
#define VSQLExtensionVersion             1 /* a string, "0.0.0" */
#define VSQLExtensionDescription         2 /* a string, "" */
#define VSQLExtensionEnabledOnConnection 3 /* 0 or 1, 0 */

/*
 * VSQLSetExtensionOption sets an option of the extension. An extension uses it
 * with VSQL_EXTENSION_SET(Option, Value). It does not copy a string, so the
 * string must stay valid while the program runs, such as a string literal. It
 * returns SQL_ERROR for an option that does not exist.
 */
SQLRETURN VSQLSetExtensionOption(
    struct VSQLExtension *Extension,
    SQLINTEGER   Option,
    SQLPOINTER   Value);

/*
 * VSQLGetExtensionOption puts the value of an option of the extension into the
 * variable that Value points to. An extension uses it with
 * VSQL_EXTENSION_GET(Option, Variable). The variable is a ``const char *`` for a
 * string and an SQLINTEGER for a number. For an option that does not exist, it
 * returns SQL_ERROR and does not change the variable.
 */
SQLRETURN VSQLGetExtensionOption(
    const struct VSQLExtension *Extension,
    SQLINTEGER   Option,
    SQLPOINTER   Value);

/*
 * VSQL_EXTENSION_SET sets an option of the extension, in a VSQL_EXTENSION. For
 * example::
 *
 *   VSQL_EXTENSION_SET(VSQLExtensionVersion, "1.0.0");
 */
#define VSQL_EXTENSION_SET(Option, Value)                                      \
  ((void)VSQLSetExtensionOption(Extension, (Option),                           \
                                (SQLPOINTER)(intptr_t)(Value)))

/*
 * VSQL_EXTENSION_GET puts the value of an option (or its default) into a
 * variable, in a VSQL_EXTENSION or a VSQL_EXTENSION_ENABLE. For example::
 *
 *   const char *version;
 *   VSQL_EXTENSION_GET(VSQLExtensionVersion, version);
 */
#define VSQL_EXTENSION_GET(Option, Variable)                                   \
  ((void)VSQLGetExtensionOption(Extension, (Option), (SQLPOINTER)&(Variable)))

/*
 * VSQL_EXTENSION_ENABLE declares the C function that registers the objects of an
 * extension on a connection. After the macro, write the body of the function,
 * which has the parameters ConnectionHandle and State and returns an int (0 if it
 * was successful). Name is the same as in the VSQL_EXTENSION of the extension.
 */
#define VSQL_EXTENSION_ENABLE(Name)                                            \
  static int Name##_extension_enable(                                          \
      VSQL_MAYBE_UNUSED const struct VSQLExtension *Extension,                 \
      VSQL_MAYBE_UNUSED SQLINTEGER ConnectionHandle,                           \
      VSQL_MAYBE_UNUSED SQLPOINTER *State)

/* VSQL_CONSTRUCTOR_ declares a function that runs when the program loads the
 * code. */
#if defined(_MSC_VER)
#define VSQL_CONSTRUCTOR_(Function)                                            \
  static void __cdecl Function(void);                                          \
  __pragma(section(".CRT$XCU", read))                                          \
      __declspec(allocate(".CRT$XCU")) static void(__cdecl * Function##_)(     \
          void) = Function;                                                    \
  static void __cdecl Function(void)
#else
#define VSQL_CONSTRUCTOR_(Function)                                            \
  static void __attribute__((constructor)) Function(void)
#endif

/* VSQL_EXTENSION_DECLARE_ declares the struct VSQLExtension and the functions
 * that it uses. */
#define VSQL_EXTENSION_DECLARE_(Name)                                          \
  static int Name##_extension_enable(const struct VSQLExtension *Extension,    \
                                     SQLINTEGER ConnectionHandle,              \
                                     SQLPOINTER *State);                       \
  static void Name##_extension_options(struct VSQLExtension *Extension);       \
  static struct VSQLExtension Name##_extension = {                             \
      #Name, "0.0.0", "", 0, Name##_extension_enable, 0, 0};

/*
 * VSQL_EXTENSION declares an extension, and registers it when the program loads
 * the code. Thus, the program does not call anything. After the macro, write
 * the block that sets the options, which can be empty. The extension must also
 * have a VSQL_EXTENSION_ENABLE with the same name.
 *
 * Name is the name of the extension. It is part of the names of C symbols (such
 * as Name_extension), so it must be a C identifier. For example::
 *
 *   VSQL_EXTENSION(greeting) {}
 *
 *   VSQL_EXTENSION_ENABLE(greeting) {
 *     return 0;
 *   }
 */
#define VSQL_EXTENSION(Name)                                                   \
  VSQL_EXTENSION_DECLARE_(Name)                                                \
  VSQL_CONSTRUCTOR_(Name##_extension_register) {                               \
    Name##_extension_options(&Name##_extension);                               \
    VSQLRegisterExtension(&Name##_extension);                                  \
  }                                                                            \
  static void Name##_extension_options(                                        \
      VSQL_MAYBE_UNUSED struct VSQLExtension *Extension)

/*
 * VSQL_EXTENSION_DISABLE declares the C function that frees the State of an
 * extension after a connection closes. After the macro, write the body of the
 * function, which has the parameter State and returns nothing. Name is the same
 * as in the VSQL_EXTENSION of the extension, which must be before it in the same
 * file. An extension that has nothing to free does not need it.
 */
#define VSQL_EXTENSION_DISABLE(Name)                                           \
  static void Name##_extension_disable(const struct VSQLExtension *Extension,  \
                                       SQLPOINTER State);                      \
  VSQL_CONSTRUCTOR_(Name##_extension_set_disable) {                            \
    Name##_extension.Disable = Name##_extension_disable;                       \
  }                                                                            \
  static void Name##_extension_disable(                                        \
      VSQL_MAYBE_UNUSED const struct VSQLExtension *Extension,                 \
      VSQL_MAYBE_UNUSED SQLPOINTER State)

/*
 * vsql_module_agent is not part of the SQL/CLI. The C that "vsql module" makes
 * uses it, so that the SQL-client modules in a program share the same SQL-agent
 * (Feature F181, "Multiple module support"). It is a pointer that is NULL until
 * the first module sets it.
 */
void **vsql_module_agent(void);

#ifdef __cplusplus
}
#endif

/*
 * Testing
 * -------
 *
 * These macros test a program (or an extension) that uses vsql::
 *
 *   VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt));
 *
 *   VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT, y VARCHAR(10))");
 *   VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t VALUES (?, ?)", "1", "a");
 *   VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t VALUES (?, ?)", "2", NULL);
 *
 *   VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x, y FROM t ORDER BY x");
 *   VSQL_ASSERT_ROWS(stmt, "X: 1 Y: a", "X: 2 Y: NULL");
 *
 *   VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t WHERE x = 9");
 *   VSQL_ASSERT_NO_ROWS(stmt);
 *
 *   VSQL_ASSERT_EXEC(stmt, "42P01", "SELECT * FROM missing");
 *
 *   VSQL_ASSERT_ERROR(SQLFetch(stmt));
 *   VSQL_ASSERT_STATE(stmt, "24000");
 *
 * There is a macro for each return code of a routine. After the routine,
 * VSQL_ASSERT_STATE compares the SQLSTATE.
 *
 * One statement can execute all of the SQL. But a query keeps its cursor
 * open until VSQL_ASSERT_ROWS, VSQL_ASSERT_NO_ROWS or SQLCloseCursor closes it.
 * Until then, the statement cannot execute more SQL (24000).
 *
 * Testing example
 * ~~~~~~~~~~~~~~~
 *
 * This is a full test of the extension in `Extension example`_. It does not
 * need a test suite::
 *
 *   #include "libvsql.h"
 *
 *   int main(void) {
 *     SQLHENV env;
 *     SQLHDBC dbc;
 *     SQLHSTMT stmt;
 *
 *     VSQL_ASSERT_SUCCESS(
 *         SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env));
 *     VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_DBC, env, &dbc));
 *     VSQL_ASSERT_SUCCESS(SQLConnect(dbc, (SQLCHAR *)":memory:", SQL_NTS, NULL,
 *                                    0, NULL, 0));
 *     VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt));
 *
 *     VSQL_ASSERT_EXEC(stmt, "00000", "SET EXTENSIONS ENABLE 'greeting'");
 *     VSQL_ASSERT_EXEC(stmt, "00000", "VALUES hello()");
 *     VSQL_ASSERT_ROWS(stmt, "COL1: hello");
 *     VSQL_ASSERT_EXEC(stmt, "00000", "SELECT price FROM produce");
 *     VSQL_ASSERT_ROWS(stmt, "PRICE: 42");
 *
 *     return 0;
 *   }
 *
 * Compile it with the extension, and link it with libvsql::
 *
 *   cc greeting_test.c greeting.c -Iinclude -Llib -lvsql -Wl,-rpath,"$PWD/lib"
 *
 * Use a different test suite
 * ~~~~~~~~~~~~~~~~~~~~~~~~~~
 *
 * All of the assertions use VSQL_ASSERT_EQ to compare integers, or
 * VSQL_ASSERT_STREQ to compare strings. By default, a difference is printed to
 * stderr and then stops the program with abort(), also if you define NDEBUG.
 *
 * To use a test suite, define these two macros before you include this header.
 * Use each argument only one time, because it can be a call. For example, for
 * utest.h::
 *
 *   #define VSQL_ASSERT_EQ(Expected, Actual) ASSERT_EQ(Actual, Expected)
 *   #define VSQL_ASSERT_STREQ(Expected, Actual) ASSERT_STREQ(Actual, Expected)
 *   #include "utest.h"
 *   #include "libvsql.h"
 *
 * Or for Unity::
 *
 *   #define VSQL_ASSERT_EQ(Expected, Actual) \
 *     TEST_ASSERT_EQUAL(Expected, Actual)
 *   #define VSQL_ASSERT_STREQ(Expected, Actual) \
 *     TEST_ASSERT_EQUAL_STRING(Expected, Actual)
 *   #include "unity.h"
 *   #include "libvsql.h"
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/*
 * Assertions
 * ~~~~~~~~~~
 */

/*
 * VSQL_ASSERT_EQ compares two integers, such as a value that you fetched. For
 * example::
 *
 *   VSQL_ASSERT_EQ(42, price);
 */
#ifndef VSQL_ASSERT_EQ
#define VSQL_ASSERT_EQ(Expected, Actual)                                       \
  do {                                                                         \
    const long Expected_ = (long)(Expected);                                   \
    const long Actual_ = (long)(Actual);                                       \
    if (Expected_ != Actual_) {                                                \
      fprintf(stderr, "%s:%d: %s\n  Expected: %ld\n    Actual: %ld\n",         \
              __FILE__, __LINE__, #Actual, Expected_, Actual_);                \
      abort();                                                                 \
    }                                                                          \
  } while (0)
#endif

/*
 * VSQL_ASSERT_STREQ compares two strings. For example::
 *
 *   VSQL_ASSERT_STREQ("apple", name);
 */
#ifndef VSQL_ASSERT_STREQ
#define VSQL_ASSERT_STREQ(Expected, Actual)                                    \
  do {                                                                         \
    const char *const Expected_ = (Expected);                                  \
    const char *const Actual_ = (Actual);                                      \
    if (strcmp(Expected_, Actual_) != 0) {                                     \
      fprintf(stderr, "%s:%d: %s\n  Expected: \"%s\"\n    Actual: \"%s\"\n",   \
              __FILE__, __LINE__, #Actual, Expected_, Actual_);                \
      abort();                                                                 \
    }                                                                          \
  } while (0)
#endif

/*
 * VSQL_ASSERT_SUCCESS calls a routine, which must return SQL_SUCCESS. A failure
 * shows the name of the return code (see VSQLReturnName). For example::
 *
 *   VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt));
 */
#define VSQL_ASSERT_SUCCESS(Call)                                              \
  VSQL_ASSERT_STREQ("SQL_SUCCESS", VSQLReturnName(Call))

/*
 * VSQL_ASSERT_SUCCESS_WITH_INFO calls a routine, which must return
 * SQL_SUCCESS_WITH_INFO. Use VSQL_ASSERT_STATE after it to compare the
 * warnings. For example::
 *
 *   VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetData(stmt, 1, SQL_CHAR, buf, 2, NULL));
 */
#define VSQL_ASSERT_SUCCESS_WITH_INFO(Call)                                    \
  VSQL_ASSERT_STREQ("SQL_SUCCESS_WITH_INFO", VSQLReturnName(Call))

/*
 * VSQL_ASSERT_NO_DATA calls a routine, which must return SQL_NO_DATA. For
 * example, there are no more rows::
 *
 *   VSQL_ASSERT_NO_DATA(SQLFetch(stmt));
 */
#define VSQL_ASSERT_NO_DATA(Call)                                              \
  VSQL_ASSERT_STREQ("SQL_NO_DATA", VSQLReturnName(Call))

/*
 * VSQL_ASSERT_NEED_DATA calls a routine, which must return SQL_NEED_DATA. For
 * example, a parameter has the length SQL_DATA_AT_EXEC::
 *
 *   VSQL_ASSERT_NEED_DATA(SQLExecute(stmt));
 */
#define VSQL_ASSERT_NEED_DATA(Call)                                            \
  VSQL_ASSERT_STREQ("SQL_NEED_DATA", VSQLReturnName(Call))

/*
 * VSQL_ASSERT_ERROR calls a routine, which must return SQL_ERROR. Use
 * VSQL_ASSERT_STATE after it to compare the SQLSTATE. For example::
 *
 *   VSQL_ASSERT_ERROR(SQLFetch(stmt));
 */
#define VSQL_ASSERT_ERROR(Call)                                                \
  VSQL_ASSERT_STREQ("SQL_ERROR", VSQLReturnName(Call))

/*
 * VSQL_ASSERT_INVALID_HANDLE calls a routine, which must return
 * SQL_INVALID_HANDLE. There is no SQLSTATE. For example::
 *
 *   VSQL_ASSERT_INVALID_HANDLE(SQLFetch(SQL_NULL_HANDLE));
 */
#define VSQL_ASSERT_INVALID_HANDLE(Call)                                       \
  VSQL_ASSERT_STREQ("SQL_INVALID_HANDLE", VSQLReturnName(Call))

/*
 * VSQL_ASSERT_STATE compares the SQLSTATEs of a handle of any type. Use it
 * immediately after the routine, because the next routine removes them. States
 * must include all of the diagnostic records, in order, with a space between
 * them. It is "" if there are none. For example::
 *
 *   VSQL_ASSERT_ERROR(SQLSetCursorName(stmt, NULL, 0));
 *   VSQL_ASSERT_STATE(stmt, "HY009");
 *
 * A failure also shows the message.
 */
#define VSQL_ASSERT_STATE(Handle, States)                                      \
  do {                                                                         \
    char Text_[VSQL_TEST_TEXT_];                                               \
    VSQL_ASSERT_STREQ(States, VSQLHandleText_(Text_, Handle, States));         \
  } while (0)

/*
 * VSQL_ASSERT_EXEC executes an SQL statement with SQLExecDirect. The arguments
 * after States are the SQL, and then a value for each parameter ("?")::
 *
 *   VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t (x) VALUES (1)");
 *   VSQL_ASSERT_EXEC(stmt, "00000", "DELETE FROM t WHERE x = ?", "1");
 *
 * Each value is a string (or NULL for a null value). vsql converts it to the
 * type that the SQL needs. If there are no values, a statement with parameters
 * uses those of SQLBindParameter. If there are values, they replace them, and
 * the macro then removes the parameters and the diagnostic records.
 *
 * States is the SQLSTATE that the statement must have, which is also the return
 * code:
 *
 * ================= ===================== ===================================
 * States            Return code           Result
 * ================= ===================== ===================================
 * "00000"           SQL_SUCCESS           No warnings
 * "01004"           SQL_SUCCESS_WITH_INFO One warning
 * "01003 01004"     SQL_SUCCESS_WITH_INFO All of the warnings, in order
 * "02000"           SQL_NO_DATA           Such as a DELETE that found no rows
 * "42P01"           SQL_ERROR             All other SQLSTATEs are an error
 * ================= ===================== ===================================
 *
 * A failure also shows the message and the SQL. A query that finds no rows is
 * "00000".
 *
 * States can also be less specific. If it has two characters, only the class of
 * the first SQLSTATE must be the same. If it is NULL, the statement can have
 * any result, and the macro never fails. Thus, use NULL only when the result is
 * not important, such as to remove a table that possibly does not exist::
 *
 *   VSQL_ASSERT_EXEC(stmt, "01", "SELECT CAST('abc' AS CHAR(1)) FROM t");
 *   VSQL_ASSERT_EXEC(stmt, NULL, "DROP TABLE t");
 */
#define VSQL_ASSERT_EXEC(StatementHandle, States, ...)                         \
  do {                                                                         \
    const char *const Args_[] = {__VA_ARGS__};                                 \
    const int Count_ = (int)(sizeof(Args_) / sizeof(Args_[0]));                \
    char Text_[VSQL_TEST_TEXT_];                                               \
    VSQL_ASSERT_STREQ(                                                         \
        VSQLExpected_(States),                                                 \
        VSQLExecuteText_(Text_, StatementHandle, States, Args_, Count_));      \
  } while (0)

/*
 * VSQL_ASSERT_ROWS compares the remaining rows of a query, and closes the
 * cursor. There is one string for each row, which has the name and the value of
 * each column. A NULL is "NULL". There must not be more rows. For example::
 *
 *   VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x, y FROM t ORDER BY x");
 *   VSQL_ASSERT_ROWS(stmt, "X: 1 Y: a", "X: 2 Y: NULL");
 */
#define VSQL_ASSERT_ROWS(StatementHandle, ...)                                 \
  do {                                                                         \
    const char *const Rows_[] = {__VA_ARGS__};                                 \
    char Text_[VSQL_TEST_TEXT_];                                               \
    unsigned Row_;                                                             \
    for (Row_ = 0; Row_ < sizeof(Rows_) / sizeof(Rows_[0]); Row_++) {          \
      VSQL_ASSERT_STREQ(Rows_[Row_], VSQLRowText_(Text_, StatementHandle));    \
    }                                                                          \
    VSQL_ASSERT_NO_ROWS(StatementHandle);                                      \
  } while (0)

/*
 * VSQL_ASSERT_NO_ROWS checks that a query has no more rows, and closes the
 * cursor. It fails for a statement that is not a query. For example::
 *
 *   VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t WHERE x = 9");
 *   VSQL_ASSERT_NO_ROWS(stmt);
 */
#define VSQL_ASSERT_NO_ROWS(StatementHandle)                                   \
  do {                                                                         \
    char End_[VSQL_TEST_TEXT_];                                                \
    VSQL_ASSERT_STREQ("(no more rows)", VSQLRowText_(End_, StatementHandle));  \
    SQLCloseCursor(StatementHandle);                                           \
  } while (0)

/* VSQL_TEST_TEXT_ is the size of the buffer for the text of an assertion.
 * Longer text is truncated. */
#define VSQL_TEST_TEXT_ 4096

/* VSQLExecute_ executes Args[0]. The other Args are the parameters. */
static inline SQLRETURN VSQLExecute_(SQLHSTMT Statement,
                                     const char *const *Args, int Count) {
  static SQLINTEGER Null = SQL_NULL_DATA, Length = SQL_NTS;
  SQLRETURN rc;
  int i;
  if (Count > 1) {
    SQLFreeStmt(Statement, SQL_RESET_PARAMS);
  }
  for (i = 1; i < Count; i++) {
    const char *Value = Args[i] ? Args[i] : "";
    rc = SQLBindParameter(Statement, (SQLSMALLINT)i, SQL_PARAM_MODE_IN,
                          SQL_CHAR, SQL_VARCHAR, (SQLINTEGER)strlen(Value) + 1,
                          0, (SQLPOINTER)Value, 0, Args[i] ? &Length : &Null);
    if (rc != SQL_SUCCESS) {
      return rc;
    }
  }
  return SQLExecDirect(Statement, (SQLCHAR *)Args[0], SQL_NTS);
}

/* VSQLStatesText_ puts the SQLSTATEs of a handle in Text, with a space between
 * them. If they are not States, Text also has the first message. */
static inline const char *VSQLStatesText_(char *Text, SQLSMALLINT Type,
                                          SQLINTEGER Handle,
                                          const char *States) {
  SQLCHAR State[6] = "", Message[1000] = "";
  SQLSMALLINT i;
  size_t Used = 0;
  Text[0] = 0;
  for (i = 1; Used + 10 < VSQL_TEST_TEXT_ &&
              SQLGetDiagRec(Type, Handle, i, State, NULL, NULL, 0, NULL) ==
                  SQL_SUCCESS;
       i++) {
    snprintf(Text + Used, VSQL_TEST_TEXT_ - Used, "%s%s", i > 1 ? " " : "",
             (char *)State);
    Used = strlen(Text);
  }
  if (Used > 0 && strcmp(States, Text) != 0) {
    SQLGetDiagRec(Type, Handle, 1, NULL, NULL, Message, sizeof(Message), NULL);
    snprintf(Text + Used, VSQL_TEST_TEXT_ - Used, " (%s)", (char *)Message);
  }
  return Text;
}

/* VSQLHandleText_ is VSQLStatesText_ for a handle of any type. It finds the
 * type, because two handles cannot have the same number. */
static inline const char *VSQLHandleText_(char *Text, SQLINTEGER Handle,
                                          const char *States) {
  static const SQLSMALLINT Types[] = {SQL_HANDLE_STMT, SQL_HANDLE_DBC,
                                      SQL_HANDLE_ENV, SQL_HANDLE_DESC};
  int i;
  for (i = 0; i < 4; i++) {
    if (SQLGetDiagRec(Types[i], Handle, 1, NULL, NULL, NULL, 0, NULL) !=
        SQL_INVALID_HANDLE) {
      return VSQLStatesText_(Text, Types[i], Handle, States);
    }
  }
  return strcpy(Text, "(invalid handle)");
}

/* VSQLExpected_ is the text that VSQLExecuteText_ returns if States is correct,
 * because NULL is not a string that VSQL_ASSERT_STREQ can compare. */
static inline const char *VSQLExpected_(const char *States) {
  return States ? States : "(any)";
}

/* VSQLExecuteText_ executes a statement and puts the SQLSTATEs in Text. The
 * return codes without a diagnostic record have a SQLSTATE or a description
 * here. If they are not correct, Text also has the message and the SQL. If only
 * the class must be correct, or nothing, Text is VSQLExpected_. */
static inline const char *VSQLExecuteText_(char *Text, SQLHSTMT Statement,
                                           const char *States,
                                           const char *const *Args, int Count) {
  SQLRETURN rc = VSQLExecute_(Statement, Args, Count);
  size_t Used;
  if (rc == SQL_SUCCESS) {
    strcpy(Text, "00000");
  } else if (rc == SQL_NO_DATA) {
    strcpy(Text, "02000");
  } else if (rc == SQL_NEED_DATA) {
    strcpy(Text, "(need data)");
  } else if (rc == SQL_INVALID_HANDLE) {
    strcpy(Text, "(invalid handle)");
  } else {
    VSQLStatesText_(Text, SQL_HANDLE_STMT, Statement, VSQLExpected_(States));
  }
  if (!States || (strlen(States) == 2 && strncmp(States, Text, 2) == 0)) {
    strcpy(Text, VSQLExpected_(States));
  } else if (strcmp(States, Text) != 0) {
    Used = strlen(Text);
    snprintf(Text + Used, VSQL_TEST_TEXT_ - Used, ": %s", Args[0]);
  }
  if (Count > 1) {
    SQLFreeStmt(Statement, SQL_RESET_PARAMS);
  }
  return Text;
}

/* VSQLAddValue_ adds the value of a column of the current row to Text. */
static inline void VSQLAddValue_(char *Text, SQLHSTMT Statement,
                                 SQLSMALLINT Column) {
  size_t Used = strlen(Text);
  SQLINTEGER Length = 0;
  SQLRETURN rc = SQLGetData(Statement, Column, SQL_CHAR, Text + Used,
                            (SQLINTEGER)(VSQL_TEST_TEXT_ - Used), &Length);
  if (rc != SQL_SUCCESS && rc != SQL_SUCCESS_WITH_INFO) {
    snprintf(Text + Used, VSQL_TEST_TEXT_ - Used, "(error)");
  } else if (Length == SQL_NULL_DATA) {
    snprintf(Text + Used, VSQL_TEST_TEXT_ - Used, "NULL");
  }
}

/* VSQLRowText_ fetches the next row and puts it in Text. If there is no row,
 * Text is the reason. */
static inline const char *VSQLRowText_(char *Text, SQLHSTMT Statement) {
  SQLSMALLINT Columns = 0, i, NameLength, Type, Digits, Nullable;
  SQLINTEGER Size;
  SQLCHAR Name[256] = "";
  size_t Used;
  SQLRETURN rc = SQLFetch(Statement);
  Text[0] = 0;
  if (rc == SQL_NO_DATA) {
    snprintf(Text, VSQL_TEST_TEXT_, "(no more rows)");
    return Text;
  }
  if (rc != SQL_SUCCESS && rc != SQL_SUCCESS_WITH_INFO) {
    SQLGetDiagRec(SQL_HANDLE_STMT, Statement, 1, Name, NULL, NULL, 0, NULL);
    snprintf(Text, VSQL_TEST_TEXT_, "(error %s)", (char *)Name);
    return Text;
  }
  SQLNumResultCols(Statement, &Columns);
  for (i = 1; i <= Columns; i++) {
    Name[0] = 0;
    SQLDescribeCol(Statement, i, Name, sizeof(Name), &NameLength, &Type, &Size,
                   &Digits, &Nullable);
    Used = strlen(Text);
    snprintf(Text + Used, VSQL_TEST_TEXT_ - Used, "%s%s: ", i > 1 ? " " : "",
             (char *)Name);
    VSQLAddValue_(Text, Statement, i);
  }
  return Text;
}

#endif
