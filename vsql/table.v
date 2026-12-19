// table.v contains the definition of a table: its columns and constraints, and
// how vsql stores the definition in the file.
//
// ISO/IEC 9075-1:2023, 4.5, Tables

module vsql

// A Column is a column of a Table, or a column of a Result.
struct Column implements IClone {
pub:
	// name is the full name of the column, with its table. For only the name
	// of the column, use name.sub_entity_name.
	name Identifier
	// typ is the type of the column, with its size or precision.
	typ Type
pub mut:
	// not_null is true if the column has ``NOT NULL``. For a column of a
	// Result, it is true when the value of the column cannot be NULL. vsql
	// knows this only for a column reference that is NOT NULL. The column must
	// also not be on the side of an outer join that can have NULLs.
	not_null bool
pub:
	// default_value is the ``DEFAULT`` of the column, if there is one. A column
	// without a default has a default of ``NULL``.
	default_value ?&DefaultOption
	// default_text is the text of the <default option> of default_value. The
	// file has this text (see Table.bytes), and the COLUMN_DEFAULT of the
	// INFORMATION_SCHEMA.COLUMNS view shows it.
	//
	// ISO/IEC 9075-11:2006, 6.20, COLUMNS base table, Description, 7.c
	default_text string
	// identity is set when the column is the identity column of the table (see
	// Table.identity_column). It is a value, so that each copy of the column
	// owns and frees its own copy. The pointer that it was never got freed.
	identity ?IdentityColumn
	// generated is set when the column is a generated column, whose value is
	// always the result of its generation expression.
	generated ?&GenerationClause
	// unnamed is true when the column of a result has an
	// implementation-dependent name (such as COL1), because the query did not
	// give it a name. Examples are an expression without an AS clause, and a
	// column of VALUES.
	unnamed bool
	// from_aggregate is true when the column of a result comes from an
	// expression that has an aggregate function of that query, such as
	// "COUNT(*) AS c". Only the SQL Flagger uses it.
	from_aggregate bool
	// recursive is true for a column of the working table of a RecursiveQuery.
	// It is also true for a column of a result that comes from such a column
	// (it is recursively derived). See create_recursive_union_plan.
	//
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 19.b.ii.2.A
	recursive bool
	// features are the features that a reference to the column needs, other
	// than the features of its table. An example is T111 for
	// INFORMATION_SCHEMA.COLUMNS.IS_UPDATABLE (see information_schema_features).
	// Only the SQL Flagger uses them.
	features []string
	// key_type is 1 for a column of a result that is a member of the primary
	// key of the result. It is 2 for a member of its preferred candidate key,
	// when the result has no primary key. If not, it is 0 (zero). vsql knows
	// these only for a query of one table that is not grouped. They are the
	// KEY_TYPE and KEY_MEMBER of a descriptor of the result.
	key_type int
}

// is_generated_always is true if a statement cannot set the column to a value
// other than DEFAULT. This is true for a generated column, and for an identity
// column that is GENERATED ALWAYS.
//
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 11.b.ii and 13.d
// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, Syntax Rules, 5
fn (c Column) is_generated_always() bool {
	if identity := c.identity {
		return identity.always
	}

	return c.generated != none
}

// str returns the column definition like::
//
//   "foo" INT
//   BAR DOUBLE PRECISION NOT NULL
//
// The result does not have the DEFAULT, because only the table definition has
// it (see ``Table.bytes``).
pub fn (c Column) str() string {
	// A column with the same name as a different column in a result has a
	// custom_id (see new_expr_operation). The custom_id is not part of its
	// name.
	name := if c.name.custom_id != '' && c.name.sub_entity_name != '' {
		c.name.column_str()
	} else {
		c.name.str()
	}
	mut f := '${name} ${c.typ}'
	if c.not_null {
		f += ' NOT NULL'
	}

	return f
}

type Columns = []Column

// types are the types of the columns. It is a loop, because -autofree does not
// free the result of map (https://github.com/vlang/v/issues/33831).
fn (c Columns) types() []Type {
	mut types := []Type{cap: c.len}
	for i in 0 .. c.len {
		types << c[i].typ
	}
	return types
}

fn (c Columns) str() string {
	mut s := []string{}
	for col in c {
		s << col.str()
	}

	return s.join(', ')
}

