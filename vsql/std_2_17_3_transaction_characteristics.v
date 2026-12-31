module vsql

// ISO/IEC 9075-2:2023, 17.3, <transaction characteristics>
//
// This file contains the transaction characteristics: the access mode, the
// isolation level and the diagnostics size.
//
// The <diagnostics size> is the most conditions that are kept in
// Connection.warnings during the SQL-transaction.

// max_conditions is the maximum number of conditions in Connection.warnings,
// and the number when there is no <diagnostics size>.
//
// ISO/IEC 9075-2:2023, 17.3, <transaction characteristics>, Syntax Rules, 7
const max_conditions = 100

type TransactionMode = DiagnosticsSize | IsolationLevel | TransactionAccessMode

struct DiagnosticsSize {
	number_of_conditions ValueSpecification
}

enum TransactionAccessMode {
	read_only
	read_write
}

// IsolationLevel is the <level of isolation>. An SQL-implementation may use a
// stricter level than the one that is asked for, so READ UNCOMMITTED runs as
// READ COMMITTED. REPEATABLE READ uses snapshot isolation (see
// ``Storage.take_snapshot``). See ``isolation.v``.
//
// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 6
pub enum IsolationLevel {
	read_uncommitted
	read_committed
	repeatable_read
	serializable
}

// locks_transaction is true if the SQL-transaction must hold the isolation lock
// until it ends, so that no other transaction can commit in the meantime.
fn (level IsolationLevel) locks_transaction() bool {
	return level == .serializable
}

fn (level IsolationLevel) str() string {
	return match level {
		.read_uncommitted { 'READ UNCOMMITTED' }
		.read_committed { 'READ COMMITTED' }
		.repeatable_read { 'REPEATABLE READ' }
		.serializable { 'SERIALIZABLE' }
	}
}

// transaction_isolation_level returns the isolation level of the current
// SQL-transaction (or the previous one, if there is no current one), such as
// "SERIALIZABLE". It is the level that was asked for, which is not always how
// the SQL-transaction runs (see the "Transactions" documentation).
pub fn (conn Connection) transaction_isolation_level() string {
	return conn.isolation_level.str()
}

// next_transaction_characteristics returns the <transaction characteristics>
// that a SET TRANSACTION set for the next SQL-transaction, such as
// "ISOLATION LEVEL READ COMMITTED, DIAGNOSTICS SIZE 1", or an empty string if
// there was not one. A client that starts each SQL-transaction itself (such as
// libvsql) uses this, so that its START TRANSACTION has them. When the next
// SQL-transaction is a branch (see set_branch_of) and there was not a SET LOCAL
// TRANSACTION, they are the characteristics of the SQL-transaction.
pub fn (conn Connection) next_transaction_characteristics() string {
	next := conn.next_transaction or { conn.branch_of or { return '' } }
	mut modes := ['ISOLATION LEVEL ${next.isolation_level}']
	// READ UNCOMMITTED is always READ ONLY.
	if next.read_only && next.isolation_level != .read_uncommitted {
		modes << 'READ ONLY'
	}
	if next.condition_area_limit > 0 {
		modes << 'DIAGNOSTICS SIZE ${next.condition_area_limit}'
	}

	return modes.join(', ')
}

// set_branch_of makes the next SQL-transaction of conn a branch of the
// SQL-transaction that is active on other (T262), with the same characteristics
// (unless a SET LOCAL TRANSACTION changes them). A call where other is conn, or
// where other does not have an active SQL-transaction, ends the branch. It is
// for a client that has more than one SQL-connection in an SQL-agent (such as
// libvsql), like Agent, before each statement. While it is a branch, START
// TRANSACTION and SET TRANSACTION are 25001. So a client that starts each
// SQL-transaction itself gets next_transaction_characteristics first, and then
// calls set_branch_of with conn.
//
// ISO/IEC 9075-2:2023, 4.43.7.2, Encompassing transaction belonging to the SQL-agent
pub fn (mut conn Connection) set_branch_of(other &Connection) {
	conn.branch_of = if voidptr(other) != voidptr(conn) && other.is_active() {
		other.current_characteristics()
	} else {
		none
	}
}

// next_diagnostics_size returns the <number of conditions> of the DIAGNOSTICS
// SIZE that a SET TRANSACTION set for the next SQL-transaction, or 0 if there
// was not one. libvsql uses this for an SQL-transaction that SQLStartTran
// starts, which only has an access mode and isolation level.
pub fn (conn Connection) next_diagnostics_size() int {
	next := conn.next_transaction or { return 0 }

	return next.condition_area_limit
}

