module vsql

// Each function in this file is manualfree. The flagger only reads the
// statement, but -autofree frees the parts of the statement that the flagger
// copies into variables (there is no small repro yet). The flagger runs only
// when you enable it.

// ISO/IEC 9075-1:2023, 9.6, SQL flagger
//
// An SQL Flagger finds the SQL language that is not Core SQL, so that you can
// move the SQL to a different SQL-implementation. vsql gives "Core SQL
// Flagging" with "Syntax Only" checking, and also "SQL Feature Flagging". vsql
// flags each statement with the optional features of ISO/IEC 9075-2:2023 that
// it uses.
//
// The parser records the features (see Parser.flag) of the language that a
// Conformance Rule of ISO/IEC 9075-2 does not permit without a feature. vsql
// finds the rules that depend on what a name refers to when it plans the
// statement with the catalog (see Connection.resolved_features).
//
// An implementation-defined feature (an extension that only vsql has) has a
// Feature ID that starts with "V" (see ISO/IEC 9075-1:2023, 6.3.10, Feature ID
// and Feature Name). It is VXXX-YY, where VXXX is the thing that vsql extends
// and YY is each extension of it. The first digit of VXXX is the kind of thing
// that vsql extends:
//
// - 0 for a statement that is not in the standard.
// - 1 for a statement of the standard (with its aliases).
// - 2 for a query.
// - 3 for an operator or predicate.
// - 4 for a function, by its category in the Functions docs.
// - 5 for PostgreSQL compatibility, which vsql registers only for the clients
//   of the server (see pg.v), by its section of the PostgreSQL docs.
// - 6 for an object in the database that is not in the standard (such as a
//   view of the VSQL schema), or a change to an object of the standard.

