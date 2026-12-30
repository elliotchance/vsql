/*
 * pg.c is the extension pg. It has the names of the PostgreSQL types that are
 * not in standard SQL. It also has the functions and the tables of the system
 * catalog that PostgreSQL clients use when they connect or list the tables. The
 * vsql command has it compiled in, but it is not enabled when a connection
 * starts. "vsql server" enables it on the connection of each client. A different
 * connection can use SET EXTENSIONS ENABLE 'pg'.
 *
 * Only the connection that enabled the extension has the types, functions and
 * tables.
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
 *
 * A table that has the same rows on each connection is a virtual table. A table
 * that has the objects of the database is a temporary view of the
 * INFORMATION_SCHEMA. Thus, it is also in the INFORMATION_SCHEMA itself.
 */
#include "libvsql.h"
#include <stdio.h>
#include <string.h>

/* version has the same version as server_version of pg_parameters (vsql/pg.v). */
static VSQL_FUNCTION(version) {
  return VSQLSetResult(
      Call,
      VSQLVarchar("PostgreSQL 9.3.10 on x86_64-unknown-linux-gnu, compiled "
                  "by gcc (Ubuntu 4.8.2-19ubuntu1) 4.8.2, 64-bit"));
}

/* current_setting returns server_version_num for all of the settings. */
static VSQL_FUNCTION(current_setting) {
  return VSQLSetResult(Call, VSQLVarchar("90310"));
}

static VSQL_FUNCTION(pg_get_userbyid) {
  return VSQLSetResult(Call, VSQLVarchar("vsql"));
}

static VSQL_FUNCTION(pg_encoding_to_char) {
  return VSQLSetResult(Call, VSQLVarchar("UTF8"));
}

static VSQL_FUNCTION(pg_tablespace_location) {
  return VSQLSetResult(Call, VSQLVarchar(""));
}

static VSQL_FUNCTION(obj_description) {
  return VSQLSetResult(Call, VSQLNull());
}

static VSQL_FUNCTION(shobj_description) {
  return VSQLSetResult(Call, VSQLNull());
}

static VSQL_FUNCTION(pg_database_size) {
  return VSQLSetResult(Call, VSQLNull());
}

static VSQL_FUNCTION(pg_total_relation_size) {
  return VSQLSetResult(Call, VSQLNull());
}

static VSQL_FUNCTION(pg_relation_size) {
  return VSQLSetResult(Call, VSQLNull());
}

static VSQL_FUNCTION(pg_table_size) { return VSQLSetResult(Call, VSQLNull()); }

static VSQL_FUNCTION(pg_indexes_size) {
  return VSQLSetResult(Call, VSQLNull());
}

static VSQL_FUNCTION(pg_stat_get_numscans) {
  return VSQLSetResult(Call, VSQLNull());
}

/* pg_get_expr returns the expression (see pg_attrdef) with no change. The third
 * argument (pretty) is optional, and it changes nothing. */
static VSQL_FUNCTION(pg_get_expr) {
  return VSQLSetResult(Call, VSQLGetArgument(Call, 1));
}

static VSQL_FUNCTION(pg_get_indexdef) {
  return VSQLSetResult(Call, VSQLVarchar(""));
}

/* The second argument (pretty) of pg_get_constraintdef is optional. */
static VSQL_FUNCTION(pg_get_constraintdef) {
  return VSQLSetResult(Call, VSQLVarchar(""));
}

static VSQL_FUNCTION(pg_get_ruledef) {
  return VSQLSetResult(Call, VSQLVarchar(""));
}

static VSQL_FUNCTION(pg_get_function_identity_arguments) {
  return VSQLSetResult(Call, VSQLVarchar(""));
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
  VSQLValue type_oid = VSQLGetArgument(Call, 1);
  VSQLValue modifier = VSQLGetArgument(Call, 2);
  long typemod = VSQLIsNull(modifier) ? -1 : (long)VSQLAsInteger(modifier);

  if (VSQLIsNull(type_oid)) {
    return VSQLSetResult(Call, VSQLNull());
  }

  switch (VSQLAsInteger(type_oid)) {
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
      snprintf(result, sizeof(result), "%s(%ld)%s", name, typemod, zone);
    } else {
      snprintf(result, sizeof(result), "%s%s", name, zone);
    }
  } else if (typemod < 4) {
    snprintf(result, sizeof(result), "%s", name);
  } else if (VSQLAsInteger(type_oid) == 1700) {
    snprintf(result, sizeof(result), "%s(%ld,%ld)", name, (typemod - 4) / 65536,
             (typemod - 4) % 65536);
  } else {
    snprintf(result, sizeof(result), "%s(%ld)", name, typemod - 4);
  }

  return VSQLSetResult(Call, VSQLVarchar(result));
}

/* execute runs a statement. It returns 0 if the statement succeeded, or puts the
 * SQLSTATE of the error into sqlstate (which has 6 characters) and returns 1. */
