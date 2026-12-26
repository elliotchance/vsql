module vsql

// ISO/IEC 9075-11:2006, 5, Information Schema
//
// Each catalog has an INFORMATION_SCHEMA that describes its tables. The
// standard defines the views of the Information Schema on the base tables of
// the Definition Schema (6), which "need do no more than simulate the
// existence of the Definition Schema, as viewed through the Information Schema
// views" (4.1). Each view of the Information Schema is a virtual table that
// vsql makes from the table and view definitions when you read it. You cannot
// change the INFORMATION_SCHEMA, and the file does not keep it.
//
// ISO/IEC 9075-1:2023, 4.4.9.3, Information Schema
//
// Each INFORMATION_SCHEMA only describes the schemas of its own catalog, which
// is implementation-defined. The DEFINITION_SCHEMA (6.1) exists only as these
// views, and a schema cannot have its name:
//
//   ISO/IEC 9075-11:2006, 4.1, Introduction to the Definition Schema
//   ISO/IEC 9075-11:2006, 6.1, DEFINITION_SCHEMA Schema
//
// The views are in all catalogs, and they describe themselves (they are in
// TABLES, and vsql stores their identifiers the same as all other names). Some
// views have a column from a later edition, which the standard permits:
//
//   ISO/IEC 9075-11:2006, 4.2, Introduction to the Information Schema
//
// The schema is always there, and you cannot create or drop it. There are no
// authorization identifiers (#732), so _SYSTEM owns it, like all other schemas
// (see SCHEMATA). It does not own itself:
//
//   ISO/IEC 9075-11:2006, 5.1, INFORMATION_SCHEMA Schema

const information_schema_name = 'INFORMATION_SCHEMA'

// The domains of the Information Schema (5.3 to 5.7) are their data types,
// because vsql does not have domains (F251), and all character sets are UTF8.
// An SQL_IDENTIFIER can hold any name (max_identifier_length) and
// CHARACTER_DATA any character string (max_character_length). Those maximums
// are the implementation-defined L and ML:
//
//   ISO/IEC 9075-11:2006, 5.5, SQL_IDENTIFIER domain, Description, 2
//   ISO/IEC 9075-11:2006, 5.4, CHARACTER_DATA domain, Description, 2
//
// The values of a CARDINAL_NUMBER are never negative, and of a YES_OR_NO are
// only YES or NO, since only vsql sets them:
//
//   ISO/IEC 9075-11:2006, 5.3, CARDINAL_NUMBER domain, Description, 1
//   ISO/IEC 9075-11:2006, 5.7, YES_OR_NO domain, Description, 1
//
// A TIME_STAMP (5.6) is a TIMESTAMP(2) WITH TIME ZONE, which only ROUTINES
// uses (see routine_time_value).
const information_schema_sql_identifier = 'CHARACTER VARYING(128)'
const information_schema_character_data = 'CHARACTER VARYING(10485760)'
const information_schema_cardinal_number = 'INTEGER'
const information_schema_yes_or_no = 'CHARACTER VARYING(3)'
const information_schema_time_stamp = 'TIMESTAMP(2) WITH TIME ZONE'

// check_writable_schema returns an error if the schema of a fully qualified
// identifier is the INFORMATION_SCHEMA or the VSQL schema. The
// INFORMATION_SCHEMA permits only SELECT (4.2), and you cannot change the VSQL
// schema.
fn check_writable_schema(ident Identifier) ! {
	if ident.schema_name in system_schema_names {
		return sqlstate_42501('${ident.schema_name} is read-only')
	}
}

