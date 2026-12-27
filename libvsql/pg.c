/*
 * pg.c is the extension pg. It has the names of the PostgreSQL types that are
 * not in standard SQL. It also has the functions that PostgreSQL clients call
 * when they connect or list the tables. The vsql command has it compiled in,
 * but it is not enabled when a connection starts. "vsql server" enables it on
 * the connection of each client. A different connection can use SET EXTENSIONS
 * ENABLE 'pg'.
 *
 * Only the connection that enabled the extension has the types and functions.
 *
 * The values that most of the functions return are fixed:
 *
 * - The only user (vsql, see pg_get_userbyid) owns all of the objects.
 * - There are no comments (NULL).
 * - The sizes and statistics are not known (NULL).
 * - A definition (such as of an index or constraint) is empty.
 *
 * The server registers current_database(), because only the server knows the
 * name of the database that the client used (see register_pg_functions in
 * vsql/pg.v).
 */
#include "libvsql.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* version has the same version as server_version of pg_parameters (vsql/pg.v). */
static VSQL_FUNCTION(version) {
  VSQL_RETURN_VARCHAR("PostgreSQL 9.3.10 on x86_64-unknown-linux-gnu, compiled "
                      "by gcc (Ubuntu 4.8.2-19ubuntu1) 4.8.2, 64-bit");
}

/* current_setting returns server_version_num for all of the settings. */
static VSQL_FUNCTION(current_setting) { VSQL_RETURN_VARCHAR("90310"); }

static VSQL_FUNCTION(pg_get_userbyid) { VSQL_RETURN_VARCHAR("vsql"); }

static VSQL_FUNCTION(pg_encoding_to_char) { VSQL_RETURN_VARCHAR("UTF8"); }

static VSQL_FUNCTION(pg_tablespace_location) { VSQL_RETURN_VARCHAR(""); }

static VSQL_FUNCTION(obj_description) { VSQL_RETURN_NULL(); }

static VSQL_FUNCTION(shobj_description) { VSQL_RETURN_NULL(); }

static VSQL_FUNCTION(pg_database_size) { VSQL_RETURN_NULL(); }

static VSQL_FUNCTION(pg_total_relation_size) { VSQL_RETURN_NULL(); }

static VSQL_FUNCTION(pg_relation_size) { VSQL_RETURN_NULL(); }

static VSQL_FUNCTION(pg_table_size) { VSQL_RETURN_NULL(); }

static VSQL_FUNCTION(pg_indexes_size) { VSQL_RETURN_NULL(); }

static VSQL_FUNCTION(pg_stat_get_numscans) { VSQL_RETURN_NULL(); }

/* pg_get_expr returns the expression (see pg_attrdef) with no change. The
 * expression has no maximum length, so it cannot use VSQL_ARG_VARCHAR. The third
 * argument (pretty) is optional, and it changes nothing. */
static VSQL_FUNCTION(pg_get_expr) {
  char empty;
  char *expr;
  SQLINTEGER length;
  SQLRETURN rc;

  /* This only gets the length. */
  rc = VSQLGetArgument(Call, 1, SQL_CHAR, &empty, sizeof(empty), &length);
  if (rc == SQL_ERROR) {
    return rc;
  }
  if (length == SQL_NULL_DATA) {
    VSQL_RETURN_NULL();
  }

  expr = (char *)malloc((size_t)length + 1);
  if (expr == NULL) {
    VSQL_RETURN_ERROR("HY001", "memory allocation error");
  }
  rc = VSQLGetArgument(Call, 1, SQL_CHAR, expr, length + 1, &length);
  if (rc == SQL_SUCCESS) {
    rc = VSQLSetResult(Call, SQL_CHAR, expr, SQL_NTS);
  }
  free(expr);

  return rc;
}

static VSQL_FUNCTION(pg_get_indexdef) { VSQL_RETURN_VARCHAR(""); }

/* The second argument (pretty) of pg_get_constraintdef is optional. */
static VSQL_FUNCTION(pg_get_constraintdef) { VSQL_RETURN_VARCHAR(""); }

static VSQL_FUNCTION(pg_get_ruledef) { VSQL_RETURN_VARCHAR(""); }