// A Table is the definition of a table, see CatalogConnection.schema_tables.
pub struct Table implements IClone {
mut:
	// The tid is the transaction ID that created this table.
	tid u64
	// The id is unique for each table in the file, and vsql never uses it
	// again. The key of each row starts with it (see row_key_prefix).
	id u64
	// The CHECK constraints of the table, in the order they were defined. A
	// CHECK on a column is the same as a CHECK on the table.
	check_constraints []CheckConstraintDefinition
	// The UNIQUE constraints of the table (other than the PRIMARY KEY), in the
	// order they were defined. A UNIQUE on a column is the same as a UNIQUE on
	// the table.
	unique_constraints []UniqueConstraint
	// The name of the PRIMARY KEY, if there is one.
	primary_key_name string
	// The <constraint characteristics> of a DEFERRABLE PRIMARY KEY (see
	// key_columns). They are empty for all other PRIMARY KEYs.
	primary_key_characteristics ConstraintCharacteristics
	// The names of the NOT NULL constraints, keyed by the column name.
	not_null_names map[string]string
	// The <constraint characteristics> of each DEFERRABLE NOT NULL, by the
	// column name. Column.not_null is false for its column (if the column is
	// not in the PRIMARY KEY). Thus vsql stores the column, and gives it a type,
	// like a column that can be NULL. vsql checks the constraint like a CHECK
	// (see CheckConstraints.verify).
	deferrable_not_nulls map[string]ConstraintCharacteristics
	// The FOREIGN KEY constraints of the table, in the order they were defined.
	// A REFERENCES on a column is the same as a FOREIGN KEY on the table.
	foreign_keys []ForeignKey
	// updatable is true for a view (see view_table) that a statement can
	// change (see updatable_view).
	updatable bool
pub mut:
	// name is the name of the table, with the schema.
	name Identifier
	// columns are the columns of the table, in order.
	columns Columns
	// primary_key are the names of the columns of the PRIMARY KEY, in order, or
	// empty if the table does not have one.
	primary_key []string
	// is_virtual is true for a virtual table (such as the views of the
	// INFORMATION_SCHEMA), which is not stored in the file.
	is_virtual bool
}

// column_names returns the names of the columns, in order.
pub fn (t Table) column_names() []string {
	// An index, because -autofree copies each value of a for loop.
	mut names := []string{cap: t.columns.len}
	for i in 0 .. t.columns.len {
		names << t.columns[i].name.sub_entity_name
	}

	return names
}

// identity_column returns the identity column of the table, if it has one. A
// table can have at most one (ISO/IEC 9075-2:2023, 11.3, Syntax Rules, 15).
fn (t Table) identity_column() ?Column {
	for col in t.columns {
		if _ := col.identity {
			return col
		}
	}

	return none
}

// has_identity_column reports whether a column is an identity column. It takes
// the columns, and not a Table, so that a function that builds the columns
// does not have to make a Table to call it.
fn has_identity_column(columns []Column) bool {
	for i in 0 .. columns.len {
		if _ := columns[i].identity {
			return true
		}
	}
	return false
}

// column_ref is column, but it returns a reference to the column of the
// table, and not a copy.
fn (t &Table) column_ref(name string) !&Column {
	for i in 0 .. t.columns.len {
		if name == t.columns[i].name.sub_entity_name {
			return unsafe { &t.columns[i] }
		}
	}

	return sqlstate_42703(t.name, name) // column does not exist
}

// has_column is true if the table has a column with the name.
fn (t Table) has_column(name string) bool {
	for i in 0 .. t.columns.len {
		if name == t.columns[i].name.sub_entity_name {
			return true
		}
	}

	return false
}

// find_column finds a column by name. It is for a check, where the error of
// column would not be used, because -autofree does not free an error
// (https://github.com/vlang/v/issues/33843).
fn (t Table) find_column(name string) ?Column {
	// The columns are looked at by index so that only the one returned is
	// copied.
	for i in 0 .. t.columns.len {
		if name == t.columns[i].name.sub_entity_name {
			return t.columns[i]
		}
	}

	return none
}

// column finds a column by name, or returns an error 42703.
pub fn (t Table) column(name string) !Column {
	// The columns are looked at by index so that only the one returned is
	// copied.
	for i in 0 .. t.columns.len {
		if name == t.columns[i].name.sub_entity_name {
			return t.columns[i]
		}
	}

	return sqlstate_42703(t.name, name) // column does not exist
}

