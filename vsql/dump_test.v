module vsql

// dump_test.v tests Connection.dump with DumpOptions (see "vsql out").

import os
import strings

// dump_with is the statements of a dump, without the lines of the rows and
// columns.
fn dump_with(mut db Connection, options DumpOptions) ![]string {
	mut sb := strings.new_builder(1024)
	db.dump(mut sb, options)!

	return sb.str().split_into_lines().filter(it != '' && !it.starts_with('  ') && !it.starts_with(')')
		&& !it.starts_with('INSERT') && !it.starts_with('SELECT')).map(it.all_before(' (').trim_right(';'))
}

// The expected output of each database was loaded into that database.
fn test_dump_compat() {
	mut db := open(':memory:')!
	for stmt in split_statements(os.read_file('cmd/tests/out-compat/fixture.sql')!) {
		db.query(stmt)!
	}

	for compat, file in {
		DumpCompat.sqlite3:    'sqlite3'
		DumpCompat.mysql:      'mysql'
		DumpCompat.postgresql: 'postgresql'
	} {
		mut sb := strings.new_builder(1024)
		db.dump(mut sb, compat: compat, transaction: true)!
		assert sb.str() == os.read_file('cmd/tests/out-compat/${file}.sql')!

		mut schema := strings.new_builder(1024)
		db.dump(mut schema, compat: compat, schema_only: true)!
		output := schema.str()
		assert output.contains('CREATE TABLE')
		assert !output.contains('INSERT')
		assert !output.contains('RESTART')
		assert !output.contains('setval')
		assert !output.contains('sqlite_sequence')
		assert !output.contains('AUTO_INCREMENT =')

		mut data := strings.new_builder(1024)
		db.dump(mut data, compat: compat, data_only: true)!
		rows := data.str()
		assert rows.contains('INSERT')
		assert !rows.contains('CREATE')
		assert !rows.contains('ADD CONSTRAINT')
	}

	// The rows have the values of a generated column that is not kept, but not
	// of a generated column that is kept.
	mut sb := strings.new_builder(1024)
	db.dump(mut sb, compat: .postgresql, include: ['public.types'])!
	assert sb.str().contains('INSERT INTO "types" ("i", "b", "si", "bi", "r", "d", "c", "c2", "c2_more", "vc", "lv", "de", "n", "dt", "t", "tz", "ts", "tstz", "g2", "cat", "sch") OVERRIDING SYSTEM VALUE VALUES')

	// A foreign key is selected separately from its table, even in SQLite.
	mut only_table := strings.new_builder(1024)
	db.dump(mut only_table, compat: .sqlite3, include: ['foo.child', 'foo.fk2'])!
	output := only_table.str()
	assert output.contains('"fk2"')
	assert !output.contains('"fk1"')

	// An empty schema still needs to be created.
	mut schema := strings.new_builder(1024)
	db.dump(mut schema, compat: .postgresql, include: ['nothing.*'])!
	assert schema.str() == 'CREATE SCHEMA "nothing";\n\n'

	// Other databases do not have distinct types, so a column has the source type.
	db.query('CREATE SCHEMA d CREATE TYPE cents AS SMALLINT CREATE TABLE t (x cents)')!
	db.query('INSERT INTO d.t VALUES (CAST(5 AS SMALLINT))')!
	mut distinct := strings.new_builder(1024)
	db.dump(mut distinct, compat: .postgresql, include: ['d.*'])!
	distinct_sql := distinct.str()
	assert distinct_sql.contains('CREATE TABLE "d"."t" (\n  "x" SMALLINT\n);'), distinct_sql
	assert distinct_sql.contains('INSERT INTO "d"."t" ("x") VALUES (5);'), distinct_sql
	db.query('DROP SCHEMA d CASCADE')!

	// The output leaves out each expression that is possibly not the same.
	columns := ['X', 'y z']
	assert DumpCompat.postgresql.expression_sql('X > 1.5e-3 AND "y z" = \'a\\b\'', columns)? == '"x" > 1.5e-3 AND "y z" = \'a\\b\''
	assert DumpCompat.mysql.expression_sql("X = 'a\\b'", columns)? == '"x" = \'a\\\\b\''
	assert DumpCompat.mysql.expression_sql('X / 2', columns) == none
	assert DumpCompat.mysql.expression_sql('NOPE(X)', columns) == none
	assert DumpCompat.mysql.expression_sql('"other" > 1', columns) == none

	// A line break in a name cannot end a comment early.
	assert compat_comment('a\nb\rc') == '-- a b c'
	// A name that was not delimited becomes lower case, and a delimited name
	// stays the same.
	assert compat_name('FOO') == '"foo"'
	assert compat_name('Foo') == '"Foo"'
	assert compat_name('FOO BAR') == '"FOO BAR"'
	assert compat_name('a"b') == '"a""b"'
}