static int execute(SQLHDBC dbc, const char *sql, char *sqlstate) {
  SQLHSTMT stmt = SQL_NULL_HANDLE;
  int failed;

  strcpy(sqlstate, "HY000");
  if (SQLAllocHandle(SQL_HANDLE_STMT, dbc, &stmt) != SQL_SUCCESS) {
    return 1;
  }
  failed = SQLExecDirect(stmt, (SQLCHAR *)sql, SQL_NTS) == SQL_ERROR;
  if (failed) {
    SQLGetDiagRec(SQL_HANDLE_STMT, stmt, 1, (SQLCHAR *)sqlstate, NULL, NULL, 0,
                  NULL);
  }
  SQLFreeHandle(SQL_HANDLE_STMT, stmt);

  return failed;
}

/* create_type runs a CREATE TEMPORARY DOMAIN, which gives an SQL type the name
 * of a PostgreSQL type. The domain is in the current schema. If the schema already
 * has a domain with that name (42710), the connection uses that domain. */
static int create_type(SQLHDBC dbc, const char *sql) {
  char sqlstate[6];

  return execute(dbc, sql, sqlstate) && strcmp(sqlstate, "42710") != 0;
}

/* empty_table is a table with no rows. There are no comments (pg_description
 * and pg_shdescription), dependencies (pg_depend), enums (pg_enum) or functions
 * (pg_proc) to describe. A classoid is the name of the table, like the regclass
 * that a query compares it with. */
static VSQL_TABLE(empty_table) { VSQL_END_TABLE(); }

/* built_in_type is a built-in type of pg_type. */
struct built_in_type {
  SQLINTEGER oid;
  const char *name;
  SQLINTEGER length;
  const char *category;
};

static const struct built_in_type built_in_types[] = {
    {16, "bool", 1, "B"},          {20, "int8", 8, "N"},
    {21, "int2", 2, "N"},          {23, "int4", 4, "N"},
    {25, "text", -1, "S"},         {700, "float4", 4, "N"},
    {701, "float8", 8, "N"},       {1042, "bpchar", -1, "S"},
    {1043, "varchar", -1, "S"},    {1082, "date", 4, "D"},
    {1083, "time", 8, "D"},        {1114, "timestamp", 8, "D"},
    {1184, "timestamptz", 8, "D"}, {1266, "timetz", 12, "D"},
    {1700, "numeric", -1, "N"},
};

/* pg_type has the built-in types that columns can have (see pg_attribute).
 * A column of a distinct type has its source type. */
static VSQL_TABLE(pg_type) {
  size_t i;
  /* A row does not have copies of its strings, so each one has its own array. */
  char input[32], output[32], receive[32], send[32];

  for (i = 0; i < sizeof(built_in_types) / sizeof(built_in_types[0]); i++) {
    const struct built_in_type *type = &built_in_types[i];

    snprintf(input, sizeof(input), "%sin", type->name);
    snprintf(output, sizeof(output), "%sout", type->name);
    snprintf(receive, sizeof(receive), "%srecv", type->name);
    snprintf(send, sizeof(send), "%ssend", type->name);

    if (VSQLAddRow(Table, VSQL_ROW(VSQLInteger(type->oid),    // oid
                                   VSQLVarchar(type->name),   // typname
                                   VSQLInteger(11),           // typnamespace
                                   VSQLInteger(10),           // typowner
                                   VSQLInteger(type->length), // typlen
                                   VSQLBoolean(type->length > 0 &&
                                               type->length <= 8), // typbyval
                                   VSQLVarchar("b"),               // typtype
                                   VSQLVarchar(type->category), // typcategory
                                   VSQLBoolean(0),       // typispreferred
                                   VSQLBoolean(1),       // typisdefined
                                   VSQLVarchar(","),     // typdelim
                                   VSQLInteger(0),       // typrelid
                                   VSQLInteger(0),       // typelem
                                   VSQLInteger(0),       // typarray
                                   VSQLVarchar(input),   // typinput
                                   VSQLVarchar(output),  // typoutput
                                   VSQLVarchar(receive), // typreceive
                                   VSQLVarchar(send),    // typsend
                                   VSQLVarchar("-"),     // typmodin
                                   VSQLVarchar("-"),     // typmodout
                                   VSQLVarchar("-"),     // typanalyze
                                   VSQLVarchar("i"),     // typalign
                                   VSQLVarchar("p"),     // typstorage
                                   VSQLBoolean(0),       // typnotnull
                                   VSQLInteger(0),       // typbasetype
                                   VSQLInteger(-1),      // typtypmod
                                   VSQLInteger(0),       // typndims
                                   VSQLInteger(0),       // typcollation
                                   VSQLNull(),           // typdefaultbin
                                   VSQLNull(),           // typdefault
                                   VSQLNull()            // typacl
                                   )) != SQL_SUCCESS) {
      return SQL_ERROR;
    }
  }

  VSQL_END_TABLE();
}

/* pg_roles has the only user (see pg_get_userbyid). */
static VSQL_TABLE(pg_roles) {
  if (VSQLAddRow(Table, VSQL_ROW(VSQLInteger(10),         // oid
                                 VSQLVarchar("vsql"),     // rolname
                                 VSQLBoolean(1),          // rolsuper
                                 VSQLBoolean(1),          // rolinherit
                                 VSQLBoolean(1),          // rolcreaterole
                                 VSQLBoolean(1),          // rolcreatedb
                                 VSQLBoolean(1),          // rolcanlogin
                                 VSQLBoolean(0),          // rolreplication
                                 VSQLInteger(-1),         // rolconnlimit
                                 VSQLVarchar("********"), // rolpassword
                                 VSQLNull(),              // rolvaliduntil
                                 VSQLBoolean(1),          // rolbypassrls
                                 VSQLNull()               // rolconfig
                                 )) != SQL_SUCCESS) {
    return SQL_ERROR;
  }

  VSQL_END_TABLE();
}