// bytes is how the table is stored in the file: its CREATE TABLE statement,
// with each column on its own line, like:
//
//   CREATE TABLE "PUBLIC"."FOO" (
//     "ID" INTEGER NOT NULL,
//     "BAR" CHARACTER VARYING(10) DEFAULT 'baz',
//     PRIMARY KEY ("ID"),
//     UNIQUE ("BAR"),
//     FOREIGN KEY ("BAR") REFERENCES "PUBLIC"."BAZ" ("NAME"),
//     CONSTRAINT "POSITIVE_ID" CHECK ("ID" > 0)
//   )
//
// A constraint has a CONSTRAINT clause only when its name is not the default
// name (see constraint_name_definition).
fn (t Table) bytes() []u8 {
	// Locals and indexes, because -autofree does not free a call result that
	// is an argument or a part of a chain, and copies each value of a for loop.
	mut elements := []string{}
	for i in 0 .. t.columns.len {
		col := t.columns[i]
		name := delimit_identifier(col.name.sub_entity_name)
		typ := col.typ.str()
		// The element grows with "x = '${x}y'", and not "x += 'y'", because
		// -autofree does not free the old string of +=
		// (https://github.com/vlang/v/issues/33541). The parts are locals,
		// because -autofree does not free a str() in an interpolation.
		mut element := '${name} ${typ}'
		if col.default_value != none {
			default_text := escape_definition_strings(col.default_text)
			element = '${element} DEFAULT ${default_text}'
		}
		if identity := col.identity {
			identity_text := identity.str()
			element = '${element} ${identity_text}'
		}
		if generated := col.generated {
			generated_text := (*generated).str()
			element = '${element} ${generated_text}'
		}
		if t.has_not_null(col) {
			default_name := constraint_name(t, 'NOT_NULL', i)
			not_null_name := t.not_null_names[col.name.sub_entity_name]
			definition := constraint_name_definition(not_null_name, default_name)
			characteristics := t.deferrable_not_nulls[col.name.sub_entity_name]
			characteristics_text := characteristics.str()
			element = '${element} ${definition}NOT NULL${characteristics_text}'
		}
		elements << '  ${element}'
	}

	if t.primary_key.len > 0 {
		default_name := constraint_name(t, 'PRIMARY_KEY', 0)
		definition := constraint_name_definition(t.primary_key_name, default_name)
		mut key_columns := []string{cap: t.primary_key.len}
		for i in 0 .. t.primary_key.len {
			key_column := delimit_identifier(t.primary_key[i])
			key_columns << key_column
		}
		joined := key_columns.join(', ')
		characteristics := t.primary_key_characteristics.str()
		elements << '  ${definition}PRIMARY KEY (${joined})${characteristics}'
	}

	for i in 0 .. t.unique_constraints.len {
		default_name := constraint_name(t, 'UNIQUE', i)
		definition := constraint_name_definition(t.unique_constraints[i].name, default_name)
		constraint := t.unique_constraints[i].str()
		elements << '  ${definition}${constraint}'
	}

	for i in 0 .. t.foreign_keys.len {
		default_name := constraint_name(t, 'FOREIGN_KEY', i)
		definition := constraint_name_definition(t.foreign_keys[i].name, default_name)
		constraint := t.foreign_keys[i].str()
		elements << '  ${definition}${constraint}'
	}

	for i in 0 .. t.check_constraints.len {
		default_name := constraint_name(t, 'CHECK', i)
		definition := constraint_name_definition(t.check_constraints[i].name.entity_name,
			default_name)
		elements << '  ${definition}${t.check_constraints[i]}'
	}

	name := t.name.storage_sql()
	joined := elements.join(',\n')
	sql := 'CREATE TABLE ${name} (\n${joined}\n)'
	return sql.bytes()
}

// constraint_name_definition is the CONSTRAINT clause (and a space) of a
// constraint in the file. It is empty when the name is default_name, which is
// the name that a constraint without a name gets when vsql reads it. Thus older
// versions of vsql can still read a table that does not need names.
fn constraint_name_definition(name string, default_name string) string {
	if name == default_name {
		return ''
	}

	return 'CONSTRAINT ${delimit_identifier(name)} '
}

