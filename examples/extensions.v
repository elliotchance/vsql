import vsql

fn main() {
	example() or { panic(err) }
}

fn example() ! {
	mut db := vsql.open(':memory:')!

	// An extension is a bundle of SQL objects and functions that a program
	// registers, and then installs in the database.
	db.register_extension(vsql.Extension{
		name:    'greeting'
		version: '1.0.0'
		install: fn (mut ctx vsql.ExtensionContext) ! {
			ctx.create_function('CREATE FUNCTION hello() RETURNS varchar LANGUAGE C NO SQL EXTERNAL',
				fn (_ vsql.FunctionContext, _ []vsql.Value) !vsql.Value {
					return vsql.new_varchar_value('hello')
				})!
		}
	})!
	db.query('CREATE EXTENSION greeting')!

	result := db.query('SELECT hello() AS greeting')!
	for row in result {
		println(row.get_string('GREETING')!)
	}

	// VSQL.EXTENSIONS has the version that is installed.
	extensions := db.query('SELECT name, version, installed_version FROM vsql.extensions')!
	for row in extensions {
		println('${row.get_string('NAME')!} ${row.get_string('INSTALLED_VERSION')!}')
	}

	db.close()
}