fn test_dump_data_and_schema_only() {
	mut db := open(':memory:')!
	for stmt in [
		'CREATE SCHEMA foo',
		'CREATE SEQUENCE foo.seq1',
		'SELECT NEXT VALUE FOR foo.seq1 FROM (VALUES 1) AS t',
		'CREATE TABLE foo.parent (id INT NOT NULL PRIMARY KEY)',
		'CREATE TABLE foo.child (pid INT, CONSTRAINT fk1 FOREIGN KEY (pid) REFERENCES foo.parent (id))',
		'INSERT INTO foo.parent (id) VALUES (1)',
		'CREATE TABLE foo.emp (id INT PRIMARY KEY, boss INT REFERENCES foo.emp)',
	] {
		db.query(stmt)!
	}

	mut schema := strings.new_builder(1024)
	db.dump(mut schema, schema_only: true)!
	schema_sql := schema.str()
	assert schema_sql.contains('CREATE SCHEMA "FOO"')
	assert schema_sql.contains('CREATE SEQUENCE "FOO"."SEQ1"')
	assert schema_sql.contains('CREATE TABLE "FOO"."PARENT"')
	assert schema_sql.contains('CONSTRAINT "FK1" FOREIGN KEY')
	// A table that references itself has its FOREIGN KEY in its CREATE TABLE
	// when there are no rows.
	assert schema_sql.contains('  FOREIGN KEY ("BOSS") REFERENCES "FOO"."EMP" ("ID")')
	assert !schema_sql.contains('ALTER TABLE')
	assert !schema_sql.contains('INSERT')
	assert !schema_sql.contains('RESTART')

	mut data := strings.new_builder(1024)
	db.dump(mut data, data_only: true)!
	data_sql := data.str()
	assert data_sql.contains('INSERT INTO "FOO"."PARENT"')
	assert data_sql.contains('ALTER SEQUENCE "FOO"."SEQ1" RESTART WITH 1')
	assert !data_sql.contains('CREATE')
	assert !data_sql.contains('ADD CONSTRAINT')

	// To load the two in that order is the same as to load the full dump.
	mut copy := open(':memory:')!
	for stmt in split_statements(schema_sql) {
		copy.query(stmt)!
	}
	for stmt in split_statements(data_sql) {
		copy.query(stmt)!
	}
	mut whole := strings.new_builder(1024)
	db.dump(mut whole)!
	whole_sql := whole.str()
	assert whole_sql.contains('ALTER TABLE "FOO"."EMP" ADD CONSTRAINT "EMP_FOREIGN_KEY_1"')
	mut copied := strings.new_builder(1024)
	copy.dump(mut copied)!
	assert copied.str() == whole_sql

	mut sb := strings.new_builder(1024)
	db.dump(mut sb, data_only: true, schema_only: true) or {
		assert err.msg() == 'data_only and schema_only cannot be used together'
		return
	}
	assert false
}