// elements are the table elements of the definition of the table, with the
// names of its constraints. vsql uses them to define the table again with
// changes (such as for ALTER TABLE ADD COLUMN).
fn (t Table) elements() []TableElement {
	mut elements := []TableElement{}
	for column in t.columns {
		elements << column
		if t.has_not_null(column) {
			elements << NotNullConstraint{
				name:            Identifier{
					entity_name: t.not_null_names[column.name.sub_entity_name]
				}
				column:          column.name.sub_entity_name
				characteristics: t.deferrable_not_nulls[column.name.sub_entity_name]
			}
		}
	}
	if t.primary_key.len > 0 {
		elements << UniqueConstraintDefinition{
			name:            Identifier{
				entity_name: t.primary_key_name
			}
			columns:         t.primary_key.map(Identifier{
				sub_entity_name: it
			})
			is_primary_key:  true
			characteristics: t.primary_key_characteristics
		}
	}
	for constraint in t.unique_constraints {
		elements << UniqueConstraintDefinition{
			name:               Identifier{
				entity_name: constraint.name
			}
			columns:            constraint.columns.map(Identifier{
				sub_entity_name: it
			})
			characteristics:    constraint.characteristics
			nulls_not_distinct: constraint.nulls_not_distinct
		}
	}
	for key in t.foreign_keys {
		elements << ReferentialConstraintDefinition{
			name:               Identifier{
				entity_name: key.name
			}
			columns:            key.columns.map(Identifier{
				sub_entity_name: it
			})
			referenced_table:   key.referenced_table
			referenced_columns: key.referenced_columns.map(Identifier{
				sub_entity_name: it
			})
			match_type:         key.match_type
			update_rule:        key.update_rule
			delete_rule:        key.delete_rule
			characteristics:    key.characteristics
		}
	}
	for constraint in t.check_constraints {
		elements << constraint
	}

	return elements
}

// constraint_identifier is the name of a constraint of the table, which is in
// the schema of the table.
fn (t Table) constraint_identifier(name string) Identifier {
	return Identifier{
		catalog_name: t.name.catalog_name
		schema_name:  t.name.schema_name
		entity_name:  name
	}
}

// constraint_names are the names of all of the constraints of the table: the
// NOT NULL constraints (in the order of the columns), the PRIMARY KEY, and then
// each UNIQUE, FOREIGN KEY and CHECK. A constraint of a new definition that
// does not have a name yet (see name_constraints) has an empty name.
//
// The names are copies, so that -autofree knows that the caller owns the
// names (https://github.com/vlang/v/issues/35119).
fn (t Table) constraint_names() []string {
	mut names := []string{}
	for column in t.columns {
		if t.has_not_null(column) {
			names << t.not_null_names[column.name.sub_entity_name].clone()
		}
	}
	if t.primary_key.len > 0 {
		names << t.primary_key_name.clone()
	}
	for constraint in t.unique_constraints {
		names << constraint.name.clone()
	}
	for key in t.foreign_keys {
		names << key.name.clone()
	}
	for constraint in t.check_constraints {
		names << constraint.name.entity_name.clone()
	}
	return names
}

// name_constraints gives a name to each constraint of a new definition of the
// table that does not have a name. A constraint name must be unique in the
// schema. Thus it is an error if more than one constraint of the table has the
// same name. It is also an error if a name is one of other_names (the names of
// the constraints of the other tables in the schema). This is also the
// assertion of ISO/IEC 9075-11:2006, 6.4, UNIQUE_CONSTRAINT_NAME assertion
// (vsql has no domains or assertions).
//
// A constraint without a name gets an implementation-dependent name, like its
// default name (see constraint_name). The name has the first number that no
// constraint or index (index_names are the names of the indexes in the schema)
// uses. The numbers start at 1 (or at the position of the column for a NOT
// NULL). Thus a constraint can get the name of a constraint that was dropped.
//
// ISO/IEC 9075-2:2023, 11.6, <table constraint definition>, Syntax Rules, 3 and 4
fn (mut t Table) name_constraints(other_names []string, index_names []string) ! {
	mut used := map[string]bool{}
	for name in other_names {
		used[name] = true
	}
	// A local, because -autofree does not free the array of a for loop that
	// is a call result.
	names := t.constraint_names()
	for name in names {
		if name == '' {
			continue
		}
		if name in used {
			return sqlstate_42710('constraint', name)
		}
		used[name] = true
	}

	// A UNIQUE constraint or FOREIGN KEY can get an index with its name (see
	// build_constraint_indexes). Thus a new name is not the name of an index.
	for name in index_names {
		used[name] = true
	}

	t.fill_constraint_names(mut used, true)
}

// default_constraint_names gives the default name to each constraint without a
// name, in a table that vsql read from the file. The file has a name only when
// it is not the default (see Table.bytes). Thus this is always the name that
// the constraint had.
fn (mut t Table) default_constraint_names() {
	mut used := map[string]bool{}
	t.fill_constraint_names(mut used, false)
}

