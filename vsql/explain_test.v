module vsql

// plan_operation_texts is the str() of each operation of the plan, after the
// operations of its subplans.
fn plan_operation_texts(plan &Plan) []string {
	mut texts := []string{}
	mut names := plan.subplans.keys()
	names.sort()
	for name in names {
		texts << plan_operation_texts(plan.subplans[name] or { continue })
	}
	for operation in plan.operations {
		texts << operation.str()
	}

	return texts
}

// EXPLAIN describes most operations itself (see operation_step). But V still
// uses str() of an operation when it prints a plan, such as for debugging.
fn test_plan_operation_str() ! {
	mut db := open(':memory:')!
	defer {
		db.close()
	}
	db.query('CREATE TABLE t (id INT PRIMARY KEY, x INT, y VARCHAR(10))')!
	db.query('CREATE INDEX t_x ON t (x)')!
	db.query('CREATE TABLE u (id INT, t_id INT)')!
	t := '":memory:".PUBLIC.T'
	u := '":memory:".PUBLIC.U'
	t_columns := '(ID INTEGER NOT NULL, X INTEGER, Y CHARACTER VARYING(10))'
	all_t := '${t}.ID INTEGER NOT NULL, ${t}.X INTEGER, ${t}.Y CHARACTER VARYING(10)'
	tests := {
		'SELECT * FROM t WHERE id = 3':                  [
			'PRIMARY KEY ${t} ${t_columns} RANGE ID = 3',
			'EXPR (${all_t})',
		]
		'SELECT * FROM t WHERE x > 3':                   [
			'INDEX ":memory:".PUBLIC.T_X ON ${t} ${t_columns} RANGE X > 3',
			'EXPR (${all_t})',
		]
		'SELECT * FROM t WHERE x > 3 OR id = 3':         [
			'INDEX ":memory:".PUBLIC.T_X ON ${t} ${t_columns} RANGE X > 3 UNION PRIMARY KEY ${t} ${t_columns} RANGE ID = 3',
			'WHERE X > 3 OR ID = 3',
			'EXPR (${all_t})',
		]
		"SELECT * FROM t WHERE y = 'a'":                 [
			'TABLE ${t} ${t_columns}',
			"WHERE Y = 'a'",
			'EXPR (${all_t})',
		]
		'SELECT * FROM t ORDER BY x':                    [
			'INDEX ":memory:".PUBLIC.T_X ON ${t} ${t_columns}',
			'EXPR (${all_t})',
		]
		'SELECT DISTINCT y, COUNT(*) FROM t GROUP BY y': [
			'TABLE ${t} ${t_columns}',
			'GROUP BY (${t}.Y CHARACTER VARYING(10), COUNT(*) INTEGER)',
			'DISTINCT',
			'EXPR (Y CHARACTER VARYING(10), COL2 INTEGER)',
		]
		'SELECT * FROM t JOIN u ON u.t_id = t.x':        [
			'TABLE ${t} ${t_columns}',
			'TABLE ${u} (ID INTEGER, T_ID INTEGER)',
			'INNER JOIN ON U.T_ID = T.X (${all_t}, ${u}.ID INTEGER, ${u}.T_ID INTEGER)',
			'EXPR (${all_t}, ${u}.ID INTEGER, ${u}.T_ID INTEGER)',
		]
		'SELECT id FROM t UNION SELECT id FROM u':       [
			'TABLE ${t} ${t_columns}',
			'EXPR (ID INTEGER NOT NULL)',
			'TABLE ${u} (ID INTEGER, T_ID INTEGER)',
			'EXPR (ID INTEGER)',
			'UNION DISTINCT (ID INTEGER)',
		]
		'SELECT * FROM NEW TABLE (UPDATE t SET x = 1)':  [
			'NEW TABLE (UPDATE T) ${t_columns}',
			'TABLE $1 ${t_columns}',
			'EXPR ($1.ID INTEGER NOT NULL, $1.X INTEGER, $1.Y CHARACTER VARYING(10))',
		]
		'SELECT 1':                                      [
			'SINGLE ROW',
			'EXPR (COL1 INTEGER)',
		]
		'VALUES 1':                                      [
			'VALUES (COL1 INTEGER) = ROW(1)',
		]
	}
	for sql, expected in tests {
		stmt, _, _, _ := parse_sql(sql)!
		plan := db.plan(create_plan(stmt, map[string]Value{}, mut db)!)
		assert plan_operation_texts(plan) == expected, sql
	}
}