fn test_dump_no_schema() {
	mut db := open(':memory:')!
	for stmt in [
		'CREATE SCHEMA foo',
		'CREATE SEQUENCE foo.seq1',
		"SET SCHEMA 'FOO'",
		"CREATE TABLE parent (id INT NOT NULL PRIMARY KEY, x INT CHECK (foo.parent.x > 0), y INT GENERATED ALWAYS AS (foo . parent.x /* it's */ + 1), z VARCHAR(20) DEFAULT 'FOO.PARENT.X')",
		'CREATE TABLE child (pid INT, CONSTRAINT fk1 FOREIGN KEY (pid) REFERENCES foo.parent (id))',
		'INSERT INTO foo.parent (id, x) VALUES (1, 2)',
		"SET SCHEMA 'PUBLIC'",
	] {
		db.query(stmt)!
	}

	for compat in [DumpCompat.vsql, .sqlite3, .mysql, .postgresql] {
		mut sb := strings.new_builder(1024)
		db.dump(mut sb, compat: compat, no_schema: true)!
		output := sb.str()
		assert !output.contains('CREATE SCHEMA')
		assert !output.contains('SET SCHEMA')
		assert !output.contains('FOO"')
		assert !output.contains('foo')
		assert !output.contains(' FOO.PARENT')
		assert !output.contains('(FOO.PARENT')
	}

	mut sb := strings.new_builder(1024)
	db.dump(mut sb, no_schema: true)!
	output := sb.str()
	assert output.contains('CREATE TABLE "PARENT" (')
	assert output.contains('CHECK (PARENT.X > 0)')
	assert output.contains("GENERATED ALWAYS AS (parent.x /* it's */ + 1)")
	assert output.contains("DEFAULT 'FOO.PARENT.X'")

	// You can load it into a schema that has a different name.
	mut copy := open(':memory:')!
	for stmt in split_statements(output) {
		copy.query(stmt)!
	}
	assert copy.query('SELECT y FROM parent')!.rows[0].get_int('Y')! == 3

	db.dump(mut sb, no_schema: true, create_public_schema: true) or {
		assert err.msg() == 'no_schema and create_public_schema cannot be used together'
		return
	}
	assert false
}