// The implementation-defined features, which the SQL Flagging docs also list.
// vsql flags them, which is implementation-defined (ISO/IEC 9075-1:2023, 9.5,
// Extensions and options).
//
// V001: EXPLAIN.
// - V001-01: EXPLAIN before a query (such as SELECT or VALUES).
// - V001-02: EXPLAIN before a searched DELETE.
// - V001-03: EXPLAIN before a searched UPDATE.
//
// V002: CREATE INDEX.
// - V002-01: CREATE INDEX.
// - V002-02: CREATE UNIQUE INDEX.
// - V002-03: CREATE INDEX IF NOT EXISTS.
//
// V003: DROP INDEX.
// - V003-01: DROP INDEX.
// - V003-02: DROP INDEX IF EXISTS.
//
// V004: VACUUM.
// - V004-01: VACUUM.
//
// V005: CREATE VIRTUAL TABLE.
// - V005-01: CREATE VIRTUAL TABLE.
//
// V006: SHOW STORAGE.
// - V006-01: SHOW STORAGE of TABLES (also without FOR, or FOR ALL).
// - V006-02: SHOW STORAGE of INDEXES (also without FOR, or FOR ALL).
// - V006-03: SHOW STORAGE of LARGE OBJECTS (also without FOR, or FOR ALL).
// - V006-04: SHOW STORAGE FOR CATALOG.
// - V006-05: SHOW STORAGE with LIKE.
// - V006-06: SHOW STORAGE with IN.
// - V006-07: SHOW STORAGE with ORDER BY.
//
// V007: SHOW FUNCTIONS.
// - V007-01: SHOW FUNCTIONS.
// - V007-02: SHOW FUNCTIONS with LIKE.
//
// V008: SHOW SCHEMAS.
// - V008-01: SHOW SCHEMAS.
// - V008-02: SHOW SCHEMAS with LIKE.
//
// V009: SHOW SEQUENCES.
// - V009-01: SHOW SEQUENCES.
// - V009-02: SHOW SEQUENCES with LIKE.
// - V009-03: SHOW SEQUENCES with IN.
//
// V010: SHOW TABLES.
// - V010-01: SHOW TABLES.
// - V010-02: SHOW TABLES with LIKE.
// - V010-03: SHOW TABLES with IN.
//
// V011: SHOW VIEWS.
// - V011-01: SHOW VIEWS.
// - V011-02: SHOW VIEWS with LIKE.
// - V011-03: SHOW VIEWS with IN.
//
// V012: SHOW CREATE SEQUENCE.
// - V012-01: SHOW CREATE SEQUENCE.
//
// V013: SHOW CREATE TABLE.
// - V013-01: SHOW CREATE TABLE.
// - V013-02: SHOW CREATE TABLE with ONLY.
// - V013-03: SHOW CREATE TABLE with WITHOUT.
//
// V014: SHOW CREATE VIEW.
// - V014-01: SHOW CREATE VIEW.
//
// V015: SHOW EXPLAIN.
// - V015-01: SHOW EXPLAIN.
//
// V016: SHOW OPTIMIZATIONS.
// - V016-01: SHOW OPTIMIZATIONS.
//
// V017: SET OPTIMIZATIONS.
// - V017-01: SET OPTIMIZATIONS.
//
// V018: SET COSTS.
// - V018-01: SET COSTS.
//
// V019: SHOW COSTS.
// - V019-01: SHOW COSTS.
//
// V101: CREATE SCHEMA.
// - V101-01: CREATE SCHEMA IF NOT EXISTS.
//
// V102: DROP SCHEMA.
// - V102-01: DROP SCHEMA IF EXISTS.
//
// V103: CREATE TABLE.
// - V103-01: CREATE TABLE IF NOT EXISTS.
// - V103-02: CREATE TABLE AS with a query that is not in parentheses.
// - V103-03: CREATE TABLE AS without WITH DATA or WITH NO DATA (it is WITH
//   DATA).
//
// V104: DROP TABLE.
// - V104-01: DROP TABLE without a <drop behavior> (it is RESTRICT).
// - V104-02: DROP TABLE IF EXISTS.
//
// V105: ALTER TABLE.
// - V105-01: DROP COLUMN without a <drop behavior> (it is RESTRICT).
// - V105-02: DROP CONSTRAINT without a <drop behavior> (it is RESTRICT).
//
// V106: CREATE SEQUENCE.
// - V106-01: CREATE SEQUENCE IF NOT EXISTS.
//
// V107: DROP SEQUENCE.
// - V107-01: DROP SEQUENCE without a <drop behavior> (it is RESTRICT).
// - V107-02: DROP SEQUENCE IF EXISTS.
//
// V108: DECLARE CURSOR.
// - V108-01: DECLARE CURSOR outside of an SQL-client module.
//
// V109: OPEN.
// - V109-01: OPEN outside of an SQL-client module.
//
// V110: FETCH.
// - V110-01: FETCH without INTO (the row is returned).
//
// V111: CLOSE.
// - V111-01: CLOSE outside of an SQL-client module.
//
// V112: DELETE.
// - V112-01: DELETE WHERE CURRENT OF outside of an SQL-client module.
//
// V113: UPDATE.
// - V113-01: UPDATE WHERE CURRENT OF outside of an SQL-client module.
//
// V114: START TRANSACTION.
// - V114-01: BEGIN instead of START TRANSACTION.
//
// V115: COMMIT.
// - V115-01: COMMIT TRANSACTION instead of COMMIT.
// - V115-02: END instead of COMMIT.
//
// V116: ROLLBACK.
// - V116-01: ROLLBACK TRANSACTION instead of ROLLBACK.
// - V116-02: ABORT instead of ROLLBACK.
//
// V117: PREPARE.
// - V117-01: PREPARE from a literal, rather than a host parameter.
//
// V118: EXECUTE IMMEDIATE.
// - V118-01: EXECUTE IMMEDIATE of a literal, rather than a host parameter.
//
// V119: DROP VIEW.
// - V119-01: DROP VIEW without a <drop behavior> (it is RESTRICT).
//
// V122: CREATE FUNCTION.
// - V122-01: CREATE OR REPLACE FUNCTION.
//
// V201: FROM.
// - V201-01: SELECT without a FROM clause.
// - V201-02: A derived table without a correlation name.
//
// V202: ORDER BY.
// - V202-01: A sort key without a column reference.
// - V202-02: A sort key that contains a subquery.
// - V202-03: A sort key that contains an aggregate function.
//
// V203: LIMIT.
// - V203-01: LIMIT instead of FETCH FIRST.
// - V203-02: OFFSET without ROW or ROWS.
// - V203-03: LIMIT offset, count.
//
// V204: Select list.
// - V204-01: An asterisk with other items in the select list.
//
// V301: Comparison operators.
// - V301-01: != as an alias for <>.
//
// V302: ILIKE.
// - V302-01: ILIKE and NOT ILIKE (a case-insensitive LIKE).
//
// V303: CAST.
// - V303-01: x::type instead of CAST(x AS type).
// - V303-02: a COLLATE in the data type of a CAST.
//
// V304: Dynamic parameters.
// - V304-01: $1, $2 and the other numbered parameters instead of ?.
//
// V305: Datetime subtraction.
// - V305-01: DATE - DATE without an interval qualifier.
// - V305-02: TIME - TIME without an interval qualifier.
// - V305-03: TIMESTAMP - TIMESTAMP without an interval qualifier.
//
// V401: Conditional functions.
// - V401-01: IF.
//
// V402: Date and time functions.
// - V402-01: NOW() instead of CURRENT_TIMESTAMP.
// - V402-02 to V402-08: EXTRACT fields (see vsql_extract_fields).
// - V402-09: MAKE_DATE.
// - V402-10: MAKE_TIME.
// - V402-11: MAKE_TIMESTAMP.
// - V402-12: MAKE_TIMESTAMPTZ.
// - V402-13 to V402-19: more EXTRACT fields (see vsql_extract_fields).
// - V402-20: DATE_TRUNC.
// - V402-21: MAKE_INTERVAL.
// - V402-22: LAST_DAY.
// - V402-23: AGE.
// - V402-24: TO_TIMESTAMP.
//
// V403: Mathematical functions.
// - V403-01: MOD with an argument that has a scale or is approximate.
// - V403-02: ROUND.
// - V403-03: TRUNC.
// - V403-04: SIGN.
// - V403-05: PI.
// - V403-06: RANDOM.
// - V403-07: ATAN2.
// - V403-08: DEGREES.
// - V403-09: RADIANS.
// - V403-10: CBRT.
// - V403-11: FACTORIAL.
// - V403-12: GCD.
// - V403-13: LCM.
// - V403-14: ERF.
// - V403-15: ERFC.
// - V403-16: GAMMA.
// - V403-17: LGAMMA.
// - V403-18: INTEGER_TO_BASE.
// - V403-19: BASE_TO_INTEGER.
// - V403-20: INTEGER_TO_HEX.
// - V403-21: HEX_TO_INTEGER.
// - V403-22: TRIM_SCALE.
// - V403-23: MIN_SCALE.
// - V403-24: RANDOM with a minimum and maximum.
// - V403-25: RANDOM_NORMAL.
// - V403-26: RANDOM_BINARY.
// - V403-27: ASINH.
// - V403-28: ACOSH.
// - V403-29: ATANH.
//
// V404: String functions.
// - V404-01: TRIM with only FROM.
// - V404-02: REPLACE.
// - V404-03: REPEAT.
// - V404-04: INITCAP.
// - V404-05: CHR.
// - V404-06: UNICODE.
// - V404-07: SPLIT_PART.
// - V404-08: CONCAT.
// - V404-09: CONCAT_WS.
// - V404-10: LENGTH.
// - V404-11: REVERSE.
// - V404-12: STARTS_WITH.
// - V404-13: ENDS_WITH.
// - V404-14: QUOTE.
// - V404-15: QUOTE_IDENT.
// - V404-16: LEFT.
// - V404-17: RIGHT.
// - V404-18: TRANSLATE with three arguments.
// - V404-20: SUBSTRING with commas.
// - V404-24: LIKE_ESCAPE.
// - V404-25: SIMILAR_ESCAPE.
// - V404-26: LEVENSHTEIN.
// - V404-27: SOUNDEX.
// - V404-28: FORMAT.
// - V404-29: UNQUOTE_IDENT.
//
// V405: Aggregate functions.
// - V405-01: MODE() WITHIN GROUP.
// - V405-02: PRODUCT.
// - V405-03: MEDIAN.
// - V405-04: BIT_AND.
// - V405-05: BIT_OR.
// - V405-06: BIT_XOR.
// - V405-07: ARG_MIN.
// - V405-08: ARG_MAX.
//
// V406: Binary string functions.
// - V406-01: BINARY_TO_HEX.
// - V406-02: HEX_TO_BINARY.
// - V406-03: BINARY_TO_BASE64.
// - V406-04: BASE64_TO_BINARY.
// - V406-05: COMPRESS.
// - V406-06: DECOMPRESS.
// - V406-07: TEXT_TO_BINARY.
// - V406-08: BINARY_TO_TEXT.
//
// V407: UUID functions.
// - V407-01: GENERATE_UUID_V4.
// - V407-02: GENERATE_UUID_V7.
// - V407-03: UUID_TO_BINARY.
// - V407-04: BINARY_TO_UUID.
//
// V410: Size functions.
// - V410-01: FORMAT_SIZE.
// - V410-02: PARSE_SIZE.
//
// V411: Build functions.
// - V411-01: BUILD_VERSION.
// - V411-02: BUILD_COMMIT.
// - V411-03: BUILD_DATE.
// - V411-04: BUILD_V_VERSION.
// - V411-05: BUILD_V_COMMIT.
// - V411-06: BUILD_C_COMPILER.
//
// V412: Series functions.
// - V412-01: GENERATE_SERIES.
//
// V413: Sequence functions.
// - V413-01: CURRVAL.
// - V413-02: LASTVAL.
//
// V414: Utility functions.
// - V414-01: ERROR.
// - V414-02: SLEEP.
//
// V415: Diagnostics functions.
// - V415-01: ROW_COUNT.
// - V415-02: TRANSACTION_ACTIVE.
// - V415-03: RETURNED_SQLSTATE.
// - V415-04: MESSAGE_TEXT.
// - V415-05: DIAGNOSTICS(COMMAND_FUNCTION).
// - V415-06: DIAGNOSTICS(COMMAND_FUNCTION_CODE).
// - V415-07: DIAGNOSTICS(DYNAMIC_FUNCTION).
// - V415-08: DIAGNOSTICS(DYNAMIC_FUNCTION_CODE).
// - V415-09: DIAGNOSTICS(MORE).
// - V415-10: DIAGNOSTICS(NUMBER).
// - V415-11: DIAGNOSTICS(ROW_COUNT).
// - V415-12: DIAGNOSTICS(TRANSACTION_ACTIVE).
// - V415-13: DIAGNOSTICS(TRANSACTIONS_COMMITTED).
// - V415-14: DIAGNOSTICS(TRANSACTIONS_ROLLED_BACK).
// - V415-15: DIAGNOSTICS(CATALOG_NAME, n).
// - V415-16: DIAGNOSTICS(CLASS_ORIGIN, n).
// - V415-17: DIAGNOSTICS(COLUMN_NAME, n).
// - V415-18: DIAGNOSTICS(CONDITION_NUMBER, n).
// - V415-19: DIAGNOSTICS(CONNECTION_NAME, n).
// - V415-20: DIAGNOSTICS(CONSTRAINT_CATALOG, n).
// - V415-21: DIAGNOSTICS(CONSTRAINT_NAME, n).
// - V415-22: DIAGNOSTICS(CONSTRAINT_SCHEMA, n).
// - V415-23: DIAGNOSTICS(CURSOR_NAME, n).
// - V415-24: DIAGNOSTICS(MESSAGE_LENGTH, n).
// - V415-25: DIAGNOSTICS(MESSAGE_OCTET_LENGTH, n).
// - V415-26: DIAGNOSTICS(MESSAGE_TEXT, n).
// - V415-27: DIAGNOSTICS(PARAMETER_MODE, n).
// - V415-28: DIAGNOSTICS(PARAMETER_NAME, n).
// - V415-29: DIAGNOSTICS(PARAMETER_ORDINAL_POSITION, n).
// - V415-30: DIAGNOSTICS(RETURNED_SQLSTATE, n).
// - V415-31: DIAGNOSTICS(ROUTINE_CATALOG, n).
// - V415-32: DIAGNOSTICS(ROUTINE_NAME, n).
// - V415-33: DIAGNOSTICS(ROUTINE_SCHEMA, n).
// - V415-34: DIAGNOSTICS(SCHEMA_NAME, n).
// - V415-35: DIAGNOSTICS(SERVER_NAME, n).
// - V415-36: DIAGNOSTICS(SPECIFIC_NAME, n).
// - V415-37: DIAGNOSTICS(SUBCLASS_ORIGIN, n).
// - V415-38: DIAGNOSTICS(TABLE_NAME, n).
// - V415-39: DIAGNOSTICS(TRIGGER_CATALOG, n).
// - V415-40: DIAGNOSTICS(TRIGGER_NAME, n).
// - V415-41: DIAGNOSTICS(TRIGGER_SCHEMA, n).
//
// V416: File functions.
// - V416-01: READ_FILE.
// - V416-02: WRITE_FILE.
// - V416-03: APPEND_FILE.
// - V416-04: FILE_EXISTS.
// - V416-05: FILE_SIZE.
// - V416-06: DELETE_FILE.
// - V416-07: MAKE_DIR.
// - V416-08: REMOVE_DIR.
// - V416-09: READ_DIR.
// - V416-10: DIR_EXISTS.
//
// V417: IP address functions.
// - V417-01: IP_TO_BINARY.
// - V417-02: BINARY_TO_IP.
// - V417-03: IP_IN_RANGE.
// - V417-04: IS_IPV4.
// - V417-05: IS_IPV6.
//
// V418: Unit functions.
// - V418-01: CONVERT_UNIT.
//
// V501: PostgreSQL session information functions.
// - V501-01: current_database().
// - V501-02: version().
//
// V502: PostgreSQL system catalogs.
// - V502-01: pg_aggregate.
// - V502-02: pg_am.
// - V502-03: pg_attrdef.
// - V502-04: pg_attribute.
// - V502-05: pg_class.
// - V502-06: pg_collation.
// - V502-07: pg_constraint.
// - V502-08: pg_conversion.
// - V502-09: pg_database.
// - V502-10: pg_default_acl.
// - V502-11: pg_depend.
// - V502-12: pg_description.
// - V502-13: pg_enum.
// - V502-14: pg_event_trigger.
// - V502-15: pg_extension.
// - V502-16: pg_foreign_data_wrapper.
// - V502-17: pg_foreign_server.
// - V502-18: pg_index.
// - V502-19: pg_inherits.
// - V502-20: pg_language.
// - V502-21: pg_namespace.
// - V502-22: pg_proc.
// - V502-23: pg_rewrite.
// - V502-24: pg_shdescription.
// - V502-25: pg_tablespace.
// - V502-26: pg_trigger.
// - V502-27: pg_type.
//
// V503: PostgreSQL system views.
// - V503-01: pg_available_extensions.
// - V503-02: pg_roles.
// - V503-03: pg_settings.
//
// V504: PostgreSQL statistics.
// - V504-01: pg_stat_get_numscans().
// - V504-02: pg_statio_user_tables.
//
// V505: PostgreSQL system catalog information functions.
// - V505-01: format_type().
// - V505-02: pg_encoding_to_char().
// - V505-03: pg_get_constraintdef().
// - V505-04: pg_get_expr().
// - V505-05: pg_get_function_identity_arguments().
// - V505-06: pg_get_indexdef().
// - V505-07: pg_get_ruledef().
// - V505-08: pg_get_userbyid().
// - V505-09: pg_tablespace_location().
//
// V506: PostgreSQL comment information functions.
// - V506-01: obj_description().
// - V506-02: shobj_description().
//
// V507: PostgreSQL configuration settings functions.
// - V507-01: current_setting().
//
// V508: PostgreSQL database object size functions.
// - V508-01: pg_database_size().
// - V508-02: pg_indexes_size().
// - V508-03: pg_relation_size().
// - V508-04: pg_table_size().
// - V508-05: pg_total_relation_size().
//
// V601: The views of the functions in the VSQL schema.
// - V601-01: VSQL.FUNCTIONS.
// - V601-02: VSQL.FUNCTION_PARAMETERS.
//
// V602: The views of VACUUM in the VSQL schema.
// - V602-01: VSQL.LAST_VACUUM.
// - V602-02: VSQL.LAST_VACUUM_ANALYZE.
//
// V603: The views of EXPLAIN in the VSQL schema.
// - V603-01: VSQL.LAST_EXPLAIN.
// - V603-02: VSQL.OPTIMIZATIONS.
//
// V604: The views of the costs in the VSQL schema.
// - V604-01: VSQL.COSTS.
// - V604-02: VSQL.LAST_CALIBRATION.
//
// V606: The views of the properties of the objects in the VSQL schema.
// - V606-01: VSQL.OBJECT_PROPERTIES.
// - V606-02: VSQL.OBJECT_PROPERTY_TYPES.
//
// V701: BOOLEAN.
// - V701-01: BOOL as an alias for BOOLEAN.
const vsql_explain_query = 'V001-01'
const vsql_explain_delete = 'V001-02'
const vsql_explain_update = 'V001-03'
const vsql_create_index = 'V002-01'
const vsql_create_unique_index = 'V002-02'
const vsql_create_index_if_not_exists = 'V002-03'
const vsql_drop_index = 'V003-01'
const vsql_drop_index_if_exists = 'V003-02'
const vsql_vacuum = 'V004-01'
const vsql_last_vacuum = 'V602-01'
const vsql_last_vacuum_analyze = 'V602-02'
const vsql_create_virtual_table = 'V005-01'
const vsql_show_storage_tables = 'V006-01'
const vsql_show_storage_indexes = 'V006-02'
const vsql_show_storage_large_objects = 'V006-03'
const vsql_show_storage_catalog = 'V006-04'
const vsql_show_storage_like = 'V006-05'
const vsql_show_storage_in = 'V006-06'
const vsql_show_storage_order_by = 'V006-07'
const vsql_functions_view = 'V601-01'
const vsql_function_parameters_view = 'V601-02'
const vsql_last_explain = 'V603-01'
const vsql_optimizations = 'V603-02'
const vsql_costs_view = 'V604-01'
const vsql_last_calibration = 'V604-02'
const vsql_object_properties = 'V606-01'
const vsql_object_property_types = 'V606-02'
const vsql_bool_type = 'V701-01'
const vsql_show_functions = 'V007-01'
const vsql_show_functions_like = 'V007-02'
const vsql_show_schemas = 'V008-01'
const vsql_show_schemas_like = 'V008-02'
const vsql_show_sequences = 'V009-01'
const vsql_show_sequences_like = 'V009-02'
const vsql_show_sequences_in = 'V009-03'
const vsql_show_tables = 'V010-01'
const vsql_show_tables_like = 'V010-02'
const vsql_show_tables_in = 'V010-03'
const vsql_show_views = 'V011-01'
const vsql_show_views_like = 'V011-02'
const vsql_show_views_in = 'V011-03'
const vsql_show_create_sequence = 'V012-01'
const vsql_show_create_table = 'V013-01'
const vsql_show_create_only = 'V013-02'
const vsql_show_create_without = 'V013-03'
const vsql_show_create_view = 'V014-01'
const vsql_show_explain = 'V015-01'
const vsql_show_optimizations = 'V016-01'
const vsql_set_optimizations = 'V017-01'
const vsql_set_costs = 'V018-01'
const vsql_show_costs = 'V019-01'
const vsql_create_schema_if_not_exists = 'V101-01'
const vsql_drop_schema_if_exists = 'V102-01'
const vsql_create_table_if_not_exists = 'V103-01'
const vsql_create_table_as_query = 'V103-02'
const vsql_create_table_as_with_data = 'V103-03'
const vsql_drop_table_behavior = 'V104-01'
const vsql_drop_table_if_exists = 'V104-02'
const vsql_drop_column_behavior = 'V105-01'
const vsql_drop_constraint_behavior = 'V105-02'
const vsql_create_sequence_if_not_exists = 'V106-01'
const vsql_drop_sequence_behavior = 'V107-01'
const vsql_drop_sequence_if_exists = 'V107-02'
const vsql_declare_cursor = 'V108-01'
const vsql_open_cursor = 'V109-01'
const vsql_fetch_without_into = 'V110-01'
const vsql_close_cursor = 'V111-01'
const vsql_delete_positioned = 'V112-01'
const vsql_update_positioned = 'V113-01'
const vsql_begin = 'V114-01'
const vsql_commit_transaction = 'V115-01'
const vsql_end = 'V115-02'
const vsql_rollback_transaction = 'V116-01'
const vsql_abort = 'V116-02'
const vsql_prepare_literal = 'V117-01'
const vsql_execute_immediate_literal = 'V118-01'
const vsql_drop_view_behavior = 'V119-01'
const vsql_create_or_replace_function = 'V122-01'
const vsql_select_without_from = 'V201-01'
const vsql_derived_table_without_name = 'V201-02'
const vsql_sort_key_without_column = 'V202-01'
const vsql_sort_key_subquery = 'V202-02'
const vsql_sort_key_aggregate = 'V202-03'
const vsql_limit = 'V203-01'
const vsql_offset_without_rows = 'V203-02'
const vsql_limit_offset_count = 'V203-03'
const vsql_asterisk_with_other_items = 'V204-01'
const vsql_bang_equals = 'V301-01'
const vsql_ilike = 'V302-01'
const vsql_double_colon_cast = 'V303-01'
const vsql_cast_collate = 'V303-02'
const vsql_numbered_parameter = 'V304-01'
const vsql_date_subtraction = 'V305-01'
const vsql_time_subtraction = 'V305-02'
const vsql_timestamp_subtraction = 'V305-03'
const vsql_if = 'V401-01'
const vsql_now = 'V402-01'

