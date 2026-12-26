module vsql

import time

// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>
// ISO/IEC 9075-1:2023, 4.8.2.3, Transliterations
//
// This file contains CREATE TRANSLATION, and the transliterations of the
// INFORMATION_SCHEMA.

// translation_file_format_version is the file format that a translation needs
// (see Header). An older version would ignore the Translation Object, so DROP
// SCHEMA would leave it behind.
const translation_file_format_version = u16(11)

// builtin_transliterations are the names of the transliterations of the
// INFORMATION_SCHEMA. Every character set has the UCS repertoire and the UTF8
// form of use. Thus, a transliteration can only change the characters of a
// string: their case (LOWERCASE and UPPERCASE, the same as LOWER and UPPER),
// or their Unicode normalization form (NFC). Each one translates UTF8 to UTF8.
const builtin_transliterations = ['LOWERCASE', 'NFC', 'UPPERCASE']

// builtin_transliteration_func is the function of a transliteration of the
// INFORMATION_SCHEMA (see builtin_transliterations).
fn builtin_transliteration_func(name string) Func {
	varchar := Type{
		typ: .is_varchar
	}
	// A copy of name, because the caller frees the result and name.
	return Func{
		name:             name.clone()
		arg_types:        [varchar]
		func:             match name {
			'LOWERCASE' { func_lower }
			'UPPERCASE' { func_upper }
			else { func_nfc }
		}
		return_type:      varchar
		is_deterministic: true
	}
}

// func_nfc is the NFC transliteration. Its result is in Unicode Normalization
// Form C.
fn func_nfc(_ FunctionContext, args []Value) !Value {
	text := normalize_nfc(args[0].string_value())
	return new_varchar_value(text)
}

// A Translation is the descriptor of a transliteration. Its name and character
// sets do not have the catalog, because they are in the catalog of the file.
// The source and target character sets are as Type.character_set has them
// (UTF8 is empty).
//
// The routine of the transliteration is a function of the VSQL schema (that
// create_function registered) with the arg_types, or a transliteration of the
// INFORMATION_SCHEMA (function_schema is INFORMATION_SCHEMA). A translation
// from another one has the routine of the other one.
//
// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>, General Rules, 2, 3, 3.a, 3.b, 3.c and 3.d
struct Translation {
	tid             u64
	name            Identifier
	source          string
	target          string
	function_schema string
	function_name   string
	arg_types       []Type
}

// bytes is how the translation is stored in the file: its CREATE TRANSLATION
// statement, such as:
//
//   CREATE TRANSLATION "PUBLIC"."T" FOR "INFORMATION_SCHEMA".UTF8
//     TO "PUBLIC".LATIN FROM FUNCTION "VSQL"."F"(CHARACTER VARYING(100))
fn (t Translation) bytes() []u8 {
	mut s := 'CREATE TRANSLATION ${delimit_identifier(t.name.schema_name)}.${delimit_identifier(t.name.entity_name)}'
	s += ' FOR ${full_character_set_sql(t.source)} TO ${full_character_set_sql(t.target)} FROM '
	s += t.routine_sql()

	return s.bytes()
}

// routine_sql is the routine of a translation, as CREATE TRANSLATION has it.
fn (t Translation) routine_sql() string {
	name := '${delimit_identifier(t.function_schema)}.${delimit_identifier(t.function_name)}'
	if t.function_schema == information_schema_name {
		return name
	}

	return 'FUNCTION ${name}(${t.arg_types.map(it.str()).join(', ')})'
}

// full_character_set_sql is the name of a character set as Type has it, with
// its schema, such as "INFORMATION_SCHEMA".UTF8.
fn full_character_set_sql(character_set string) string {
	name := type_character_set(character_set)

	return '${delimit_identifier(name.schema)}.${name.name}'
}

fn new_translation_from_bytes(data []u8, tid u64) !Translation {
	stmt := parse_definition(data)! as TransliterationDefinition
	// Copies of the parts of stmt, and not struct updates, because -autofree
	// frees stmt. An if-guard, because -autofree frees the value of
	// "x := y or { ... }".
	mut function_schema := ''
	mut function_name := ''
	mut arg_types := []Type{}
	if routine := stmt.routine {
		function_schema = routine.name.schema_name.clone()
		function_name = routine.name.entity_name.clone()
		if types := routine.arg_types {
			arg_types = types.clone()
		}
	} else if existing := stmt.existing {
		function_schema = information_schema_name
		function_name = existing.entity_name.clone()
	}

	return Translation{
		tid:             tid
		name:            stmt.name.clone()
		source:          stmt.source.clone()
		target:          stmt.target.clone()
		function_schema: function_schema
		function_name:   function_name
		arg_types:       arg_types
	}
}

fn translation_key(name Identifier) []u8 {
	return 'U${name.storage_id()}'.bytes()
}