fn test_dump_options() {
	mut db := open(':memory:')!
	for stmt in [
		'CREATE SCHEMA foo',
		'CREATE SCHEMA nothing',
		'CREATE SEQUENCE foo.seq1',
		'CREATE TABLE foo.parent (id INT NOT NULL PRIMARY KEY)',
		'CREATE TABLE foo.child (pid INT, CONSTRAINT fk1 FOREIGN KEY (pid) REFERENCES foo.parent (id))',
		'CREATE TABLE baz (x INT)',
	] {
		db.query(stmt)!
	}
	schema_foo := 'CREATE SCHEMA "FOO"'
	schema_nothing := 'CREATE SCHEMA "NOTHING"'
	seq1 := 'CREATE SEQUENCE "FOO"."SEQ1" START WITH 1'
	child := 'CREATE TABLE "FOO"."CHILD"'
	parent := 'CREATE TABLE "FOO"."PARENT"'
	baz := 'CREATE TABLE "PUBLIC"."BAZ"'
	fk1 := 'ALTER TABLE "FOO"."CHILD" ADD CONSTRAINT "FK1" FOREIGN KEY'

	// The parent comes first, so the FOREIGN KEY is part of the CREATE TABLE of
	// the child.
	assert dump_with(mut db)! == [schema_foo, seq1, parent, child, schema_nothing, baz]
	// "*.*" is the same as no include.
	assert dump_with(mut db, include: ['*.*'])! == [schema_foo, seq1, parent, child, schema_nothing,
		baz]
	// Case is ignored, and an object can be any type.
	assert dump_with(mut db, include: ['foo.parent'])! == [schema_foo, parent]
	assert dump_with(mut db, include: ['FOO.SEQ?'])! == [schema_foo, seq1]
	assert dump_with(mut db, include: ['foo.fk*'])! == [schema_foo, fk1]
	assert dump_with(mut db, include: ['public.*', 'foo.child'])! == [schema_foo, child, baz]
	// The FOREIGN KEY is at the end when the table that it references is not in
	// the output.
	assert dump_with(mut db, include: ['foo.child', 'foo.fk1'])! == [schema_foo, child, fk1]
	// exclude removes objects from include, and it does not have to match an
	// object.
	assert dump_with(mut db, include: ['foo.*'], exclude: ['foo.fk1', '*.seq1', 'x.y'])! == [
		schema_foo,
		parent,
		child,
	]
	// A foreign key stays in the output when its table is left out.
	assert dump_with(mut db, exclude: ['foo.parent', 'foo.child', 'public.*'])! == [
		schema_foo,
		seq1,
		schema_nothing,
		fk1,
	]
	// A schema with nothing in it follows the schema of the patterns.
	assert dump_with(mut db, exclude: ['foo.*'])! == [schema_nothing, baz]
	assert dump_with(mut db, exclude: ['nothing.*'])! == [schema_foo, seq1, parent, child, baz]
	assert dump_with(mut db, include: ['nothing.*'])! == [schema_nothing]
	assert dump_with(mut db, exclude: ['*.*'])! == []
	// The output has CREATE SCHEMA PUBLIC only with create_public_schema.
	assert dump_with(mut db, include: ['public.baz'], create_public_schema: true)! == [
		'CREATE SCHEMA "PUBLIC"',
		baz,
	]
	// The transaction is around everything, with or without foreign keys.
	assert dump_with(mut db, transaction: true, include: ['foo.parent'])! == [
		'START TRANSACTION',
		schema_foo,
		parent,
		'COMMIT',
	]
	assert dump_with(mut db, transaction: true, include: ['foo.fk1'])! == [
		'START TRANSACTION',
		schema_foo,
		fk1,
		'COMMIT',
	]

	for options in [
		DumpOptions{
			include: ['foo']
		},
		DumpOptions{
			exclude: ['a.b.c']
		},
		DumpOptions{
			include: ['.x']
		},
		DumpOptions{
			exclude: ['x.']
		},
	] {
		dump_with(mut db, options) or {
			assert err.msg().ends_with('must be in the form schema.name')
			continue
		}
		assert false
	}
	dump_with(mut db, include: ['nope.*']) or {
		assert err.msg() == 'nope.*: does not match anything'
		dump_with(mut db, include: ['information_schema.*']) or {
			assert err.msg() == 'information_schema.*: INFORMATION_SCHEMA cannot be included'
			return
		}
	}
	assert false
}

fn test_dump_domains() {
	mut db := open(':memory:')!
	for stmt in [
		'CREATE DOMAIN pos AS INTEGER DEFAULT 1 CHECK (VALUE > 0)',
		'CREATE TABLE t (x pos, CHECK (x < 9))',
	] {
		db.query(stmt)!
	}

	// If the output does not have the domain, the table keeps the constraints
	// that it got from the domain.
	mut out := strings.new_builder(1024)
	db.dump(mut out, schema_only: true, exclude: ['public.pos'])!
	assert out.str().trim_space() == 'CREATE TABLE "PUBLIC"."T" (
  "X" INTEGER DEFAULT 1,
  CHECK (X > 0),
  CHECK (X < 9)
);'
}