// vsql_extract_fields are the fields of EXTRACT that are not in the standard.
const vsql_extract_fields = {
	'DOW':          'V402-02'
	'ISODOW':       'V402-03'
	'DOY':          'V402-04'
	'WEEK':         'V402-05'
	'ISOYEAR':      'V402-06'
	'QUARTER':      'V402-07'
	'EPOCH':        'V402-08'
	// V402-13 to V402-19 came after MAKE_DATE and the others.
	'JULIAN':       'V402-13'
	'CENTURY':      'V402-14'
	'DECADE':       'V402-15'
	'MILLENNIUM':   'V402-16'
	'MILLISECONDS': 'V402-17'
	'MICROSECONDS': 'V402-18'
	'TIMEZONE':     'V402-19'
}

const vsql_make_date = 'V402-09'
const vsql_make_time = 'V402-10'
const vsql_make_timestamp = 'V402-11'
const vsql_make_timestamptz = 'V402-12'
const vsql_date_trunc = 'V402-20'
const vsql_make_interval = 'V402-21'
const vsql_last_day = 'V402-22'
const vsql_age = 'V402-23'
const vsql_to_timestamp = 'V402-24'
const vsql_mod_not_integer = 'V403-01'
const vsql_round = 'V403-02'
const vsql_trunc = 'V403-03'
const vsql_sign = 'V403-04'
const vsql_pi = 'V403-05'
const vsql_random = 'V403-06'
const vsql_atan2 = 'V403-07'
const vsql_degrees = 'V403-08'
const vsql_radians = 'V403-09'
const vsql_cbrt = 'V403-10'
const vsql_factorial = 'V403-11'
const vsql_gcd = 'V403-12'
const vsql_lcm = 'V403-13'
const vsql_erf = 'V403-14'
const vsql_erfc = 'V403-15'
const vsql_gamma = 'V403-16'
const vsql_lgamma = 'V403-17'
const vsql_integer_to_base = 'V403-18'
const vsql_base_to_integer = 'V403-19'
const vsql_integer_to_hex = 'V403-20'
const vsql_hex_to_integer = 'V403-21'
const vsql_trim_scale = 'V403-22'
const vsql_min_scale = 'V403-23'
const vsql_random_range = 'V403-24'
const vsql_random_normal = 'V403-25'
const vsql_random_binary = 'V403-26'
const vsql_asinh = 'V403-27'
const vsql_acosh = 'V403-28'
const vsql_atanh = 'V403-29'
const vsql_trim_only_from = 'V404-01'
const vsql_replace = 'V404-02'
const vsql_repeat = 'V404-03'
const vsql_initcap = 'V404-04'
const vsql_chr = 'V404-05'
const vsql_unicode = 'V404-06'
const vsql_split_part = 'V404-07'
const vsql_concat = 'V404-08'
const vsql_concat_ws = 'V404-09'
const vsql_length = 'V404-10'
const vsql_reverse = 'V404-11'
const vsql_starts_with = 'V404-12'
const vsql_ends_with = 'V404-13'
const vsql_quote = 'V404-14'
const vsql_quote_ident = 'V404-15'
const vsql_left = 'V404-16'
const vsql_right = 'V404-17'
const vsql_translate = 'V404-18'
const vsql_substring_commas = 'V404-20'
const vsql_like_escape = 'V404-24'
const vsql_similar_escape = 'V404-25'
const vsql_levenshtein = 'V404-26'
const vsql_soundex = 'V404-27'
const vsql_format = 'V404-28'
const vsql_unquote_ident = 'V404-29'
const vsql_mode = 'V405-01'
const vsql_product = 'V405-02'
const vsql_median = 'V405-03'
const vsql_bit_and = 'V405-04'
const vsql_bit_or = 'V405-05'
const vsql_bit_xor = 'V405-06'
const vsql_arg_min = 'V405-07'
const vsql_arg_max = 'V405-08'
const vsql_binary_to_hex = 'V406-01'
const vsql_hex_to_binary = 'V406-02'
const vsql_binary_to_base64 = 'V406-03'
const vsql_base64_to_binary = 'V406-04'
const vsql_compress = 'V406-05'
const vsql_decompress = 'V406-06'
const vsql_text_to_binary = 'V406-07'
const vsql_binary_to_text = 'V406-08'
const vsql_generate_uuid_v4 = 'V407-01'
const vsql_generate_uuid_v7 = 'V407-02'
const vsql_uuid_to_binary = 'V407-03'
const vsql_binary_to_uuid = 'V407-04'
const vsql_format_size = 'V410-01'
const vsql_parse_size = 'V410-02'
const vsql_build_version = 'V411-01'
const vsql_build_commit = 'V411-02'
const vsql_build_date = 'V411-03'
const vsql_build_v_version = 'V411-04'
const vsql_build_v_commit = 'V411-05'
const vsql_build_c_compiler = 'V411-06'
const vsql_generate_series = 'V412-01'
const vsql_currval = 'V413-01'
const vsql_lastval = 'V413-02'
const vsql_error = 'V414-01'
const vsql_sleep = 'V414-02'
const vsql_typeof = 'V414-03'
const vsql_row_count = 'V415-01'
const vsql_transaction_active = 'V415-02'
const vsql_returned_sqlstate = 'V415-03'
const vsql_message_text = 'V415-04'
const vsql_read_file = 'V416-01'
const vsql_write_file = 'V416-02'
const vsql_append_file = 'V416-03'
const vsql_file_exists = 'V416-04'
const vsql_file_size = 'V416-05'
const vsql_delete_file = 'V416-06'
const vsql_make_dir = 'V416-07'
const vsql_remove_dir = 'V416-08'
const vsql_read_dir = 'V416-09'
const vsql_dir_exists = 'V416-10'
const vsql_ip_to_binary = 'V417-01'
const vsql_binary_to_ip = 'V417-02'
const vsql_ip_in_range = 'V417-03'
const vsql_is_ipv4 = 'V417-04'
const vsql_is_ipv6 = 'V417-05'
const vsql_convert_unit = 'V418-01'
// vsql_diagnostics_items are the items of DIAGNOSTICS. Their features start at
// V415-05, in this order: the statement information items of Table 37, and
// then the condition information items of Table 38.
const vsql_diagnostics_items = ['COMMAND_FUNCTION', 'COMMAND_FUNCTION_CODE', 'DYNAMIC_FUNCTION',
	'DYNAMIC_FUNCTION_CODE', 'MORE', 'NUMBER', 'ROW_COUNT', 'TRANSACTION_ACTIVE',
	'TRANSACTIONS_COMMITTED', 'TRANSACTIONS_ROLLED_BACK', 'CATALOG_NAME', 'CLASS_ORIGIN', 'COLUMN_NAME',
	'CONDITION_NUMBER', 'CONNECTION_NAME', 'CONSTRAINT_CATALOG', 'CONSTRAINT_NAME', 'CONSTRAINT_SCHEMA',
	'CURSOR_NAME', 'MESSAGE_LENGTH', 'MESSAGE_OCTET_LENGTH', 'MESSAGE_TEXT', 'PARAMETER_MODE',
	'PARAMETER_NAME', 'PARAMETER_ORDINAL_POSITION', 'RETURNED_SQLSTATE', 'ROUTINE_CATALOG',
	'ROUTINE_NAME', 'ROUTINE_SCHEMA', 'SCHEMA_NAME', 'SERVER_NAME', 'SPECIFIC_NAME', 'SUBCLASS_ORIGIN',
	'TABLE_NAME', 'TRIGGER_CATALOG', 'TRIGGER_NAME', 'TRIGGER_SCHEMA']
