module vsql

import strings

fn test_extension_without_install() ! {
	mut db := open(':memory:')!

	db.register_extension(Extension{
		name:    'plain'
		version: '1.0.0'
	})!
	db.query('CREATE EXTENSION plain')!

	assert db.registered_extensions().map(it.name) == ['PLAIN']
	assert 'PLAIN' in db.catalog().storage.extensions
	db.close()
}

fn test_extension_name() {
	assert extension_name('demo') or { panic(err) } == 'DEMO'
	assert extension_name('a'.repeat(max_identifier_length)) or { panic(err) } == 'A'.repeat(max_identifier_length)

	for name in ['', 'a'.repeat(max_identifier_length + 1), 'bad name'] {
		extension_name(name) or {
			assert err.code() == sqlstate_to_int('42602')
			continue
		}
		assert false, '"${name}" must be an invalid name'
	}
}

fn test_extension_upgrade_path() {
	upgrades := [
		ExtensionUpgrade{
			from: '1.0.0'
			to:   '2.0.0'
		},
		ExtensionUpgrade{
			from: '2.0.0'
			to:   '3.0.0'
		},
		ExtensionUpgrade{
			from: '3.0.0'
			to:   '1.0.0'
		},
	]

	path := extension_upgrade_path(upgrades, '1.0.0', '3.0.0', []) or { panic('no path') }
	assert path.len == 2
	assert path[0].to == '2.0.0'
	assert path[1].to == '3.0.0'
	assert extension_upgrade_path(upgrades, '2.0.0', '9.9.9', []) == none
}

fn test_dump_extension() ! {
	mut db := open(':memory:')!
	db.register_extension(Extension{
		name:    'demo'
		version: '1.0.0'
	})!
	db.query('CREATE EXTENSION demo')!

	mut sb := strings.new_builder(100)
	db.dump(mut sb, DumpOptions{})!
	dumped := sb.str()
	assert dumped.contains("CREATE EXTENSION DEMO SCHEMA PUBLIC VERSION '1.0.0';")

	// It loads again into a database whose connection has the extension.
	mut restored := open(':memory:')!
	restored.register_extension(Extension{
		name:    'demo'
		version: '1.0.0'
	})!
	for stmt in split_statements(dumped) {
		restored.query(stmt)!
	}
	extension := restored.catalog().storage.extension('DEMO') or { panic('no extension') }
	assert extension.version == '1.0.0'
	db.close()
	restored.close()
}