// transaction_read_only returns true if the current SQL-transaction (or the
// previous one, if there is no current one) is READ ONLY.
pub fn (conn Connection) transaction_read_only() bool {
	return conn.read_only
}

// enduring_isolation_level returns the isolation level of an SQL-transaction
// that does not set its own, such as "SERIALIZABLE".
pub fn (conn Connection) enduring_isolation_level() string {
	return conn.enduring_transaction.isolation_level.str()
}

// current_characteristics are the characteristics of the current
// SQL-transaction.
fn (conn Connection) current_characteristics() TransactionCharacteristics {
	return TransactionCharacteristics{
		read_only:            conn.read_only
		isolation_level:      conn.isolation_level
		condition_area_limit: conn.condition_area_limit
	}
}

struct TransactionCharacteristics {
	// read_only is the <transaction access mode>. READ WRITE is the default,
	// except for READ UNCOMMITTED.
	//
	// ISO/IEC 9075-2:2023, 17.3, <transaction characteristics>, Syntax Rules, 4
	read_only bool
	// isolation_level is SERIALIZABLE when there is no <isolation level> (see
	// Connection.enduring_characteristics).
	//
	// ISO/IEC 9075-2:2023, 4.43.4, Isolation levels of SQL-transactions
	// ISO/IEC 9075-2:2023, 17.3, <transaction characteristics>, Syntax Rules, 3
	isolation_level IsolationLevel = .serializable
	// condition_area_limit is the <number of conditions>, or 0 if there is no
	// <diagnostics size> (then the limit is max_conditions).
	condition_area_limit int
}

// check_transaction_modes makes sure that there is a maximum of one mode of
// each kind, and that READ UNCOMMITTED is not READ WRITE.
//
// ISO/IEC 9075-2:2023, 17.3, <transaction characteristics>, Syntax Rules, 2 and 5
fn check_transaction_modes(modes []TransactionMode) ! {
	if modes.filter(it is TransactionAccessMode).len > 1 {
		return sqlstate_42601('transaction access mode is specified more than once')
	}
	if modes.filter(it is IsolationLevel).len > 1 {
		return sqlstate_42601('isolation level is specified more than once')
	}
	if modes.filter(it is DiagnosticsSize).len > 1 {
		return sqlstate_42601('DIAGNOSTICS SIZE can only be used once')
	}
	if modes.any(it is IsolationLevel && it == .read_uncommitted)
		&& modes.any(it is TransactionAccessMode && it == .read_write) {
		return sqlstate_42601('READ WRITE cannot be used with READ UNCOMMITTED')
	}
}

// new_transaction_characteristics returns the characteristics of modes, which
// check_transaction_modes checked. It checks a holdable cursor that is still
// open against the isolation level, also when there is no isolation level.
//
// ISO/IEC 9075-2:2023, 17.1, <start transaction statement>, General Rules, 2.a and 4
// ISO/IEC 9075-2:2023, 17.3, <transaction characteristics>, Syntax Rules, 3
fn new_transaction_characteristics(mut conn Connection, params map[string]Value, modes []TransactionMode) !TransactionCharacteristics {
	characteristics := transaction_characteristics(mut conn, params, modes)!
	conn.check_held_cursors(characteristics.isolation_level)!

	return characteristics
}

fn transaction_characteristics(mut conn Connection, params map[string]Value, modes []TransactionMode) !TransactionCharacteristics {
	// ISO/IEC 9075-2:2023, 17.1, <start transaction statement>, General Rules, 2.a
	if modes.len == 0 {
		return conn.enduring_characteristics()
	}

	mut read_only := false
	mut isolation_level := conn.default_isolation_level
	mut limit := 0
	for mode in modes {
		match mode {
			TransactionAccessMode {
				read_only = mode == .read_only
			}
			IsolationLevel {
				isolation_level = mode
			}
			DiagnosticsSize {
				limit = condition_area_limit(mut conn, params, mode)!
			}
		}
	}

	// READ UNCOMMITTED is always READ ONLY. This is also true for the
	// ConnectionOptions.isolation_level.
	//
	// ISO/IEC 9075-2:2023, 17.3, <transaction characteristics>, Syntax Rules, 4
	if isolation_level == .read_uncommitted {
		read_only = true
	}

	return TransactionCharacteristics{
		read_only:            read_only
		isolation_level:      isolation_level
		condition_area_limit: limit
	}
}