const vsql_pg_current_database = 'V501-01'
const vsql_pg_version = 'V501-02'
const vsql_pg_aggregate = 'V502-01'
const vsql_pg_am = 'V502-02'
const vsql_pg_attrdef = 'V502-03'
const vsql_pg_attribute = 'V502-04'
const vsql_pg_class = 'V502-05'
const vsql_pg_collation = 'V502-06'
const vsql_pg_constraint = 'V502-07'
const vsql_pg_conversion = 'V502-08'
const vsql_pg_database = 'V502-09'
const vsql_pg_default_acl = 'V502-10'
const vsql_pg_depend = 'V502-11'
const vsql_pg_description = 'V502-12'
const vsql_pg_enum = 'V502-13'
const vsql_pg_event_trigger = 'V502-14'
const vsql_pg_extension = 'V502-15'
const vsql_pg_foreign_data_wrapper = 'V502-16'
const vsql_pg_foreign_server = 'V502-17'
const vsql_pg_index = 'V502-18'
const vsql_pg_inherits = 'V502-19'
const vsql_pg_language = 'V502-20'
const vsql_pg_namespace = 'V502-21'
const vsql_pg_proc = 'V502-22'
const vsql_pg_rewrite = 'V502-23'
const vsql_pg_shdescription = 'V502-24'
const vsql_pg_tablespace = 'V502-25'
const vsql_pg_trigger = 'V502-26'
const vsql_pg_type = 'V502-27'
const vsql_pg_available_extensions = 'V503-01'
const vsql_pg_roles = 'V503-02'
const vsql_pg_settings = 'V503-03'
const vsql_pg_stat_get_numscans = 'V504-01'
const vsql_pg_statio_user_tables = 'V504-02'
const vsql_pg_format_type = 'V505-01'
const vsql_pg_encoding_to_char = 'V505-02'
const vsql_pg_get_constraintdef = 'V505-03'
const vsql_pg_get_expr = 'V505-04'
const vsql_pg_get_function_identity_arguments = 'V505-05'
const vsql_pg_get_indexdef = 'V505-06'
const vsql_pg_get_ruledef = 'V505-07'
const vsql_pg_get_userbyid = 'V505-08'
const vsql_pg_tablespace_location = 'V505-09'
const vsql_pg_obj_description = 'V506-01'
const vsql_shobj_description = 'V506-02'
const vsql_pg_current_setting = 'V507-01'
const vsql_pg_database_size = 'V508-01'
const vsql_pg_indexes_size = 'V508-02'
const vsql_pg_relation_size = 'V508-03'
const vsql_pg_table_size = 'V508-04'
const vsql_pg_total_relation_size = 'V508-05'

// flag_if records a feature if cond is true.
fn (mut p Parser) flag_if(cond bool, feature string) {
	if cond {
		p.flag(feature)
	}
}

// flag_simple_case flags the case operand of a simple CASE. A row needs F262.
// vsql applies the Conformance Rules of the predicates to the equivalent
// searched CASE. Thus, the left operand of a LIKE (the case operand) that is
// not a column needs F281.
//
// ISO/IEC 9075-2:2023, 6.12, <case expression>, Syntax Rules, 2.k
// ISO/IEC 9075-2:2023, 6.12, <case expression>, Conformance Rules, 1
fn (mut p Parser) flag_simple_case(operand RowValueConstructorPredicand, whens []CaseExpressionSimpleWhen) {
	p.flag_if(operand is ExplicitRowValueConstructor, 'F262')
	if !is_column_reference(operand) {
		for when in whens {
			p.flag_if(when.operands.any(it.predicate is CharacterLikePredicate),
				'F281')
		}
	}
}

// is_long_identifier is true if an identifier (with the quotes of a
// <delimited identifier>) needs F391, see Parser.identifier. Without F391, the
// two kinds can have up to 18 characters. The body of a <regular identifier>
// is an <identifier start> and fewer than 18 <identifier part>s. A doubled
// quote in a <delimited identifier> is one <delimited identifier part>.
fn is_long_identifier(identifier string) bool {
	body := if identifier.starts_with('"') {
		identifier[1..identifier.len - 1].replace('""', '"')
	} else {
		identifier
	}

	return body.runes().len > 18
}

// name_features returns F391 if one of the names (each as it is written, with
// the quotes of a <delimited identifier>) is too long for Core SQL. It is for
// the names in a module that only ModuleTokens reads, not the parser:
//
// - The <SQL-client module name>, <schema name> and
//   <module authorization identifier>.
// - A <procedure name> and a <host parameter name>.
// - In a statement, a <statement name>, a <descriptor name> or a
//   <cursor name>.
//
// vsql does not flag an <identifier> in a <character string literal> (such as
// a descriptor name), because it is not a token of the SQL language.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Conformance Rules, 1 and 2
fn name_features(names []string) []string {
	return if names.any(is_long_identifier(it)) { ['F391'] } else { []string{} }
}

// flag_datetime_literal flags the value of a <time literal> (or a
// <timestamp literal> if is_timestamp) that has a <seconds fraction> or
// <time zone interval> that Core SQL does not permit (ISO/IEC 9075-2:2023,
// 5.3, <literal>, Conformance Rules, 2, 3 and 7).
fn (mut p Parser) flag_datetime_literal(value string, is_timestamp bool) {
	time_part := value.trim_space().all_after_last(' ')
	time_zone := time_part.index_any('+-')
	time_only := if time_zone >= 0 { time_part[..time_zone] } else { time_part }
	fraction := time_only.all_after('.')
	p.flag_if(time_zone >= 0, 'F411')
	if fraction != time_only {
		p.flag_if(!is_timestamp || fraction.len > 6, 'F555')
	}
}

// QueryContext is the position of a <query expression>. It decides the
// features that its ORDER BY, OFFSET and FETCH FIRST need. It also decides if
// its WITH needs T122 (or T132 for WITH RECURSIVE), when a different
// <query expression> contains it.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Conformance Rules, 2 and 4
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Conformance Rules, 12-22
enum QueryContext {
	// A <cursor specification>, such as the query of a statement.
	cursor
	// A <subquery> that a different query contains.
	subquery
	// A parenthesized <query expression> that is a <query primary>.
	query_primary
	// The <query expression> of a <from subquery>, which is not a
	// <cursor specification>, and which a different <query expression> does
	// not contain.
	from_subquery
}

fn (mut p Parser) flag_query_expression(e QueryExpression, context QueryContext) {
	has_offset := e.offset != none
	has_fetch := e.fetch != none
	match context {
		.cursor {
			p.flag_if(has_offset, 'F861')
			p.flag_if(has_fetch, 'F857')
		}
		.subquery {
			p.flag_if(e.with_list.len > 0, 'T122')
			p.flag_if(e.with_recursive, 'T132')
			p.flag_if(e.order.len > 0, 'F850')
			p.flag_if(e.order.len > 0, 'F851')
			p.flag_if(has_offset, 'F861')
			p.flag_if(has_offset, 'F862')
			p.flag_if(has_fetch, 'F857')
			p.flag_if(has_fetch, 'F858')
		}
		.query_primary {
			p.flag_if(e.with_list.len > 0, 'T122')
			p.flag_if(e.with_recursive, 'T132')
			p.flag_if(e.order.len > 0, 'F855')
			p.flag_if(has_offset, 'F863')
			p.flag_if(has_fetch, 'F856')
		}
		.from_subquery {
			p.flag_if(e.order.len > 0, 'F850')
			p.flag_if(has_offset, 'F861')
			p.flag_if(has_fetch, 'F857')
		}
	}
}

// flag_updatability_clause flags a FOR UPDATE of a query with an ORDER BY
// (F833), or of a cursor with a <cursor scrollability>, also NO SCROLL (F832).
// A positioned UPDATE of an ordered cursor needs F833 too, so vsql flags it
// here.
//
// ISO/IEC 9075-2:2023, 14.1, <declare cursor>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 14.3, <cursor specification>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 14.13, <update statement: positioned>, Conformance Rules, 1
fn (mut p Parser) flag_updatability_clause(e QueryExpression, properties CursorProperties, updatability UpdatabilityClause) {
	p.flag_if(updatability.for_update && properties.scrollability, 'F832')
	p.flag_if(updatability.for_update && e.order.len > 0, 'F833')
}

// SortKeyPart is a part that a <sort key> must contain or cannot contain.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 26.b
enum SortKeyPart {
	column_reference
	query_expression
	set_function
}

// parsed_sort_key_part records a part that the parser read, in all positions.
// The parser methods for the part do not know if they are in a sort key.
fn (mut p Parser) parsed_sort_key_part(part SortKeyPart) {
	p.sort_key_parts << part
}

// The parser calls parsed_routine_name for each function that an identifier
// names. Some aggregate functions are not reserved words (such as PRODUCT).
// Thus, vsql flags a sort key that contains PRODUCT(x) the same as a sort key
// that contains SUM(x).
fn (mut p Parser) parsed_routine_name(name string) {
	if name in named_aggregate_functions {
		p.parsed_sort_key_part(.set_function)
	}
}

// The parser calls start_sort_key before it reads a <sort key>. A sort key can
// contain a subquery that has its own sort keys, so the starts are a stack.
fn (mut p Parser) start_sort_key() {
	p.sort_key_starts << p.sort_key_parts.len
}

// flag_sort_key flags the <sort key> that the parser read, from the parts
// after its start.
fn (mut p Parser) flag_sort_key() {
	parts := p.sort_key_parts[p.sort_key_starts.pop()..]
	p.flag_if(SortKeyPart.column_reference !in parts, vsql_sort_key_without_column)
	p.flag_if(SortKeyPart.query_expression in parts, vsql_sort_key_subquery)
	p.flag_if(SortKeyPart.set_function in parts, vsql_sort_key_aggregate)
}

// flag_mod_argument flags an argument of MOD that contains a literal with a
// scale or an approximate literal. vsql flags it only from the syntax. Thus,
// it does not flag an argument that has a type like that for a different
// reason (such as a column).
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 12
fn (mut p Parser) flag_mod_argument(e NumericValueExpression) {
	p.flag_if(numeric_has_non_integer_literal(e), vsql_mod_not_integer)
}