// register_information_schema adds the views of the INFORMATION_SCHEMA to a
// catalog.
fn register_information_schema(mut catalog CatalogConnection) ! {
	// vsql reads the views from the catalog when you use them, and does not
	// copy them now.
	c := &catalog
	id := information_schema_sql_identifier
	cd := information_schema_character_data
	cn := information_schema_cardinal_number
	yn := information_schema_yes_or_no

	// ISO/IEC 9075-11:2006, 5.61, TABLES view
	//
	// A local, because -autofree does not free an interpolated string that is
	// an argument of a ! call.
	create_tables := 'CREATE TABLE TABLES (
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL,
		TABLE_TYPE ${cd} NOT NULL,
		SELF_REFERENCING_COLUMN_NAME ${id},
		REFERENCE_GENERATION ${cd},
		USER_DEFINED_TYPE_CATALOG ${id},
		USER_DEFINED_TYPE_SCHEMA ${id},
		USER_DEFINED_TYPE_NAME ${id},
		IS_INSERTABLE_INTO ${yn} NOT NULL,
		IS_TYPED ${yn} NOT NULL,
		COMMIT_ACTION ${cd}
	)'
	catalog.add_information_schema_table(create_tables,
		fn [c] (mut t VirtualTable) ! {
			for table in c.information_schema_tables(mut t.conn)! {
				// A local, because -autofree frees a local after next_values,
				// but not a call result or an array literal (next_values copies
				// the values).
				view_row := tables_view_row(c.catalog_name, table)
				t.next_values(view_row)
			}
			t.done()
		})!

	// ISO/IEC 9075-11:2006, 5.21, COLUMNS view
	catalog.add_information_schema_table('CREATE TABLE COLUMNS (
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL,
		COLUMN_NAME ${id} NOT NULL,
		ORDINAL_POSITION ${cn} NOT NULL,
		COLUMN_DEFAULT ${cd},
		IS_NULLABLE ${yn} NOT NULL,
		DATA_TYPE ${cd} NOT NULL,
		CHARACTER_MAXIMUM_LENGTH ${cn},
		CHARACTER_OCTET_LENGTH ${cn},
		NUMERIC_PRECISION ${cn},
		NUMERIC_PRECISION_RADIX ${cn},
		NUMERIC_SCALE ${cn},
		DATETIME_PRECISION ${cn},
		INTERVAL_TYPE ${cd},
		INTERVAL_PRECISION ${cn},
		CHARACTER_SET_CATALOG ${id},
		CHARACTER_SET_SCHEMA ${id},
		CHARACTER_SET_NAME ${id},
		COLLATION_CATALOG ${id},
		COLLATION_SCHEMA ${id},
		COLLATION_NAME ${id},
		DOMAIN_CATALOG ${id},
		DOMAIN_SCHEMA ${id},
		DOMAIN_NAME ${id},
		UDT_CATALOG ${id},
		UDT_SCHEMA ${id},
		UDT_NAME ${id},
		SCOPE_CATALOG ${id},
		SCOPE_SCHEMA ${id},
		SCOPE_NAME ${id},
		MAXIMUM_CARDINALITY ${cn},
		DTD_IDENTIFIER ${id},
		IS_SELF_REFERENCING ${yn} NOT NULL,
		IS_IDENTITY ${yn} NOT NULL,
		IDENTITY_GENERATION ${cd},
		IDENTITY_START ${cd},
		IDENTITY_INCREMENT ${cd},
		IDENTITY_MAXIMUM ${cd},
		IDENTITY_MINIMUM ${cd},
		IDENTITY_CYCLE ${yn},
		IS_GENERATED ${cd} NOT NULL,
		GENERATION_EXPRESSION ${cd},
		IS_UPDATABLE ${yn} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			for table in c.information_schema_tables(mut t.conn)! {
				// An index, because -autofree copies each column of a for
				// loop and does not free the copies.
				for i in 0 .. table.columns.len {
					// is_known_not_nullable and generation_text are arguments,
					// so that columns_view_row only reads its parameters, and
					// -autofree proves its result is new.
					// A local, because -autofree frees a local after next_values,
					// but not a call result or an array literal (next_values copies
					// the values).
					view_row := columns_view_row(c.catalog_name, table, i, table.columns[i],
						is_known_not_nullable(table, table.columns[i]), generation_text(table.columns[i]))
					t.next_values(view_row)
				}
			}
			t.done()
		})!

	// ISO/IEC 9075-11:2006, 5.14, CHECK_CONSTRAINTS view
	catalog.add_information_schema_table('CREATE TABLE CHECK_CONSTRAINTS (
		CONSTRAINT_CATALOG ${id} NOT NULL,
		CONSTRAINT_SCHEMA ${id} NOT NULL,
		CONSTRAINT_NAME ${id} NOT NULL,
		CHECK_CLAUSE ${cd}
	)',
		fn [c] (mut t VirtualTable) ! {
			for table in c.information_schema_tables(mut t.conn)! {
				for row in check_constraints_view_rows(c.catalog_name, table) {
					t.next_values(row)
				}
			}
			t.done()
		})!
	catalog.register_sql_features_view()!

	// ISO/IEC 9075-11:2006, 5.58, TABLE_CONSTRAINTS view. ENFORCED is whether
	// the table constraint is enforced (ISO/IEC 9075-2:2023, 4.25.3.1).
	catalog.add_information_schema_table('CREATE TABLE TABLE_CONSTRAINTS (
		CONSTRAINT_CATALOG ${id} NOT NULL,
		CONSTRAINT_SCHEMA ${id} NOT NULL,
		CONSTRAINT_NAME ${id} NOT NULL,
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL,
		CONSTRAINT_TYPE ${cd} NOT NULL,
		IS_DEFERRABLE ${yn} NOT NULL,
		INITIALLY_DEFERRED ${yn} NOT NULL,
		ENFORCED ${yn} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			for table in c.information_schema_tables(mut t.conn)! {
				for row in table_constraints_view_rows(c.catalog_name, table) {
					t.next_values(row)
				}
			}
			t.done()
		})!

	// ISO/IEC 9075-11:2006, 5.32, KEY_COLUMN_USAGE view
	catalog.add_information_schema_table('CREATE TABLE KEY_COLUMN_USAGE (
		CONSTRAINT_CATALOG ${id} NOT NULL,
		CONSTRAINT_SCHEMA ${id} NOT NULL,
		CONSTRAINT_NAME ${id} NOT NULL,
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL,
		COLUMN_NAME ${id} NOT NULL,
		ORDINAL_POSITION ${cn} NOT NULL,
		POSITION_IN_UNIQUE_CONSTRAINT ${cn}
	)',
		fn [c] (mut t VirtualTable) ! {
			for table in c.information_schema_tables(mut t.conn)! {
				if table.is_virtual {
					continue
				}
				if table.primary_key.len > 0 {
					for row in key_column_usage_view_rows(c.catalog_name, table, table.primary_key_name,
						table.primary_key, []int{}) {
						t.next_values(row)
					}
				}
				for constraint in table.unique_constraints {
					for row in key_column_usage_view_rows(c.catalog_name, table, constraint.name,
						constraint.columns, []int{}) {
						t.next_values(row)
					}
				}
				for key in table.foreign_keys {
					referenced := c.storage.table_named(key.referenced_table)
					_, unique_columns := unique_constraint_for(referenced, key.referenced_columns)
					positions := key.referenced_columns.map(unique_columns.index(it) + 1)
					for row in key_column_usage_view_rows(c.catalog_name, table, key.name,
						key.columns, positions) {
						t.next_values(row)
					}
				}
			}
			t.done()
		})!

	// ISO/IEC 9075-11:2006, 5.37, REFERENTIAL_CONSTRAINTS view
	catalog.add_information_schema_table('CREATE TABLE REFERENTIAL_CONSTRAINTS (
		CONSTRAINT_CATALOG ${id} NOT NULL,
		CONSTRAINT_SCHEMA ${id} NOT NULL,
		CONSTRAINT_NAME ${id} NOT NULL,
		UNIQUE_CONSTRAINT_CATALOG ${id} NOT NULL,
		UNIQUE_CONSTRAINT_SCHEMA ${id} NOT NULL,
		UNIQUE_CONSTRAINT_NAME ${id} NOT NULL,
		MATCH_OPTION ${cd} NOT NULL,
		UPDATE_RULE ${cd} NOT NULL,
		DELETE_RULE ${cd} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			for table in c.information_schema_tables(mut t.conn)! {
				for i, key in table.foreign_keys {
					// Locals, because -autofree frees a local after next_values,
					// but not a call result or an array literal (next_values copies
					// the values).
					referenced := c.storage.table_named(key.referenced_table)
					view_row := referential_constraints_view_row(c.catalog_name, table,
						i, referenced)
					t.next_values(view_row)
				}
			}
			t.done()
		})!

	// ISO/IEC 9075-11:2006, 5.53, SQL_IMPLEMENTATION_INFO view. The ID is a
	// character string (6.44).
	catalog.add_information_schema_table('CREATE TABLE SQL_IMPLEMENTATION_INFO (
		IMPLEMENTATION_INFO_ID ${cd} NOT NULL,
		IMPLEMENTATION_INFO_NAME ${cd} NOT NULL,
		INTEGER_VALUE ${cn},
		CHARACTER_VALUE ${cd},
		COMMENTS ${cd}
	)',
		fn [c] (mut t VirtualTable) ! {
			items := sql_implementation_info(c.path, c)
			for item in items {
				// A local, because -autofree frees a local after next_values,
				// but not a call result or an array literal (next_values copies
				// the values).
				view_row := implementation_info_view_row(item, t.conn)
				t.next_values(view_row)
			}
			free_implementation_info(&items)
			t.done()
		})!

	// ISO/IEC 9075-11:2006, 5.56, SQL_SIZING view
	catalog.add_information_schema_table('CREATE TABLE SQL_SIZING (
		SIZING_ID ${cn} NOT NULL,
		SIZING_NAME ${cd} NOT NULL,
		SUPPORTED_VALUE ${cn},
		COMMENTS ${cd}
	)',
		fn (mut t VirtualTable) ! {
			for item in sql_sizing() {
				// A local, because -autofree frees a local after next_values,
				// but not a call result or an array literal (next_values copies
				// the values).
				view_row := sql_sizing_view_row(item)
				t.next_values(view_row)
			}
			t.done()
		})!

	// ISO/IEC 9075-11:2006, 5.54, SQL_PACKAGES view
	catalog.add_information_schema_table('CREATE TABLE SQL_PACKAGES (
		ID ${cd} NOT NULL,
		NAME ${cd} NOT NULL,
		IS_SUPPORTED ${yn} NOT NULL,
		IS_VERIFIED_BY ${cd},
		COMMENTS ${cd}
	)',
		fn (mut t VirtualTable) ! {
			// Locals, because -autofree does not free a call result that is
			// an argument.
			rsts := sql_compliance_rsts()
			features := parse_sql_features(rsts)
			add_sql_packages_rows(mut t, features)
			t.done()
		})!

	// ISO/IEC 9075-11:2006, 5.55, SQL_PARTS view
	catalog.add_information_schema_table('CREATE TABLE SQL_PARTS (
		PART ${cd} NOT NULL,
		NAME ${cd} NOT NULL,
		IS_SUPPORTED ${yn} NOT NULL,
		IS_VERIFIED_BY ${cd},
		COMMENTS ${cd}
	)',
		fn (mut t VirtualTable) ! {
			for part in sql_parts {
				// A local, because -autofree frees a local after next_values,
				// but not a call result or an array literal (next_values copies
				// the values).
				view_row := sql_parts_view_row(part)
				t.next_values(view_row)
			}
			t.done()
		})!

	// ISO/IEC 9075-11:2006, 5.57, SQL_SIZING_PROFILES view. It's empty,
	// because no profiles are defined (ISO/IEC 9075-11:2006, 6.46,
	// Description, 1).
	catalog.add_information_schema_table('CREATE TABLE SQL_SIZING_PROFILES (
		SIZING_ID ${cn} NOT NULL,
		SIZING_NAME ${cd} NOT NULL,
		PROFILE_ID ${cd} NOT NULL,
		PROFILE_NAME ${cd} NOT NULL,
		REQUIRED_VALUE ${cn},
		COMMENTS ${cd}
	)',
		fn (mut t VirtualTable) ! {
			t.done()
		})!

	catalog.register_information_schema_catalog_name_table()!
	catalog.register_character_sets_view()!
	catalog.register_collations_views()!
	catalog.register_column_column_usage_view()!
	catalog.register_constraint_column_usage_view()!
	catalog.register_constraint_table_usage_view()!
	catalog.register_parameters_view()!
	catalog.register_routines_view()!
	catalog.register_schemata_view()!
	catalog.register_sequences_view()!
	catalog.register_translations_view()!
	catalog.register_views_view()!
	catalog.register_view_usage_views()!

	// ISO/IEC 9075-11:2006, 5.77, Short name views
	catalog.add_short_name_view('CATALOG_NAME', 'INFORMATION_SCHEMA_CATALOG_NAME', map[string]string{})!
	catalog.add_short_name_view('CHARACTER_SETS_S', 'CHARACTER_SETS', {
		'CHARACTER_SET_CATALOG':   'CHAR_SET_CATALOG'
		'CHARACTER_SET_SCHEMA':    'CHAR_SET_SCHEMA'
		'CHARACTER_REPERTOIRE':    'CHAR_REPERTOIRE'
		'DEFAULT_COLLATE_CATALOG': 'DEF_COLLATE_CAT'
		'DEFAULT_COLLATE_SCHEMA':  'DEF_COLLATE_SCHEMA'
		'DEFAULT_COLLATE_NAME':    'DEF_COLLATE_NAME'
	})!
	catalog.add_short_name_view('COLLATION_APPLIC_S', 'COLLATION_CHARACTER_SET_APPLICABILITY', {
		'CHARACTER_SET_CATALOG': 'CHAR_SET_CATALOG'
		'CHARACTER_SET_SCHEMA':  'CHAR_SET_SCHEMA'
	})!
	catalog.add_short_name_view('COLLATIONS_S', 'COLLATIONS', map[string]string{})!
	catalog.add_short_name_view('COL_COL_USAGE', 'COLUMN_COLUMN_USAGE', map[string]string{})!
	catalog.add_short_name_view('CONSTR_COL_USAGE', 'CONSTRAINT_COLUMN_USAGE', map[string]string{})!
	catalog.add_short_name_view('CONSTR_TABLE_USAGE', 'CONSTRAINT_TABLE_USAGE', map[string]string{})!
	catalog.add_short_name_view('COLUMNS_S', 'COLUMNS', {
		'CHARACTER_MAXIMUM_LENGTH': 'CHAR_MAX_LENGTH'
		'CHARACTER_OCTET_LENGTH':   'CHAR_OCTET_LENGTH'
		'NUMERIC_PRECISION_RADIX':  'NUMERIC_PREC_RADIX'
		'CHARACTER_SET_CATALOG':    'CHAR_SET_CATALOG'
		'CHARACTER_SET_SCHEMA':     'CHAR_SET_SCHEMA'
		'MAXIMUM_CARDINALITY':      'MAX_CARDINALITY'
		'IS_SELF_REFERENCING':      'IS_SELF_REF'
		'IDENTITY_GENERATION':      'ID_GENERATION'
		'IDENTITY_START':           'ID_START'
		'IDENTITY_INCREMENT':       'ID_INCREMENT'
		'IDENTITY_MAXIMUM':         'ID_MAXIMUM'
		'IDENTITY_MINIMUM':         'ID_MINIMUM'
		'IDENTITY_CYCLE':           'ID_CYCLE'
		'GENERATION_EXPRESSION':    'GENERATION_EXPR'
	})!
	catalog.add_short_name_view('KEY_COLUMN_USAGE_S', 'KEY_COLUMN_USAGE', {
		'POSITION_IN_UNIQUE_CONSTRAINT': 'POSITION_IN_UC'
	})!
	catalog.add_short_name_view('SQL_IMPL_INFO', 'SQL_IMPLEMENTATION_INFO', {
		'IMPLEMENTATION_INFO_ID':   'IMPL_INFO_ID'
		'IMPLEMENTATION_INFO_NAME': 'IMPL_INFO_NAME'
	})!
	catalog.add_short_name_view('SQL_SIZING_PROFS', 'SQL_SIZING_PROFILES', map[string]string{})!
	catalog.add_short_name_view('PARAMETERS_S', 'PARAMETERS', {
		'FROM_SQL_SPECIFIC_CATALOG': 'FROM_SQL_SPEC_CAT'
		'FROM_SQL_SPECIFIC_SCHEMA':  'FROM_SQL_SPEC_SCH'
		'FROM_SQL_SPECIFIC_NAME':    'FROM_SQL_SPEC_NAME'
		'TO_SQL_SPECIFIC_CATALOG':   'TO_SQL_SPEC_CAT'
		'TO_SQL_SPECIFIC_SCHEMA':    'TO_SQL_SPEC_SCHEMA'
		'TO_SQL_SPECIFIC_NAME':      'TO_SQL_SPEC_NAME'
		'CHARACTER_MAXIMUM_LENGTH':  'CHAR_MAX_LENGTH'
		'CHARACTER_OCTET_LENGTH':    'CHAR_OCTET_LENGTH'
		'CHARACTER_SET_CATALOG':     'CHAR_SET_CATALOG'
		'CHARACTER_SET_SCHEMA':      'CHAR_SET_SCHEMA'
		'NUMERIC_PRECISION_RADIX':   'NUMERIC_PREC_RADIX'
		'MAXIMUM_CARDINALITY':       'MAX_CARDINALITY'
	})!
	catalog.add_short_name_view('ROUTINES_S', 'ROUTINES', {
		'CHARACTER_MAXIMUM_LENGTH':       'CHAR_MAX_LENGTH'
		'CHARACTER_OCTET_LENGTH':         'CHAR_OCTET_LENGTH'
		'CHARACTER_SET_CATALOG':          'CHAR_SET_CATALOG'
		'CHARACTER_SET_SCHEMA':           'CHAR_SET_SCHEMA'
		'NUMERIC_PRECISION_RADIX':        'NUMERIC_PREC_RADIX'
		'MAXIMUM_CARDINALITY':            'MAX_CARDINALITY'
		'SCHEMA_LEVEL_ROUTINE':           'SCH_LEVEL_ROUTINE'
		'MAX_DYNAMIC_RESULT_SETS':        'MAX_DYN_RESLT_SETS'
		'IS_USER_DEFINED_CAST':           'IS_USER_DEFND_CAST'
		'IS_IMPLICITLY_INVOCABLE':        'IS_IMP_INVOCABLE'
		'TO_SQL_SPECIFIC_CATALOG':        'TO_SQL_SPEC_CAT'
		'TO_SQL_SPECIFIC_SCHEMA':         'TO_SQL_SPEC_SCHEMA'
		'TO_SQL_SPECIFIC_NAME':           'TO_SQL_SPEC_NAME'
		'NEW_SAVEPOINT_LEVEL':            'NEW_SAVEPOINT_LVL'
		'RESULT_CAST_FROM_DATA_TYPE':     'RC_FROM_DATA_TYPE'
		'RESULT_CAST_AS_LOCATOR':         'RC_AS_LOCATOR'
		'RESULT_CAST_CHAR_MAX_LENGTH':    'RC_CHAR_MAX_LENGTH'
		'RESULT_CAST_CHAR_OCTET_LENGTH':  'RC_CHAR_OCT_LENGTH'
		'RESULT_CAST_CHAR_SET_CATALOG':   'RC_CHAR_SET_CAT'
		'RESULT_CAST_CHAR_SET_SCHEMA':    'RC_CHAR_SET_SCHEMA'
		'RESULT_CAST_CHARACTER_SET_NAME': 'RC_CHAR_SET_NAME'
		'RESULT_CAST_COLLATION_CATALOG':  'RC_COLLATION_CAT'
		'RESULT_CAST_COLLATION_SCHEMA':   'RC_COLLATION_SCH'
		'RESULT_CAST_COLLATION_NAME':     'RC_COLLATION_NAME'
		'RESULT_CAST_NUMERIC_PRECISION':  'RC_NUM_PREC'
		'RESULT_CAST_NUMERIC_RADIX':      'RC_NUMERIC_RADIX'
		'RESULT_CAST_NUMERIC_SCALE':      'RC_NUMERIC_SCALE'
		'RESULT_CAST_DATETIME_PRECISION': 'RC_DATETIME_PREC'
		'RESULT_CAST_INTERVAL_TYPE':      'RC_INTERVAL_TYPE'
		'RESULT_CAST_INTERVAL_PRECISION': 'RC_INTERVAL_PREC'
		'RESULT_CAST_TYPE_UDT_CATALOG':   'RC_TYPE_UDT_CAT'
		'RESULT_CAST_TYPE_UDT_SCHEMA':    'RC_TYPE_UDT_SCHEMA'
		'RESULT_CAST_TYPE_UDT_NAME':      'RC_TYPE_UDT_NAME'
		'RESULT_CAST_SCOPE_CATALOG':      'RC_SCOPE_CATALOG'
		'RESULT_CAST_SCOPE_SCHEMA':       'RC_SCOPE_SCHEMA'
		'RESULT_CAST_SCOPE_NAME':         'RC_SCOPE_NAME'
		'RESULT_CAST_MAX_CARDINALITY':    'RC_MAX_CARDINALITY'
		'RESULT_CAST_DTD_IDENTIFIER':     'RC_DTD_IDENTIFIER'
	})!
	catalog.add_short_name_view('REF_CONSTRAINTS', 'REFERENTIAL_CONSTRAINTS', {
		'UNIQUE_CONSTRAINT_CATALOG': 'UNIQUE_CONSTR_CAT'
		'UNIQUE_CONSTRAINT_SCHEMA':  'UNIQUE_CONSTR_SCH'
		'UNIQUE_CONSTRAINT_NAME':    'UNIQUE_CONSTR_NAME'
	})!
	catalog.add_short_name_view('SCHEMATA_S', 'SCHEMATA', {
		'DEFAULT_CHARACTER_SET_CATALOG': 'DEF_CHAR_SET_CAT'
		'DEFAULT_CHARACTER_SET_SCHEMA':  'DEF_CHAR_SET_SCH'
		'DEFAULT_CHARACTER_SET_NAME':    'DEF_CHAR_SET_NAME'
	})!
	catalog.add_short_name_view('SEQUENCES_S', 'SEQUENCES', {
		'NUMERIC_PRECISION_RADIX': 'NUMERIC_PREC_RADIX'
	})!
	catalog.add_short_name_view('TRANSLATIONS_S', 'TRANSLATIONS', {
		'TRANSLATION_CATALOG':          'TRANS_CATALOG'
		'SOURCE_CHARACTER_SET_CATALOG': 'SRC_CHAR_SET_CAT'
		'SOURCE_CHARACTER_SET_SCHEMA':  'SRC_CHAR_SET_SCH'
		'SOURCE_CHARACTER_SET_NAME':    'SRC_CHAR_SET_NAME'
		'TARGET_CHARACTER_SET_CATALOG': 'TGT_CHAR_SET_CAT'
		'TARGET_CHARACTER_SET_SCHEMA':  'TGT_CHAR_SET_SCH'
		'TARGET_CHARACTER_SET_NAME':    'TGT_CHAR_SET_NAME'
		'TRANSLATION_SOURCE_CATALOG':   'TRANS_SRC_CATALOG'
		'TRANSLATION_SOURCE_SCHEMA':    'TRANS_SRC_SCHEMA'
		'TRANSLATION_SOURCE_NAME':      'TRANS_SRC_NAME'
	})!
	catalog.add_short_name_view('TABLES_S', 'TABLES', {
		'SELF_REFERENCING_COLUMN_NAME': 'SELF_REF_COL_NAME'
		'REFERENCE_GENERATION':         'REF_GENERATION'
		'USER_DEFINED_TYPE_CATALOG':    'UDT_CATALOG'
		'USER_DEFINED_TYPE_SCHEMA':     'UDT_SCHEMA'
		'USER_DEFINED_TYPE_NAME':       'UDT_NAME'
	})!
}