fn (mut f Storage) create_translation(translation Translation) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := translation_key(translation.name)
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on translation ${translation.name}')
	}

	if f.header.write_version < translation_file_format_version {
		f.header.write_version = translation_file_format_version
	}

	f.btree.add(new_page_object(key, f.transaction_id, 0, translation.bytes()))!
	f.schema_changed()!
}

// translation returns the translation, or an error if there is none (42704).
// name must have its schema.
fn (mut f Storage) translation(name Identifier) !Translation {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := translation_key(name)
	objects := f.read_objects(key, key)!
	if objects.len == 0 {
		return sqlstate_42704('translation', name.str())
	}
	// A reference, because -autofree frees a copy, and objects owns the
	// object.
	object := unsafe { &objects[0] }

	return new_translation_from_bytes(object.value, object.tid)!
}

// translations are all of the translations in the file, ordered by their
// schema and name.
fn (mut f Storage) translations() ![]Translation {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	mut translations := []Translation{}
	for object in f.read_objects('U'.bytes(), 'V'.bytes())! {
		translations << new_translation_from_bytes(object.value, object.tid)!
	}

	return translations
}

fn (mut f Storage) delete_translation(translation Translation) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.btree.expire(translation_key(translation.name), translation.tid, f.transaction_id)!
	f.schema_changed()!
}

// A SpecificRoutineDesignator is a <specific routine designator> of a
// function: SPECIFIC FUNCTION name, or FUNCTION name with optional argument
// types. ROUTINE is the same as FUNCTION, since there are no procedures.
struct SpecificRoutineDesignator {
	specific  bool
	name      Identifier
	arg_types ?[]Type
}

// TransliterationDefinition is a CREATE TRANSLATION. The source and target
// are as Type.character_set has them. The <transliteration source> is the
// name of an existing transliteration, or a routine.
struct TransliterationDefinition {
	name     Identifier
	source   string
	target   string
	existing ?Identifier
	routine  ?SpecificRoutineDesignator
}

fn (stmt TransliterationDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	stmt.create(mut conn)!

	return new_result_msg('CREATE TRANSLATION 1', elapsed_parse, t.elapsed())
}