fn numeric_has_non_integer_literal(e NumericValueExpression) bool {
	if n := e.n {
		if numeric_has_non_integer_literal(n) {
			return true
		}
	}

	return term_has_non_integer_literal(e.term)
}

fn term_has_non_integer_literal(e Term) bool {
	if term := e.term {
		if term_has_non_integer_literal(term) {
			return true
		}
	}

	return primary_has_non_integer_literal(e.factor)
}

fn primary_has_non_integer_literal(e NumericPrimary) bool {
	if e is SignedValueExpressionPrimary {
		return primary_has_non_integer_literal(*e.e)
	}
	if e is ValueExpressionPrimary && e is ParenthesizedValueExpression {
		inner := *e.e
		if inner is CommonValueExpression && inner is NumericValueExpression {
			return numeric_has_non_integer_literal(inner)
		}
		primary := value_primary_of(inner) or { return false }

		return primary is ValueSpecification && primary is Value
			&& is_non_integer_literal(primary)
	}
	value := e.value() or { return false }

	return is_non_integer_literal(value)
}

fn is_non_integer_literal(v Value) bool {
	return v.typ.typ in [.is_real, .is_double_precision] || v.typ.scale > 0
}

// flag_row_count flags a <fetch first row count> (F860) or <offset row count>
// (F865) that is not an <unsigned integer>.
fn (mut p Parser) flag_row_count(count ValueSpecification, feature string) {
	if count is Value {
		if count.typ.typ in [.is_smallint, .is_integer, .is_bigint] && count.int_value() >= 0 {
			return
		}
	}
	p.flag(feature)
}

// primary_of returns the <nonparenthesized value expression primary> that is
// an entire expression (such as a column reference or a literal), or none if
// it is a different expression.
fn primary_of(e RowValueConstructorPredicand) ?NonparenthesizedValueExpressionPrimary {
	if e is BooleanPredicand {
		if e is NonparenthesizedValueExpressionPrimary {
			return e
		}
		return none
	}
	if e is CommonValueExpression {
		primary := common_primary_of(e)?
		mut result := ?NonparenthesizedValueExpressionPrimary(none)
		if primary is NonparenthesizedValueExpressionPrimary {
			result = NonparenthesizedValueExpressionPrimary(primary)
		}
		return result
	}

	return none
}

// ValueExpressionPrimaryBox holds an expression, so that
// drop_value_expression_primary can free it.
struct ValueExpressionPrimaryBox {
	expr ValueExpressionPrimary
}

// common_primary_of returns the <value expression primary> that is an entire
// expression, or none if it is a different expression.
fn common_primary_of(e CommonValueExpression) ?ValueExpressionPrimary {
	match e {
		CharacterValueExpression {
			character := CharacterValueExpression(e)
			if character is CharacterPrimary {
				primary := CharacterPrimary(character)
				if primary is ValueExpressionPrimary {
					return ValueExpressionPrimary(primary)
				}
			}
		}
		DatetimePrimary {
			datetime := DatetimePrimary(e)
			if datetime is ValueExpressionPrimary {
				return ValueExpressionPrimary(datetime)
			}
		}
		// A <numeric value expression> is always an operation (or a numeric
		// function). A <value expression primary> alone is a
		// common_value_expression only in parentheses, and then it is a
		// <datetime primary> (see common_value_expression).
		NumericValueExpression {}
	}

	return none
}

// is_parenthesized is true if an expression is in parentheses, such as "(1)".
fn is_parenthesized(e CommonValueExpression) bool {
	primary := common_primary_of(e) or { return false }

	return primary is ParenthesizedValueExpression
}

// is_value_specification is true if an expression is a <value specification>,
// such as a literal or a parameter.
fn is_value_specification(e RowValueConstructorPredicand) bool {
	primary := primary_of(e) or { return false }

	return primary is ValueSpecification
}

// is_character_value_specification is true if a <character value expression>
// is a <value specification>, such as a literal or a parameter.
fn is_character_value_specification(e CharacterValueExpression) bool {
	return is_value_specification(RowValueConstructorPredicand(CommonValueExpression(e)))
}

// is_column_reference is true if an expression is a <column reference>.
fn is_column_reference(e RowValueConstructorPredicand) bool {
	primary := primary_of(e) or { return false }

	return primary is &Identifier
}

// flag_exists flags an EXISTS whose query has a <select list> that is not "*"
// or one column.
//
// ISO/IEC 9075-2:2023, 8.10, <exists predicate>, Conformance Rules, 1
fn (mut p Parser) flag_exists(e QueryExpression) {
	if e.body is QuerySpecification {
		exprs := e.body.exprs
		p.flag_if(exprs is []SelectSublist && exprs.len != 1, 'T501')
	}
}

// flag_unique_columns flags a UNIQUE constraint (other than a PRIMARY KEY) on
// a column of the table definition that is not NOT NULL.
//
// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, Conformance Rules, 2
fn (mut p Parser) flag_unique_columns(elements []TableElement) {
	mut not_null := []string{}
	for element in elements {
		if element is Column && element.not_null {
			not_null << element.name.sub_entity_name
		}
	}
	for element in elements {
		if element is UniqueConstraintDefinition && !element.is_primary_key {
			for column in element.columns {
				p.flag_if(column.sub_entity_name !in not_null, 'T591')
			}
		}
	}
}

// flag_json_keys flags a PRIMARY KEY, UNIQUE or FOREIGN KEY of the table
// definition that has a JSON column.
//
// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Conformance Rules, 2
fn (mut p Parser) flag_json_keys(elements []TableElement) {
	mut json_columns := []string{}
	for element in elements {
		if element is Column && element.typ.typ == .is_json {
			json_columns << element.name.sub_entity_name
		}
	}
	for element in elements {
		if element is UniqueConstraintDefinition {
			p.flag_if(element.columns.any(it.sub_entity_name in json_columns), 'T880')
		}
		if element is ReferentialConstraintDefinition {
			p.flag_if(element.columns.any(it.sub_entity_name in json_columns), 'T880')
		}
	}
}

// value_primary_of returns the <nonparenthesized value expression primary>
// that is an entire <value expression>, or none if it is a different
// expression. The parser can read a value alone (such as a column reference)
// as a <boolean value expression>.
fn value_primary_of(e ValueExpression) ?NonparenthesizedValueExpressionPrimary {
	match e {
		BooleanValueExpression {
			if is_boolean_operation(e) {
				return none
			}
			primary := *e.term.factor.expr
			if primary is BooleanPredicand {
				predicand := BooleanPredicand(primary)
				if predicand is NonparenthesizedValueExpressionPrimary {
					return NonparenthesizedValueExpressionPrimary(predicand)
				}
			}
			return none
		}
		CommonValueExpression {
			return primary_of(RowValueConstructorPredicand(e))
		}
	}
}

// is_dynamic_parameter is true if an expression is a
// <dynamic parameter specification> ("?").
fn is_dynamic_parameter(e ValueExpression) bool {
	// A local, because -autofree does not free a call result that is not used.
	parameter := dynamic_parameter_of(e) or { return false }
	_ = parameter

	return true
}

// dynamic_parameter_of returns the <dynamic parameter specification> that is an
// entire expression, or none if it is a different expression.
fn dynamic_parameter_of(e ValueExpression) ?DynamicParameterSpecification {
	primary := value_primary_of(e)?
	if primary is ValueSpecification {
		spec := ValueSpecification(primary)
		if spec is GeneralValueSpecification {
			general := GeneralValueSpecification(spec)
			if general is DynamicParameterSpecification {
				return general
			}
		}
	}

	return none
}

// is_boolean_operation is true if a <boolean value expression> is an operation
// (such as a comparison, AND or IS TRUE), so its value is a BOOLEAN. The
// parser also reads a column reference (or other value) as a
// <boolean value expression> when it can be one. But vsql knows its type only
// after it resolves it. Thus, vsql flags a boolean predicand with T031 only
// when it contains an operation.
//
// ISO/IEC 9075-2:2023, 7.1, <row value constructor>, Conformance Rules, 5
fn is_boolean_operation(e BooleanValueExpression) bool {
	if e.expr != none || e.term.term != none {
		return true
	}
	test := e.term.factor
	if test.value != none || test.inverse {
		return true
	}
	primary := *test.expr
	if primary is BooleanPredicand {
		predicand := BooleanPredicand(primary)
		if predicand is BooleanValueExpression {
			return is_boolean_operation(predicand)
		}
		return false
	}

	return true
}

// is_boolean_operation_predicand is true if a <boolean predicand> is a
// <boolean value expression> in parentheses that is an operation (see
// is_boolean_operation), such as the "(x = 1)" of "(x = 1) = b". A comparison
// (or other predicate) of one needs T031.
fn is_boolean_operation_predicand(p BooleanPredicand) bool {
	return p is BooleanValueExpression && is_boolean_operation(p)
}

// is_parenthesized_boolean is true if a <boolean value expression> is in
// parentheses, such as "(x = 1)" or "(1)".
fn is_parenthesized_boolean(e BooleanValueExpression) bool {
	predicand := boolean_predicand_of(e) or { return false }

	return predicand is BooleanValueExpression
}

// boolean_predicand_of returns the <boolean predicand> that is an entire
// <boolean value expression> (without AND, OR, NOT or IS), or none if it is a
// different expression.
fn boolean_predicand_of(e BooleanValueExpression) ?BooleanPredicand {
	if e.expr != none || e.term.term != none {
		return none
	}
	test := e.term.factor
	if test.value != none || test.inverse {
		return none
	}
	primary := *e.term.factor.expr
	if primary is BooleanPredicand {
		return BooleanPredicand(primary)
	}

	return none
}

// flag_set_quantifier flags a <general set function> with a <set quantifier>:
// COUNT(ALL ...) needs F441, and DISTINCT of anything other than a column
// reference needs F561.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Conformance Rules, 4 and 5
fn (mut p Parser) flag_set_quantifier(function string, distinct bool, e ValueExpression) {
	if !distinct {
		p.flag_if(function == 'COUNT', 'F441')
		return
	}
	primary := value_primary_of(e) or {
		p.flag('F561')
		return
	}
	p.flag_if(primary !is &Identifier, 'F561')
}

// token_features flags the language that is easier to find in the tokens of a
// statement that the parser read than in its syntax tree:
//
// - F671: A <check constraint definition> that contains a <query expression>.
// - F672: A <check constraint definition> that contains CURRENT_DATE,
//   CURRENT_TIMESTAMP or LOCALTIMESTAMP.
// - F801: A <query specification> that contains more than one DISTINCT, not
//   in a query that it contains.
//
// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>, Conformance Rules, 1 and 2
// ISO/IEC 9075-2:2023, 7.16, <query specification>, Conformance Rules, 1
fn token_features(tokens []Token) []string {
	mut features := []string{}
	for i, token in tokens {
		if token.token == token_check && i + 1 < tokens.len
			&& tokens[i + 1].token == token_operator_left_paren {
			for t in tokens[i + 1..closing_paren(tokens, i + 1)] {
				if t.token in [token_select, token_values] {
					features << 'F671'
				}
				if t.token in [token_current_date, token_current_timestamp, token_localtimestamp] {
					features << 'F672'
				}
			}
		}
		if token.token == token_select && distinct_count(tokens, i + 1) > 1 {
			features << 'F801'
		}
	}

	return features
}