// add_short_name_view adds a view of the INFORMATION_SCHEMA that has the same
// rows as a different view (that vsql already added), with some of its
// columns renamed. These are the short name views. Their names (of the view
// and its columns) are short, so they do not need Feature F391, "Long
// identifiers". Each one selects all of the columns of its view, in the same
// order (ISO/IEC 9075-11:2006, 5.77, Short name views).
fn (mut catalog CatalogConnection) add_short_name_view(name string, view_name string, renamed map[string]string) ! {
	// Locals and a pointer, because -autofree does not free a struct literal or
	// an interpolated string that is used once. It also does not free a copy of
	// a map value.
	view_id := Identifier{
		catalog_name: catalog.catalog_name
		schema_name:  information_schema_name
		entity_name:  view_name
	}
	storage_id := view_id.storage_id()
	view := unsafe { &catalog.virtual_tables[storage_id] }
	// A copy, because add_information_schema_table adds to the map, which can
	// move its values.
	data := view.data

	// Each column is on its own line, and its type comes after it.
	old_header := 'CREATE TABLE ${view_name} ('
	new_header := 'CREATE TABLE ${name} ('
	mut create_table := view.create_table_sql.replace_once(old_header, new_header)
	for column_name, short_name in renamed {
		// Locals, because -autofree does not free an interpolated string that
		// is an argument in a loop.
		old_column := '\t${column_name} '
		new_column := '\t${short_name} '
		create_table = create_table.replace_once(old_column, new_column)
	}

	catalog.add_information_schema_table(create_table, data)!
}

