module main

fn test_format_seconds() {
	assert format_seconds(0) == '0s'
	assert format_seconds(1) == '0.001s'
	assert format_seconds(53) == '0.053s'
	assert format_seconds(300) == '0.3s'
	assert format_seconds(2000) == '2s'
	assert format_seconds(8100) == '8.1s'
	assert format_seconds(8250) == '8.25s'
	assert format_seconds(125000) == '125s'
	assert format_seconds(-5) == '-0.005s'
}

fn test_format_time() {
	assert format_time(53, []) == '0.053s'
	assert format_time(40, [TimePart{'lock wait', 9}]) == '0.04s'
	assert format_time(8250, [TimePart{'lock wait', 8100}]) == '8.25s = 0.15s execution + 8.1s lock wait'
	assert format_time(12, [TimePart{'lock wait', 11}]) == '0.012s = 0.001s execution + 0.011s lock wait'
	assert format_time(2000, [TimePart{'lock wait', 10}]) == '2s = 1.99s execution + 0.01s lock wait'
	assert format_time(500, [TimePart{'lock wait', 5}, TimePart{'io wait', 20}]) == '0.5s = 0.48s execution + 0.02s io wait'
	assert format_time(500, [TimePart{'lock wait', 100}, TimePart{'io wait', 20}]) == '0.5s = 0.38s execution + 0.1s lock wait + 0.02s io wait'
}