// create creates the translation. The caller must have the write connection
// open.
fn (stmt TransliterationDefinition) create(mut conn Connection) ! {
	name := conn.resolve_schema_identifier(stmt.name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>, Syntax Rules, 2
	if existing := catalog.storage.translation(name) {
		// A name that is used, because -autofree does not free the value that
		// "if _ :=" discards.
		_ = existing
		return sqlstate_42710('translation', name.str())
	} else {
		drop_error(err)
	}

	// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>, Syntax Rules, 3 and 4
	source := translation_character_set(stmt.source)
	target := translation_character_set(stmt.target)
	mut translation := Translation{
		name:   Identifier{
			schema_name: name.schema_name
			entity_name: name.entity_name
		}
		source: source
		target: target
	}

	if routine := stmt.routine {
		f := conn.designated_function(routine)!

		// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>, Syntax Rules, 6.b
		if !is_transliteration_function(f, source, target) {
			return sqlstate_42601('${routine_designator_sql(f)} must have one character string parameter of character set ${full_character_set_sql(source)}, and return a character string of character set ${full_character_set_sql(target)}')
		}
		// Assignments to the fields, and not a struct update of translation,
		// because the new value would share the fields that the assignment
		// frees.
		unsafe {
			translation.function_schema = vsql_schema_name
			translation.function_name = f.name.clone()
			translation.arg_types = f.arg_types.clone()
		}
	} else if existing_name := stmt.existing {
		// Every character set has the same repertoire and form of use, so
		// the existing transliteration can have any character sets.
		//
		// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>, Syntax Rules, 5.a, 5.b and 5.c
		existing := conn.translation(existing_name)!
		unsafe {
			translation.function_schema = existing.function_schema.clone()
			translation.function_name = existing.function_name.clone()
			translation.arg_types = existing.arg_types.clone()
		}
	}

	// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>, General Rules, 1, 2 and 3
	catalog.storage.create_translation(translation)!
}

// translation_character_set is a character set of a translation, as
// Type.character_set has it. UTF8 is not empty, so that the same character
// set is always the same name. The parser checks that a character set exists
// (see Connection.check_character_sets).
fn translation_character_set(character_set string) string {
	// A local, because -autofree does not free a call result that is a receiver.
	name := type_character_set(character_set)
	return name.type_name()
}

// is_transliteration_function is true if the function has one character
// string parameter of the source character set. It must also return a
// character string of the target character set.
fn is_transliteration_function(f Func, source string, target string) bool {
	if f.arg_types.len != 1 || !f.arg_types[0].typ.is_string() || !f.return_type.typ.is_string() {
		return false
	}

	return translation_character_set(f.arg_types[0].character_set) == source
		&& translation_character_set(f.return_type.character_set) == target
}

// translation returns the transliteration that a name identifies, or an error
// if there is none (42704). One in the INFORMATION_SCHEMA is a built-in
// transliteration (see builtin_transliterations).
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, General Rules, 21
fn (mut conn Connection) translation(identifier Identifier) !Translation {
	name := conn.resolve_catalog_identifier(identifier)!
	if name.schema_name == information_schema_name {
		if name.entity_name in builtin_transliterations {
			return Translation{
				name:            Identifier{
					schema_name: information_schema_name
					entity_name: name.entity_name
				}
				function_schema: information_schema_name
				function_name:   name.entity_name
			}
		}

		return sqlstate_42704('translation', name.str())
	}
	resolved := conn.resolve_schema_identifier(name) or {
		drop_error(err)
		return sqlstate_42704('translation', name.str())
	}

	return conn.catalog_for(resolved).storage.translation(resolved)!
}

// designated_function returns the function of the VSQL schema that a
// <specific routine designator> identifies. Without argument types, there
// must be only one function with the name.
//
// ISO/IEC 9075-2:2023, 10.6, <specific routine designator>, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>, Syntax Rules, 6.a
fn (conn &Connection) designated_function(designator SpecificRoutineDesignator) !Func {
	if designator.name.schema_name !in ['', vsql_schema_name] {
		return sqlstate_42883('function does not exist: ${designator.name}')
	}
	mut found := []Func{}
	for routine in conn.vsql_routines() {
		if designator.specific {
			if routine.specific_name == designator.name.entity_name {
				found << own_value(*routine.func)
			}
		} else if routine.func.name == designator.name.entity_name {
			if arg_types := designator.arg_types {
				function_types := routine.func.arg_types.map(it.str())
				designated_types := arg_types.map(it.str())
				if function_types == designated_types {
					found << own_value(*routine.func)
				}
			} else {
				found << own_value(*routine.func)
			}
		}
	}

	if found.len > 1 {
		return sqlstate_42601('FUNCTION ${designator.name.entity_name} is ambiguous, it needs its argument types')
	}

	if found.len == 0 {
		return sqlstate_42883('function does not exist: ${designator.name}')
	}

	// A copy, because -autofree frees found.
	return own_value(found[0])
}

// routine_designator_sql is the <specific routine designator> of a function,
// such as FUNCTION VSQL.F(CHARACTER VARYING(10)).
fn routine_designator_sql(f Func) string {
	return 'FUNCTION ${vsql_schema_name}.${f.name}(${f.arg_types.map(it.str()).join(', ')})'
}

fn (stmt TransliterationDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE TRANSLATION')
}

// transliteration_definition is a <transliteration definition>, which is
// flagged with F695.
//
// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>, Conformance Rules, 1
fn (mut p Parser) transliteration_definition() !TransliterationDefinition {
	p.expect(token_create)!
	p.expect(token_translation)!
	name := p.transliteration_name(true)!
	p.expect(token_for)!
	source := p.character_set_specification()!.type_name()
	p.expect(token_to)!
	target := p.character_set_specification()!.type_name()
	p.expect(token_from)!

	if p.peek() in [token_specific, token_function, token_routine] {
		return TransliterationDefinition{
			name:    name
			source:  source
			target:  target
			routine: p.specific_routine_designator()!
		}
	}

	return TransliterationDefinition{
		name:     name
		source:   source
		target:   target
		existing: p.transliteration_name(false)!
	}
}

// transliteration_name is a <transliteration name>, which is flagged with
// F695. A name without a schema is in the INFORMATION_SCHEMA, except in a
// CREATE TRANSLATION or DROP TRANSLATION (in_schema is true), where it is in
// the default schema (the schema is empty).
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 13.a and 13.a.ii
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Conformance Rules, 10
fn (mut p Parser) transliteration_name(in_schema bool) !Identifier {
	name := new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!
	p.flag('F695')
	if name.schema_name == '' && !in_schema {
		return name.with_schema_name(information_schema_name)
	}

	return name
}

// specific_routine_designator is a <specific routine designator> of a
// function (see SpecificRoutineDesignator).
fn (mut p Parser) specific_routine_designator() !SpecificRoutineDesignator {
	specific := p.accept(token_specific)
	if !p.accept(token_routine) {
		p.expect(token_function)!
	}
	name := new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!
	if specific || p.peek() != token_operator_left_paren {
		return SpecificRoutineDesignator{
			specific: specific
			name:     name
		}
	}

	p.pos++
	mut arg_types := []Type{}
	if !p.accept(token_operator_right_paren) {
		arg_types << p.data_type()!
		for p.accept(token_operator_comma) {
			arg_types << p.data_type()!
		}
		p.expect(token_operator_right_paren)!
	}

	return SpecificRoutineDesignator{
		name:      name
		arg_types: arg_types
	}
}
