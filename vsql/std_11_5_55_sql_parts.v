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
// supports all of its mandatory features. The COMMENTS have the count from
// that sentence. vsql does not support a part without a page, and that part
// has no comments.

// SqlPart is a part of the standard, which is a row of
// INFORMATION_SCHEMA.SQL_PARTS.
struct SqlPart {
	id   string
	name string
}

// rst returns the docs/sql-compliance-9075-*.rst page of the part, or empty if
// it does not have one.
fn (p SqlPart) rst() string {
	return sql_compliance_rst(p.id)
}

const sql_parts = [
	SqlPart{'1', 'Framework (SQL/Framework)'},
	SqlPart{'2', 'Foundation (SQL/Foundation)'},
	SqlPart{'3', 'Call-Level Interface (SQL/CLI)'},
	SqlPart{'4', 'Persistent Stored Modules (SQL/PSM)'},
	SqlPart{'9', 'Management of External Data (SQL/MED)'},
	SqlPart{'10', 'Object Language Bindings (SQL/OLB)'},
	SqlPart{'11', 'Information and Definition Schemas (SQL/Schemata)'},
	SqlPart{'13', 'SQL Routines and Types Using the Java Programming Language (SQL/JRT)'},
	SqlPart{'14', 'XML-Related Specifications (SQL/XML)'},
	SqlPart{'15', 'Multidimensional Arrays (SQL/MDA)'},
	SqlPart{'16', 'Property Graph Queries (SQL/PGQ)'},
]

// mandatory_features_supported returns the number of mandatory features that a
// compliance page says vsql supports, and the number of mandatory features. It
// reads them from the "vsql supports N of the M mandatory features" sentence.
// It returns 0 and 0 if the page does not have this sentence.
//
// It returns a struct, because -autofree does not free the locals of a
// function that returns more than one value
// (https://github.com/vlang/v/issues/34316).
fn mandatory_features_supported(rst string) MandatoryFeatures {
	// It is the first sentence like this on the page. Locals, because
	// -autofree does not free a call result that is a receiver.
	after := rst.all_after('**vsql supports ')
	words := after.fields()
	supported := if words.len > 0 { words[0].int() } else { 0 }
	total := if words.len > 3 { words[3].int() } else { 0 }

	return MandatoryFeatures{supported, total}
}

// MandatoryFeatures is the number of mandatory features that vsql supports,
// and the number of mandatory features (see mandatory_features_supported).
struct MandatoryFeatures {
	supported int
	total     int
}

// all_mandatory_features_supported is true if a compliance page says that all
// of its mandatory features are supported.
fn all_mandatory_features_supported(rst string) bool {
	counts := mandatory_features_supported(rst)

	return counts.supported == counts.total
}

// is_core_sql_supported is true if all of the mandatory features of Part 2 and
// Part 11 are supported, which are Core SQL (ISO/IEC 9075-1:2023, 9.2,
// Minimum conformance).
fn is_core_sql_supported() bool {
	// A loop and a local, because -autofree does not free the result of filter
	// or a call result that is an argument.
	mut supported := true
	for i in 0 .. sql_parts.len {
		if sql_parts[i].id in ['2', '11'] {
			rst := sql_parts[i].rst()
			supported = supported && all_mandatory_features_supported(rst)
		}
	}

	return supported
}

// sql_parts_view_row returns a row of the SQL_PARTS view. No conformance test
// examines vsql, so IS_VERIFIED_BY is NULL.
//
// ISO/IEC 9075-11:2006, 6.43, SQL_CONFORMANCE base table, Description, 1-8
fn sql_parts_view_row(part SqlPart) []Value {
	mut is_supported := false
	mut comments := new_null_value(.is_varchar)
	rst := part.rst()
	if rst != '' {
		counts := mandatory_features_supported(rst)
		is_supported = all_mandatory_features_supported(rst)
		comments = new_varchar_value('${counts.supported} of the ${counts.total} mandatory features are supported.')
	}

	return [
		new_varchar_value(part.id), // PART
		new_varchar_value(part.name), // NAME
		yes_or_no(is_supported), // IS_SUPPORTED
		new_null_value(.is_varchar), // IS_VERIFIED_BY
		comments, // COMMENTS
	]
}