fn test_dump_distinct_types() {
	mut db := open(':memory:')!
	db.query('CREATE SCHEMA a CREATE TYPE euros AS INTEGER CREATE TABLE t (x euros)')!
	db.query('INSERT INTO a.t VALUES (1)')!

	// A pattern selects a type by its name. If the output does not have the type,
	// the column has the source type.
	assert dump_with(mut db, include: ['a.euros'])! == ['CREATE SCHEMA "A"',
		'CREATE TYPE "A"."EUROS" AS INTEGER']
	mut out := strings.new_builder(1024)
	db.dump(mut out, include: ['a.t'])!
	assert out.str().trim_space().split('\n\n')[1..] == [
		'CREATE TABLE "A"."T" (\n  "X" INTEGER\n);',
		'INSERT INTO "A"."T" ("X") VALUES (1);',
	]

	// The output with no_schema has no schema for the type, also in the column.
	mut no_schema := strings.new_builder(1024)
	db.dump(mut no_schema, no_schema: true, schema_only: true, include: ['a.*'])!
	assert no_schema.str().trim_space() == 'CREATE TYPE "EUROS" AS INTEGER;\n\nCREATE TABLE "T" (\n  "X" "EUROS"\n);'

	// The rows do not need the type.
	mut data_only := strings.new_builder(1024)
	db.dump(mut data_only, data_only: true)!
	assert data_only.str().trim_space() == 'INSERT INTO "A"."T" ("X") VALUES (1);'
}

// The output has a cast only if it has the function and the types of the cast.
fn test_dump_casts() {
	mut db := open(':memory:')!
	for stmt in ['CREATE TYPE i AS INTEGER', 'CREATE TYPE j AS INTEGER',
		'CREATE FUNCTION f(x i) RETURNS j CONTAINS SQL DETERMINISTIC RETURN 1',
		'CREATE CAST (i AS j) WITH FUNCTION f'] {
		db.query(stmt)!
	}

	mut out := strings.new_builder(1024)
	db.dump(mut out, DumpOptions{})!
	assert out.str().contains('CREATE CAST ("PUBLIC"."I" AS "PUBLIC"."J") WITH FUNCTION "PUBLIC"."F";')
	for excluded in ['public.f', 'public.i', 'public.j'] {
		out = strings.new_builder(1024)
		db.dump(mut out, exclude: [excluded])!
		assert !out.str().contains('CREATE CAST')
	}
	mut data_only := strings.new_builder(1024)
	db.dump(mut data_only, data_only: true)!
	assert data_only.str().trim_space() == ''

	mut no_schema := strings.new_builder(1024)
	db.dump(mut no_schema, no_schema: true)!
	assert no_schema.str().contains('CREATE CAST ("I" AS "J") WITH FUNCTION "F";')
}