// add_information_schema_table adds a view of the INFORMATION_SCHEMA from its
// CREATE TABLE (without the schema name).
fn (mut catalog CatalogConnection) add_information_schema_table(create_table string, data VirtualTableProviderFn) ! {
	stmt := parse_definition(create_table.bytes())!
	if stmt is TableDefinition {
		table_name := Identifier{
			catalog_name: catalog.catalog_name
			schema_name:  information_schema_name
			entity_name:  stmt.table_name.entity_name
		}
		catalog.virtual_tables[table_name.storage_id()] = VirtualTable{
			create_table_sql:  create_table
			// Each field, not ...stmt, because -autofree does not free the
			// table_name of stmt that table_name replaces.
			create_table_stmt: TableDefinition{
				table_name:     table_name
				table_elements: stmt.table_elements
				as_subquery:    stmt.as_subquery
				if_not_exists:  stmt.if_not_exists
				is_virtual:     stmt.is_virtual
			}
			data:              data
		}
	}
}

// information_schema_tables returns the tables that the INFORMATION_SCHEMA
// describes, ordered by schema and table name. These are the tables and views
// of the catalog, and the views of the INFORMATION_SCHEMA itself (Note 1).
// Virtual tables that a connection registers are not part of the catalog. A
// view is a virtual table (see view_table), the same as the views of the
// INFORMATION_SCHEMA. conn is the connection that reads the
// INFORMATION_SCHEMA.
fn (catalog &CatalogConnection) information_schema_tables(mut conn Connection) ![]Table {
	mut tables := []Table{}
	for _, table in catalog.storage.tables {
		tables << table
	}
	for _, view in catalog.storage.all_views()! {
		tables << view_table(mut conn, catalog.catalog_name, view)
	}
	for _, virtual_table in catalog.virtual_tables {
		if virtual_table.create_table_stmt.table_name.schema_name == information_schema_name {
			tables << virtual_table.table()
		}
	}

	tables.sort_with_compare(fn (a &Table, b &Table) int {
		if a.name.schema_name != b.name.schema_name {
			return if a.name.schema_name < b.name.schema_name { -1 } else { 1 }
		}

		return if a.name.entity_name < b.name.entity_name { -1 } else { 1 }
	})

	return tables
}

