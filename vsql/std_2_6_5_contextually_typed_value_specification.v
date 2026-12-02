module vsql

// ISO/IEC 9075-2:2023, 6.5, <contextually typed value specification>
//
// This file contains the values that get their data type from where they are,
// such as NULL and DEFAULT.

// ContextuallyTypedValueSpecification is a NULL or DEFAULT that gets its type
// from the column that it is assigned to.
type ContextuallyTypedValueSpecification = DefaultSpecification | NullSpecification

fn (e ContextuallyTypedValueSpecification) compile(mut c Compiler) !CompileResult {
	match e {
		DefaultSpecification, NullSpecification {
			return e.compile(mut c)!
		}
	}
}

// NullSpecification (not NullPredicate) is a NULL without a type. It is an
// expression (not a special value), because it has no type until an expression
// uses it. Also, a special SQLType for it causes many branches in the code that
// must have "this should not be possible" comments and panics.
struct NullSpecification {}

fn (e NullSpecification) pstr(_ map[string]Value) string {
	return 'NULL'
}

fn (e NullSpecification) compile(mut c Compiler) !CompileResult {
	if null_type := c.null_type {
		return CompileResult{
			run:          fn [null_type] (mut conn Connection, data Row, params map[string]Value) !Value {
				return new_null_value(null_type.typ)
			}
			typ:          null_type
			contains_agg: false
		}
	}

	return sqlstate_42601('cannot determine value of untyped NULL')
}

// DefaultSpecification is the DEFAULT key word. It is the default value of its
// column (see Compiler.default_value), or the null value if the column does
// not have a default. An identity column gets the next
// value of its sequence.
//
// ISO/IEC 9075-2:2023, 11.5, <default clause>, General Rules, 3.a, 3.b and 3.e
struct DefaultSpecification {}

fn (e DefaultSpecification) compile(mut c Compiler) !CompileResult {
	if table := c.identity {
		mut catalog := c.conn.catalog_for(table.name)
		start_value := ((table.identity_column() or { Column{} }).identity or { &IdentityColumn{} }).sequence.start_value

		return CompileResult{
			run:          fn [table, mut catalog, start_value] (mut conn Connection, data Row, params map[string]Value) !Value {
				// Like NEXT VALUE FOR, a check of the expression does not use a
				// value of the sequence.
				if conn.dry_run {
					return new_bigint_value(start_value)
				}

				next := catalog.storage.identity_next_value(table)!
				conn.lastval = next

				return new_bigint_value(next)
			}
			typ:          new_type('BIGINT', 0, 0)
			contains_agg: false
		}
	}

	if default_value := c.default_value {
		return default_value.compile(mut c)!
	}

	return NullSpecification{}.compile(mut c)!
}

// identity_of returns the table when the column is its identity column, for
// Compiler.identity.
fn identity_of(table Table, column Column) ?Table {
	if _ := column.identity {
		return table
	}

	return none
}

// is_default_specification is true when the value is DEFAULT. This is the only
// value that a statement can assign to a GENERATED ALWAYS identity column.
fn is_default_specification(e ContextuallyTypedRowValueConstructorElement) bool {
	if e is ContextuallyTypedValueSpecification {
		return e is DefaultSpecification
	}

	return false
}

// contextually_typed_value_specification is a
// <contextually typed value specification>. The caller makes sure that it is
// NULL or DEFAULT.
fn (mut p Parser) contextually_typed_value_specification() ContextuallyTypedValueSpecification {
	p.pos++
	if p.tokens[p.pos - 1].token == token_null {
		return ContextuallyTypedValueSpecification(NullSpecification{})
	}

	return ContextuallyTypedValueSpecification(DefaultSpecification{})
}