static VSQL_FUNCTION(pg_get_function_identity_arguments) {
  VSQL_RETURN_VARCHAR("");
}

/* format_type returns the SQL name of a type of pg_type, with its type modifier:
 *
 * - The precision of a TIME or TIMESTAMP, which goes before "with time zone" or
 *   "without time zone".
 * - The precision and scale of a NUMERIC, as "((precision << 16) | scale) + 4".
 * - The length of a character string, plus 4.
 * */
static VSQL_FUNCTION(format_type) {
  const char *name;
  /* The part of the name after the precision of a TIME or TIMESTAMP. */
  const char *zone = "";
  char result[64];

  VSQL_ARG_INTEGER(1, type_oid);
  VSQL_ARG_INTEGER(2, typemod);
  if (type_oid_is_null) {
    VSQL_RETURN_NULL();
  }
  if (typemod_is_null) {
    typemod = -1;
  }

  switch (type_oid) {
  case 16:
    name = "boolean";
    break;
  case 20:
    name = "bigint";
    break;
  case 21:
    name = "smallint";
    break;
  case 23:
    name = "integer";
    break;
  case 25:
    name = "text";
    break;
  case 700:
    name = "real";
    break;
  case 701:
    name = "double precision";
    break;
  case 1042:
    name = "character";
    break;
  case 1043:
    name = "character varying";
    break;
  case 1082:
    name = "date";
    break;
  case 1083:
    name = "time";
    zone = " without time zone";
    break;
  case 1114:
    name = "timestamp";
    zone = " without time zone";
    break;
  case 1184:
    name = "timestamp";
    zone = " with time zone";
    break;
  case 1266:
    name = "time";
    zone = " with time zone";
    break;
  case 1700:
    name = "numeric";
    break;
  default:
    name = "???";
  }

  if (zone[0] != 0) {
    if (typemod >= 0) {
      snprintf(result, sizeof(result), "%s(%ld)%s", name, (long)typemod, zone);
    } else {
      snprintf(result, sizeof(result), "%s%s", name, zone);
    }
  } else if (typemod < 4) {
    snprintf(result, sizeof(result), "%s", name);
  } else if (type_oid == 1700) {
    snprintf(result, sizeof(result), "%s(%ld,%ld)", name,
             (long)((typemod - 4) / 65536), (long)((typemod - 4) % 65536));
  } else {
    snprintf(result, sizeof(result), "%s(%ld)", name, (long)(typemod - 4));
  }

  VSQL_RETURN_VARCHAR(result);
}

/* create_type runs a CREATE TEMPORARY DOMAIN, which gives an SQL type the name
 * of a PostgreSQL type. The domain is in the current schema. If the schema already
 * has a domain with that name (42710), the connection uses that domain. */
static int create_type(SQLHDBC dbc, const char *sql) {
  SQLHSTMT stmt = SQL_NULL_HANDLE;
  SQLCHAR sqlstate[6] = "";
  int failed = 0;

  if (SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt) != SQL_SUCCESS) {
    return 1;
  }
  if (SQLExecDirect(stmt, (SQLCHAR *)sql, SQL_NTS) == SQL_ERROR) {
    SQLGetDiagRec(SQL_HANDLE_STMT, stmt, 1, sqlstate, NULL, NULL, 0, NULL);
    failed = strcmp((char *)sqlstate, "42710") != 0;
  }
  SQLFreeHandle(SQL_HANDLE_STMT, stmt);

  return failed;
}

VSQL_EXTENSION(pg) {
  VSQL_EXTENSION_SET(VSQLExtensionVersion, "1.0.0");
  VSQL_EXTENSION_SET(VSQLExtensionDescription,
                     "Types and functions that PostgreSQL clients use");
}

