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
	if err := input.context_error {
		return err
	}

	data := JsonPathData{
		root:   jsonb_root(input.context.string_value())
		vars:   input.vars
		errors: input.errors
		conn:   &conn
	}
	return path.eval(JsonPathEnv{
		data: &data
	})!
}
