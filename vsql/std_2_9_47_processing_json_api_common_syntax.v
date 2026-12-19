module vsql

// ISO/IEC 9075-2:2023, 9.47, Processing <JSON API common syntax>
//
// This file contains the evaluation of the SQL/JSON path of JSON_VALUE and
// JSON_QUERY and JSON_EXISTS for a context item.

// eval_json_path is the SQL/JSON sequence of the path for the context item and
// the variables of the PASSING clause. The context item is a JSON that is not
// NULL, or the error of the JSON text that it was parsed from. An error of the path is the STATUS of the standard, which the function
// handles with its ON ERROR.
//
// ISO/IEC 9075-2:2023, 9.47, Processing <JSON API common syntax>, General Rules, 2 and 3
fn eval_json_path(mut conn Connection, path JsonPath, input JsonApiInput) ![][]u8 {
	// V never frees an error (https://github.com/vlang/v/issues/33843). The path
	// returns a copy of the error of a variable.
	defer {
		free_json_variable_errors(input.errors)
	}
	if err := input.context_error {
		return err
	}

	// Locals, because -autofree does not free a call result that is an
	// argument.
	context := input.context.string_value()
	root := jsonb_root(context)
	data := JsonPathData{
		root:   root
		vars:   input.vars
		errors: input.errors
		conn:   &conn
	}
	return path.eval(JsonPathEnv{
		data: &data
	})!
}