// tables_view_row returns a row of the TABLES view (ISO/IEC 9075-11:2006,
// 6.50, TABLES base table). Each table is a persistent base table, except for
// the views (that CREATE VIEW made, or of the INFORMATION_SCHEMA). There are
// no temporary tables (F531) or typed tables (S081). Thus, the COMMIT_ACTION,
// the self-referencing column and the structured type are NULL, and IS_TYPED
// is NO (Description, 3-6 and 8).
//
// A base table is always insertable-into. Without Feature T111, a view is
// insertable-into if it is also simply updatable (Description, 7.b, see
// updatable_view). The views of the INFORMATION_SCHEMA are not
// insertable-into (Description, 2).
//
// All of the tables are accessible, because there are no privileges (#732).
// Thus, the view has all of the tables of the catalog (ISO/IEC 9075-11:2006,
// 5.61, TABLES view).
fn tables_view_row(catalog_name string, table Table) []Value {
	return [
		new_varchar_value(catalog_name), // TABLE_CATALOG
		new_varchar_value(table.name.schema_name), // TABLE_SCHEMA
		new_varchar_value(table.name.entity_name), // TABLE_NAME
		new_varchar_value(if table.is_virtual { 'VIEW' } else { 'BASE TABLE' }), // TABLE_TYPE
		new_null_value(.is_varchar), // SELF_REFERENCING_COLUMN_NAME
		new_null_value(.is_varchar), // REFERENCE_GENERATION
		new_null_value(.is_varchar), // USER_DEFINED_TYPE_CATALOG
		new_null_value(.is_varchar), // USER_DEFINED_TYPE_SCHEMA
		new_null_value(.is_varchar), // USER_DEFINED_TYPE_NAME
		yes_or_no(!table.is_virtual || table.updatable), // IS_INSERTABLE_INTO
		yes_or_no(false), // IS_TYPED
		new_null_value(.is_varchar), // COMMIT_ACTION
	]
}

// is_known_not_nullable is true if a column cannot be NULL. This is when the
// column is NOT NULL or a part of the PRIMARY KEY. It is also true when an
// enforced constraint that is not deferrable has a readily-known-not-null
// condition for the column (which is the same as NOT NULL).
//
// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Syntax Rules, 5.a
fn is_known_not_nullable(table Table, column Column) bool {
	column_name := column.name.sub_entity_name
	if column.not_null || column_name in table.primary_key {
		return true
	}
	if table.check_constraints.len == 0 {
		return false
	}

	// The search condition can use the name of the column in any of its forms.
	// Locals, because -autofree does not free a local array literal.
	column_text := requote_identifier(column_name)
	table_text := requote_identifier(table.name.entity_name)
	unqualified := '${column_text} IS NOT NULL'
	qualified := '${table_text}.${unqualified}'
	// A loop with a local, because -autofree does not free a call result in
	// the condition of any().
	params := map[string]Value{}
	for constraint in table.check_constraints {
		if constraint.characteristics.is_deferrable() {
			continue
		}
		condition := constraint.search_condition.pstr(params)
		if condition == unqualified || condition == qualified {
			return true
		}
	}
	return false
}

