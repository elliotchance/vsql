module vsql

// ISO/IEC 9075-11:2006, 5.55, SQL_PARTS view
//
// The SQL_PARTS view lists the parts of the standard, and whether vsql supports
// them. It is the PART rows of the SQL_CONFORMANCE base table (ISO/IEC
// 9075-11:2006, 6.43), which exists only as this view, SQL_FEATURES and
// SQL_PACKAGES.
//
// The parts are the parts in ISO/IEC 9075-1:2023, 5.2 to 5.12, with their
// names. To support a part, vsql must support all of its mandatory features
// (ISO/IEC 9075-1:2023, 9.3, Conformance to parts). Thus, vsql supports a part
// that has a docs/sql-compliance-9075-*.rst page when the page says that vsql
// supports all of its mandatory features. The COMMENTS have the count of
// them. vsql does not support a part without a page, and that part
// has no comments.

// SqlPart is a part of the standard, which is a row of
// INFORMATION_SCHEMA.SQL_PARTS.
struct SqlPart {
	id   string
	name string
	// rst is the docs/sql-compliance-9075-*.rst page of the part, or empty if
	// it does not have one.
	rst string
}

// sql_parts returns the parts of the standard.
fn sql_parts() []SqlPart {
	foundation := $embed_file('../docs/sql-compliance-9075-2.rst')
	cli := $embed_file('../docs/sql-compliance-9075-3.rst')
	schemata := $embed_file('../docs/sql-compliance-9075-11.rst')

	return [
		SqlPart{'1', 'Framework (SQL/Framework)', ''},
		SqlPart{'2', 'Foundation (SQL/Foundation)', foundation.to_string()},
		SqlPart{'3', 'Call-Level Interface (SQL/CLI)', cli.to_string()},
		SqlPart{'4', 'Persistent Stored Modules (SQL/PSM)', ''},
		SqlPart{'9', 'Management of External Data (SQL/MED)', ''},
		SqlPart{'10', 'Object Language Bindings (SQL/OLB)', ''},
		SqlPart{'11', 'Information and Definition Schemas (SQL/Schemata)', schemata.to_string()},
		SqlPart{'13', 'SQL Routines and Types Using the Java Programming Language (SQL/JRT)', ''},
		SqlPart{'14', 'XML-Related Specifications (SQL/XML)', ''},
		SqlPart{'15', 'Multidimensional Arrays (SQL/MDA)', ''},
		SqlPart{'16', 'Property Graph Queries (SQL/PGQ)', ''},
	]
}

// mandatory_features_supported returns the number of mandatory features that a
// compliance page says vsql supports, and the number of mandatory features. It
// counts the rows of the table in the "Mandatory Features" section. The docs
// count them in the same way (see docs/compliance_counts.py).
fn mandatory_features_supported(rst string) (int, int) {
	// The section ends at the underline of the next heading. The name of that
	// heading is not a row, so it does not change the count.
	heading := 'Mandatory Features\n------------------\n'
	features := parse_sql_features(rst.replace('\r\n', '\n').all_after(heading).all_before('\n---'))

	return features.filter(it.is_supported).len, features.len
}

// all_mandatory_features_supported is true if a compliance page says that all
// of its mandatory features are supported.
fn all_mandatory_features_supported(rst string) bool {
	supported, total := mandatory_features_supported(rst)

	return supported == total
}

// is_core_sql_supported is true if all of the mandatory features of Part 2 and
// Part 11 are supported, which are Core SQL (ISO/IEC 9075-1:2023, 9.2,
// Minimum conformance).
fn is_core_sql_supported() bool {
	return sql_parts().filter(it.id in ['2', '11']).all(all_mandatory_features_supported(it.rst))
}

// sql_parts_view_row returns a row of the SQL_PARTS view. No conformance test
// examines vsql, so IS_VERIFIED_BY is NULL.
//
// ISO/IEC 9075-11:2006, 6.43, SQL_CONFORMANCE base table, Description, 1-8
fn sql_parts_view_row(part SqlPart) []Value {
	mut is_supported := false
	mut comments := new_null_value(.is_varchar)
	if part.rst != '' {
		supported, total := mandatory_features_supported(part.rst)
		is_supported = all_mandatory_features_supported(part.rst)
		comments = new_varchar_value('${supported} of the ${total} mandatory features are supported.')
	}

	return [
		new_varchar_value(part.id), // PART
		new_varchar_value(part.name), // NAME
		yes_or_no(is_supported), // IS_SUPPORTED
		new_null_value(.is_varchar), // IS_VERIFIED_BY
		comments, // COMMENTS
	]
}
