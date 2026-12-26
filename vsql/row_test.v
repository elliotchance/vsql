module vsql

import strings

fn row_test_table(column_names ...string) Table {
	mut columns := []Column{}
	for name in column_names {
		columns << Column{
			name:     Identifier{
				sub_entity_name: name
			}
			typ:      Type{ typ: .is_integer }
			not_null: false
		}
	}

	return Table{
		name:    Identifier{
			entity_name: 'T'
		}
		columns: columns
	}
}

fn test_row_with_fewer_columns_than_table() ! {
	old_table := row_test_table('A')
	new_table := row_test_table('A', 'B')

	row := Row{
		id:   [u8(1)]
		data: new_row_data_from_map({
			'A': new_integer_value(123)
		})
	}
	read := new_row_from_bytes(new_table, row.bytes(old_table)!, 0)

	assert read.id == [u8(1)]
	assert read.get_int('A')! == 123
	assert read.get_null('B')!
}

fn test_row_with_more_columns_than_table() ! {
	old_table := row_test_table('A', 'B')
	new_table := row_test_table('A')

	row := Row{
		id:   [u8(1)]
		data: new_row_data_from_map({
			'A': new_integer_value(123)
			'B': new_integer_value(456)
		})
	}
	read := new_row_from_bytes(new_table, row.bytes(old_table)!, 0)

	assert read.get_int('A')! == 123
	assert read.data.len() == 1
}

fn test_row_get_column_in_other_case() ! {
	row := Row{
		data: new_row_data_from_map({
			'A': new_integer_value(123)
		})
	}

	row.get('a') or {
		assert err.msg() == 'no such column a, did you mean A?'
		return
	}
	assert false
}

fn test_row_for_storage_with_the_same_name() ! {
	mut data := RowData{}
	data.set('T.A', new_integer_value(1))
	data.set('U.A', new_integer_value(2))
	row := Row{
		data: data
	}
	stored := row.for_storage()

	assert stored.data.len() == 1
	assert stored.get_int('A')! == 2
}

fn test_numeric_value_of_null() {
	numeric := new_null_value(.is_numeric).numeric_value()
	assert numeric.numerator.signum == 0
	assert new_null_value(.is_date).time_value() == Time{}
	decfloat := new_null_value(.is_decfloat).decfloat_value()
	assert decfloat.exponent == 0
}

fn test_write_zpad_and_hex4() {
	mut sb := strings.new_builder(20)
	write_zpad(mut sb, 7, 2)
	sb.write_string(' ')
	write_zpad(mut sb, 1234, 2)
	sb.write_string(' ')
	write_zpad(mut sb, -5, 3)
	sb.write_string(' ')
	write_hex4(mut sb, 0xAB)
	sb.write_string(' ')
	write_hex4(mut sb, 0x1F600)
	assert sb.str() == '07 1234 -05 00AB 1F600'
}
