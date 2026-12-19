module vsql

import time

// ISO/IEC 9075-2:2023, 14.5, <fetch statement>
//
// This file contains FETCH, which moves a cursor to a row and reads it.

// FetchStatement is a <fetch statement>. The result is the row. vsql does not
// assign the row to a <fetch target list> (V110-01).
struct FetchStatement {
	name        string
	orientation FetchOrientation
}

// FetchDirection is the <fetch orientation>, which is NEXT if there is no
// <fetch orientation>.
//
// ISO/IEC 9075-2:2023, 14.5, <fetch statement>, Syntax Rules, 2
enum FetchDirection {
	next
	prior
	first
	last
	absolute
	relative
}

// FetchOrientation is a <fetch orientation>. value is the row number of
// ABSOLUTE, or the number of rows to move for RELATIVE.
struct FetchOrientation {
	direction FetchDirection
	value     ?ValueSpecification
}

fn (stmt FetchStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	mut cursor := conn.open_cursor(stmt.name)!

	// Only a FETCH of a SCROLL cursor can use a direction that is not NEXT.
	//
	// ISO/IEC 9075-2:2023, 14.5, <fetch statement>, Syntax Rules, 7
	// ISO/IEC 9075-2:2023, 15.3, Determination of the current row of a cursor, General Rules, 4
	if stmt.orientation.direction != .next && !cursor.scroll {
		return sqlstate_42601('cursor ${stmt.name} is not a SCROLL cursor, so it can only FETCH NEXT')
	}

	j := stmt.orientation.number(mut conn, params)!
	cursor.fetched = true

	// The cursor moves to the row. If there is no row, the cursor moves before
	// the first row or after the last row, and the result is no data. The rows
	// of the result of the cursor do not change while the cursor is open (also
	// a row that a DELETE through the cursor removed). Thus, vsql finds the row
	// by its index.
	//
	// ISO/IEC 9075-2:2023, 14.5, <fetch statement>, General Rules, 3 and 4
	if !cursor.move(stmt.orientation.direction, j) {
		conn.add_warning(sqlstate_02000())

		// A Result, not new_result, because -autofree does not free an array
		// literal that is an argument of a function that copies it into a
		// struct.
		return Result{
			columns:       cursor.columns
			rows:          []Row{}
			elapsed_parse: elapsed_parse
			elapsed_exec:  t.elapsed()
		}
	}

	return Result{
		columns:       cursor.columns
		rows:          [cursor.rows[cursor.position]]
		elapsed_parse: elapsed_parse
		elapsed_exec:  t.elapsed()
	}
}

// number returns the value of ABSOLUTE or RELATIVE, which must be an exact
// numeric with scale 0. It returns 1 for NEXT and FIRST, and -1 for PRIOR and
// LAST.
//
// ISO/IEC 9075-2:2023, 14.5, <fetch statement>, Syntax Rules, 8
// ISO/IEC 9075-2:2023, 15.3, Determination of the current row of a cursor, General Rules, 5
fn (o FetchOrientation) number(mut conn Connection, params map[string]Value) !i64 {
	value := o.value or { return if o.direction in [.next, .first] { 1 } else { -1 } }
	mut c := Compiler{
		conn:   conn
		params: params
	}

	compiled_expr := value.compile(mut c)!
	// Locals, because -autofree does not free a call result that is a
	// receiver, an interpolation or an argument with "!".
	direction := o.direction.str()
	upper := direction.to_upper()
	description := '${upper} value'
	n := compiled_expr.eval(mut conn, Row{}, params)!
	return exact_integer(description, n)
}

// move moves the cursor for a FETCH, and returns true if the cursor is on a
// row. J is the result of FetchOrientation.number.
//
// When the cursor is not on a row, it is between the row at position and the
// row after it (the first row when position is -1). position can also be
// rows.len, which is after the last row.
//
// Tt is the set of rows that the cursor can move to:
//
// - All of the rows, for FIRST, LAST and ABSOLUTE.
// - The rows after the cursor, for NEXT and a positive RELATIVE.
// - The rows before the cursor, for PRIOR and a negative RELATIVE.
// - The current row (if there is one), for RELATIVE 0.
//
// The cursor moves to row K of Tt. K counts from the end when J is negative.
// If there is no such row, the cursor goes after the last row when it moved
// forward (or for LAST). If not, it goes before the first row. RELATIVE 0 does
// not move the cursor.
//
// ISO/IEC 9075-2:2023, 15.3, Determination of the current row of a cursor, General Rules, 6-9
fn (mut cursor Cursor) move(direction FetchDirection, j i64) bool {
	n := i64(cursor.rows.len)
	position := i64(cursor.position)
	// after is the first row after the cursor, and before is the last row before
	// the cursor (each can be outside of the rows).
	after := position + 1
	before := if cursor.on_row {
		position - 1
	} else if position < n {
		position
	} else {
		n - 1
	}

	// first is the index of the first row of Tt, and count is the number of rows
	// in it.
	mut first := i64(0)
	mut count := n
	if direction in [.next, .relative] && j > 0 {
		first = if after < n { after } else { n }
		count = n - first
	} else if direction in [.prior, .relative] && j < 0 {
		count = before + 1
	} else if direction == .relative {
		return cursor.on_row
	}

	// k is the (1-based) row of Tt.
	k := if j < 0 { count + j + 1 } else { j }
	if k > 0 && k <= count {
		cursor.position = int(first + k - 1)
		cursor.on_row = true
		return true
	}

	cursor.on_row = false
	cursor.position = if direction in [.next, .last]
		|| (direction in [.absolute, .relative] && k > count) {
		cursor.rows.len
	} else {
		-1
	}

	return false
}