// check_held_cursors makes sure that a holdable cursor that is still open from
// a previous SQL-transaction has the new isolation level. This must be the
// isolation level of the SQL-transaction that opened the cursor.
//
// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 1.a.ii
fn (conn Connection) check_held_cursors(level IsolationLevel) ! {
	for _, cursor in conn.cursors {
		if cursor.hold && cursor.is_open && cursor.isolation_level != level {
			return sqlstate_25008()
		}
	}
}

// condition_area_limit is the <number of conditions> of a <diagnostics size>.
fn condition_area_limit(mut conn Connection, params map[string]Value, size DiagnosticsSize) !int {
	mut c := Compiler{
		conn:   conn
		params: params
	}
	compiled_expr := size.number_of_conditions.compile(mut c)!
	v := compiled_expr.eval(mut conn, Row{}, params)!

	// ISO/IEC 9075-2:2023, 17.3, <transaction characteristics>, Syntax Rules, 6
	if !v.typ.uses_int() && !(v.typ.typ in [.is_numeric, .is_decimal] && v.typ.scale == 0) {
		return sqlstate_42804('for DIAGNOSTICS SIZE', 'exact numeric with scale 0', v.typ.str())
	}

	// ISO/IEC 9075-2:2023, 17.1, <start transaction statement>, General Rules, 3
	// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 2
	n := v.as_int()
	if v.is_null || n < 1 {
		return sqlstate_35000()
	}

	// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 3
	if n > max_conditions {
		conn.add_warning(sqlstate_01012())
		return max_conditions
	}

	return int(n)
}

// enduring_characteristics are the enduring transaction characteristics of the
// SQL-session, for an SQL-transaction that does not have its own. They start
// as SERIALIZABLE (if the connection did not open with a different
// ConnectionOptions.isolation_level), READ WRITE and max_conditions. SET
// SESSION CHARACTERISTICS changes them. It can set READ WRITE and READ
// UNCOMMITTED separately, but READ UNCOMMITTED is still always READ ONLY.
//
// ISO/IEC 9075-2:2023, 4.43.4, Isolation levels of SQL-transactions
fn (conn Connection) enduring_characteristics() TransactionCharacteristics {
	return TransactionCharacteristics{
		...conn.enduring_transaction
		read_only: conn.enduring_transaction.read_only
			|| conn.enduring_transaction.isolation_level == .read_uncommitted
	}
}

// initiate_transaction sets the access mode, isolation level and condition area
// limit of an SQL-transaction that starts now. If the limit is 0, it is
// max_conditions. The characteristics of a SET TRANSACTION are only for the
// next SQL-transaction. A new SQL-session, and the SQL-transaction after a
// COMMIT or ROLLBACK, have the enduring transaction characteristics (see
// enduring_characteristics).
//
// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 7
// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 10.b.i
// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 2.h.ii.1
// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 9.c, 13.b and 13.e
fn (mut conn Connection) initiate_transaction(characteristics TransactionCharacteristics) {
	conn.read_only = characteristics.read_only
	conn.isolation_level = characteristics.isolation_level
	conn.condition_area_limit = if characteristics.condition_area_limit > 0 {
		characteristics.condition_area_limit
	} else {
		max_conditions
	}
	conn.next_transaction = none
}

// changes_database is true for a statement that always changes the database.
// On its own, such a statement in a SERIALIZABLE transaction must wait for
// other SERIALIZABLE transactions (see isolation.v). It cannot be in a READ
// ONLY transaction.
fn (p PreparedStmt) changes_database() bool {
	return p.changes_database_name() != ''
}