/* pg_tablespace has the only tablespace. */
static VSQL_TABLE(pg_tablespace) {
  if (VSQLAddRow(Table, VSQL_ROW(VSQLInteger(1663),         // oid
                                 VSQLVarchar("pg_default"), // spcname
                                 VSQLInteger(10),           // spcowner
                                 VSQLNull(),                // spcacl
                                 VSQLNull()                 // spcoptions
                                 )) != SQL_SUCCESS) {
    return SQL_ERROR;
  }

  VSQL_END_TABLE();
}

/* pg_conversion has the only encoding (UTF8). */
static VSQL_TABLE(pg_conversion) {
  if (VSQLAddRow(Table, VSQL_ROW(VSQLInteger(12000),  // oid
                                 VSQLVarchar("utf8"), // conname
                                 VSQLInteger(11),     // connamespace
                                 VSQLInteger(10),     // conowner
                                 VSQLInteger(6),      // conforencoding
                                 VSQLInteger(6),      // contoencoding
                                 VSQLVarchar("-"),    // conproc
                                 VSQLBoolean(1)       // condefault
                                 )) != SQL_SUCCESS) {
    return SQL_ERROR;
  }

  VSQL_END_TABLE();
}

/* pg_am has the only index access method. */
static VSQL_TABLE(pg_am) {
  if (VSQLAddRow(Table, VSQL_ROW(VSQLInteger(403),         // oid
                                 VSQLVarchar("btree"),     // amname
                                 VSQLVarchar("bthandler"), // amhandler
                                 VSQLVarchar("i")          // amtype
                                 )) != SQL_SUCCESS) {
    return SQL_ERROR;
  }

  VSQL_END_TABLE();
}

/* pg_language has the built-in languages. */
static VSQL_TABLE(pg_language) {
  static const char *const names[] = {"internal", "c", "sql"};
  SQLINTEGER i;

  for (i = 0; i < 3; i++) {
    if (VSQLAddRow(Table, VSQL_ROW(VSQLInteger(12 + i),   // oid
                                   VSQLVarchar(names[i]), // lanname
                                   VSQLInteger(10),       // lanowner
                                   VSQLBoolean(0),        // lanispl
                                   VSQLBoolean(i == 2),   // lanpltrusted
                                   VSQLInteger(0),        // lanplcallfoid
                                   VSQLInteger(0),        // laninline
                                   VSQLInteger(0),        // lanvalidator
                                   VSQLNull()             // lanacl
                                   )) != SQL_SUCCESS) {
      return SQL_ERROR;
    }
  }

  VSQL_END_TABLE();
}

/* pg_settings has the run-time parameters: those that the server reports when a
 * client connects (pg_parameters in vsql/pg.v), and the search_path. */
static VSQL_TABLE(pg_settings) {
  static const char *const settings[][2] = {
      {"server_version", "9.3.10"},
      {"server_encoding", "UTF8"},
      {"client_encoding", "UTF8"},
      {"DateStyle", "ISO, MDY"},
      {"TimeZone", "UTC"},
      {"integer_datetimes", "on"},
      {"standard_conforming_strings", "on"},
      {"is_superuser", "on"},
      {"session_authorization", "vsql"},
      {"search_path", "PUBLIC"},
  };
  size_t i;

  for (i = 0; i < sizeof(settings) / sizeof(settings[0]); i++) {
    if (VSQLAddRow(Table, VSQL_ROW(VSQLVarchar(settings[i][0]), // name
                                   VSQLVarchar(settings[i][1]), // setting
                                   VSQLNull(),                  // unit
                                   VSQLVarchar(""),             // category
                                   VSQLVarchar(""),             // short_desc
                                   VSQLVarchar("string"),       // vartype
                                   VSQLVarchar("default"),      // source
                                   VSQLVarchar(settings[i][1]), // boot_val
                                   VSQLVarchar(settings[i][1])  // reset_val
                                   )) != SQL_SUCCESS) {
      return SQL_ERROR;
    }
  }

  VSQL_END_TABLE();
}

/* create_table registers a table. If the schema already has a table with that
 * name (42P07), the connection uses that table. */
static int create_table(SQLHDBC dbc, const char *sql, VSQLTABLEFUNCTION table) {
  SQLCHAR sqlstate[6] = "";

  if (VSQLCreateVirtualTable(dbc, sql, table, NULL) == SQL_SUCCESS) {
    return 0;
  }
  SQLGetDiagRec(SQL_HANDLE_DBC, dbc, 1, sqlstate, NULL, NULL, 0, NULL);

  return strcmp((char *)sqlstate, "42P07") != 0;
}

/* NUMBERED_TABLES is the table t in the query of a view. It has the schema (s),
 * name, relkind (kind) and position (n) of each table, by schema and name.
 * JSON_TABLE gives the positions. It must be the first table of a FROM, because
 * a join runs it again for each row of the table before it. relkind is 'r' for a
 * table, or 'v' for a view (also the views of the INFORMATION_SCHEMA). It does
 * not have the views of this extension. */
