// vorm is a driver for V's built-in ORM:
//
//   import elliotchance.vsql.vorm
//
//   struct Product {
//       id    int @[primary; sql: serial]
//       name  string
//       price f64
//   }
//
//   mut db := vorm.open('test.vsql')!
//   sql db {
//       create table Product
//   }!
//
// See docs/v-orm.rst.

module vorm

import orm
import vsql

// quote delimits all of the table and column names. A delimited name keeps
// the same case as the V struct and its fields. Also, a name can then be a
// reserved word of SQL (such as "user" or "order").
const quote = '"'

// The ORM gives each placeholder a number (:p1, :p2, :p3 and so on). The
// number of a placeholder is the position of its value in the QueryData.
const placeholder = ':p'

// DB is a vsql connection for V's ORM.
pub struct DB {
pub mut:
	// conn is the vsql connection. Use it to run SQL in the same connection
	// (and transaction) as the ORM.
	conn &vsql.Connection
mut:
	// last_serial is the last value given to a serial field, see last_id().
	last_serial int
}

// open opens a vsql database file (or ":memory:") for the ORM.
pub fn open(path string) !DB {
	return new(vsql.open(path)!)
}

// new uses an existing vsql connection for the ORM.
pub fn new(conn &vsql.Connection) DB {
	return DB{
		conn: conn
	}
}

// last_id returns the last value that insert gave to a serial field. V's ORM
// calls it after an `INSERT` to get the ID of the new row.
pub fn (mut db DB) last_id() int {
	return db.last_serial
}

// execute runs a raw SQL query. It returns each value as a string, and a NULL
// as an empty string. The V drivers for SQLite, PostgreSQL and MySQL also do
// this, because orm.Row has only strings. To find a NULL, use db.conn.
pub fn (mut db DB) execute(query string) ![]orm.Row {
	mut result := db.conn.query(query)!
	names := result.columns.map(it.name.sub_entity_name)

	mut rows := []orm.Row{}
	for row in result {
		mut vals := []string{}
		for name in names {
			value := row.get(name)!
			vals << if value.is_null { '' } else { value.str() }
		}
		rows << orm.Row{
			vals:  vals
			names: names
		}
	}

	return rows
}

// orm_begin starts a transaction for the ORM.
pub fn (mut db DB) orm_begin() ! {
	db.conn.query('START TRANSACTION')!
}

// orm_commit commits a transaction for the ORM.
pub fn (mut db DB) orm_commit() ! {
	db.conn.query('COMMIT')!
}

// orm_rollback rolls back a transaction for the ORM.
pub fn (mut db DB) orm_rollback() ! {
	db.conn.query('ROLLBACK')!
}

// orm_savepoint establishes a savepoint for the ORM.
pub fn (mut db DB) orm_savepoint(name string) ! {
	db.conn.query('SAVEPOINT ${savepoint_name(name)}')!
}

// orm_rollback_to rolls back to a savepoint for the ORM.
pub fn (mut db DB) orm_rollback_to(name string) ! {
	db.conn.query('ROLLBACK TO SAVEPOINT ${savepoint_name(name)}')!
}

// orm_release_savepoint destroys a savepoint for the ORM.
pub fn (mut db DB) orm_release_savepoint(name string) ! {
	db.conn.query('RELEASE SAVEPOINT ${savepoint_name(name)}')!
}

// savepoint_name makes a delimited identifier from name. Thus, SAVEPOINT,
// ROLLBACK TO SAVEPOINT and RELEASE SAVEPOINT use the same name, with the same
// case as the ORM gives it.
fn savepoint_name(name string) string {
	return '"${name.replace('"', '""')}"'
}