fn (stmt FetchStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN FETCH')
}

// fetch_statement compiles a <fetch statement> in a module, after FETCH. It
// assigns the values of the next row to the targets, like a
// <select statement: single row>.
fn (mut t ModuleTokens) fetch_statement(p ExternallyInvokedProcedure, cursors []ModuleCursor) !ModuleStatement {
	if t.accept('NEXT') {
		t.expect('FROM')!
	} else {
		t.accept('FROM')
	}
	cursor := t.module_cursor(p, cursors)!
	if cursor.statement != '' {
		return t.dynamic_fetch_statement(p, cursor)
	}
	t.expect('INTO')!
	targets := t.target_list(p, 'INTO')!
	t.end_of_statement(p)!

	// The number of targets must be the degree of the cursor.
	//
	// ISO/IEC 9075-2:2023, 14.5, <fetch statement>, Syntax Rules, 9.b.i
	if cursor.degree >= 0 && cursor.degree != targets.len {
		are := if targets.len == 1 { 'is' } else { 'are' }
		return sqlstate_42601('procedure ${p.name}: cursor ${cursor.name} has ${cursor.degree} ${pluralize(cursor.degree, 'column')}, but there ${are} ${targets.len} ${pluralize(targets.len, 'target')}')
	}

	mut b := BoundParameters{
		sections: ['connection', 'target', 'cursor', 'fetch']
	}
	targets_c, assignments := bind_targets(targets, p, mut b)!
	call := 'vsql_m_fetch(SQLSTATE, ${cursor.index}, ${targets.len}, vsql_m_t)'

	return ModuleStatement{b.sections, b.used, cursor.begin('FETCH', 45) + targets_c +
		assign_targets(call, assignments)}
}

// fetch_statement is a <fetch statement> without INTO (V110-01). Without a
// <fetch orientation>, it is NEXT.
fn (mut p Parser) fetch_statement() !Stmt {
	p.expect(token_fetch)!
	p.flag(vsql_fetch_without_into)
	if p.accept(token_from) {
		return Stmt(FetchStatement{
			name: p.cursor_name()!
		})
	}
	// FROM comes after a <fetch orientation>. If not, the word is the name of
	// the cursor (a <non-reserved word>).
	is_orientation := match p.peek() {
		token_next, token_prior, token_first, token_last { p.peek_at(1) == token_from }
		token_absolute, token_relative { p.peek_at(1) != 0 }
		else { false }
	}
	if !is_orientation {
		return Stmt(FetchStatement{
			name: p.cursor_name()!
		})
	}

	orientation := p.fetch_orientation()!
	p.expect(token_from)!

	return Stmt(FetchStatement{p.cursor_name()!, orientation})
}

// fetch_orientation is a <fetch orientation>. It is flagged with the feature of
// its direction.
fn (mut p Parser) fetch_orientation() !FetchOrientation {
	token := p.peek()
	p.pos++
	match token {
		token_next {
			p.flag('F432')
			return FetchOrientation{}
		}
		token_prior {
			p.flag('F435')
			return FetchOrientation{
				direction: .prior
			}
		}
		token_first {
			p.flag('F433')
			return FetchOrientation{
				direction: .first
			}
		}
		token_last {
			p.flag('F434')
			return FetchOrientation{
				direction: .last
			}
		}
		token_absolute {
			p.flag('F436')
			return FetchOrientation{
				direction: .absolute
				value:     p.simple_value_specification()!
			}
		}
		else {
			p.flag('F437')
			return FetchOrientation{
				direction: .relative
				value:     p.simple_value_specification()!
			}
		}
	}
}
