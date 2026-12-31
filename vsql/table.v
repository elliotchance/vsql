// table.v contains the definition of a table: its columns and constraints, and
// how vsql stores the definition in the file.
//
// ISO/IEC 9075-1:2023, 4.5, Tables

module vsql

// A Column is a column of a Table, or a column of a Result.
struct Column {
pub:
	// name is the full name of the column, with its table. For only the name
	// of the column, use name.sub_entity_name.
	name Identifier
	// typ is the type of the column, with its size or precision.
	typ Type
	// domain_name is the domain (with its schema) that the definition of the
	// column has as its type, or empty. typ is the type of the domain.
	domain_name Identifier
	// not_null is true if the column has ``NOT NULL``. For a column of a
	// Result, it is true when the value of the column cannot be NULL. vsql
	// knows this only for a column reference that is NOT NULL. The column must
	// also not be on the side of an outer join that can have NULLs.
	not_null bool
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
	// Table.identity_column).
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

fn (c Columns) str() string {
	mut s := []string{}
	for col in c {
		s << col.str()
	}

	return s.join(', ')
}

// A Table is the definition of a table, see CatalogConnection.schema_tables.
pub struct Table {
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
	mut names := []string{}
	for col in t.columns {
		names << col.name.sub_entity_name
	}

	return names
}

// table_without_columns is a table for a value that must not have a column. Each
// column is then an unknown column.
const table_without_columns = &Table{}

// column_index is the position of the column with the name, or -1.
fn (t &Table) column_index(name string) int {
	mut index := -1
	for i, col in t.columns {
		if col.name.sub_entity_name == name {
			index = i
			break
		}
	}

	return index
}

// copy returns a copy of the table with its own lists. Thus, a change to the
// copy does not change t.
fn (t Table) copy() Table {
	return Table{
		...t
		check_constraints:    t.check_constraints.clone()
		unique_constraints:   t.unique_constraints.clone()
		not_null_names:       t.not_null_names.clone()
		deferrable_not_nulls: t.deferrable_not_nulls.clone()
		foreign_keys:         t.foreign_keys.clone()
		columns:              t.columns.clone()
		primary_key:          t.primary_key.clone()
	}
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
	mut elements := []string{}
	for i, col in t.columns {
		typ := if col.domain_name.entity_name == '' {
			col.typ.str()
		} else {
			col.domain_name.storage_sql()
		}
		mut element := '${delimit_identifier(col.name.sub_entity_name)} ${typ}'
		if col.default_value != none {
			element += ' DEFAULT ${escape_definition_strings(col.default_text)}'
		}
		if identity := col.identity {
			element += ' ${identity}'
		}
		if generated := col.generated {
			element += ' ${*generated}'
		}
		if t.has_not_null(col) {
			element += ' ${constraint_name_definition(t.not_null_names[col.name.sub_entity_name], constraint_name(t, 'NOT_NULL', i))}NOT NULL${t.deferrable_not_nulls[col.name.sub_entity_name]}'
		}
		elements << '  ${element}'
	}

	if t.primary_key.len > 0 {
		elements << '  ${constraint_name_definition(t.primary_key_name, constraint_name(t, 'PRIMARY_KEY', 0))}PRIMARY KEY (${t.primary_key.map(delimit_identifier(it)).join(', ')})${t.primary_key_characteristics}'
	}

	for i, constraint in t.unique_constraints {
		elements << '  ${constraint_name_definition(constraint.name, constraint_name(t, 'UNIQUE', i))}${constraint}'
	}

	for i, key in t.foreign_keys {
		elements << '  ${constraint_name_definition(key.name, constraint_name(t, 'FOREIGN_KEY', i))}${key}'
	}

	for i, constraint in t.check_constraints {
		elements << '  ${constraint_name_definition(constraint.name.entity_name, constraint_name(t, 'CHECK', i))}${constraint}'
	}

	return 'CREATE TABLE ${t.name.storage_sql()} (\n${elements.join(',\n')}\n)'.bytes()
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
fn (t Table) constraint_names() []string {
	mut names := []string{}
	for column in t.columns {
		if t.has_not_null(column) {
			names << t.not_null_names[column.name.sub_entity_name]
		}
	}
	if t.primary_key.len > 0 {
		names << t.primary_key_name
	}
	for constraint in t.unique_constraints {
		names << constraint.name
	}
	for key in t.foreign_keys {
		names << key.name
	}
	for constraint in t.check_constraints {
		names << constraint.name.entity_name
	}

	return names
}

// name_constraints gives a name to each constraint of a new definition of the
// table that does not have a name. A constraint name must be unique in the
// schema. Thus it is an error if more than one constraint of the table has the
// same name. It is also an error if a name is one of other_names (the names of
// the constraints of the other tables, and of the domains, in the schema). This is also the
// assertion of ISO/IEC 9075-11:2006, 6.4, UNIQUE_CONSTRAINT_NAME assertion
// (vsql has no assertions).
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
	for name in t.constraint_names() {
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
			name := t.new_constraint_name(mut used, is_new, 'NOT_NULL', i)
			t.not_null_names[column.name.sub_entity_name] = name
		}
	}
	if t.primary_key.len > 0 && t.primary_key_name == '' {
		t.primary_key_name = t.new_constraint_name(mut used, is_new, 'PRIMARY_KEY', 0)
	}
	for i, constraint in t.unique_constraints {
		if constraint.name == '' {
			name := t.new_constraint_name(mut used, is_new, 'UNIQUE', i)
			t.unique_constraints[i] = UniqueConstraint{
				...constraint
				name: name
			}
		}
	}
	for i, key in t.foreign_keys {
		if key.name == '' {
			name := t.new_constraint_name(mut used, is_new, 'FOREIGN_KEY', i)
			t.foreign_keys[i] = ForeignKey{
				...key
				name: name
			}
		}
	}
	for i, constraint in t.check_constraints {
		if constraint.name.entity_name == '' {
			name := t.new_constraint_name(mut used, is_new, 'CHECK', i)
			t.check_constraints[i] = CheckConstraintDefinition{
				...constraint
				name: Identifier{
					entity_name: name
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
	for constraint_name(t, kind, n) in used {
		n++
	}
	name := constraint_name(t, kind, n)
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
fn (t Table) key_columns() []string {
	return if t.primary_key_characteristics.is_deferrable() { []string{} } else { t.primary_key }
}

// unique_constraints_to_check are the UNIQUE constraints of the table, after a
// DEFERRABLE PRIMARY KEY (see key_columns), which has an index with its name
// like a UNIQUE (see build_constraint_indexes).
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
	constraints << t.unique_constraints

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
	return t.bytes().bytestr() + ';'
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
	conn     &Connection
	subplans map[string]&Plan
	// needed tells if vsql reads each column of the table. If it is empty, the
	// plan finds the columns (see Plan.needed_columns). A join sets it for the
	// read of its inner table (see Plan.read_only_needed_join_columns), and the
	// plan sets it for a table that is not streamed (see
	// Plan.read_only_needed_columns).
	needed []bool
	// stats are counted when the step runs, see StepStats.
	stats StepStats
	// reverse is true when vsql reads the rows in the reverse order of the
	// PRIMARY KEY (see use_key_order).
	reverse bool
	// count_only is true when the plan uses only the number of rows (see
	// Plan.count_rows_in_scan). Then vsql counts the rows, and does not make
	// a row for each.
	count_only bool
}

fn (o &TableOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &TableOperation) connection() &Connection {
	return o.conn
}

fn (o TableOperation) str() string {
	return 'TABLE ${o.table_name} (${o.pretty_columns()})'
}

// pretty_columns are the columns of the operation, with only the column names
// (not the table names), so the EXPLAIN output is shorter.
fn (o TableOperation) pretty_columns() Columns {
	mut cols := []Column{}
	for c in o.columns() {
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
	mut columns := []Column{}
	for column in t.columns {
		columns << Column{
			...column
			not_null: is_known_not_nullable(t, column)
		}
	}

	return columns
}

fn (mut o TableOperation) execute(_ []Row) ![]Row {
	mut rows := []Row{}

	if o.table_is_subplan {
		mut subplan := o.subplans[o.table_name.id()] or { &Plan{} }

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
		subplan_columns := subplan.columns()
		for i, column in subplan_columns {
			key := if i < o.table.columns.len { o.table.columns[i].name.id() } else { '' }
			names[column.name.id()] = key
			if column.name.sub_entity_name !in names {
				names[column.name.sub_entity_name] = key
			}
		}

		// vsql makes the new keys again only when the keys of a row are
		// different from the keys of the row before it.
		mut from_keys := RowKeys{}
		mut keys := []string{}
		mut new_keys := RowKeys{}
		for row in subplan.execute_nested(mut o.stats)! {
			if keys.len == 0 || !same_keys(row.data.keys, from_keys) {
				from_keys = row.data.keys
				keys = row.data.keys.names.map(names[it] or { '${o.table_name.id()}.${it}' })
				new_keys = row_keys(keys.filter(it != ''))
			}

			// A cursor needs the id, so vsql keeps it (see
			// ExprOperation.execute).
			if subplan_columns.len > o.table.columns.len {
				mut kept_values := []Value{}
				for i, key in keys {
					if key != '' {
						kept_values << row.data.values[i]
					}
				}
				rows << Row{row.id, row.tid, RowData{new_keys, kept_values}}
			} else {
				rows << Row{row.id, row.tid, RowData{new_keys, row.data.values}}
			}
		}
	} else {
		mut catalog := o.conn.catalogs[o.table_name.catalog_name] or {
			return sqlstate_3d000(o.table_name.catalog_name)
		}
		rows = catalog.storage.read_rows_needed(o.table_name, o.needed, o.reverse)!
	}

	return rows
}
