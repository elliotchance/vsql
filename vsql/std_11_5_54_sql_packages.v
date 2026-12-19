module vsql

// ISO/IEC 9075-11:2006, 5.54, SQL_PACKAGES view
//
// The SQL_PACKAGES view lists the packages of the standard, and whether vsql
// supports them. It is the PACKAGE rows of the SQL_CONFORMANCE base table
// (ISO/IEC 9075-11:2006, 6.43), which exists only as this view, SQL_FEATURES
// and SQL_PARTS.
//
// The packages are the packages of SQL:2003 (Part 1, Subclause 8.4,
// Conformance to SQL packages, Table 3), with their features (8.4.1 to 8.4.7).
// SQL:2023 has no packages, but vsql keeps the view, because Part 11 still has
// it. A package is Core SQL and its features. Thus, vsql supports a package
// only when it supports Core SQL (see is_core_sql_supported) and each feature
// of the package in the compliance tables (see SQL_FEATURES). vsql does not
// support a feature that is not in the tables (such as the features of Part 4,
// SQL/PSM). The COMMENTS tell how many of its features vsql supports.

// SqlPackage is a package of the standard, which is a row of
// INFORMATION_SCHEMA.SQL_PACKAGES.
struct SqlPackage {
	id       string
	name     string
	features []string
}

// The features of "Enhanced object support" are all of the features of "Basic
// object support", and some more (8.4.5).
const sql_packages = [
	SqlPackage{
		id:       'PKG001'
		name:     'Enhanced datetime facilities'
		features: ['F052', 'F411', 'F555']
	},
	SqlPackage{
		id:       'PKG002'
		name:     'Enhanced integrity management'
		features: ['F191', 'F521', 'F701', 'F491', 'F671', 'T201', 'T211', 'T212', 'T191']
	},
	SqlPackage{
		id:       'PKG004'
		name:     'PSM'
		features: ['T322', 'P001', 'P002', 'P003']
	},
	SqlPackage{
		id:       'PKG006'
		name:     'Basic object support'
		features: ['S023', 'S041', 'S051', 'S151', 'T041']
	},
	SqlPackage{
		id:       'PKG007'
		name:     'Enhanced object support'
		features: ['S023', 'S041', 'S051', 'S151', 'T041', 'S024', 'S043', 'S071', 'S081', 'S111',
			'S161', 'S211', 'S231', 'S241']
	},
	SqlPackage{
		id:       'PKG008'
		name:     'Active database'
		features: ['T211']
	},
	SqlPackage{
		id:       'PKG010'
		name:     'OLAP'
		features: ['T431', 'T611']
	},
]

// add_sql_packages_rows adds the rows of the SQL_PACKAGES view to t. No
// conformance test examines vsql, so IS_VERIFIED_BY is NULL.
//
// ISO/IEC 9075-11:2006, 6.43, SQL_CONFORMANCE base table, Description, 1-8
fn add_sql_packages_rows(mut t VirtualTable, features []SqlFeature) {
	// Indexes, loops and locals, because -autofree copies each value of a for
	// loop, does not free the result of filter, and does not free an array
	// literal that is an argument.
	is_core_sql := is_core_sql_supported()
	for i in 0 .. sql_packages.len {
		mut count := 0
		for j in 0 .. sql_packages[i].features.len {
			if is_sql_feature_supported(features, sql_packages[i].features[j]) {
				count++
			}
		}
		total := sql_packages[i].features.len
		comments := '${count} of the ${total} features are supported.'
		row_values := [
			new_varchar_value(sql_packages[i].id), // ID
			new_varchar_value(sql_packages[i].name), // NAME
			yes_or_no(is_core_sql && count == total), // IS_SUPPORTED
			new_null_value(.is_varchar), // IS_VERIFIED_BY
			new_varchar_value(comments), // COMMENTS
		]
		t.next_values(row_values)
	}
}

// is_sql_feature_supported is true when features has the feature with id, and
// it is supported.
fn is_sql_feature_supported(features []SqlFeature, id string) bool {
	for i in 0 .. features.len {
		if features[i].id == id {
			return features[i].is_supported
		}
	}

	return false
}