// changes_database_name is the name of a statement that always changes the
// database. For other statements, it is empty. NEXT VALUE FOR is not one of
// these statements, because changes to a sequence generator are not part of the
// SQL-transaction. A CALL changes the database only if its procedure is
// MODIFIES SQL DATA.
fn (p PreparedStmt) changes_database_name() string {
	return match p.stmt {
		AlterDomainStatement { 'ALTER DOMAIN' }
		AlterSequenceGeneratorStatement { 'ALTER SEQUENCE' }
		AlterTableStatement { 'ALTER TABLE' }
		CallStatement {
			if p.call_modifies_sql_data() or { true } { 'CALL' } else { '' }
		}
		CharacterSetDefinition { 'CREATE CHARACTER SET' }
		CollationDefinition { 'CREATE COLLATION' }
		CommentStatement { 'COMMENT' }
		CreateIndexStatement { 'CREATE INDEX' }
		DeleteStatementPositioned, DeleteStatementSearched { 'DELETE' }
		DropCharacterSetStatement { 'DROP CHARACTER SET' }
		DropCollationStatement { 'DROP COLLATION' }
		DropTransliterationStatement { 'DROP TRANSLATION' }
		TransliterationDefinition { 'CREATE TRANSLATION' }
		DomainDefinition { 'CREATE DOMAIN' }
		DropDomainStatement { 'DROP DOMAIN' }
		DropIndexStatement { 'DROP INDEX' }
		DropSchemaStatement { 'DROP SCHEMA' }
		DropRoutineStatement { 'DROP FUNCTION' }
		DropSequenceGeneratorStatement { 'DROP SEQUENCE' }
		DropTableStatement { 'DROP TABLE' }
		DropUserDefinedCastStatement { 'DROP CAST' }
		DropUserDefinedTypeStatement { 'DROP TYPE' }
		DropViewStatement { 'DROP VIEW' }
		InsertStatement { 'INSERT' }
		MergeStatement { 'MERGE' }
		SchemaDefinition { 'CREATE SCHEMA' }
		// A CREATE FUNCTION with EXTERNAL cannot be executed (see
		// SchemaFunction.execute).
		SchemaFunction {
			if p.stmt.return_statement != none { 'CREATE FUNCTION' } else { '' }
		}
		SchemaProcedure { 'CREATE PROCEDURE' }
		SequenceGeneratorDefinition { 'CREATE SEQUENCE' }
		SetCostsStatement { 'SET COSTS' }
		TableDefinition { 'CREATE TABLE' }
		UpdateStatementPositioned, UpdateStatementSearched { 'UPDATE' }
		UserDefinedCastDefinition { 'CREATE CAST' }
		UserDefinedTypeDefinition { 'CREATE TYPE' }
		VacuumStatement { 'VACUUM' }
		ViewDefinition { 'CREATE VIEW' }
		else { '' }
	}
}

// call_modifies_sql_data is CallStatement.modifies_sql_data for a CALL. If
// vsql cannot read the file, the CALL also has that error.
fn (p PreparedStmt) call_modifies_sql_data() !bool {
	mut conn := unsafe { p.c }
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	return (p.stmt as CallStatement).modifies_sql_data(mut conn)
}

// transaction_characteristics is the <transaction mode>s of <transaction
// characteristics>, separated by commas.
fn (mut p Parser) transaction_characteristics() ![]TransactionMode {
	mut modes := []TransactionMode{}
	modes << p.transaction_mode()!
	for p.accept(token_operator_comma) {
		modes << p.transaction_mode()!
	}

	return modes
}

// level_of_isolation is a <level of isolation>.
//
// ISO/IEC 9075-2:2023, 17.3, <transaction characteristics>, Conformance Rules, 1 to 4
fn (mut p Parser) level_of_isolation() !IsolationLevel {
	if p.accept(token_serializable) {
		return IsolationLevel.serializable
	}
	if p.accept(token_repeatable) {
		p.expect(token_read)!
		p.flag('F111')
		p.flag('F114')
		return IsolationLevel.repeatable_read
	}

	p.expect(token_read)!
	p.flag('F111')
	if p.accept(token_uncommitted) {
		p.flag('F112')
		return IsolationLevel.read_uncommitted
	}
	p.expect(token_committed)!
	p.flag('F113')

	return IsolationLevel.read_committed
}

// transaction_mode is a <transaction mode>. A <diagnostics size> is flagged
// with F124.
fn (mut p Parser) transaction_mode() !TransactionMode {
	if p.accept(token_isolation) {
		p.expect(token_level)!
		return TransactionMode(p.level_of_isolation()!)
	}
	if p.accept(token_diagnostics) {
		p.expect(token_size)!
		p.flag('F124')
		return TransactionMode(DiagnosticsSize{p.simple_value_specification()!})
	}

	p.expect(token_read)!
	if p.accept(token_only) {
		return TransactionMode(TransactionAccessMode.read_only)
	}
	p.expect(token_write)!

	return TransactionMode(TransactionAccessMode.read_write)
}
