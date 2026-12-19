module vsql

// ISO/IEC 9075-11:2006, 5.52, SQL_FEATURES view
//
// The SQL_FEATURES view lists the features and subfeatures of the standard, and
// whether vsql supports them. It is the FEATURE and SUBFEATURE rows of the
// SQL_CONFORMANCE base table (ISO/IEC 9075-11:2006, 6.43), which exists only
// as this view.
//
// There is one source of truth. vsql reads the rows from the tables in the
// docs/sql-compliance-9075-*.rst pages (one for each part of the standard),
// which the build puts into vsql. A ✅ is supported ('YES'), and a ⭕ or ❌ is
// not supported ('NO').
//
// A feature can be in more than one table (for different parts of the
// standard). Then it is supported only if all of the tables support it, and it
// has the name from the first table. There are no packages or parts in the
// view.

// sql_compliance_rst is the compliance page of a part of the standard, or empty
// if the part does not have one. The pages are embedded files, and they become
// strings only when they are read. to_string() returns a copy.
fn sql_compliance_rst(part string) string {
	page := match part {
		'2' { $embed_file('../docs/sql-compliance-9075-2.rst') }
		'3' { $embed_file('../docs/sql-compliance-9075-3.rst') }
		'11' { $embed_file('../docs/sql-compliance-9075-11.rst') }
		else { return '' }
	}
	return page.to_string()
}

// sql_compliance_rsts is every compliance page, one after the other.
fn sql_compliance_rsts() string {
	// Locals, because -autofree does not free a call result that is a part
	// of an expression.
	part2 := sql_compliance_rst('2')
	part3 := sql_compliance_rst('3')
	part11 := sql_compliance_rst('11')
	return '${part2}${part3}${part11}'
}

// SqlFeature is a feature ("E011") or subfeature ("E011-01") from the
// compliance tables.
struct SqlFeature {
	id           string
	name         string
	is_supported bool
}

// parse_sql_features returns the features and subfeatures of the compliance
// tables, ordered by their ID (so a feature is before its subfeatures). Each
// row of a table is a "* - " line with the status and ID, followed by a "- "
// line with the name.
fn parse_sql_features(rst string) []SqlFeature {
	// Locals, loops and no map, because -autofree does not free a temporary
	// value of a chain, or the result of map
	// (https://github.com/vlang/v/issues/33831).
	mut names := map[string]string{}
	mut supported := map[string]bool{}
	lines := rst.split_into_lines()
	for i in 0 .. lines.len {
		trimmed := lines[i].trim_space()
		if !trimmed.starts_with('* - ') || i + 1 >= lines.len {
			continue
		}
		rest := trimmed[4..]
		fields := rest.split(' ')
		if fields.len < 2 || fields[0] !in ['✅', '⭕', '❌'] {
			continue
		}
		id := fields[1].trim('*')
		if !is_sql_feature_id(id) {
			continue
		}
		if id !in names {
			next := lines[i + 1].trim_space()
			name := next.trim_string_left('- ')
			unbolded := name.replace('**', '')
			names[id] = unbolded.replace('``', '')
		}
		supported[id] = fields[0] == '✅' && supported[id] or { true }
	}

	mut ids := names.keys()
	ids.sort()
	mut features := []SqlFeature{cap: ids.len}
	for i in 0 .. ids.len {
		features << SqlFeature{
			id:           ids[i].clone()
			name:         names[ids[i]]
			is_supported: supported[ids[i]]
		}
	}
	return features
}

// is_sql_feature_id is true for a feature (such as E011) or a subfeature (such
// as E011-01).
fn is_sql_feature_id(id string) bool {
	if id.len == 4 && id[0].is_letter() {
		for i in 1 .. id.len {
			if !id[i].is_digit() {
				return false
			}
		}
		return true
	}

	return id.len == 7 && id[4] == `-` && id[0].is_letter()
}

// add_sql_features_rows adds the rows of the SQL_FEATURES view to t. A
// subfeature has the ID and name of its feature, and its own subfeature ID
// ("01") and name. The SUB_FEATURE_ID and SUB_FEATURE_NAME of a feature are
// one space. No conformance test examines vsql, and there are no comments, so
// IS_VERIFIED_BY and COMMENTS are NULL.
//
// ISO/IEC 9075-11:2006, 6.43, SQL_CONFORMANCE base table, Description, 1-8
fn add_sql_features_rows(mut t VirtualTable, features []SqlFeature) {
	// The features are in order of ID, so a feature comes before its
	// subfeatures. Indexes, locals and no map, because -autofree copies each
	// value of a for loop, and does not free an array literal that is an
	// argument.
	mut feature := -1
	for i in 0 .. features.len {
		id := features[i].id
		if id.len == 4 {
			feature = i
		}
		is_subfeature := id.len != 4
		has_feature := feature >= 0 && id.starts_with(features[feature].id)
		feature_id := if is_subfeature { id[..4] } else { id.clone() }
		sub_feature_id := if is_subfeature { id[5..] } else { ' ' }
		row_values := [
			new_varchar_value(feature_id), // FEATURE_ID
			new_varchar_value(if has_feature { features[feature].name } else { '' }), // FEATURE_NAME
			new_varchar_value(sub_feature_id), // SUB_FEATURE_ID
			new_varchar_value(if is_subfeature { features[i].name } else { ' ' }), // SUB_FEATURE_NAME
			yes_or_no(features[i].is_supported), // IS_SUPPORTED
			new_null_value(.is_varchar), // IS_VERIFIED_BY
			new_null_value(.is_varchar), // COMMENTS
		]
		t.next_values(row_values)
	}
}

// register_sql_features_view adds the SQL_FEATURES view to the
// INFORMATION_SCHEMA of a catalog.
fn (mut catalog CatalogConnection) register_sql_features_view() ! {
	cd := information_schema_character_data
	yn := information_schema_yes_or_no
	catalog.add_information_schema_table('CREATE TABLE SQL_FEATURES (
		FEATURE_ID ${cd},
		FEATURE_NAME ${cd} NOT NULL,
		SUB_FEATURE_ID ${cd},
		SUB_FEATURE_NAME ${cd},
		IS_SUPPORTED ${yn} NOT NULL,
		IS_VERIFIED_BY ${cd},
		COMMENTS ${cd}
	)',
		fn (mut t VirtualTable) ! {
			// Locals, because -autofree does not free a call result that is
			// an argument.
			rsts := sql_compliance_rsts()
			features := parse_sql_features(rsts)
			add_sql_features_rows(mut t, features)
			t.done()
		})!
}