// closing_paren returns the position of the ")" that closes the "(" at
// tokens[start]. The parser read the statement, so there is one.
fn closing_paren(tokens []Token, start int) int {
	mut depth := 0
	mut i := start
	for {
		match tokens[i].token {
			token_operator_left_paren, token_operator_left_paren_asterisk { depth++ }
			token_operator_right_paren { depth-- }
			else {}
		}
		if depth == 0 {
			return i
		}
		i++
	}
}

// distinct_count returns the number of DISTINCTs in the <query specification>
// that starts at tokens[start] (after its SELECT). It does not count the
// DISTINCTs of the queries that it contains.
fn distinct_count(tokens []Token, start int) int {
	mut count := 0
	mut depth := 0
	mut i := start
	for i < tokens.len {
		match tokens[i].token {
			token_operator_left_paren, token_operator_left_paren_asterisk {
				if i + 1 < tokens.len && tokens[i + 1].token in [token_select, token_values] {
					i = closing_paren(tokens, i)
				} else {
					depth++
				}
			}
			token_operator_right_paren {
				depth--
				if depth < 0 {
					break
				}
			}
			token_union, token_except, token_intersect, token_order, token_offset, token_fetch {
				if depth == 0 {
					break
				}
			}
			token_distinct {
				count++
			}
			else {}
		}
		i++
	}

	return count
}

// parse_module_sql parses a statement of an SQL-client module, with a "?" in
// place of each host parameter, and returns the features that it uses. A
// module cannot contain a "?" of its own. Thus, the "?" is not a
// <dynamic parameter specification> (B031). A cursor in a module is standard
// SQL, so the features of a cursor outside of a module are removed.
fn parse_module_sql(text_sql string) !(Stmt, []string) {
	parsed := parse_sql(text_sql)!

	return parsed.stmt, parsed.features.filter(it !in ['B031', vsql_declare_cursor,
		vsql_delete_positioned, vsql_update_positioned])
}

// module_statement_features returns the features of the
// <SQL procedure statement> of a procedure. vsql compiled the statement, so it
// is valid. The parser does not read a connection statement or an
// <SQL dynamic statement>, so the rules for them are here. The name of a
// statement, dynamic cursor or descriptor is only in one of the statements
// that need B031. A <dynamic single row select statement> is the same, because
// it can be only in a PREPARE.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Conformance Rules, 8 and 19 to 20
// ISO/IEC 9075-2:2023, 14.5, <fetch statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 18.1, <connect statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 18.2, <set connection statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 18.3, <disconnect statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.2, <allocate descriptor statement>, Conformance Rules, 1 and 2
// ISO/IEC 9075-2:2023, 20.3, <deallocate descriptor statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.4, <get descriptor statement>, Conformance Rules, 1 and 2
// ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.9, <deallocate prepared statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.10, <describe statement>, Conformance Rules, 1 and 2
// ISO/IEC 9075-2:2023, 20.11, <input using clause>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.12, <output using clause>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.13, <execute statement>, Conformance Rules, 1 and 2
// ISO/IEC 9075-2:2023, 20.14, <execute immediate statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.19, <dynamic open statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.20, <dynamic fetch statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.21, <dynamic single row select statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.22, <dynamic close statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.23, <dynamic delete statement: positioned>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 20.24, <dynamic update statement: positioned>, Conformance Rules, 1
fn module_statement_features(text string, p ExternallyInvokedProcedure, cursors []ModuleCursor) ![]string {
	mut t := new_module_tokens(text)!
	mut features := t.dynamic_features()
	match t.next_word() {
		'CONNECT', 'DISCONNECT' {
			return ['F771']
		}
		'SET' {
			if t.accept('CONNECTION') {
				return ['F771']
			}
			if t.accept_descriptor_keyword()! {
				return features
			}
		}
		'GET' {
			if t.accept('DIAGNOSTICS') {
				return t.diagnostics_features(p)
			}
			for i, tok in t.tokens[1..] {
				if tok.text == '=' && t.tokens[i + 2].text.to_upper() == 'KEY_MEMBER' {
					features << 'T301'
				}
			}
			return features
		}
		'ALLOCATE' {
			if t.tokens.any(it.is_colon()) {
				features << 'B032'
			}
			return features
		}
		'DEALLOCATE' {
			if t.accept('PREPARE') {
				features << 'B032'
			}
			return features
		}
		'DESCRIBE' {
			if t.accept('INPUT') {
				features << 'B036'
			}
			return features
		}
		'PREPARE' {
			if t.tokens.any(it.kind == .literal) {
				features << vsql_prepare_literal
			}
			return features
		}
		'EXECUTE' {
			if t.accept('IMMEDIATE') {
				if t.tokens.any(it.kind == .literal) {
					features << vsql_execute_immediate_literal
				}
				return features
			}
			t.identifier('statement name')!
			if t.accept('INTO') {
				features << 'B032'
			}
			return features
		}
		'OPEN', 'CLOSE' {
			cursor := t.module_cursor(p, cursors)!
			return if cursor.statement == '' { []string{} } else { features }
		}
		'FETCH' {
			mut fetch := if t.accept('NEXT') { ['F432'] } else { []string{} }
			t.accept('FROM')
			if t.module_cursor(p, cursors)!.statement != '' {
				fetch << features
			}
			return fetch
		}
		else {}
	}

	query, targets := split_select_into(text)!
	text_sql, _ := rewrite_host_parameters(if targets == '' { text } else { query }, p)!
	stmt, mut statement_features := parse_module_sql(text_sql)!
	if stmt is DeleteStatementPositioned {
		statement_features << dynamic_cursor_features(stmt.cursor_name, p, cursors)!
	}
	if stmt is UpdateStatementPositioned {
		statement_features << dynamic_cursor_features(stmt.cursor_name, p, cursors)!
	}

	return statement_features
}

// dynamic_cursor_features returns B031 for a positioned DELETE or UPDATE of a
// dynamic cursor.
fn dynamic_cursor_features(name string, p ExternallyInvokedProcedure, cursors []ModuleCursor) ![]string {
	return if find_module_cursor(cursors, name, p)!.statement == '' {
		[]string{}
	} else {
		['B031']
	}
}

// is_colon is true for the ":" of a host parameter, not a literal of ":".
fn (t ModuleToken) is_colon() bool {
	return t.kind == .other && t.text == ':'
}

// dynamic_features returns the features of an <SQL dynamic statement>: B031,
// and B035 for a <non-extended descriptor name>, which is an identifier without
// GLOBAL or LOCAL (these are the keywords that can be before DESCRIPTOR in a
// statement, where it is not a name).
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Conformance Rules, 24
fn (t ModuleTokens) dynamic_features() []string {
	mut features := ['B031']
	for i in 1 .. t.tokens.len - 1 {
		if t.tokens[i].text.to_upper() == 'DESCRIPTOR'
			&& t.tokens[i - 1].text.to_upper() in ['ALLOCATE', 'DEALLOCATE', 'GET', 'SET', 'SQL',
				'USING', 'INTO'] {
			name := t.tokens[i + 1]
			if name.kind == .delimited
				|| (name.kind == .word && name.text.to_upper() !in ['GLOBAL', 'LOCAL']) {
				features << 'B035'
			}
		}
	}

	return features
}

// diagnostics_features returns the features of a <get diagnostics statement>:
//
// - F120 for each <get diagnostics statement>.
// - T511 for TRANSACTIONS_COMMITTED, TRANSACTIONS_ROLLED_BACK or
//   TRANSACTION_ACTIVE.
// - F122 for a CHARACTER target of a character string item. Only a CHARACTER
//   VARYING target has the same declared type as the item.
//
// An item that is a number is an exact numeric with a scale of 0. The standard
// does not say which one, so all of these types are permitted for the
// target.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, Conformance Rules, 1 to 3
fn (t ModuleTokens) diagnostics_features(p ExternallyInvokedProcedure) ![]string {
	mut features := ['F120']
	for i, tok in t.tokens {
		if tok.is_colon() && t.tokens[i + 2].text == '=' {
			item := t.tokens[i + 3].text.to_upper()
			if item in ['TRANSACTIONS_COMMITTED', 'TRANSACTIONS_ROLLED_BACK', 'TRANSACTION_ACTIVE'] {
				features << 'T511'
			}
			typ := p.reference(t.tokens[i + 1].text)!.typ or { HostParameterType{} }
			if item !in exact_numeric_diagnostics_items && typ.typ == .is_character {
				features << 'F122'
			}
		}
	}

	return features
}

// indicator_types returns the data type of each <indicator parameter> in a
// statement of the procedure, which is a host parameter straight after another
// one (with an optional INDICATOR between them). The ":" of a member of
// JSON_OBJECT is not a host parameter (see json_separator_runes).
fn indicator_types(text string, p ExternallyInvokedProcedure) ![]string {
	t := new_module_tokens(text)!
	separators := json_separator_runes(text)!
	mut types := []string{}
	for i, tok in t.tokens {
		if tok.is_colon() && tok.start !in separators && ((i >= 2 && t.tokens[i - 2].is_colon())
			|| (i >= 3 && t.tokens[i - 3].is_colon() && t.tokens[i - 1].text.to_upper() == 'INDICATOR')) {
			typ := p.reference(t.tokens[i + 1].text)!.typ or { HostParameterType{} }
			types << typ.sql()
		}
	}

	return types
}

// parameter_features returns the features of the data type of each host
// parameter of a procedure, also if the statement does not use it.
fn (p ExternallyInvokedProcedure) parameter_features() ![]string {
	mut features := []string{}
	for parameter in p.parameters {
		if typ := parameter.typ {
			_, type_features := parse_module_sql('SELECT CAST(NULL AS ${typ.sql()}) FROM t')!
			features << type_features
		}
	}

	return features
}

// unique_features returns the features (and the other ones) sorted and without
// duplicates.
fn unique_features(all []string, others ...string) []string {
	// The capacity, because -autofree does not free the buffer that an array
	// outgrows. There is no combined array (such as from arrays.append),
	// because it is a shallow copy, but -autofree frees its strings.
	mut features := []string{cap: all.len + others.len}
	for feature in all {
		if feature !in features {
			features << feature
		}
	}
	for feature in others {
		if feature !in features {
			features << feature
		}
	}
	features.sort()

	return features
}

// flag_plan plans stmt only to flag its features, and frees the plan. The plan
// is a local, because -autofree does not free an unused call result (it frees
// the local plan). V never frees an IError, so free_error frees the error.
fn flag_plan(stmt Stmt, params map[string]Value, mut conn Connection) {
	plan := create_plan(stmt, params, mut conn) or {
		drop_error(err)
		return
	}
	_ = plan
}