// columns_view_row returns a row of the COLUMNS view (ISO/IEC 9075-11:2006,
// 6.20, COLUMNS base table) for the column at index i of a table:
//
// - The columns of the query of a view describe the columns of the view
//   (Description, 1.b, see view_table). The views of the INFORMATION_SCHEMA
//   describe themselves.
// - There are no domains (F251) or typed tables (S081), so the domain is NULL
//   and IS_SELF_REFERENCING is NO (Description, 5 and 9).
// - A column is known not nullable if it is NOT NULL, a part of the PRIMARY
//   KEY, or has a CHECK that is exactly "c IS NOT NULL" (Description, 8, see
//   is_known_not_nullable).
// - Description, 10-16 describe the identity columns, and Description, 17 and
//   18 describe the generated columns.
// - IS_UPDATABLE is YES for a column of a base table, or of a view that is
//   simply updatable (see updatable_view). The views of the
//   INFORMATION_SCHEMA are not simply updatable (Description, 19).
//
// All of the columns are accessible, because there are no privileges (#732).
// Thus, the view has all of the columns of the catalog (ISO/IEC 9075-11:2006,
// 5.21, COLUMNS view).
fn columns_view_row(catalog_name string, table Table, i int, column Column, not_nullable bool, generation string) []Value {
	column_name := column.name.sub_entity_name
	mut row := [
		new_varchar_value(catalog_name), // TABLE_CATALOG
		new_varchar_value(table.name.schema_name), // TABLE_SCHEMA
		new_varchar_value(table.name.entity_name), // TABLE_NAME
		new_varchar_value(column_name), // COLUMN_NAME
		new_integer_value(i + 1), // ORDINAL_POSITION
		column_default(column), // COLUMN_DEFAULT
		yes_or_no(!not_nullable), // IS_NULLABLE
	]
	row << data_type_descriptor(catalog_name, column.typ)
	// A local, because -autofree does not free an interpolation that is an
	// argument.
	dtd_identifier := '${i + 1}'
	row << [
		new_null_value(.is_varchar), // DOMAIN_CATALOG
		new_null_value(.is_varchar), // DOMAIN_SCHEMA
		new_null_value(.is_varchar), // DOMAIN_NAME
		new_null_value(.is_varchar), // UDT_CATALOG
		new_null_value(.is_varchar), // UDT_SCHEMA
		new_null_value(.is_varchar), // UDT_NAME
		new_null_value(.is_varchar), // SCOPE_CATALOG
		new_null_value(.is_varchar), // SCOPE_SCHEMA
		new_null_value(.is_varchar), // SCOPE_NAME
		new_null_value(.is_integer), // MAXIMUM_CARDINALITY
		// The DTD_IDENTIFIER is implementation-dependent, but it must identify
		// the data type of the column in the table. Thus, it is the ordinal
		// position (ISO/IEC 9075-11:2006, 6.21, DATA_TYPE_DESCRIPTOR base
		// table, Description, 2).
		new_varchar_value(dtd_identifier), // DTD_IDENTIFIER
		yes_or_no(false), // IS_SELF_REFERENCING
	]
	row << identity_descriptor(column)
	row << [
		new_varchar_value(if column.generated != none { 'ALWAYS' } else { 'NEVER' }), // IS_GENERATED
		generation_expression(generation), // GENERATION_EXPRESSION
		yes_or_no(!table.is_virtual || table.updatable), // IS_UPDATABLE
	]

	return row
}

// generation_text is the text of the generation expression of a column, or
// an empty string for a column that is not a generated column (an expression
// is never empty). It is a copy, because -autofree frees the argument of
// columns_view_row.
fn generation_text(column Column) string {
	generated := column.generated or { return '' }
	return generated.text.clone()
}

// generation_expression returns the GENERATION_EXPRESSION of the COLUMNS view
// from generation_text, which is NULL for a column that is not a generated
// column.
fn generation_expression(text string) Value {
	if text == '' {
		return new_null_value(.is_varchar)
	}

	result_text := escape_definition_strings(text)
	return new_varchar_value(result_text)
}

// identity_descriptor is IS_IDENTITY to IDENTITY_CYCLE of the COLUMNS view,
// which describe the identity column and its sequence.
fn identity_descriptor(column Column) []Value {
	identity := column.identity or {
		return [yes_or_no(false), new_null_value(.is_varchar), new_null_value(.is_varchar),
			new_null_value(.is_varchar), new_null_value(.is_varchar), new_null_value(.is_varchar),
			new_null_value(.is_varchar)]
	}

	return [
		yes_or_no(true), // IS_IDENTITY
		new_varchar_value(if identity.always { 'ALWAYS' } else { 'BY DEFAULT' }), // IDENTITY_GENERATION
		new_varchar_value('${identity.sequence.start_value}'), // IDENTITY_START
		new_varchar_value('${identity.sequence.increment_by}'), // IDENTITY_INCREMENT
		new_varchar_value('${identity.sequence.max_value}'), // IDENTITY_MAXIMUM
		new_varchar_value('${identity.sequence.min_value}'), // IDENTITY_MINIMUM
		yes_or_no(identity.sequence.cycle), // IDENTITY_CYCLE
	]
}

// check_constraints_view_rows returns the rows of the CHECK_CONSTRAINTS view
// (ISO/IEC 9075-11:2006, 6.14, CHECK_CONSTRAINTS base table) for a table. A
// NOT NULL column is the same as a CHECK (column IS NOT NULL) constraint
// (ISO/IEC 9075-2:2023, 11.4, Syntax Rules, 17.a). Thus, the view has it, in
// the order of the columns, before the CHECK constraints in the order of
// their definitions. The views of the INFORMATION_SCHEMA do not have
// constraints. There are no domain constraints (F251) or assertions (F521), so
// these are the only check constraints. The CHECK_CLAUSE is the text of the
// <search condition> (Description, 2.a).
//
// The view has only the constraints of the schemas that the current user
// owns. There are no owners (#732), so it has the constraints of all of the
// schemas of the catalog (ISO/IEC 9075-11:2006, 5.14, CHECK_CONSTRAINTS
// view).
fn check_constraints_view_rows(catalog_name string, table Table) [][]Value {
	if table.is_virtual {
		return [][]Value{}
	}

	mut rows := [][]Value{}
	for column in table.columns {
		if table.has_not_null(column) {
			rows << check_constraints_view_row(catalog_name, table, table.not_null_names[column.name.sub_entity_name],
				'${requote_identifier(column.name.sub_entity_name)} IS NOT NULL')
		}
	}
	for constraint in table.check_constraints {
		rows << check_constraints_view_row(catalog_name, table, constraint.name.entity_name,
			constraint.search_condition.pstr(no_params))
	}

	return rows
}