VSQL_EXTENSION_ENABLE(pg) {
  SQLHSTMT stmt = SQL_NULL_HANDLE;

  /* A SERIALIZABLE transaction waits for the transactions of other connections,
   * and the types do not need it. This is an error if a transaction is already
   * active, which then continues. */
  if (SQLAllocHandle(SQL_HANDLE_STMT, ConnectionHandle, &stmt) != SQL_SUCCESS) {
    return 1;
  }
  SQLExecDirect(stmt,
                (SQLCHAR *)"SET TRANSACTION ISOLATION LEVEL READ COMMITTED",
                SQL_NTS);
  SQLFreeHandle(SQL_HANDLE_STMT, stmt);

  /* The names of PostgreSQL for the standard types. */
  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN int2 AS SMALLINT")) {
    return 1;
  }

  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN int4 AS INTEGER")) {
    return 1;
  }

  if (create_type(ConnectionHandle, "CREATE TEMPORARY DOMAIN int8 AS BIGINT")) {
    return 1;
  }

  if (create_type(ConnectionHandle, "CREATE TEMPORARY DOMAIN float4 AS REAL")) {
    return 1;
  }

  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN float8 AS DOUBLE PRECISION")) {
    return 1;
  }

  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN bool AS BOOLEAN")) {
    return 1;
  }

  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN text AS CHARACTER VARYING")) {
    return 1;
  }

  /* A domain has no parameters, so these always have the default precision of
   * PostgreSQL. */
  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN timetz AS TIME(6) WITH TIME ZONE")) {
    return 1;
  }

  if (create_type(ConnectionHandle, "CREATE TEMPORARY DOMAIN timestamptz AS "
                                    "TIMESTAMP(6) WITH TIME ZONE")) {
    return 1;
  }

  /* The types that the queries of the system catalog use. A type that names an
   * object, such as regclass, is only text. */
  if (create_type(ConnectionHandle, "CREATE TEMPORARY DOMAIN oid AS INTEGER")) {
    return 1;
  }

  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN name AS VARCHAR(255)")) {
    return 1;
  }

  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN regtype AS VARCHAR(255)")) {
    return 1;
  }

  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN regclass AS VARCHAR(255)")) {
    return 1;
  }

  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN regproc AS VARCHAR(255)")) {
    return 1;
  }

  if (create_type(ConnectionHandle,
                  "CREATE TEMPORARY DOMAIN regnamespace AS VARCHAR(255)")) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(ConnectionHandle,
                           "CREATE FUNCTION version() RETURNS varchar LANGUAGE "
                           "C NO SQL DETERMINISTIC EXTERNAL",
                           version) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION current_setting(setting_name varchar) RETURNS "
          "varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          current_setting) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_userbyid(role_oid integer) RETURNS varchar "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_userbyid) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_encoding_to_char(encoding integer) RETURNS "
          "varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_encoding_to_char) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_tablespace_location(tablespace_oid integer) "
          "RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_tablespace_location) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION obj_description(object integer, catalog_name "
          "varchar) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          obj_description) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION shobj_description(object integer, catalog_name "
          "varchar) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          shobj_description) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_database_size(database_oid integer) RETURNS "
          "bigint LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_database_size) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_total_relation_size(relation integer) RETURNS "
          "bigint LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_total_relation_size) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_relation_size(relation integer) RETURNS bigint "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_relation_size) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_table_size(relation integer) RETURNS bigint "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_table_size) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_indexes_size(relation integer) RETURNS bigint "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_indexes_size) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_stat_get_numscans(relation integer) RETURNS "
          "bigint LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_stat_get_numscans) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_expr(expr varchar, relation integer) RETURNS "
          "varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_expr) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_expr(expr varchar, relation integer, pretty "
          "boolean) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_expr) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(ConnectionHandle,
                           "CREATE FUNCTION pg_get_indexdef(index_oid integer, "
                           "column_no integer, pretty boolean) RETURNS varchar "
                           "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
                           pg_get_indexdef) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_constraintdef(constraint_oid integer) "
          "RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_constraintdef) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_constraintdef(constraint_oid integer, pretty "
          "boolean) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_constraintdef) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_ruledef(rule_oid integer) RETURNS varchar "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_ruledef) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_function_identity_arguments(func_oid "
          "integer) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_function_identity_arguments) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQL_CREATE_FUNCTION(
          ConnectionHandle,
          "CREATE FUNCTION format_type(type_oid integer, typemod integer) "
          "RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          format_type) != SQL_SUCCESS) {
    return 1;
  }

  return 0;
}