// flag_query_expression_plan is flag_plan for the query of a cursor.
fn flag_query_expression_plan(query QueryExpression, params map[string]Value, mut conn Connection) {
	plan := create_query_expression_plan(query, params, mut conn, Correlation{}) or { return }
	_ = plan
}

// resolved_features returns the features of the rules that depend on what a
// name refers to. vsql cannot flag a feature by mistake, because the planner
// resolves the names, the same as when vsql executes the statement. But vsql
// does not execute the statement. A statement that vsql cannot plan (such as
// for a table that does not exist, or a dynamic parameter without a value) has
// only the features that vsql found before that point.
fn (mut conn Connection) resolved_features(stmt Stmt, params map[string]Value) []string {
	if stmt is QueryExpression && stmt.show {
		return []
	}

	conn.open_read_connection() or {
		drop_error(err)
		return []
	}
	defer {
		conn.release_read_connection()
	}

	conn.flagging = true
	// The features and the tables of the statement before are freed here, and
	// not when it ends. The caller gets a copy of the features. -autofree does
	// not free the value that an assignment to a field replaces.
	free_string_list(mut conn.flagged_features)
	free_string_list(mut conn.flagged_tables)
	defer {
		conn.flagging = false
	}
	// The plans are only flagged, so the plans of their subqueries are freed
	// at the end (see own_unframed_subquery_plans).
	plans_mark := conn.own_unframed_subquery_plans()
	defer {
		conn.free_unframed_subquery_plans(plans_mark)
	}

	match stmt {
		AlterTableStatement {
			conn.flag_alter_table(stmt)
		}
		DeclareCursor {
			flag_query_expression_plan(stmt.query, params, mut conn)
		}
		DeleteStatementSearched {
			flag_plan(stmt, params, mut conn)
			conn.flag_self_reference(stmt.table_name)
		}
		InsertStatement {
			// Only a <from subquery> cannot read the table (without F781), not
			// a subquery in the VALUES of a <from constructor>.
			if query := stmt.query {
				conn.flag_query_tables = true
				flag_plan(query, params, mut conn)
				conn.flag_query_tables = false
				conn.flag_self_reference(stmt.table_name)
			}
		}
		QueryExpression {
			flag_plan(stmt, params, mut conn)
		}
		TableDefinition {
			if as_subquery := stmt.as_subquery {
				flag_plan(as_subquery.query, params, mut conn)
			}
			// A local, because -autofree does not free a call result that is
			// an argument.
			table_name := conn.resolve_identifier(stmt.table_name)
			conn.flag_foreign_keys(stmt, table_name, 0)
		}
		SchemaFunction {
			// The body of an SQL function is compiled at its definition, which
			// flags its features (see SqlFunction.compile).
			if body := stmt.return_statement {
				name := conn.resolve_identifier(stmt.name)
				properties := map[string]Value{}
				f := stmt.sql_function(name, body, properties)
				tables_mark := conn.plan_mark()
				if compiled := f.compile(mut conn, name.catalog_name, unsafe { nil }, true) {
					_ = compiled
				} else {
					drop_error(err)
				}
				conn.free_plan_tables(tables_mark)
			}
		}
		UpdateStatementPositioned {
			conn.flag_set_clauses(stmt.table_name, stmt.set, params)
		}
		UpdateStatementSearched {
			flag_plan(stmt, params, mut conn)
			conn.flag_set_clauses(stmt.table_name, stmt.set, params)
		}
		else {}
	}

	// The connection keeps flagged_features, thus the caller gets a copy.
	return copy_strings(conn.flagged_features)
}

// flag_subquery_table records a base table that a subquery (or the query of an
// INSERT) reads.
fn (mut conn Connection) flag_subquery_table(table_name Identifier) {
	if conn.flagging && (conn.subquery_scopes.len > 0 || conn.flag_query_tables) {
		conn.flagged_tables << table_name.id()
	}
}

// information_schema_features are the features that a reference to a view of
// the INFORMATION_SCHEMA ("VIEW"), or to one of its columns ("VIEW.COLUMN"),
// needs. A query references a view when it reads it (with or without
// "INFORMATION_SCHEMA." before it). It references a column when a column
// reference or an asterisk resolves to it (see Column.features). Core SQL can
// reference a view that is not here.
//
// ISO/IEC 9075-11:2006, 5.2, INFORMATION_SCHEMA_CATALOG_NAME base table, Conformance Rules, 1 and 2
// ISO/IEC 9075-11:2006, 5.12, CHARACTER_SETS view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.15, COLLATIONS view, Conformance Rules, 1 and 2
// ISO/IEC 9075-11:2006, 5.16, COLLATION_CHARACTER_SET_APPLICABILITY view, Conformance Rules, 1 and 2
// ISO/IEC 9075-11:2006, 5.17, COLUMN_COLUMN_USAGE view, Conformance Rules, 1, 2 and 3
// ISO/IEC 9075-11:2006, 5.21, COLUMNS view, Conformance Rules, 1, 2, 3 and 4
// ISO/IEC 9075-11:2006, 5.22, CONSTRAINT_COLUMN_USAGE view, Conformance Rules, 1 and 2
// ISO/IEC 9075-11:2006, 5.23, CONSTRAINT_TABLE_USAGE view, Conformance Rules, 1 and 2
// ISO/IEC 9075-11:2006, 5.32, KEY_COLUMN_USAGE view, Conformance Rules, 1 and 2
// ISO/IEC 9075-11:2006, 5.35, PARAMETERS view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.37, REFERENTIAL_CONSTRAINTS view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.49, ROUTINES view, Conformance Rules, 1, 2, 3 and 4
// ISO/IEC 9075-11:2006, 5.50, SCHEMATA view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.51, SEQUENCES view, Conformance Rules, 1 and 2
// ISO/IEC 9075-11:2006, 5.53, SQL_IMPLEMENTATION_INFO view, Conformance Rules, 1 and 2
// ISO/IEC 9075-11:2006, 5.54, SQL_PACKAGES view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.55, SQL_PARTS view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.57, SQL_SIZING_PROFILES view, Conformance Rules, 1 and 2
// ISO/IEC 9075-11:2006, 5.61, TABLES view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.63, TRANSLATIONS view, Conformance Rules, 1, 2 and 3
// ISO/IEC 9075-11:2006, 5.73, VIEW_COLUMN_USAGE view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.74, VIEW_ROUTINE_USAGE view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.75, VIEW_TABLE_USAGE view, Conformance Rules, 1
// ISO/IEC 9075-11:2006, 5.77, Short name views, Conformance Rules, 7, 8, 9, 18, 19, 20, 21, 22, 23, 33, 34, 37, 38, 39, 40, 42 and 50
const information_schema_features = {
	'CHARACTER_SETS':                          ['F391']
	'COLLATION_CHARACTER_SET_APPLICABILITY':   ['F391', 'F690']
	'COLLATIONS':                              ['F391', 'F690']
	'COLLATIONS_S':                            ['F690']
	'COL_COL_USAGE':                           ['F341', 'T175']
	'COLUMN_COLUMN_USAGE':                     ['F341', 'F391', 'T175']
	'COLUMNS':                                 ['F391']
	'COLUMNS.IS_GENERATED':                    ['T175']
	'COLUMNS.GENERATION_EXPRESSION':           ['T175']
	'COLUMNS.IS_UPDATABLE':                    ['T111']
	'COLUMNS_S.IS_GENERATED':                  ['T175']
	'COLUMNS_S.GENERATION_EXPR':               ['T175']
	'COLUMNS_S.IS_UPDATABLE':                  ['T111']
	'CONSTR_COL_USAGE':                        ['F341']
	'CONSTR_TABLE_USAGE':                      ['F341']
	'CONSTRAINT_COLUMN_USAGE':                 ['F341', 'F391']
	'CONSTRAINT_TABLE_USAGE':                  ['F341', 'F391']
	'INFORMATION_SCHEMA_CATALOG_NAME':         ['F391', 'F651']
	'KEY_COLUMN_USAGE':                        ['F341', 'F391']
	'KEY_COLUMN_USAGE_S':                      ['F341']
	'PARAMETERS':                              ['F391']
	'REFERENTIAL_CONSTRAINTS':                 ['F391']
	'ROUTINES':                                ['F391']
	'ROUTINES.CREATED':                        ['T011']
	'ROUTINES.LAST_ALTERED':                   ['T011']
	'ROUTINES.NEW_SAVEPOINT_LEVEL':            ['T272']
	'ROUTINES_S.CREATED':                      ['T011']
	'ROUTINES_S.LAST_ALTERED':                 ['T011']
	'ROUTINES_S.NEW_SAVEPOINT_LVL':            ['T272']
	'SCHEMATA':                                ['F391']
	'SEQUENCES':                               ['F391', 'T176']
	'SEQUENCES_S':                             ['T176']
	'SQL_IMPLEMENTATION_INFO':                 ['F391', 'F502']
	'SQL_IMPL_INFO':                           ['F502']
	'SQL_PACKAGES':                            ['F502']
	'SQL_PARTS':                               ['F502']
	'SQL_SIZING_PROFILES':                     ['F391', 'F502']
	'SQL_SIZING_PROFS':                        ['F502']
	'TABLES':                                  ['F391']
	'TRANSLATIONS':                            ['F391', 'F695']
	'TRANSLATIONS.TRANSLATION_SOURCE_CATALOG': ['F696']
	'TRANSLATIONS.TRANSLATION_SOURCE_SCHEMA':  ['F696']
	'TRANSLATIONS.TRANSLATION_SOURCE_NAME':    ['F696']
	'TRANSLATIONS_S':                          ['F695']
	'TRANSLATIONS_S.TRANS_SRC_CATALOG':        ['F696']
	'TRANSLATIONS_S.TRANS_SRC_SCHEMA':         ['F696']
	'TRANSLATIONS_S.TRANS_SRC_NAME':           ['F696']
	'VIEW_COLUMN_USAGE':                       ['F341']
	'VIEW_ROUTINE_USAGE':                      ['F341']
	'VIEW_TABLE_USAGE':                        ['F341']
}

// information_schema_column_features are the features that a reference to a
// column of a table needs, if the table is a view of the INFORMATION_SCHEMA
// (see information_schema_features).
fn information_schema_column_features(table_name Identifier, column_name string) []string {
	if table_name.schema_name != information_schema_name {
		return []
	}

	// A copy, because -autofree treats a map read as borrowed. Then no caller of
	// PlanOperation.columns would free its result (see VirtualTable).
	key := '${table_name.entity_name}.${column_name}'
	if key in information_schema_features {
		// Not in an unsafe block, because then -autofree frees the array in
		// the map (https://github.com/vlang/v/issues/35424).
		return information_schema_features[key].clone()
	}

	return []
}

