module vsql

import time

// ISO/IEC 9075-2:2023, 11.73, <alter sequence generator statement>
//
// This file contains ALTER SEQUENCE.

struct AlterSequenceGeneratorStatement {
	name    Identifier
	options []SequenceGeneratorOption
}

fn (stmt AlterSequenceGeneratorStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	check_sequence_options(stmt.options)!

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := conn.resolve_schema_identifier(stmt.name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	// ISO/IEC 9075-2:2023, 11.73, <alter sequence generator statement>, Syntax Rules, 2
	old_sequence := catalog.storage.sequence(name)!
	sequence := alter_sequence(mut conn, params, old_sequence, stmt.options)!
	catalog.storage.update_sequence(old_sequence, sequence)!

	return new_result_msg('ALTER SEQUENCE 1', elapsed_parse, t.elapsed())
}

fn (stmt AlterSequenceGeneratorStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN ALTER SEQUENCE')
}

// alter_sequence returns the sequence (an external sequence or the sequence of
// an identity column) with the options of an ALTER. NO MINVALUE and NO MAXVALUE
// are the implicit limits for the (new) direction of the sequence, see
// Sequence.min and Sequence.max.
//
// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, Syntax Rules, 5-9
// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, General Rules, 2
fn alter_sequence(mut conn Connection, params map[string]Value, old_sequence Sequence, options []SequenceGeneratorOption) !Sequence {
	mut sequence := old_sequence.copy()
	mut c := Compiler{
		conn:   conn
		params: params
	}
	mut restart_value := ?i64(none)
	mut restart_name := ''
	mut new_min_value := false
	mut new_max_value := false

	for option in options {
		match option {
			SequenceGeneratorStartWithOption, SequenceGeneratorDataTypeOption {
				// Not possible.
			}
			SequenceGeneratorRestartOption {
				// A local, because -autofree does not free a value that is an
				// argument. It is before the if, because -autofree makes C that
				// does not compile when it is in the if
				// (https://github.com/vlang/v/issues/34359).
				given := option.restart_value or { Value{} }
				if option.restart_value != none {
					restart_value = sequence_option_value(mut c, mut conn, given)!
					restart_name = 'RESTART WITH'
				} else {
					restart_value = sequence.start_value
					restart_name = 'START WITH'
				}
			}
			SequenceGeneratorIncrementByOption {
				sequence.increment_by = sequence_option_value(mut c, mut conn, option.increment_by)!
			}
			SequenceGeneratorMinvalueOption {
				if option.min_value != none {
					sequence.min_value = sequence_option_value(mut c, mut conn, option.min_value or { Value{} })!
					sequence.has_min_value = true
				} else {
					sequence.has_min_value = false
				}
				new_min_value = true
			}
			SequenceGeneratorMaxvalueOption {
				if option.max_value != none {
					sequence.max_value = sequence_option_value(mut c, mut conn, option.max_value or { Value{} })!
					sequence.has_max_value = true
				} else {
					sequence.has_max_value = false
				}
				new_max_value = true
			}
			SequenceGeneratorCycleOption {
				sequence.cycle = option.cycle
			}
		}
	}

	// A limit that the ALTER does not change stays the same, also when it was
	// implicit and INCREMENT BY changes the direction of the sequence.
	//
	// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, Syntax Rules, 6.b and 7.b
	if (old_sequence.increment_by > 0) != (sequence.increment_by > 0) {
		if !new_min_value && !old_sequence.has_min_value {
			sequence.has_min_value = true
			sequence.min_value = old_sequence.min()
		}
		if !new_max_value && !old_sequence.has_max_value {
			sequence.has_max_value = true
			sequence.max_value = old_sequence.max()
		}
	}

	sequence.check_data_type()!

	// Only RESTART changes the current base value. Usually, the current base
	// value is the last value that NEXT VALUE FOR returned, so the next value
	// uses the new INCREMENT BY. But in a new or restarted sequence, NEXT VALUE
	// FOR did not return the current base value yet, so the current base value
	// is the next value. Then vsql must change current_value for the new
	// INCREMENT BY. These calculations wrap around like add_i64 (see
	// Sequence.next).
	//
	// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, Syntax Rules, 9
	// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, General Rules, 2.e
	if v := restart_value {
		sequence.check_in_range(restart_name, v)!
		sequence.current_value = i64(u64(v) - u64(sequence.increment_by))
		sequence.exhausted = false
		sequence.unused = true
	} else {
		mut next_value := i64(0)
		mut has_next := true
		if old_sequence.unused {
			next_value = i64(u64(old_sequence.current_value) + u64(old_sequence.increment_by))
			sequence.current_value = i64(u64(next_value) - u64(sequence.increment_by))
		} else {
			next_value, sequence.exhausted = add_i64(old_sequence.current_value, sequence.increment_by)
			has_next = !sequence.exhausted
		}

		// The next value must be within a new MINVALUE or MAXVALUE. vsql does
		// not check it against limits that do not change. Thus, CYCLE or NO
		// MAXVALUE can make a sequence usable again after it went past its
		// limit.
		//
		// ISO/IEC 9075-2:2023, 9.37, Altering a sequence generator, Syntax Rules, 12
		if has_next && new_min_value && next_value < sequence.min() {
			return sqlstate_42601('MINVALUE (${sequence.min()}) must not be greater than the next value (${next_value})')
		}
		if has_next && new_max_value && next_value > sequence.max() {
			return sqlstate_42601('MAXVALUE (${sequence.max()}) must not be less than the next value (${next_value})')
		}
	}

	return sequence
}

// sequence_option_value is the integer of an option of ALTER SEQUENCE that has
// a value, such as RESTART WITH.
fn sequence_option_value(mut c Compiler, mut conn Connection, value Value) !i64 {
	compiled_expr := value.compile(mut c)!
	// A local, because -autofree does not always free a map literal that
	// is an argument (as_table_elements leaked it).
	empty_params := map[string]Value{}
	return (compiled_expr.eval(mut conn, Row{}, empty_params)!).as_int()
}

// alter_sequence_generator_statement is an
// <alter sequence generator statement>, which is flagged with T176. A RESTART
// without a value is flagged with T177.
fn (mut p Parser) alter_sequence_generator_statement() !Stmt {
	p.expect(token_alter)!
	p.expect(token_sequence)!
	name := p.sequence_generator_name()!
	mut options := []SequenceGeneratorOption{}
	for {
		if p.peek() == token_restart {
			option := p.alter_sequence_generator_restart_option()!
			if option.restart_value == none {
				p.flag('T177')
			}
			options << SequenceGeneratorOption(option)
		} else {
			options << p.basic_sequence_generator_option()!
		}
		if p.peek() !in [token_restart, token_increment, token_maxvalue, token_minvalue, token_cycle,
			token_no] {
			break
		}
	}
	p.flag('T176')

	return Stmt(AlterSequenceGeneratorStatement{
		name:    name
		options: options
	})
}

// alter_sequence_generator_restart_option is an
// <alter sequence generator restart option>.
fn (mut p Parser) alter_sequence_generator_restart_option() !SequenceGeneratorRestartOption {
	p.expect(token_restart)!
	if !p.accept(token_with) {
		return SequenceGeneratorRestartOption{}
	}

	return SequenceGeneratorRestartOption{
		restart_value: p.signed_numeric_literal()!
	}
}