// table_constraints_view_rows returns the rows of the TABLE_CONSTRAINTS view
// (ISO/IEC 9075-11:2006, 6.47, TABLE_CONSTRAINTS base table) for a table, in
// this order:
//
// - The PRIMARY KEY.
// - Each UNIQUE.
// - Each FOREIGN KEY.
// - The same check constraints as the CHECK_CONSTRAINTS view, in the same
//   order and with the same names.
//
// vsql does not support NOT ENFORCED constraints yet.
//
// A constraint without a name has the default name from constraint_name,
// which is implementation-defined (Description, 1). Description, 2, 4 and 5
// describe the CONSTRAINT_TYPE, IS_DEFERRABLE and INITIALLY_DEFERRED. ENFORCED
// is not in this edition. A later edition added it.
//
// The view has only the constraints of the tables that the current user has a
// privilege (other than SELECT) on. There are no privileges (#732), so it has
// the constraints of all of the tables of the catalog (ISO/IEC 9075-11:2006,
// 5.58, TABLE_CONSTRAINTS view).
fn table_constraints_view_rows(catalog_name string, table Table) [][]Value {
	if table.is_virtual {
		return [][]Value{}
	}

	mut rows := [][]Value{}
	if table.primary_key.len > 0 {
		rows << table_constraints_view_row(catalog_name, table, table.primary_key_name,
			'PRIMARY KEY', table.primary_key_characteristics)
	}
	for constraint in table.unique_constraints {
		rows << table_constraints_view_row(catalog_name, table, constraint.name, 'UNIQUE',
			constraint.characteristics)
	}
	for key in table.foreign_keys {
		rows << table_constraints_view_row(catalog_name, table, key.name, 'FOREIGN KEY',
			key.characteristics)
	}
	for column in table.columns {
		if table.has_not_null(column) {
			rows << table_constraints_view_row(catalog_name, table, table.not_null_names[column.name.sub_entity_name],
				'CHECK', table.deferrable_not_nulls[column.name.sub_entity_name])
		}
	}
	for constraint in table.check_constraints {
		rows << table_constraints_view_row(catalog_name, table, constraint.name.entity_name,
			'CHECK', constraint.characteristics)
	}

	return rows
}

// referential_constraints_view_row is the row of the REFERENTIAL_CONSTRAINTS
// view (ISO/IEC 9075-11:2006, 6.33, REFERENTIAL_CONSTRAINTS base table) for
// the ith FOREIGN KEY of a table, which references the referenced table. The
// unique constraint (Description, 2) is the PRIMARY KEY or UNIQUE of the
// referenced table that has the referenced columns, with its name in the
// TABLE_CONSTRAINTS view. The MATCH_OPTION is NONE for MATCH SIMPLE (or no
// MATCH) (Description, 3). The UPDATE_RULE and DELETE_RULE are NO ACTION when
// the FOREIGN KEY does not specify them (Description, 4 and 5).
//
// The view only has the constraints that are in the TABLE_CONSTRAINTS view,
// which is every one, because there are no privileges (#732) (ISO/IEC
// 9075-11:2006, 5.37, REFERENTIAL_CONSTRAINTS view).
fn referential_constraints_view_row(catalog_name string, table Table, i int, referenced Table) []Value {
	unique_constraint_name, _ := unique_constraint_for(referenced, table.foreign_keys[i].referenced_columns)

	// Locals, because -autofree does not free a call result that is an argument.
	update_action := table.foreign_keys[i].update_action()
	delete_action := table.foreign_keys[i].delete_action()

	return [
		new_varchar_value(catalog_name), // CONSTRAINT_CATALOG
		new_varchar_value(table.name.schema_name), // CONSTRAINT_SCHEMA
		new_varchar_value(table.foreign_keys[i].name), // CONSTRAINT_NAME
		new_varchar_value(catalog_name), // UNIQUE_CONSTRAINT_CATALOG
		new_varchar_value(referenced.name.schema_name), // UNIQUE_CONSTRAINT_SCHEMA
		new_varchar_value(unique_constraint_name), // UNIQUE_CONSTRAINT_NAME
		new_varchar_value(if table.foreign_keys[i].match_type == '' {
			'NONE'
		} else {
			table.foreign_keys[i].match_type
		}), // MATCH_OPTION
		new_varchar_value(update_action), // UPDATE_RULE
		new_varchar_value(delete_action), // DELETE_RULE
	]
}

// unique_constraint_for returns the name and columns of the PRIMARY KEY or
// UNIQUE of a table that has the referenced columns of a FOREIGN KEY (in any
// order).
fn unique_constraint_for(referenced Table, referenced_columns []string) (string, []string) {
	mut columns := referenced_columns.clone()
	columns.sort()
	for constraint in referenced.unique_constraints {
		mut sorted := constraint.columns.clone()
		sorted.sort()
		if sorted == columns {
			// V requires each value of a multi-return to be a copy, not part of a parameter.
			return constraint.name.clone(), constraint.columns.clone()
		}
	}

	return referenced.primary_key_name.clone(), referenced.primary_key.clone()
}

// key_column_usage_view_rows are the rows of the KEY_COLUMN_USAGE view (ISO/IEC
// 9075-11:2006, 6.28, KEY_COLUMN_USAGE base table) for the columns of a PRIMARY
// KEY, UNIQUE or FOREIGN KEY. The positions are the
// POSITION_IN_UNIQUE_CONSTRAINT of each column of a FOREIGN KEY: the position
// of the referenced column in the unique constraint that it references
// (Description, 4.a). The other constraints do not have positions (Description,
// 4.b). The ORDINAL_POSITION is the position of the column in the constraint
// (Description, 3).
//
// The view only has the constraints whose columns the current user has
// privileges on. There are no privileges (#732), so it has every constraint
// (ISO/IEC 9075-11:2006, 5.32, KEY_COLUMN_USAGE view).
fn key_column_usage_view_rows(catalog_name string, table Table, name string, columns []string, positions []int) [][]Value {
	mut rows := [][]Value{}
	for i, column in columns {
		rows << [
			new_varchar_value(catalog_name), // CONSTRAINT_CATALOG
			new_varchar_value(table.name.schema_name), // CONSTRAINT_SCHEMA
			new_varchar_value(name), // CONSTRAINT_NAME
			new_varchar_value(catalog_name), // TABLE_CATALOG
			new_varchar_value(table.name.schema_name), // TABLE_SCHEMA
			new_varchar_value(table.name.entity_name), // TABLE_NAME
			new_varchar_value(column), // COLUMN_NAME
			new_integer_value(i + 1), // ORDINAL_POSITION
			if positions.len > 0 {
				new_integer_value(positions[i])
			} else {
				new_null_value(.is_integer)
			}, // POSITION_IN_UNIQUE_CONSTRAINT
		]
	}

	return rows
}

// table_constraints_view_row is a row of the TABLE_CONSTRAINTS view.
fn table_constraints_view_row(catalog_name string, table Table, name string, constraint_type string, characteristics ConstraintCharacteristics) []Value {
	return [
		new_varchar_value(catalog_name), // CONSTRAINT_CATALOG
		new_varchar_value(table.name.schema_name), // CONSTRAINT_SCHEMA
		new_varchar_value(name), // CONSTRAINT_NAME
		new_varchar_value(catalog_name), // TABLE_CATALOG
		new_varchar_value(table.name.schema_name), // TABLE_SCHEMA
		new_varchar_value(table.name.entity_name), // TABLE_NAME
		new_varchar_value(constraint_type), // CONSTRAINT_TYPE
		yes_or_no(characteristics.is_deferrable()), // IS_DEFERRABLE
		yes_or_no(characteristics.is_initially_deferred()), // INITIALLY_DEFERRED
		new_varchar_value('YES'), // ENFORCED
	]
}