// fill_constraint_names gives a name to each constraint that does not have a
// name. The name is the default name, or if is_new is true, the first name
// that is not used (see name_constraints).
fn (mut t Table) fill_constraint_names(mut used map[string]bool, is_new bool) {
	for i, column in t.columns {
		if t.has_not_null(column) && t.not_null_names[column.name.sub_entity_name] == '' {
			// A local, because -autofree stores a copy of a method result in a
			// map and does not free the result
			// (https://github.com/vlang/v/issues/35053).
			name := t.new_constraint_name(mut used, is_new, 'NOT_NULL', i)
			t.not_null_names[column.name.sub_entity_name] = name
		}
	}
	if t.primary_key.len > 0 && t.primary_key_name == '' {
		t.primary_key_name = t.new_constraint_name(mut used, is_new, 'PRIMARY_KEY', 0)
	}
	// -autofree does not free the element that an assignment through a
	// reference replaces, so the function frees it first. The new element is
	// a copy of the loop copy.
	for i, constraint in t.unique_constraints {
		if constraint.name == '' {
			$if autofree {
				$if !vsql_arena ? {
					drop_unique_constraint(&t.unique_constraints[i])
				}
			}
			t.unique_constraints[i] = UniqueConstraint{
				...constraint
				name: t.new_constraint_name(mut used, is_new, 'UNIQUE', i)
			}
		}
	}
	for i, key in t.foreign_keys {
		if key.name == '' {
			$if autofree {
				$if !vsql_arena ? {
					drop_foreign_key(&t.foreign_keys[i])
				}
			}
			t.foreign_keys[i] = ForeignKey{
				...key
				name: t.new_constraint_name(mut used, is_new, 'FOREIGN_KEY', i)
			}
		}
	}
	for i, constraint in t.check_constraints {
		if constraint.name.entity_name == '' {
			$if autofree {
				$if !vsql_arena ? {
					drop_check_constraint_definition(&t.check_constraints[i])
				}
			}
			t.check_constraints[i] = CheckConstraintDefinition{
				...constraint
				name: Identifier{
					entity_name: t.new_constraint_name(mut used, is_new, 'CHECK', i)
				}
			}
		}
	}
}

// new_constraint_name is the name of the ith constraint of a kind (or the NOT
// NULL of the ith column) that does not have a name. The name is the default
// name, or if is_new is true, the first name that is not used. The numbers
// start at 1 (or at the position of the column for a NOT NULL).
fn (t Table) new_constraint_name(mut used map[string]bool, is_new bool, kind string, i int) string {
	if !is_new {
		return constraint_name(t, kind, i)
	}

	mut n := if kind == 'NOT_NULL' { i } else { 0 }
	// A local, because -autofree does not free a call result in the condition
	// of a loop.
	mut name := constraint_name(t, kind, n)
	for (name in used) {
		n++
		name = constraint_name(t, kind, n)
	}
	used[name] = true

	return name
}

// constraint_name is the default name of a constraint without a name. For
// table T, examples are:
//
// - T_CHECK_1 for the first CHECK.
// - T_UNIQUE_1 for the first UNIQUE.
// - T_FOREIGN_KEY_1 for the first FOREIGN KEY.
// - T_NOT_NULL_2 for the NOT NULL of the second column.
// - T_PRIMARY_KEY for the PRIMARY KEY (or T_PRIMARY_KEY_2 when a different
//   constraint uses T_PRIMARY_KEY, see name_constraints).
//
// The default name of the ith constraint (from 0) has the number i + 1.
fn constraint_name(table Table, kind string, i int) string {
	if kind == 'PRIMARY_KEY' && i == 0 {
		return '${table.name.entity_name}_PRIMARY_KEY'
	}

	return '${table.name.entity_name}_${kind}_${i + 1}'
}

// ConstraintKind is the kind of a constraint of a table.
enum ConstraintKind {
	not_null
	primary_key
	unique
	foreign_key
	check
}

