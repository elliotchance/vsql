module vsql

// ISO/IEC 9075-2:2023, 9.47, Processing <JSON API common syntax>
//
// This file contains the evaluation of the SQL/JSON path of JSON_VALUE and
// JSON_EXISTS for a context item.

// eval_json_path is the SQL/JSON sequence of the path for the context item,
// which is a JSON that is not NULL. An error of the path is the STATUS of the
// standard, which the function handles with its ON ERROR.
//
// ISO/IEC 9075-2:2023, 9.47, Processing <JSON API common syntax>, General Rules, 2 and 3
fn eval_json_path(path JsonPath, context Value) ![][]u8 {
	return path.eval(jsonb_root(context.string_value()))!
}