#define NUMBERED_TABLES                                                        \
  "JSON_TABLE((SELECT JSON_ARRAYAGG(JSON_OBJECT('s' VALUE table_schema, "      \
  "'name' VALUE table_name, 'kind' VALUE CASE table_type WHEN 'VIEW' THEN "    \
  "'v' ELSE 'r' END) ORDER BY table_schema, table_name) FROM "                 \
  "INFORMATION_SCHEMA.TABLES WHERE table_type <> 'VIEW' OR table_name NOT IN " \
  "('PG_DATABASE', 'PG_NAMESPACE', 'PG_CLASS', 'PG_ATTRIBUTE', 'PG_ATTRDEF', " \
  "'PG_STATIO_USER_TABLES', 'PG_COLLATION')), 'lax $[*]' COLUMNS (n FOR "      \
  "ORDINALITY, s VARCHAR(255) PATH 'lax $.s', name VARCHAR(255) PATH 'lax "    \
  "$.name', kind VARCHAR(1) PATH 'lax $.kind')) AS t"

/* TABLE_OID is the oid of a table of NUMBERED_TABLES. The oids start at 16384,
 * like the objects that a PostgreSQL user creates. The schemas come first (by
 * name, see pg_namespace), and then the tables. */
#define TABLE_OID                                                              \
  "16383 + (SELECT COUNT(*) FROM INFORMATION_SCHEMA.SCHEMATA) + t.n"

/* PG_DATABASE is the CREATE TEMPORARY VIEW of pg_database. Name is the
 * expression for the name of the only database. */
#define PG_DATABASE(Name)                                                      \
  "CREATE TEMPORARY VIEW pg_database (oid, datname, datdba, encoding, "        \
  "datcollate, datctype, datistemplate, datallowconn, datconnlimit, "          \
  "datlastsysoid, datfrozenxid, datminmxid, dattablespace, datacl) AS VALUES " \
  "(CAST(13000 AS INTEGER), CAST(" Name                                        \
  " AS VARCHAR(255)), CAST(10 AS INTEGER), CAST(6 AS INTEGER), CAST('C' AS "   \
  "VARCHAR(255)), CAST('C' AS VARCHAR(255)), FALSE, TRUE, CAST(-1 AS "         \
  "INTEGER), CAST(13000 AS INTEGER), CAST(0 AS INTEGER), CAST(0 AS INTEGER), " \
  "CAST(1663 AS INTEGER), CAST(NULL AS VARCHAR(255)))"

/* create_view runs a CREATE TEMPORARY VIEW, for a table that has the objects of
 * the database. If the schema already has a table with that name (42P07), the
 * connection uses that table. A view that uses such a table can then have no
 * column that it needs (42703), so the connection does not have that view. */
static int create_view(SQLHDBC dbc, const char *sql) {
  char sqlstate[6];

  return execute(dbc, sql, sqlstate) && strcmp(sqlstate, "42P07") != 0 &&
         strcmp(sqlstate, "42703") != 0;
}

VSQL_EXTENSION(pg) {
  VSQL_EXTENSION_SET(VSQLExtensionVersion, "1.0.0");
  VSQL_EXTENSION_SET(VSQLExtensionDescription,
                     "Types, functions and tables that PostgreSQL clients use");
}