// find_constraint returns the kind of the constraint of the table that has the
// name, and its position. For a NOT NULL, the position is the column. For other
// kinds, it is the position in the list of that kind. If the table does not
// have the constraint, it returns an error. The name can have the schema (and
// catalog) of the table.
fn (t Table) find_constraint(name Identifier) !(ConstraintKind, int) {
	if name.catalog_name in ['', t.name.catalog_name] && name.schema_name in ['', t.name.schema_name] {
		for i, column in t.columns {
			if t.has_not_null(column) && t.not_null_names[column.name.sub_entity_name] == name.entity_name {
				return .not_null, i
			}
		}
		if t.primary_key.len > 0 && t.primary_key_name == name.entity_name {
			return .primary_key, 0
		}
		for i, constraint in t.unique_constraints {
			if constraint.name == name.entity_name {
				return .unique, i
			}
		}
		for i, key in t.foreign_keys {
			if key.name == name.entity_name {
				return .foreign_key, i
			}
		}
		for i, constraint in t.check_constraints {
			if constraint.name.entity_name == name.entity_name {
				return .check, i
			}
		}
	}

	return sqlstate_42704('constraint', '${name} on ${t.name}')
}

// constraint_characteristics are the characteristics of the constraint that
// find_constraint found. A NOT NULL or PRIMARY KEY is never deferrable.
fn (t Table) constraint_characteristics(kind ConstraintKind, i int) ConstraintCharacteristics {
	return match kind {
		.not_null { t.deferrable_not_nulls[t.columns[i].name.sub_entity_name] }
		.primary_key { t.primary_key_characteristics }
		.unique { t.unique_constraints[i].characteristics }
		.foreign_key { t.foreign_keys[i].characteristics }
		.check { t.check_constraints[i].characteristics }
	}
}

// has_not_null is true if the column has a NOT NULL constraint, which can be
// DEFERRABLE (see deferrable_not_nulls).
fn (t Table) has_not_null(column Column) bool {
	return column.not_null || column.name.sub_entity_name in t.deferrable_not_nulls
}

// key_columns are the columns of the keys of the rows (see Row.object_key):
// the PRIMARY KEY, if it is not DEFERRABLE. A DEFERRABLE PRIMARY KEY can have
// duplicates until vsql checks it. Thus vsql stores its rows by row ID, like a
// table without a PRIMARY KEY, and checks it like a UNIQUE (see
// unique_constraints_to_check).
//
// The result is always a new array. If it could be t.primary_key, -autofree
// would not free it.
fn (t Table) key_columns() []string {
	if t.primary_key_characteristics.is_deferrable() {
		return []string{}
	}
	return t.primary_key.map(it.clone())
}

// has_key_columns returns true if key_columns has columns. It does not copy
// them.
fn (t Table) has_key_columns() bool {
	return !t.primary_key_characteristics.is_deferrable() && t.primary_key.len > 0
}

// unique_constraints_to_check are the UNIQUE constraints of the table, after a
// DEFERRABLE PRIMARY KEY (see key_columns), which has an index with its name
// like a UNIQUE (see build_constraint_indexes).
//
// The constraints are copies of the constraints of the table, and the function
// is manualfree, to work around https://github.com/vlang/v/issues/32932
// (-autofree).
fn (t Table) unique_constraints_to_check() []UniqueConstraint {
	// When a DROP COLUMN drops the PRIMARY KEY, the characteristics stay.
	if t.primary_key.len == 0 || !t.primary_key_characteristics.is_deferrable() {
		return t.unique_constraints
	}

	mut constraints := [
		UniqueConstraint{
			name:            t.primary_key_name
			columns:         t.primary_key
			characteristics: t.primary_key_characteristics
			is_primary_key:  true
		},
	]
	constraints << t.unique_constraints.clone()

	return constraints
}

// table_object_key is the key of the definition of a table.
fn table_object_key(table_id u64) []u8 {
	mut key := new_empty_bytes()
	key.write_u8(`T`)
	key.write_u64(table_id)

	return key.bytes()
}

// identity_key is the key of the current value of the sequence of the identity
// column of a table (see Storage.add_identity).
fn identity_key(table_id u64) []u8 {
	mut key := new_empty_bytes()
	key.write_u8(`I`)
	key.write_u64(table_id)

	return key.bytes()
}

// row_key_prefix is the start of the key of every row in a table. The rows of
// a table are in the range from row_key_prefix(id) to row_key_prefix(id + 1).
fn row_key_prefix(table_id u64) []u8 {
	mut key := new_empty_bytes()
	key.write_u8(`R`)
	key.write_u64(table_id)

	return key.bytes()
}

fn new_table_from_bytes(key []u8, data []u8, tid u64, catalog_name string, boxes &AstBoxes) !Table {
	stmt := parse_definition_boxes(data, boxes)!
	if stmt is TableDefinition {
		mut table := stmt.table(Identifier{
			catalog_name: catalog_name
			schema_name:  stmt.table_name.schema_name
			entity_name:  stmt.table_name.entity_name
		}, tid)!
		table.default_constraint_names()

		mut buf := new_bytes(key[1..])
		table.id = buf.read_u64()

		return table
	}

	return sqlstate_xx001('not a table definition: ${data.bytestr()}')
}