fn test_dump_views() {
	mut db := open(':memory:')!
	for stmt in [
		'CREATE SCHEMA foo',
		'CREATE TABLE foo.parent (id INT NOT NULL PRIMARY KEY)',
		'CREATE TABLE foo.child (pid INT, CONSTRAINT fk1 FOREIGN KEY (pid) REFERENCES foo.parent (id))',
		'INSERT INTO foo.parent (id) VALUES (1)',
		'CREATE VIEW foo.v1 AS SELECT id FROM parent',
		'CREATE VIEW foo.v2 (x) AS SELECT id + 1 FROM v1',
	] {
		db.query(stmt)!
	}
	v1 := 'CREATE VIEW "FOO"."V1"'
	v2 := 'CREATE VIEW "FOO"."V2"'

	// A pattern selects a view by its name, like a table.
	assert dump_with(mut db, include: ['foo.v*'])! == ['CREATE SCHEMA "FOO"', v1, v2]
	assert dump_with(mut db, include: ['foo.*'], exclude: ['foo.v1', 'foo.parent', 'foo.child'])! == [
		'CREATE SCHEMA "FOO"',
		'ALTER TABLE "FOO"."CHILD" ADD CONSTRAINT "FK1" FOREIGN KEY',
		v2,
	]
	// The transaction is around the views too.
	assert dump_with(mut db, transaction: true, include: ['foo.v2'])! == [
		'START TRANSACTION',
		'CREATE SCHEMA "FOO"',
		v2,
		'COMMIT',
	]

	mut schema := strings.new_builder(1024)
	db.dump(mut schema, schema_only: true)!
	assert schema.str().contains('${v2} ("X") AS SELECT id + 1 FROM v1;')

	mut data := strings.new_builder(1024)
	db.dump(mut data, data_only: true)!
	assert !data.str().contains('VIEW')

	// Without the schema, the query is the same, so its names are found in the
	// current schema of whatever loads it.
	mut sb := strings.new_builder(1024)
	db.dump(mut sb, no_schema: true)!
	output := sb.str()
	assert output.contains('CREATE VIEW "V1" ("ID") AS SELECT id FROM parent;')
	mut copy := open(':memory:')!
	for stmt in split_statements(output) {
		copy.query(stmt)!
	}
	assert copy.query('SELECT x FROM v2')!.rows[0].get_int('X')! == 2

	// The query is possibly not correct for another database, so a comment
	// replaces the view.
	for compat, view in {
		DumpCompat.sqlite3:    '"foo_v1"'
		DumpCompat.mysql:      '"foo"."v1"'
		DumpCompat.postgresql: '"foo"."v1"'
	} {
		mut compat_sb := strings.new_builder(1024)
		db.dump(mut compat_sb, compat: compat, transaction: true)!
		assert compat_sb.str().contains('-- The view ${view} is left out: ${v1} ("ID") AS SELECT id FROM parent\n')

		mut views_only := strings.new_builder(1024)
		db.dump(mut views_only, compat: compat, transaction: true, include: ['foo.v1'])!
		assert views_only.str().contains('AS SELECT id FROM parent\n\nCOMMIT;')

		mut compat_data := strings.new_builder(1024)
		db.dump(mut compat_data, compat: compat, data_only: true)!
		assert !compat_data.str().contains('VIEW')
	}
}

// A character string that is not in NFC is not a literal, since a literal is
// normalized. Its INSERT must still give the same value.
fn test_dump_non_nfc() {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (n VARCHAR(100) NOT NULL PRIMARY KEY)')!
	mut insert := db.prepare('INSERT INTO t (n) VALUES (?)')!
	punct := '~!#%&*+-./:;<=>?@^_|'
	e := rune(0xE000).str()
	values := [
		'Fejka' + rune(0x301).str(),
		'Fejk' + rune(0xE1).str(),
		// The mark composes with the vowel before it, but it is a starter.
		rune(0xB47).str() + rune(0xB3E).str(),
		// These are not in NFC on their own.
		rune(0x212B).str(),
		'A' + rune(0x212B).str(),
		'a' + rune(0x340).str(),
		rune(0xF900).str(),
		// U+E000 is in the value, so the sentinel must not be a run of it (a
		// prefix of the value ends with it, see nfc_sentinel).
		punct + e + rune(0x212B).str() + 'x',
		punct + e + e + rune(0x212B).str(),
	]
	for value in values {
		insert.query({
			'?1': new_varchar_value(value)
		})!
	}

	mut sb := strings.new_builder(1024)
	db.dump(mut sb)!
	dump_sql := sb.str()
	assert dump_sql.contains('REPLACE(')
	assert dump_sql.contains('CHR(')

	mut copy := open(':memory:')!
	for stmt in split_statements(dump_sql) {
		copy.query(stmt)!
	}
	rows := copy.query('SELECT n FROM t')!
	mut got := rows.rows.map(it.get_string('N')!)
	mut want := values.clone()
	got.sort()
	want.sort()
	assert got == want
}

fn test_nfc_sentinel() {
	// A private use character when every punctuation character is in s.
	punctuation := '~!#%&*+-./:;<=>?@^_|'
	e := rune(0xE000).str()
	assert nfc_sentinel(punctuation) == e

	// The next private use character when it is in s. It is also the next
	// one at the end of s, because a prefix of s can end with the sentinel.
	assert nfc_sentinel(punctuation + e + 'x') == rune(0xE001).str()
	assert nfc_sentinel(punctuation + e) == rune(0xE001).str()
}