VSQL_EXTENSION_ENABLE(pg) {
  char sqlstate[6];

  /* A SERIALIZABLE transaction waits for the transactions of other connections,
   * and the types do not need it. This is an error if a transaction is already
   * active, which then continues. */
  execute(ConnectionHandle, "SET TRANSACTION ISOLATION LEVEL READ COMMITTED",
          sqlstate);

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

  /* PostgreSQL does not have datetime, but MySQL and SQLite do. */
  if (create_type(ConnectionHandle, "CREATE TEMPORARY DOMAIN datetime AS "
                                    "TIMESTAMP(6) WITHOUT TIME ZONE")) {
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

  if (VSQLCreateFunction(ConnectionHandle,
                         "CREATE FUNCTION version() RETURNS varchar LANGUAGE "
                         "C NO SQL DETERMINISTIC EXTERNAL",
                         version, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION current_setting(setting_name varchar) RETURNS "
          "varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          current_setting, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_userbyid(role_oid integer) RETURNS varchar "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_userbyid, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_encoding_to_char(encoding integer) RETURNS "
          "varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_encoding_to_char, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_tablespace_location(tablespace_oid integer) "
          "RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_tablespace_location, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION obj_description(object integer, catalog_name "
          "varchar) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          obj_description, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION shobj_description(object integer, catalog_name "
          "varchar) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          shobj_description, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_database_size(database_oid integer) RETURNS "
          "bigint LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_database_size, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_total_relation_size(relation integer) RETURNS "
          "bigint LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_total_relation_size, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_relation_size(relation integer) RETURNS bigint "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_relation_size, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_table_size(relation integer) RETURNS bigint "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_table_size, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_indexes_size(relation integer) RETURNS bigint "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_indexes_size, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_stat_get_numscans(relation integer) RETURNS "
          "bigint LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_stat_get_numscans, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_expr(expr varchar, relation integer) RETURNS "
          "varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_expr, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_expr(expr varchar, relation integer, pretty "
          "boolean) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_expr, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(ConnectionHandle,
                         "CREATE FUNCTION pg_get_indexdef(index_oid integer, "
                         "column_no integer, pretty boolean) RETURNS varchar "
                         "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
                         pg_get_indexdef, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_constraintdef(constraint_oid integer) "
          "RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_constraintdef, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_constraintdef(constraint_oid integer, pretty "
          "boolean) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_constraintdef, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_ruledef(rule_oid integer) RETURNS varchar "
          "LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_ruledef, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION pg_get_function_identity_arguments(func_oid "
          "integer) RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          pg_get_function_identity_arguments, NULL) != SQL_SUCCESS) {
    return 1;
  }

  if (VSQLCreateFunction(
          ConnectionHandle,
          "CREATE FUNCTION format_type(type_oid integer, typemod integer) "
          "RETURNS varchar LANGUAGE C NO SQL DETERMINISTIC EXTERNAL",
          format_type, NULL) != SQL_SUCCESS) {
    return 1;
  }

  /* The tables that have the same rows on each connection. */
  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_type (oid INTEGER, typname VARCHAR(255), "
          "typnamespace INTEGER, typowner INTEGER, typlen INTEGER, typbyval "
          "BOOLEAN, typtype VARCHAR(1), typcategory VARCHAR(1), typispreferred "
          "BOOLEAN, typisdefined BOOLEAN, typdelim VARCHAR(1), typrelid "
          "INTEGER, typelem INTEGER, typarray INTEGER, typinput VARCHAR(255), "
          "typoutput VARCHAR(255), typreceive VARCHAR(255), typsend "
          "VARCHAR(255), typmodin VARCHAR(255), typmodout VARCHAR(255), "
          "typanalyze VARCHAR(255), typalign VARCHAR(1), typstorage "
          "VARCHAR(1), typnotnull BOOLEAN, typbasetype INTEGER, typtypmod "
          "INTEGER, typndims INTEGER, typcollation INTEGER, typdefaultbin "
          "VARCHAR(255), typdefault VARCHAR(255), typacl VARCHAR(255))",
          pg_type)) {
    return 1;
  }

  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_roles (oid INTEGER, rolname VARCHAR(255), "
          "rolsuper BOOLEAN, rolinherit BOOLEAN, rolcreaterole BOOLEAN, "
          "rolcreatedb BOOLEAN, rolcanlogin BOOLEAN, rolreplication BOOLEAN, "
          "rolconnlimit INTEGER, rolpassword VARCHAR(255), rolvaliduntil "
          "VARCHAR(255), rolbypassrls BOOLEAN, rolconfig VARCHAR(255))",
          pg_roles)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_tablespace (oid INTEGER, spcname "
                   "VARCHAR(255), spcowner INTEGER, spcacl VARCHAR(255), "
                   "spcoptions VARCHAR(255))",
                   pg_tablespace)) {
    return 1;
  }

  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_settings (name VARCHAR(255), setting "
          "VARCHAR(255), unit VARCHAR(255), category VARCHAR(255), short_desc "
          "VARCHAR(255), vartype VARCHAR(255), source VARCHAR(255), boot_val "
          "VARCHAR(255), reset_val VARCHAR(255))",
          pg_settings)) {
    return 1;
  }

  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_description (objoid INTEGER, classoid "
          "VARCHAR(255), objsubid INTEGER, description VARCHAR(255))",
          empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_shdescription (objoid INTEGER, "
                   "classoid VARCHAR(255), description VARCHAR(255))",
                   empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_depend (classid INTEGER, objid "
                   "INTEGER, objsubid INTEGER, refclassid INTEGER, refobjid "
                   "INTEGER, refobjsubid INTEGER, deptype VARCHAR(1))",
                   empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_enum (enumtypid INTEGER, enumlabel "
                   "VARCHAR(255), enumsortorder DOUBLE PRECISION)",
                   empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_conversion (oid INTEGER, conname "
                   "VARCHAR(255), connamespace INTEGER, conowner INTEGER, "
                   "conforencoding INTEGER, contoencoding INTEGER, conproc "
                   "VARCHAR(255), condefault BOOLEAN)",
                   pg_conversion)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_am (oid INTEGER, amname "
                   "VARCHAR(255), amhandler VARCHAR(255), amtype VARCHAR(1))",
                   pg_am)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_language (oid INTEGER, lanname "
                   "VARCHAR(255), lanowner INTEGER, lanispl BOOLEAN, "
                   "lanpltrusted BOOLEAN, lanplcallfoid INTEGER, laninline "
                   "INTEGER, lanvalidator INTEGER, lanacl VARCHAR(255))",
                   pg_language)) {
    return 1;
  }

  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_proc (oid INTEGER, proname VARCHAR(255), "
          "pronamespace INTEGER, proowner INTEGER, proisagg BOOLEAN, "
          "proiswindow BOOLEAN, prorettype VARCHAR(255), prolang INTEGER, "
          "proargdefaults VARCHAR(255))",
          empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_inherits (inhrelid INTEGER, "
                   "inhparent INTEGER, inhseqno INTEGER)",
                   empty_table)) {
    return 1;
  }

  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_constraint (oid INTEGER, conname "
          "VARCHAR(255), connamespace INTEGER, contype VARCHAR(1), "
          "condeferrable BOOLEAN, condeferred BOOLEAN, convalidated BOOLEAN, "
          "conrelid INTEGER, contypid INTEGER, conindid INTEGER, confrelid "
          "INTEGER, confupdtype VARCHAR(1), confdeltype VARCHAR(1), "
          "confmatchtype VARCHAR(1), conislocal BOOLEAN, coninhcount INTEGER, "
          "connoinherit BOOLEAN, conkey VARCHAR(255), confkey VARCHAR(255), "
          "conbin VARCHAR(255), consrc VARCHAR(255))",
          empty_table)) {
    return 1;
  }

  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_index (indexrelid INTEGER, indrelid "
          "INTEGER, indnatts INTEGER, indisunique BOOLEAN, indisprimary "
          "BOOLEAN, indisexclusion BOOLEAN, indimmediate BOOLEAN, "
          "indisclustered BOOLEAN, indisvalid BOOLEAN, indcheckxmin BOOLEAN, "
          "indisready BOOLEAN, indislive BOOLEAN, indisreplident BOOLEAN, "
          "indkey VARCHAR(255), indcollation VARCHAR(255), indclass "
          "VARCHAR(255), indoption VARCHAR(255), indexprs VARCHAR(255), "
          "indpred VARCHAR(255))",
          empty_table)) {
    return 1;
  }

  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_trigger (oid INTEGER, tgrelid INTEGER, "
          "tgname VARCHAR(255), tgfoid INTEGER, tgtype INTEGER, tgenabled "
          "VARCHAR(1), tgisinternal BOOLEAN, tgconstrrelid INTEGER, "
          "tgconstrindid INTEGER, tgconstraint INTEGER, tgdeferrable BOOLEAN, "
          "tginitdeferred BOOLEAN, tgnargs INTEGER, tgattr VARCHAR(255), "
          "tgargs VARCHAR(255), tgqual VARCHAR(255))",
          empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_rewrite (oid INTEGER, rulename "
                   "VARCHAR(255), ev_class INTEGER, ev_type VARCHAR(1), "
                   "ev_enabled VARCHAR(1), is_instead BOOLEAN, ev_qual "
                   "VARCHAR(255), ev_action VARCHAR(255))",
                   empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_aggregate (aggfnoid INTEGER, "
                   "aggkind VARCHAR(1), aggnumdirectargs INTEGER, aggtransfn "
                   "VARCHAR(255), aggfinalfn VARCHAR(255), aggsortop INTEGER, "
                   "aggtranstype INTEGER, agginitval VARCHAR(255))",
                   empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_default_acl (oid INTEGER, "
                   "defaclrole INTEGER, defaclnamespace INTEGER, defaclobjtype "
                   "VARCHAR(1), defaclacl VARCHAR(255))",
                   empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_extension (oid INTEGER, extname "
                   "VARCHAR(255), extowner INTEGER, extnamespace INTEGER, "
                   "extrelocatable BOOLEAN, extversion VARCHAR(255), extconfig "
                   "VARCHAR(255), extcondition VARCHAR(255))",
                   empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_available_extensions (name "
                   "VARCHAR(255), default_version VARCHAR(255), "
                   "installed_version VARCHAR(255), comment VARCHAR(255))",
                   empty_table)) {
    return 1;
  }

  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_event_trigger (oid INTEGER, evtname "
          "VARCHAR(255), evtevent VARCHAR(255), evtowner INTEGER, evtfoid "
          "INTEGER, evtenabled VARCHAR(1), evttags VARCHAR(255))",
          empty_table)) {
    return 1;
  }

  if (create_table(
          ConnectionHandle,
          "CREATE VIRTUAL TABLE pg_foreign_data_wrapper (oid INTEGER, fdwname "
          "VARCHAR(255), fdwowner INTEGER, fdwhandler INTEGER, fdwvalidator "
          "INTEGER, fdwacl VARCHAR(255), fdwoptions VARCHAR(255))",
          empty_table)) {
    return 1;
  }

  if (create_table(ConnectionHandle,
                   "CREATE VIRTUAL TABLE pg_foreign_server (oid INTEGER, "
                   "srvname VARCHAR(255), srvowner INTEGER, srvfdw INTEGER, "
                   "srvtype VARCHAR(255), srvversion VARCHAR(255), srvacl "
                   "VARCHAR(255), srvoptions VARCHAR(255))",
                   empty_table)) {
    return 1;
  }

  /* The tables that have the objects of the database. A C function cannot run a
   * query on its own connection, so each one is a view of the
   * INFORMATION_SCHEMA. */

  /* pg_database has the only database. The server registers current_database()
   * before it enables the extension. A different connection does not have it, so
   * the name is that of the catalog. */
  if (create_view(
          ConnectionHandle,
          execute(ConnectionHandle, "VALUES current_database()", sqlstate)
              ? PG_DATABASE("CURRENT_CATALOG")
              : PG_DATABASE("current_database()"))) {
    return 1;
  }

  /* The schemas (by name). The built-in types (pg_type) are in pg_catalog. */
  if (create_view(
          ConnectionHandle,
          "CREATE TEMPORARY VIEW pg_namespace (oid, nspname, nspowner, nspacl) "
          "AS VALUES (11, CAST('pg_catalog' AS VARCHAR(255)), 10, CAST(NULL AS "
          "VARCHAR(255))) UNION ALL SELECT CAST(16383 + s.n AS INTEGER), "
          "s.name, CAST(10 AS INTEGER), CAST(NULL AS VARCHAR(255)) FROM "
          "JSON_TABLE((SELECT JSON_ARRAYAGG(schema_name ORDER BY schema_name) "
          "FROM INFORMATION_SCHEMA.SCHEMATA), 'lax $[*]' COLUMNS (n FOR "
          "ORDINALITY, name VARCHAR(255) PATH 'lax $')) AS s")) {
    return 1;
  }

  /* The number of rows is not known (-1). INFORMATION_SCHEMA has a CHECK
   * constraint for each NOT NULL, which relchecks does not count. */
  if (create_view(
          ConnectionHandle,
          "CREATE TEMPORARY VIEW pg_class (oid, relname, relnamespace, "
          "relkind, relowner, reltuples, reltype, reloftype, relam, "
          "relfilenode, reltablespace, relpages, relallvisible, reltoastrelid, "
          "relhasindex, relisshared, relpersistence, relnatts, relchecks, "
          "relhasoids, relhaspkey, relhasrules, relhastriggers, "
          "relhassubclass, relrowsecurity, relforcerowsecurity, "
          "relispopulated, relreplident, relispartition, relfrozenxid, "
          "relminmxid, relacl, reloptions, relpartbound) AS SELECT "
          "CAST(" TABLE_OID
          " AS INTEGER), t.name, n.oid, t.kind, CAST(10 AS INTEGER), CAST(-1 "
          "AS BIGINT), CAST(0 AS INTEGER), CAST(0 AS INTEGER), CAST(0 AS "
          "INTEGER), CAST(0 AS INTEGER), CAST(0 AS INTEGER), CAST(0 AS "
          "INTEGER), CAST(0 AS INTEGER), CAST(0 AS INTEGER), COALESCE(k.keys, "
          "0) > 0, FALSE, CAST('p' AS VARCHAR(1)), CAST(c.columns AS INTEGER), "
          "CAST(COALESCE(k.checks, 0) AS INTEGER), FALSE, COALESCE(k.keys, 0) "
          "> 0, FALSE, FALSE, FALSE, FALSE, FALSE, TRUE, CAST('d' AS "
          "VARCHAR(1)), FALSE, CAST(0 AS INTEGER), CAST(0 AS INTEGER), "
          "CAST(NULL AS VARCHAR(255)), CAST(NULL AS VARCHAR(255)), CAST(NULL "
          "AS VARCHAR(255)) FROM " NUMBERED_TABLES
          " JOIN pg_namespace AS n ON n.nspname = t.s JOIN (SELECT "
          "table_schema, table_name, COUNT(*) AS columns FROM "
          "INFORMATION_SCHEMA.COLUMNS GROUP BY table_schema, table_name) AS c "
          "ON c.table_schema = t.s AND c.table_name = t.name LEFT JOIN (SELECT "
          "table_schema, table_name, SUM(CASE constraint_type WHEN 'PRIMARY "
          "KEY' THEN 1 ELSE 0 END) AS keys, SUM(CASE WHEN constraint_type = "
          "'CHECK' AND constraint_name NOT LIKE table_name || '_NOT_NULL_%' "
          "THEN 1 ELSE 0 END) AS checks FROM "
          "INFORMATION_SCHEMA.TABLE_CONSTRAINTS GROUP BY table_schema, "
          "table_name) AS k ON k.table_schema = t.s AND k.table_name = "
          "t.name")) {
    return 1;
  }

  /* The default collation (100), and each collation by schema and name. */
  if (create_view(
          ConnectionHandle,
          "CREATE TEMPORARY VIEW pg_collation (oid, collname, collnamespace, "
          "collowner, collprovider, collencoding, collcollate, collctype) AS "
          "VALUES (100, CAST('default' AS VARCHAR(255)), 11, 10, CAST('d' AS "
          "VARCHAR(1)), -1, CAST('' AS VARCHAR(255)), CAST('' AS "
          "VARCHAR(255))) UNION ALL SELECT CAST(12099 + c.n AS INTEGER), "
          "c.name, n.oid, CAST(10 AS INTEGER), CAST('c' AS VARCHAR(1)), CAST(6 "
          "AS INTEGER), CAST('C' AS VARCHAR(255)), CAST('C' AS VARCHAR(255)) "
          "FROM JSON_TABLE((SELECT JSON_ARRAYAGG(JSON_OBJECT('s' VALUE "
          "collation_schema, 'name' VALUE collation_name) ORDER BY "
          "collation_schema, collation_name) FROM "
          "INFORMATION_SCHEMA.COLLATIONS), 'lax $[*]' COLUMNS (n FOR "
          "ORDINALITY, s VARCHAR(255) PATH 'lax $.s', name VARCHAR(255) PATH "
          "'lax $.name')) AS c JOIN pg_namespace AS n ON n.nspname = c.s")) {
    return 1;
  }

  /* The columns of each table, numbered from 1. A type that PostgreSQL does not
   * have (or that has a different text format) is text. atttypmod is what
   * format_type() uses. A NUMERIC with no precision has the precision 1000.
   * A column with the collation UCS_BASIC has the default collation. A column of
   * a distinct type has its source type. */
  if (create_view(
          ConnectionHandle,
          "CREATE TEMPORARY VIEW pg_attribute (attrelid, attname, atttypid, "
          "attstattarget, attlen, attnum, attndims, attcacheoff, atttypmod, "
          "attbyval, attstorage, attalign, attnotnull, atthasdef, attidentity, "
          "attgenerated, attisdropped, attislocal, attinhcount, attcollation, "
          "attacl, attoptions, attfdwoptions) AS SELECT CAST(" TABLE_OID
          " AS INTEGER), CAST(c.column_name AS VARCHAR(255)), y.oid, CAST(-1 "
          "AS INTEGER), y.typlen, CAST(c.ordinal_position AS INTEGER), CAST(0 "
          "AS INTEGER), CAST(-1 AS INTEGER), CAST(CASE WHEN y.oid IN (1042, "
          "1043) THEN COALESCE(c.character_maximum_length, "
          "d.character_maximum_length) + 4 WHEN y.oid IN (1083, 1114, 1184, "
          "1266) THEN COALESCE(c.datetime_precision, d.datetime_precision) "
          "WHEN y.oid = 1700 AND COALESCE(c.numeric_precision, "
          "d.numeric_precision) < 1000 THEN COALESCE(c.numeric_precision, "
          "d.numeric_precision) * 65536 + COALESCE(c.numeric_scale, "
          "d.numeric_scale) + 4 ELSE -1 END AS INTEGER), y.typbyval, CAST('p' "
          "AS VARCHAR(1)), CAST('i' AS VARCHAR(1)), c.is_nullable = 'NO', "
          "c.column_default IS NOT NULL, CAST(CASE c.is_identity WHEN 'YES' "
          "THEN 'd' ELSE '' END AS VARCHAR(1)), CAST('' AS VARCHAR(1)), FALSE, "
          "TRUE, CAST(0 AS INTEGER), CAST(CASE WHEN COALESCE(c.collation_name, "
          "d.collation_name) IS NULL THEN 0 WHEN COALESCE(c.collation_schema, "
          "d.collation_schema) = 'INFORMATION_SCHEMA' AND "
          "COALESCE(c.collation_name, d.collation_name) = 'UCS_BASIC' THEN 100 "
          "ELSE (SELECT l.oid FROM pg_collation AS l JOIN pg_namespace AS m ON "
          "m.oid = l.collnamespace WHERE m.nspname = "
          "COALESCE(c.collation_schema, d.collation_schema) AND l.collname = "
          "COALESCE(c.collation_name, d.collation_name)) END AS INTEGER), "
          "CAST(NULL AS VARCHAR(255)), CAST(NULL AS VARCHAR(255)), CAST(NULL "
          "AS VARCHAR(255)) FROM " NUMBERED_TABLES
          " JOIN INFORMATION_SCHEMA.COLUMNS AS c ON t.s = c.table_schema AND "
          "t.name = c.table_name LEFT JOIN "
          "INFORMATION_SCHEMA.USER_DEFINED_TYPES AS d ON "
          "d.user_defined_type_schema = c.udt_schema AND "
          "d.user_defined_type_name = c.udt_name JOIN pg_type AS y ON y.oid = "
          "CASE COALESCE(d.data_type, c.data_type) WHEN 'BOOLEAN' THEN 16 WHEN "
          "'BIGINT' THEN 20 WHEN 'SMALLINT' THEN 21 WHEN 'INTEGER' THEN 23 "
          "WHEN 'REAL' THEN 700 WHEN 'DOUBLE PRECISION' THEN 701 WHEN "
          "'CHARACTER' THEN 1042 WHEN 'CHARACTER VARYING' THEN 1043 WHEN "
          "'DATE' THEN 1082 WHEN 'TIME' THEN 1083 WHEN 'TIMESTAMP' THEN 1114 "
          "WHEN 'TIMESTAMP WITH TIME ZONE' THEN 1184 WHEN 'TIME WITH TIME "
          "ZONE' THEN 1266 WHEN 'DECIMAL' THEN 1700 WHEN 'NUMERIC' THEN 1700 "
          "ELSE 25 END")) {
    return 1;
  }

  /* The defaults of the columns. pg_get_expr returns adbin with no change. */
  if (create_view(
          ConnectionHandle,
          "CREATE TEMPORARY VIEW pg_attrdef (oid, adrelid, adnum, adbin, "
          "adsrc) AS SELECT CAST(0 AS INTEGER), CAST(" TABLE_OID
          " AS INTEGER), CAST(c.ordinal_position AS INTEGER), "
          "CAST(c.column_default AS VARCHAR(4000)), CAST(c.column_default AS "
          "VARCHAR(4000)) FROM " NUMBERED_TABLES
          " JOIN INFORMATION_SCHEMA.COLUMNS AS c ON t.s = c.table_schema AND "
          "t.name = c.table_name WHERE c.column_default IS NOT NULL")) {
    return 1;
  }

  /* The tables (but not the views) of each schema. */
  if (create_view(ConnectionHandle,
                  "CREATE TEMPORARY VIEW pg_statio_user_tables (relid, "
                  "schemaname, relname) AS SELECT CAST(" TABLE_OID
                  " AS INTEGER), t.s, t.name FROM " NUMBERED_TABLES
                  " WHERE t.kind = 'r'")) {
    return 1;
  }

  return 0;
}