// check_constraints_view_row returns a row of the CHECK_CONSTRAINTS view. A
// CHECK_CLAUSE that is longer than CHARACTER_DATA can hold is NULL (ISO/IEC
// 9075-11:2006, 6.14, CHECK_CONSTRAINTS base table, Description, 2.b).
fn check_constraints_view_row(catalog_name string, table Table, name string, check_clause string) []Value {
	return [
		new_varchar_value(catalog_name), // CONSTRAINT_CATALOG
		new_varchar_value(table.name.schema_name), // CONSTRAINT_SCHEMA
		new_varchar_value(name), // CONSTRAINT_NAME
		if check_clause.runes().len > max_character_length {
			new_null_value(.is_varchar)
		} else {
			new_varchar_value(check_clause)
		}, // CHECK_CLAUSE
	]
}

// column_default returns the text of the DEFAULT of a column as it was
// written, or NULL if the column does not have one. A default that is longer
// than CHARACTER_DATA can hold is "TRUNCATED" (6.20, Description 7).
fn column_default(column Column) Value {
	if column.default_value == none {
		return new_null_value(.is_varchar)
	}
	s := escape_definition_strings(column.default_text)
	if s.runes().len > max_character_length {
		return new_varchar_value('TRUNCATED')
	}

	return new_varchar_value(s)
}

// data_type_descriptor is the values of the COLUMNS view, from DATA_TYPE to
// COLLATION_NAME, that describe a data type (ISO/IEC 9075-11:2006, 6.21,
// DATA_TYPE_DESCRIPTOR base table). Character strings are UTF-8, which can use
// up to 4 bytes for each character. A character string without a collation
// has the default collation of its character set, UCS_BASIC (Description, 4.a
// and 5).
// Description, 6 describes the precision of a numeric type and the
// fractional seconds precision of a datetime type. There are no arrays, row
// types, reference types or user-defined types, so the other values are NULL
// (Description, 4.d, 8, 9, 11 and 13).
fn data_type_descriptor(catalog_name string, t Type) []Value {
	mut data_type := t.typ.str()
	mut character_maximum_length := ?int(none)
	mut character_octet_length := ?int(none)
	mut numeric_precision := ?int(none)
	mut numeric_precision_radix := ?int(none)
	mut numeric_scale := ?int(none)
	mut datetime_precision := ?int(none)
	mut interval_type := ''
	mut interval_precision := ?int(none)
	mut character_set := false

	match t.typ {
		.is_character, .is_varchar {
			// A length in octets is converted to the same number of characters,
			// since a character is at least one octet.
			//
			// ISO/IEC 9075-2:2023, 6.1, <data type>, General Rules, 3
			character_maximum_length = t.size
			character_octet_length = if t.octets { t.size } else { t.size * 4 }
			character_set = true
		}
		.is_smallint, .is_integer, .is_bigint {
			// The precision of SMALLINT, INTEGER and BIGINT is in bits.
			numeric_precision = match t.typ {
				.is_smallint { 16 }
				.is_integer { 32 }
				else { 64 }
			}
			numeric_precision_radix = 2
			numeric_scale = 0
		}
		.is_numeric, .is_decimal {
			numeric_precision = t.numeric_precision()
			numeric_precision_radix = 10
			numeric_scale = t.scale
		}
		.is_real {
			numeric_precision = 24
			numeric_precision_radix = 2
		}
		.is_double_precision {
			// A FLOAT(p) is a DOUBLE PRECISION.
			numeric_precision = max_float_precision
			numeric_precision_radix = 2
		}
		.is_date {
			datetime_precision = 0
		}
		.is_time_without_time_zone, .is_timestamp_without_time_zone {
			data_type = data_type.replace(' WITHOUT TIME ZONE', '')
			datetime_precision = t.size
		}
		.is_time_with_time_zone, .is_timestamp_with_time_zone {
			datetime_precision = t.size
		}
		// A BOOLEAN and a JSON have no length or precision.
		.is_boolean, .is_json {}
		.is_clob {
			// A CHARACTER LARGE OBJECT without a length has the maximum length.
			length := if t.size == 0 { max_large_object_length } else { t.size }
			character_maximum_length = length
			character_octet_length = if t.octets {
				length
			} else if length > max_large_object_length / 4 {
				max_large_object_length
			} else {
				length * 4
			}
			character_set = true
		}
		.is_binary, .is_varbinary, .is_blob {
			// The length of a binary string is in octets (Description, 4.b).
			length := if t.size == 0 { max_large_object_length } else { t.size }
			character_maximum_length = length
			character_octet_length = length
		}
		// The precision of a DECFLOAT is in decimal digits.
		//
		// ISO/IEC 9075-2:2023, 6.1, <data type>, General Rules, 18, 18.a, 18.b and 18.c
		.is_decfloat {
			numeric_precision = t.size
			numeric_precision_radix = 10
		}
		.is_interval_year_month, .is_interval_day_time {
			// The fields of the interval, without their precisions, and the
			// leading field precision (Description, 10). A parameter (or the
			// result) of a function can be an interval with any fields, which
			// has no qualifier (its size is 0), so they are NULL.
			if t.size != 0 {
				q := t.interval_qualifier()
				// Assignments, because -autofree does not free a string that an
				// if expression makes (https://github.com/vlang/v/issues/33536).
				if q.start == q.end {
					interval_type = '${q.start}'
				} else {
					interval_type = '${q.start} TO ${q.end}'
				}
				interval_precision = q.leading_precision
				datetime_precision = q.fractional_precision
			}
		}
	}

	collation_schema, collation_name := t.collation_name()
	character_set_name := type_character_set(t.character_set)

	// A local, because -autofree does not free the locals that are arguments
	// in a returned literal.
	row := [
		new_varchar_value(data_type), // DATA_TYPE
		optional_integer_value(character_maximum_length), // CHARACTER_MAXIMUM_LENGTH
		optional_integer_value(character_octet_length), // CHARACTER_OCTET_LENGTH
		optional_integer_value(numeric_precision), // NUMERIC_PRECISION
		optional_integer_value(numeric_precision_radix), // NUMERIC_PRECISION_RADIX
		optional_integer_value(numeric_scale), // NUMERIC_SCALE
		optional_integer_value(datetime_precision), // DATETIME_PRECISION
		optional_varchar_value(interval_type != '', interval_type), // INTERVAL_TYPE
		optional_integer_value(interval_precision), // INTERVAL_PRECISION
		optional_varchar_value(character_set, catalog_name), // CHARACTER_SET_CATALOG
		optional_varchar_value(character_set, character_set_name.schema), // CHARACTER_SET_SCHEMA
		optional_varchar_value(character_set, character_set_name.name), // CHARACTER_SET_NAME
		optional_varchar_value(character_set, catalog_name), // COLLATION_CATALOG
		optional_varchar_value(character_set, collation_schema), // COLLATION_SCHEMA
		optional_varchar_value(character_set, collation_name), // COLLATION_NAME
	]
	return row
}

fn yes_or_no(b bool) Value {
	return new_varchar_value(if b { 'YES' } else { 'NO' })
}

fn optional_integer_value(x ?int) Value {
	return new_integer_value(x or { return new_null_value(.is_integer) })
}

fn optional_varchar_value(present bool, s string) Value {
	return if present { new_varchar_value(s) } else { new_null_value(.is_varchar) }
}
