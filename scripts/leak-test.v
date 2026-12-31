// leak-test.v runs statements of each kind on a database in memory and one on
// disk, and then closes them, so that a leak checker (LeakSanitizer in CI, see
// "make leak-test") can report anything that vsql didn't free. It's built with
// -autofree, without a garbage collector.
//
//   leak-test [TRANSACTIONS]
//
// It is an ordinary program: it frees nothing itself, and -autofree frees all of
// its values.
import os
import vsql

// q runs a statement, and does not use its result.
fn q(mut conn vsql.Connection, stmt string) ! {
	conn.query(stmt)!
}

// read_rows reads the rows of a query.
fn read_rows(mut stmt vsql.PreparedStmt, params map[string]vsql.Value) ! {
	mut r := stmt.query(params)!
	for row in r {
		_ := row.get('ABALANCE')!
	}
}

fn run_statements(path string, transactions int) ! {
	mut conn := vsql.open(path)!
	defer {
		conn.close()
	}

	// Schema changes.
	q(mut conn, 'CREATE SCHEMA tpc_b')!
	q(mut conn, 'CREATE TABLE tpc_b.accounts (aid INT, abalance INT, PRIMARY KEY (aid))')!
	q(mut conn, 'CREATE TABLE tpc_b.tellers (tid INT, tbalance INT, PRIMARY KEY (tid))')!
	q(mut conn, 'CREATE TABLE tpc_b.branches (bid INT, bbalance INT, PRIMARY KEY (bid))')!
	q(mut conn, 'CREATE TABLE tpc_b.history (tid INT, bid INT, aid INT, delta INT, mtime TIMESTAMP)')!
	q(mut conn, 'CREATE SEQUENCE tpc_b.ids')!
	q(mut conn, 'CREATE VIEW tpc_b.rich AS SELECT aid FROM tpc_b.accounts WHERE abalance > 100')!
	q(mut conn, 'CREATE INDEX history_aid ON tpc_b.history (aid)')!
	q(mut conn, 'CREATE RECURSIVE VIEW tpc_b.ten (n) AS VALUES 1 UNION ALL SELECT n + 1 FROM ten WHERE n < 10')!
	q(mut conn, 'CREATE TABLE tpc_b.notes (id INT DEFAULT 0, doubled INT GENERATED ALWAYS AS (id * 2))')!
	for i in 1 .. 11 {
		q(mut conn, 'INSERT INTO tpc_b.accounts (aid, abalance) VALUES (${i}, 0)')!
		q(mut conn, 'INSERT INTO tpc_b.tellers (tid, tbalance) VALUES (${i}, 0)')!
		q(mut conn, 'INSERT INTO tpc_b.branches (bid, bbalance) VALUES (${i}, 0)')!
	}

	// TPC-B transactions.
	for i in 0 .. transactions {
		id := i % 10 + 1
		q(mut conn, 'START TRANSACTION')!
		q(mut conn, 'UPDATE tpc_b.accounts SET abalance = abalance + ${i} WHERE aid = ${id}')!
		q(mut conn, 'SELECT abalance FROM tpc_b.accounts WHERE aid = ${id}')!
		q(mut conn, 'UPDATE tpc_b.tellers SET tbalance = tbalance + ${i} WHERE tid = ${id}')!
		q(mut conn, 'UPDATE tpc_b.branches SET bbalance = bbalance + ${i} WHERE bid = ${id}')!
		q(mut conn, 'INSERT INTO tpc_b.history (tid, bid, aid, delta, mtime) VALUES (${id}, ${id}, ${id}, ${i}, CURRENT_TIMESTAMP)')!
		q(mut conn, 'COMMIT')!
	}

	// Statements that change the session, rather than the database.
	q(mut conn, "SET SCHEMA 'TPC_B'")!
	q(mut conn, 'SELECT * FROM rich')!
	q(mut conn, 'SELECT * FROM ten')!
	q(mut conn, 'INSERT INTO notes (id) VALUES (1)')!
	q(mut conn, 'WITH r AS (SELECT aid FROM rich) SELECT * FROM r, notes')!
	q(mut conn, 'WITH RECURSIVE n (x) AS (VALUES 1 UNION ALL SELECT x + 1 FROM n WHERE x < 5) SELECT * FROM n')!
	q(mut conn, 'SELECT NEXT VALUE FOR ids FROM (VALUES 1) AS t')!
	q(mut conn, "SET SCHEMA 'PUBLIC'")!

	// Savepoints and cursors.
	q(mut conn, 'START TRANSACTION')!
	q(mut conn, 'SAVEPOINT a')!
	q(mut conn, 'DELETE FROM tpc_b.history WHERE aid = 1')!
	q(mut conn, 'ROLLBACK TO SAVEPOINT a')!
	q(mut conn, 'RELEASE SAVEPOINT a')!
	q(mut conn, 'DECLARE c CURSOR FOR SELECT aid, abalance FROM tpc_b.accounts ORDER BY aid')!
	q(mut conn, 'OPEN c')!
	q(mut conn, 'FETCH c')!
	q(mut conn, 'FETCH NEXT FROM c')!
	q(mut conn, 'CLOSE c')!
	q(mut conn, 'COMMIT')!

	// A prepared statement, with a parameter.
	mut stmt := conn.prepare('SELECT abalance FROM tpc_b.accounts WHERE aid = ?')!
	mut params := map[string]vsql.Value{}
	for i in 1 .. 11 {
		params['?1'] = vsql.new_integer_value(i)
		read_rows(mut stmt, params)!
	}

	// Errors.
	q(mut conn, 'SELECT * FROM no_such_table') or {}
	q(mut conn, 'INSERT INTO tpc_b.accounts (aid, abalance) VALUES (1, 0)') or {}
}

// fail_to_create_log runs a statement that cannot create its log, because a
// folder has the name of the log.
fn fail_to_create_log(path string) ! {
	log_path := '${path}.wal'
	defer {
		os.rmdir(log_path) or {}
	}
	mut conn := vsql.open(path)!
	defer {
		conn.close()
	}
	os.mkdir(log_path)!
	mut failed := false
	q(mut conn, 'INSERT INTO tpc_b.accounts (aid, abalance) VALUES (100, 0)') or {
		failed = true
	}
	if !failed {
		return error('the statement created its log')
	}
}

fn main() {
	transactions := if os.args.len > 1 { os.args[1].int() } else { 20 }
	run_statements(':memory:', transactions)!
	// The last connection to the file removes its log and lock files. The
	// folder functions of os aren't used, since they leak.
	path := '${os.temp_dir()}/vsql-leak-test-${os.getpid()}.vsql'
	defer {
		os.rm(path) or {}
	}
	run_statements(path, transactions)!
	fail_to_create_log(path)!
	println('ok')
}
