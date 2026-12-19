module vsql

// ISO/IEC 9075-2:2023, 8.11, <unique predicate>
//
// This file contains UNIQUE, which is true if a subquery has no duplicate rows.

// UniquePredicate is "UNIQUE (SELECT ...)". It is never UNKNOWN.
struct UniquePredicate {
	subquery Subquery
	// nulls_not_distinct is NULLS NOT DISTINCT. If it is false, the predicate
	// is NULLS DISTINCT.
	nulls_not_distinct bool
}

fn (e UniquePredicate) pstr(params map[string]Value) string {
	null_treatment := if e.nulls_not_distinct { 'NULLS NOT DISTINCT ' } else { '' }
	return 'UNIQUE ${null_treatment}${e.subquery.pstr(params)}'
}

fn (e UniquePredicate) compile(mut c Compiler) !BoundExpr {
	plan := e.subquery.plan(mut c)!

	// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Syntax Rules, 1.h
	//
	// -autofree thinks that the columns are a part of the plan, so the
	// defer frees them. An index, because V copies the element of a for-in
	// loop.
	mut columns := plan.plan.columns()
	defer {
		unsafe { columns.free() }
	}
	for i in 0 .. columns.len {
		check_grouping_operand(mut c.conn, columns[i].typ, 'column ${i + 1} of UNIQUE')!
	}

	// The op is empty, because it has a subquery.
	return BoundExpr{
		eval_fn:      eval_unique
		data:         UniqueData{box_subquery_plan(plan), e.nulls_not_distinct}
		typ:          new_type('BOOLEAN', 0, 0)
		contains_agg: plan.contains_agg
	}
}

// UniqueData is the BoundData of UNIQUE.
struct UniqueData {
	plan               &SubqueryPlan
	nulls_not_distinct bool
}

fn eval_unique(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as UniqueData)
	rows := subquery_rows(mut conn, d.plan, data)!

	return new_boolean_value(is_unique_rows(conn, rows, d.nulls_not_distinct)!)
}

// is_unique_rows is true if no two rows are duplicates. It is TRUE when there
// are no rows. vsql compares each column like a grouping operation, the same as
// for SELECT DISTINCT.
//
// Without a <unique null treatment>, the standard lets each implementation
// decide it. In vsql, it is NULLS DISTINCT, so a row with a NULL is never a
// duplicate.
//
// ISO/IEC 9075-2:2023, 8.11, <unique predicate>, Syntax Rules, 2 and 3
// ISO/IEC 9075-2:2023, 8.11, <unique predicate>, General Rules, 2.a, 2.b and 2.d
//
// With NULLS NOT DISTINCT, a NULL is the same as a different NULL (like a
// grouping operation). Thus, rows that are all NULL are also duplicates (the
// standard lets each implementation decide this).
//
// ISO/IEC 9075-2:2023, 4.25.3.2, Unique constraints
// ISO/IEC 9075-2:2023, 8.11, <unique predicate>, General Rules, 2.c
fn is_unique_rows(conn &Connection, rows [][]Value, nulls_not_distinct bool) !bool {
	mut kept := [][]Value{}
	for row in rows {
		if !nulls_not_distinct && has_null(row) {
			continue
		}

		for existing in kept {
			if is_duplicate_row(conn, row, existing)! {
				return false
			}
		}
		kept << row
	}

	return true
}

// unique_predicate is a <unique predicate>, which is flagged with F291, and a
// <unique null treatment> with F292. nulls_not_distinct is true for NULLS NOT
// DISTINCT.
//
// ISO/IEC 9075-2:2023, 8.11, <unique predicate>, Conformance Rules, 1 and 2
fn (mut p Parser) unique_predicate() !UniquePredicate {
	p.expect(token_unique)!
	p.flag('F291')
	mut nulls_not_distinct := false
	if p.accept(token_nulls) {
		p.flag('F292')
		nulls_not_distinct = p.accept(token_not)
		p.expect(token_distinct)!
	}
	subquery := p.table_subquery()!

	return UniquePredicate{p.new_subquery(subquery.body as QueryExpression), nulls_not_distinct}
}