// str returns the CREATE TABLE statement, with the semicolon at the end. It is
// the same as the definition that is stored in the file.
pub fn (t Table) str() string {
	// Locals, because -autofree does not free a call result that is the
	// receiver of a call.
	data := t.bytes()
	text := data.bytestr()
	return text + ';'
}

// A TableOperation reads all of the rows of a table, or of a subplan (such as
// a view or a derived table).
struct TableOperation {
	table_name Identifier
	// table_is_subplan is true if the rows come from the subplan of table_name,
	// not from a table in the file.
	table_is_subplan bool
	table            Table
	params           map[string]Value
mut:
	conn &Connection
	// subplan is the plan that the rows come from, when table_is_subplan is
	// true. The operation borrows it from the subplans of its plan.
	subplan &Plan = unsafe { nil }
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

// new_table_operation reads the rows of table, or of subplan if it is not nil.
// The operation gets its own copy of table and params, so that Plan.free can
// free them. It is on the heap, because -autofree copies a TableOperation
// that a function returns by value (when it goes into a PlanOperation), and
// does not free the original.
fn new_table_operation(table_name Identifier, table Table, params map[string]Value, conn &Connection, subplan &Plan) &TableOperation {
	return &TableOperation{
		table_name:       table_name
		table_is_subplan: !isnil(subplan)
		table:            table
		params:           params
		conn:             conn
		subplan:          unsafe { subplan }
	}
}

// copy_table_operation is a copy of o that has its own table and params.
fn copy_table_operation(o TableOperation) &TableOperation {
	return new_table_operation(o.table_name, o.table, o.params, o.conn, o.subplan)
}

fn (o &TableOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o TableOperation) str() string {
	return 'TABLE ${o.table_name} (${o.pretty_columns()})'
}

// pretty_columns are the columns of the operation, with only the column names
// (not the table names), so the EXPLAIN output is shorter.
fn (o TableOperation) pretty_columns() Columns {
	mut cols := []Column{}
	// A local, because -autofree does not free a call result that is the
	// array of a for-in loop.
	columns := o.columns()
	for c in columns {
		cols << Column{
			name:     Identifier{
				sub_entity_name: c.name.sub_entity_name
			}
			typ:      c.typ
			not_null: c.not_null
		}
	}

	return cols
}

fn (o TableOperation) columns() Columns {
	return o.table.result_columns()
}

// result_columns are the columns of the table for a query. not_null is true
// for each column that is known not nullable (for example, because of a CHECK).
// These are not the columns of the descriptor of the table. The not_null of a
// column of the table changes how vsql stores a row, and a CHECK must not
// change that.
//
// ISO/IEC 9075-2:2023, 4.15 (Columns, fields, and attributes)
fn (t Table) result_columns() []Column {
	// The capacity, so that the array never grows (-autofree does not free
	// the buffer that it outgrows).
	mut columns := []Column{cap: t.columns.len}
	for i in 0 .. t.columns.len {
		columns << Column{
			...t.columns[i]
			not_null: is_known_not_nullable(t, t.columns[i])
		}
	}

	return columns
}

// It is manualfree because the rows share keys (see RowData), and -autofree
// frees them when vsql replaces keys.
// subplan_column_key is the key in a row of a table operation of the column
// name of its subplan (see TableOperation.execute).
fn subplan_column_key(names map[string]string, table_name Identifier, name string) string {
	if key := names[name] {
		return key.clone()
	}
	id := table_name.id()
	return '${id}.${name}'
}

@[manualfree]
fn (mut o TableOperation) execute(_ []Row) ![]Row {
	mut rows := []Row{}

	if o.table_is_subplan {
		mut subplan := unsafe { o.subplan }

		// A derived column list can change the names of the columns, such as
		// "(SELECT a FROM t) AS x (b)". A row of a table (such as "t AS x (b)")
		// uses the fully qualified column name, but a subquery possibly does
		// not. Two columns of a subquery can have the same name. Then the key of
		// each column is its id (see new_expr_operation), and vsql uses the
		// column at the same position.
		//
		// A view does not have the columns of its query that were not in the
		// view when it was created (see Correlation.degree). Their key is empty,
		// and vsql removes them.
		mut names := map[string]string{}
		// A defer, so that the map is also freed when the subplan fails.
		defer {
			unsafe { drop_string_map(&names) }
		}
		// The local variable stops -autofree from freeing each column two times
		// (there is no small repro yet).
		mut subplan_columns := subplan.columns()
		defer {
			unsafe { subplan_columns.free() }
		}
		// A pointer to each element, because V copies the element of a
		// for-in loop, and does not free the copy in a manualfree function.
		for i in 0 .. subplan_columns.len {
			column := unsafe { &subplan_columns[i] }
			key := if i < o.table.columns.len { o.table.columns[i].name.id() } else { '' }
			// Each value is a copy, because names owns its values (see
			// drop_string_map).
			names[column.name.id()] = key.clone()
			if column.name.sub_entity_name !in names {
				names[column.name.sub_entity_name] = key.clone()
			}
			unsafe { key.free() }
		}

		// vsql makes the new keys again only when the keys of a row are
		// different from the keys of the row before it. A pointer to each
		// row, because V copies the element of a for-in loop, and does not
		// free the copy in a manualfree function.
		mut subplan_rows := subplan.execute_nested(mut o.stats)!
		// The capacity, so that rows never grows (-autofree does not free the
		// buffer that it outgrows).
		rows = []Row{cap: subplan_rows.len}
		mut from_keys := empty_row_keys
		mut keys := []string{}
		mut new_keys := empty_row_keys
		mut kept := empty_row_keys
		for i_row in 0 .. subplan_rows.len {
			row := unsafe { &subplan_rows[i_row] }
			if keys.len == 0 || !same_keys(row.data.keys, from_keys) {
				from_keys = row.data.keys
				unsafe { keys.free() }
				// A loop and a function, because the function is manualfree,
				// and map copies each key and loses the original.
				keys = []string{cap: row.data.keys.names.len}
				for j in 0 .. row.data.keys.names.len {
					keys << subplan_column_key(names, o.table_name, row.data.keys.names[j])
				}
				new_keys = row_keys(keys)
				kept = empty_row_keys
				for i in 0 .. keys.len {
					if keys[i] != '' {
						kept = kept.with(keys[i])
					}
				}
			}

			// A cursor needs the id, so vsql keeps it (see
			// ExprOperation.execute).
			if subplan_columns.len > o.table.columns.len {
				// The capacity, so that the array never grows (-autofree does
				// not free the buffer that it outgrows).
				mut kept_values := []Value{cap: keys.len}
				for i in 0 .. keys.len {
					if keys[i] != '' {
						kept_values << row.data.values[i].clone()
					}
				}
				rows << Row{row.id.clone(), row.tid, RowData{kept, kept_values}}
				// The row has a copy of the values, and the function is
				// manualfree.
				$if autofree {
					$if !vsql_arena ? {
						drop_values(&kept_values)
					}
				}
			} else {
				rows << Row{row.id.clone(), row.tid, RowData{new_keys, row.data.values.map(it.clone())}}
			}
		}
		// The function is manualfree, so it frees the rows of the subplan, and
		// its own keys and names. Each row has its own copy.
		unsafe {
			subplan_rows.free()
			keys.free()
		}
	} else {
		mut catalog := o.conn.catalogs[o.table_name.catalog_name] or {
			return sqlstate_3d000(o.table_name.catalog_name)
		}
		rows = catalog.storage.read_rows(o.table_name)!
	}

	return rows
}

// drop_values frees the values and the array, but not the value at v. owned
// is a copy that the function owns, so -autofree frees it at the end. The copy
// is in a struct, because -autofree does not free a copy of an array.
fn drop_values(v &[]Value) {
	owned := ValuesBox{unsafe { *v }}
	_ = owned
}

// ValuesBox holds values, so that drop_values can free them.
struct ValuesBox {
	values []Value
}

// drop_rows frees the rows and the array, but not the value at r. owned is a
// copy that the function owns, so -autofree frees it at the end. The copy is
// in a struct, because -autofree does not free a copy of an array.
fn drop_rows(r &[]Row) {
	owned := RowsBox{unsafe { *r }}
	_ = owned
}

// RowsBox holds rows, so that drop_rows can free them.
struct RowsBox {
	rows []Row
}

// drop_row frees the data of the row at r, but not the row. owned is a copy
// that the function owns, so -autofree frees it at the end.
fn drop_row(r &Row) {
	owned := RowBox{unsafe { *r }}
	_ = owned
}

// RowBox holds a row, so that drop_row can free it.
struct RowBox {
	row Row
}