// flag_information_schema_view flags a view of the INFORMATION_SCHEMA that a
// query reads (see information_schema_features).
fn (mut conn Connection) flag_information_schema_view(table_name Identifier) {
	if conn.flagging && table_name.schema_name == information_schema_name {
		// The list is not copied, because -autofree does not free a copy
		// that is an argument.
		if table_name.entity_name in information_schema_features {
			conn.flag_all(unsafe { information_schema_features[table_name.entity_name] })
		}
	}
}

// flag_asterisk flags the columns of a table that an asterisk (such as "SELECT
// *" or "SELECT t.*") expands to, since each of them is referenced.
fn (mut conn Connection) flag_asterisk(table Table) {
	if conn.flagging {
		for column in table.columns {
			conn.flag_all(column.features)
		}
	}
}

// flag_self_reference flags a DELETE or UPDATE with a subquery that reads the
// table that the statement changes. It also flags an INSERT with a query that
// reads the table in any position. The leaf generally underlying tables are the
// base tables that the statement reads, also through a view. A table name that
// is only the qualifier of a column reference is not read.
//
// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, Conformance Rules, 1.a
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Conformance Rules, 1.a
// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, Conformance Rules, 1.a
// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Conformance Rules, 1.a
fn (mut conn Connection) flag_self_reference(table_name Identifier) {
	if conn.resolve_identifier(table_name).id() in conn.flagged_tables {
		conn.flag('F781')
	}
}

// flag_set_clauses compiles the value of each <set clause>, which is not a
// part of the plan of an UPDATE.
fn (mut conn Connection) flag_set_clauses(table_name Identifier, set []SetClause, params map[string]Value) {
	mut c := Compiler{
		conn:    conn
		params:  params
		context: conn.resolve_identifier(table_name)
	}
	for clause in set {
		// V never frees an error (https://github.com/vlang/v/issues/33843).
		if compiled := clause.source.compile(mut c) {
			_ = compiled
		} else {
			drop_error(err)
		}
	}
	conn.flag_self_reference(table_name)
}

// flag_alter_table flags a FOREIGN KEY that an ALTER TABLE adds, either as a
// constraint or on a new column. The FOREIGN KEYs that the table already has
// are not a part of the statement.
fn (mut conn Connection) flag_alter_table(stmt AlterTableStatement) {
	table_name := conn.resolve_table_identifier(stmt.table_name, false) or {
		drop_error(err)
		return
	}
	table := conn.catalog_for(table_name).storage.table_named(table_name)
	mut elements := table.elements()
	match stmt.action {
		AddColumnDefinition { elements << stmt.action.column_definition }
		AddTableConstraintDefinition { elements << stmt.action.constraint }
		else { return }
	}
	// A local, because -autofree does not free a struct literal that is an
	// argument.
	definition := TableDefinition{
		table_name:     table.name
		table_elements: elements
	}
	conn.flag_foreign_keys(definition, table.name, table.foreign_keys.len)
}

// flag_foreign_keys flags each FOREIGN KEY of a definition with a referencing
// column that has a different data type from its referenced column. It does
// not flag the existing keys, which are first. The referenced table must
// already exist, so that vsql can examine it.
//
// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Conformance Rules, 5
@[manualfree]
fn (mut conn Connection) flag_foreign_keys(definition TableDefinition, table_name Identifier, existing int) {
	// V never frees an error (https://github.com/vlang/v/issues/33843).
	mut table := definition.table(table_name, 0) or {
		drop_error(err)
		return
	}
	// The function is manualfree, so it frees its values. It reads the keys
	// and the columns in place, because V copies the element of a for-in
	// loop, and the value of an if expression.
	table_id := table_name.storage_id()
	defer {
		$if autofree {
			unsafe {
				free_table_fields(&table)
				table_id.free()
			}
		}
	}
	resolve_foreign_keys(mut conn, mut table) or {
		drop_error(err)
		return
	}
	for i_key in existing .. table.foreign_keys.len {
		key := unsafe { &table.foreign_keys[i_key] }
		referenced_id := key.referenced_table.storage_id()
		mut other := Table{}
		if referenced_id != table_id {
			// The function is manualfree, so the assignment does not free the
			// empty table.
			$if autofree {
				unsafe { free_table_fields(&other) }
			}
			other = conn.catalog_for(key.referenced_table).storage.table(referenced_id)
		}
		referenced := if referenced_id == table_id { &table } else { &other }
		for i in 0 .. key.referenced_columns.len {
			a := referenced.column(key.referenced_columns[i]) or { Column{} }
			b := table.column(key.columns[i]) or { Column{} }
			if a.typ.typ != b.typ.typ || a.typ.size != b.typ.size || a.typ.scale != b.typ.scale {
				conn.flag('T201')
			}
			$if autofree {
				drop_column(&a)
				drop_column(&b)
			}
		}
		$if autofree {
			unsafe {
				free_table_fields(&other)
				referenced_id.free()
			}
		}
	}
}

// flag_set_function flags an aggregate function with an argument that contains
// an outer reference, unless the argument is only that column reference. It
// also flags an argument with mixed column references (see
// flag_mixed_references). vsql examines each argument of a binary set function
// separately. arg_columns are the column references of each argument.
//
// The aggregation query is the innermost query of its column references. Thus,
// a column that is not of the table that vsql aggregates (10.9, Conformance
// Rules, 5) can be only one of several. This function also flags that case. For
// the same reason, a binary set function has no column reference of that table
// only when it has no column references.
//
// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 6
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Conformance Rules, 6-9, 19 and 20
fn (mut c Compiler) flag_set_function(e RoutineInvocation, arg_columns [][]AggregatedColumn) {
	if !c.conn.flagging {
		return
	}

	if e.function_name in binary_set_functions && arg_columns.all(it.len == 0) {
		c.conn.flag('F441')
	}

	for i, columns in arg_columns {
		if !columns.any(it.scope >= 0) {
			continue
		}

		if !is_column_argument(e.args[i]) {
			c.conn.flag('F441')
		}

		c.flag_mixed_references(columns)
	}
}

// is_column_argument is true if an argument of an aggregate function is only a
// column reference. An argument of a binary set function is a <numeric value
// expression>, which is only a column reference when it is one
// <numeric primary>.
fn is_column_argument(e ValueExpression) bool {
	// Pointers, because -autofree clones the value of a sum type cast, and
	// does not free the clone.
	if e is CommonValueExpression {
		common := unsafe { &CommonValueExpression(&e) }
		if common is NumericValueExpression {
			numeric := unsafe { &NumericValueExpression(common) }
			factor := unsafe { &numeric.term.factor }
			// Smart casts of factor, and not casts. The cast of a pointer to a
			// sum type ("&T(p)") copies the value to the heap, and -autofree
			// does not free the copy (https://github.com/vlang/v/issues/34432).
			if numeric.n == none && numeric.term.term == none {
				if factor is ValueExpressionPrimary {
					if factor is NonparenthesizedValueExpressionPrimary {
						return factor is &Identifier
					}
				}
			}
		}
	}

	primary := value_primary_of(e) or { return false }

	return primary is &Identifier
}

// flag_ordered_set_function flags an argument or a sort key of a hypothetical
// set function or an inverse distribution function with mixed column
// references (see flag_mixed_references). vsql does not compile the arguments
// as the argument of an aggregate function. Thus, it compiles each argument
// again as one, to find its column references.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Conformance Rules, 17, 18 and 21
fn (mut c Compiler) flag_ordered_set_function(e OrderedSetFunction) {
	if !c.conn.flagging {
		return
	}

	in_aggregate := c.in_aggregate
	c.in_aggregate = true
	defer {
		c.in_aggregate = in_aggregate
	}

	mut exprs := []ValueExpression{cap: e.args.len + e.order.len}
	exprs << e.args
	for spec in e.order {
		exprs << spec.expr
	}
	for expr in exprs {
		aggregated_start := c.begin_aggregated_columns()
		// A local, because -autofree does not free a result that the code
		// ignores.
		if compiled := expr.compile(mut c) {
			_ = compiled
		}
		columns := c.aggregated_copy(c.aggregated_start)
		c.flag_mixed_references(columns)
		c.end_aggregated_columns(aggregated_start)
	}
}

// flag_mixed_references flags a value expression of an aggregate function with
// the column references columns. It flags it when there is more than one column
// reference, and one of them is an outer reference. vsql can compile an
// expression more than one time, so it counts each column only one time.
fn (mut c Compiler) flag_mixed_references(columns []AggregatedColumn) {
	if !columns.any(it.scope >= 0) {
		return
	}

	mut names := map[string]bool{}
	for column in columns {
		names['${column.scope} ${column.name}'] = true
	}
	if names.len > 1 {
		c.conn.flag('F442')
	}
}

// flag_column_reference flags a column reference that is derived from an
// aggregate function, when it is in a WHERE clause or an aggregate function.
// It also flags a column that needs a feature to be referenced (see
// Column.features). vsql calls it only after it compiles the reference, so
// the reference is valid.
//
// ISO/IEC 9075-2:2023, 7.12, <where clause>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Conformance Rules, 10
fn (mut c Compiler) flag_column_reference(e Identifier) {
	if !c.conn.flagging || e.custom_id != '' {
		return
	}

	// The same order that Identifier.compile_column finds the column.
	tables := c.column_tables(e)

	in_where_or_aggregate := c.in_aggregate || c.clause in [.where_clause, .joined_filter]
	for _, table in tables {
		if e.is_column_of_table(c.conn, table) {
			column := table.column(e.sub_entity_name) or { Column{} }
			if column.from_aggregate && in_where_or_aggregate {
				c.conn.flag('F441')
			}
			c.conn.flag_all(column.features)
		}
	}
}

// features returns the Feature IDs outside of Core SQL that the statement uses
// (see the SQL Compliance docs), sorted and without duplicates. A statement
// that only uses Core SQL returns an empty array.
//
// The rules that depend on what a name refers to use the catalog as it is when
// this is called. It does not execute the statement.
//
// IDs that start with "V" are features that only vsql has, such as "V001-01"
// for EXPLAIN.
pub fn (p PreparedStmt) features() []string {
	mut conn := unsafe { p.c }

	// Locals, because -autofree frees neither a map literal nor a call result
	// that is an argument.
	params := map[string]Value{}
	resolved := conn.resolved_features(p.stmt, params)
	return unique_features(p.features, ...resolved)
}

// any_dynamic_parameter is true if any of values is a dynamic parameter. It
// uses a loop and not values.any(). If the array is a value from the stack of
// the parser, -autofree frees the array after any(). But the syntax tree
// still uses the array.
fn any_dynamic_parameter(values []ValueExpression) bool {
	for i in 0 .. values.len {
		if is_dynamic_parameter(values[i]) {
			return true
		}
	}

	return false
}

// all_value_specifications is true if each of values is a value
// specification.
fn all_value_specifications(values []RowValueConstructorPredicand) bool {
	for i in 0 .. values.len {
		if !is_value_specification(values[i]) {
			return false
		}
	}

	return true
}
