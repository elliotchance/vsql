module vsql

// CONVERT_UNIT(x, from_unit, to_unit) converts a value from one unit of
// measure to another (V418-01), such as kilometers to miles. It is not in the
// SQL standard.
//
// The names of the units are the unit identifiers of Unicode CLDR, such as
// kilometer, mile and fahrenheit. The case of a name is not important. The
// factors and offsets are from the <convertUnits> section of
// common/supplemental/units.xml, at the CLDR tag release-49:
//
// https://github.com/unicode-org/cldr/blob/release-49/common/supplemental/units.xml
//
// A name can be:
//
// - A simple unit from cldr_units, such as mile or nautical-mile.
// - A simple unit with a prefix (unit_prefixes), such as kilometer or
//   kibibyte. Only a prefixable unit can have a prefix.
// - A power of a unit, such as square-meter, cubic-foot or pow4-meter.
// - A product of units, such as kilowatt-hour.
// - A quotient, such as kilometer-per-hour. All of the units after "per"
//   divide the value.
// - A positive integer in a product, such as liter-per-100-kilometer.
//
// A unit with "and" (such as foot-and-inch) is not supported.

fn register_unit_funcs(mut conn Connection) ! {
	// vsql casts each number to a DOUBLE PRECISION.
	double_precision := Type{SQLType.is_double_precision, 0, 0, false, false, 0}
	varchar := Type{SQLType.is_varchar, 0, 0, false, false, 0}
	conn.register_func(Func{'CONVERT_UNIT', [double_precision, varchar, varchar], false, func_convert_unit, double_precision, false, true, [
		vsql_convert_unit,
	], ['X', 'FROM_UNIT', 'TO_UNIT'], false})!
}

// CldrUnit is a simple unit from CLDR. A value of the unit is equal to
// (value * factor_num / factor_den + offset_num / offset_den) of the base
// unit. Each base unit is a product of the units that have no factor, such as
// kilogram and meter.
struct CldrUnit {
	name       string
	base       string
	factor_num f64
	factor_den f64
	offset_num f64
	offset_den f64
	prefixable bool
}

// UnitPrefix is an SI prefix (such as kilo) or a binary prefix (such as
// kibi). Its factor is num / den.
struct UnitPrefix {
	name string
	num  f64
	den  f64
}

// Unit is a unit that parse_unit found. A value of the unit is equal to
// (value * num / den + offset_num / offset_den) of its base units. The
// exponent of each base unit is in dims, such as {'meter': 1, 'second': -1}
// for kilometer-per-hour.
//
// Only a unit that is one simple unit has an offset, such as celsius. CLDR
// does the same thing.
struct Unit {
mut:
	num        f64 = 1
	den        f64 = 1
	offset_num f64
	offset_den f64 = 1
	dims       map[string]int
}

// CONVERT_UNIT(DOUBLE PRECISION, CHARACTER VARYING, CHARACTER VARYING) DOUBLE PRECISION
//
// These are a 22023 error:
//
// - An unknown unit.
// - Two units that do not have the same base units, such as meter and second.
//
// The factors are rational numbers. Thus, the conversion uses one division at
// the end, and is exact when the products are integers that are less than
// 2^53.
fn func_convert_unit(_ FunctionContext, args []Value) !Value {
	from := parse_unit(args[1].string_value())!
	to := parse_unit(args[2].string_value())!
	if !same_unit_dims(from.dims, to.dims) {
		return sqlstate_22023('CONVERT_UNIT: cannot convert ${args[1].string_value()} to ${args[2].string_value()}')
	}

	// The value in the base units is (x * from.num / from.den + from.offset).
	// The result is (base - to.offset) * to.den / to.num. Thus, the result
	// is (x * a + b) / d.
	a := from.num * from.offset_den * to.offset_den * to.den
	b := (from.offset_num * to.offset_den - to.offset_num * from.offset_den) * from.den * to.den
	d := from.den * from.offset_den * to.offset_den * to.num

	return approximate_value((args[0].f64_value() * a + b) / d, .is_double_precision)
}

// parse_unit finds the factor, offset and base units of a CLDR unit
// identifier. The case of the name is not important. An unknown unit is a
// 22023 error.
fn parse_unit(name string) !Unit {
	unit := parse_unit_identifier(name.to_lower()) or {
		return sqlstate_22023('CONVERT_UNIT: unknown unit: ${name}')
	}

	return unit
}

// parse_unit_identifier reads the parts of a unit identifier that is in lower
// case. Each simple unit is the longest name that it finds.
fn parse_unit_identifier(name string) ?Unit {
	tokens := name.split('-')
	mut unit := Unit{}
	mut sign := 1
	mut power := 0
	mut parts := 0
	mut simple := CldrUnit{}
	mut simple_exponent := 0
	mut i := 0
	for i < tokens.len {
		token := tokens[i]
		if power == 0 && token == 'per' && sign == 1 {
			sign = -1
			i++
			continue
		}
		if power == 0 {
			if p := unit_power(token) {
				power = p
				i++
				continue
			}
		}

		exponent := sign * if power == 0 { 1 } else { power }
		power = 0
		parts++
		if is_unit_number(token) {
			unit.multiply(token.f64(), 1, exponent)
			i++
			continue
		}

		mut found := false
		for j := tokens.len; j > i; j-- {
			if s := find_simple_unit(tokens[i..j].join('-')) {
				unit.multiply(s.prefix.num * s.unit.factor_num, s.prefix.den * s.unit.factor_den,
					exponent)
				if s.unit.base == s.unit.name {
					unit.dims[s.unit.name] += exponent
				} else {
					base := parse_unit_identifier(s.unit.base)?
					for k, v in base.dims {
						unit.dims[k] += v * exponent
					}
				}
				simple = s.unit
				simple_exponent = exponent
				i = j
				found = true
				break
			}
		}
		if !found {
			return none
		}
	}

	// A power or "per" must have a unit after it.
	if power != 0 || parts == 0 || tokens.last() == 'per' {
		return none
	}

	if parts == 1 && simple_exponent == 1 {
		unit.offset_num = simple.offset_num
		unit.offset_den = simple.offset_den
	}

	return unit
}

// multiply multiplies the factor of the unit by (num / den) to the power of
// exponent. The exponent can be negative.
fn (mut u Unit) multiply(num f64, den f64, exponent int) {
	for _ in 0 .. if exponent < 0 { -exponent } else { exponent } {
		if exponent > 0 {
			u.num *= num
			u.den *= den
		} else {
			u.num *= den
			u.den *= num
		}
	}
}

// unit_power is the power of "square", "cubic" or "pow2" to "pow15".
fn unit_power(token string) ?int {
	match token {
		'square' {
			return 2
		}
		'cubic' {
			return 3
		}
		else {
			if token.starts_with('pow') && is_unit_number(token[3..]) {
				p := token[3..].int()
				if p >= 2 && p <= 15 {
					return p
				}
			}
			return none
		}
	}
}

// is_unit_number is true for a positive integer, such as 100. It must not
// start with 0.
fn is_unit_number(token string) bool {
	if token.len == 0 || token.len > 15 || token[0] == `0` {
		return false
	}
	for c in token {
		if !c.is_digit() {
			return false
		}
	}

	return true
}

// SimpleUnit is a simple unit and its prefix. The prefix has a factor of 1
// when the unit does not have a prefix.
struct SimpleUnit {
	unit   CldrUnit
	prefix UnitPrefix
}

// find_simple_unit finds a simple unit, such as mile, or a prefixable simple
// unit with a prefix, such as kilometer.
fn find_simple_unit(name string) ?SimpleUnit {
	if u := cldr_unit_index[name] {
		return SimpleUnit{u, UnitPrefix{'', 1, 1}}
	}
	for prefix in unit_prefixes {
		if name.starts_with(prefix.name) {
			if u := cldr_unit_index[name[prefix.name.len..]] {
				if u.prefixable {
					return SimpleUnit{u, prefix}
				}
			}
		}
	}

	return none
}

// same_unit_dims is true when two units have the same base units, each with
// the same exponent. An exponent of 0 is the same as no base unit.
fn same_unit_dims(a map[string]int, b map[string]int) bool {
	for k, v in a {
		if b[k] or { 0 } != v {
			return false
		}
	}
	for k, v in b {
		if a[k] or { 0 } != v {
			return false
		}
	}

	return true
}

const cldr_unit_index = build_cldr_unit_index()

fn build_cldr_unit_index() map[string]CldrUnit {
	mut index := map[string]CldrUnit{}
	for u in cldr_units {
		index[u.name] = u
	}

	return index
}

const unit_prefixes = [
	UnitPrefix{'quecto', 1.0, 1e30},
	UnitPrefix{'ronto', 1.0, 1e27},
	UnitPrefix{'yocto', 1.0, 1e24},
	UnitPrefix{'zepto', 1.0, 1e21},
	UnitPrefix{'atto', 1.0, 1e18},
	UnitPrefix{'femto', 1.0, 1e15},
	UnitPrefix{'pico', 1.0, 1e12},
	UnitPrefix{'nano', 1.0, 1e9},
	UnitPrefix{'micro', 1.0, 1e6},
	UnitPrefix{'milli', 1.0, 1e3},
	UnitPrefix{'centi', 1.0, 1e2},
	UnitPrefix{'deci', 1.0, 1e1},
	UnitPrefix{'deka', 1e1, 1.0},
	UnitPrefix{'hecto', 1e2, 1.0},
	UnitPrefix{'kilo', 1e3, 1.0},
	UnitPrefix{'mega', 1e6, 1.0},
	UnitPrefix{'giga', 1e9, 1.0},
	UnitPrefix{'tera', 1e12, 1.0},
	UnitPrefix{'peta', 1e15, 1.0},
	UnitPrefix{'exa', 1e18, 1.0},
	UnitPrefix{'zetta', 1e21, 1.0},
	UnitPrefix{'yotta', 1e24, 1.0},
	UnitPrefix{'ronna', 1e27, 1.0},
	UnitPrefix{'quetta', 1e30, 1.0},
	UnitPrefix{'kibi', 1024.0, 1.0},
	UnitPrefix{'mebi', 1048576.0, 1.0},
	UnitPrefix{'gibi', 1073741824.0, 1.0},
	UnitPrefix{'tebi', 1099511627776.0, 1.0},
	UnitPrefix{'pebi', 1125899906842624.0, 1.0},
	UnitPrefix{'exbi', 1152921504606846976.0, 1.0},
	UnitPrefix{'zebi', 1180591620717411303424.0, 1.0},
	UnitPrefix{'yobi', 1208925819614629174706176.0, 1.0},
]

// cldr_units are the units of the <convertUnits> section of CLDR release-49.
// The factors and offsets are reduced fractions. A fraction with a numerator
// or denominator of more than 2^53 is the nearest DOUBLE PRECISION instead.
// beaufort is not here, because it is not linear.
const cldr_units = [
	CldrUnit{'candela', 'candela', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'dalton', 'kilogram', 1.66053878283e-27, 1.0, 0.0, 1.0, true},
	CldrUnit{'grain', 'kilogram', 6479891.0, 100000000000.0, 0.0, 1.0, false},
	CldrUnit{'carat', 'kilogram', 1.0, 5000.0, 0.0, 1.0, false},
	CldrUnit{'gram', 'kilogram', 1.0, 1000.0, 0.0, 1.0, true},
	CldrUnit{'ounce', 'kilogram', 45359237.0, 1600000000.0, 0.0, 1.0, false},
	CldrUnit{'ounce-troy', 'kilogram', 777587.0, 25000000.0, 0.0, 1.0, false},
	CldrUnit{'pound', 'kilogram', 45359237.0, 100000000.0, 0.0, 1.0, false},
	CldrUnit{'kilogram', 'kilogram', 1.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'stone', 'kilogram', 317514659.0, 50000000.0, 0.0, 1.0, false},
	CldrUnit{'slug', 'kilogram', 8896443230521.0, 609600000000.0, 0.0, 1.0, false},
	CldrUnit{'ton', 'kilogram', 45359237.0, 50000.0, 0.0, 1.0, false},
	CldrUnit{'tonne', 'kilogram', 1000.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'earth-mass', 'kilogram', 5.9722e+24, 1.0, 0.0, 1.0, false},
	CldrUnit{'solar-mass', 'kilogram', 1.98847e+30, 1.0, 0.0, 1.0, false},
	CldrUnit{'drop', 'cubic-meter', 157725491.0, 3072000000000000.0, 0.0, 1.0, false},
	CldrUnit{'pinch', 'cubic-meter', 473176473.0, 2048000000000000.0, 0.0, 1.0, false},
	CldrUnit{'dessert-spoon', 'cubic-meter', 473176473.0, 256000000000000.0, 0.0, 1.0, false},
	CldrUnit{'dessert-spoon-imperial', 'cubic-meter', 454609.0, 204800000000.0, 0.0, 1.0, false},
	CldrUnit{'dram', 'cubic-meter', 473176473.0, 128000000000000.0, 0.0, 1.0, false},
	CldrUnit{'teaspoon', 'cubic-meter', 157725491.0, 32000000000000.0, 0.0, 1.0, false},
	CldrUnit{'tablespoon', 'cubic-meter', 473176473.0, 32000000000000.0, 0.0, 1.0, false},
	CldrUnit{'fluid-ounce-metric', 'cubic-meter', 3.0, 100000.0, 0.0, 1.0, false},
	CldrUnit{'fluid-ounce-imperial', 'cubic-meter', 454609.0, 16000000000.0, 0.0, 1.0, false},
	CldrUnit{'fluid-ounce', 'cubic-meter', 473176473.0, 16000000000000.0, 0.0, 1.0, false},
	CldrUnit{'jigger', 'cubic-meter', 1419529419.0, 32000000000000.0, 0.0, 1.0, false},
	CldrUnit{'cup', 'cubic-meter', 473176473.0, 2000000000000.0, 0.0, 1.0, false},
	CldrUnit{'cup-imperial', 'cubic-meter', 454609.0, 1600000000.0, 0.0, 1.0, false},
	CldrUnit{'cup-metric', 'cubic-meter', 1.0, 4000.0, 0.0, 1.0, false},
	CldrUnit{'pint', 'cubic-meter', 473176473.0, 1000000000000.0, 0.0, 1.0, false},
	CldrUnit{'pint-metric', 'cubic-meter', 1.0, 2000.0, 0.0, 1.0, false},
	CldrUnit{'pint-imperial', 'cubic-meter', 454609.0, 800000000.0, 0.0, 1.0, false},
	CldrUnit{'quart', 'cubic-meter', 473176473.0, 500000000000.0, 0.0, 1.0, false},
	CldrUnit{'liter', 'cubic-meter', 1.0, 1000.0, 0.0, 1.0, true},
	CldrUnit{'quart-imperial', 'cubic-meter', 454609.0, 400000000.0, 0.0, 1.0, false},
	CldrUnit{'gallon', 'cubic-meter', 473176473.0, 125000000000.0, 0.0, 1.0, false},
	CldrUnit{'gallon-imperial', 'cubic-meter', 454609.0, 100000000.0, 0.0, 1.0, false},
	CldrUnit{'bushel', 'cubic-meter', 220244188543.0, 6250000000000.0, 0.0, 1.0, false},
	CldrUnit{'barrel', 'cubic-meter', 9936705933.0, 62500000000.0, 0.0, 1.0, false},
	CldrUnit{'dunam', 'square-meter', 1000.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'acre', 'square-meter', 316160658.0, 78125.0, 0.0, 1.0, false},
	CldrUnit{'hectare', 'square-meter', 10000.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'point', 'meter', 127.0, 360000.0, 0.0, 1.0, false},
	CldrUnit{'inch', 'meter', 127.0, 5000.0, 0.0, 1.0, false},
	CldrUnit{'foot', 'meter', 381.0, 1250.0, 0.0, 1.0, false},
	CldrUnit{'yard', 'meter', 1143.0, 1250.0, 0.0, 1.0, false},
	CldrUnit{'meter', 'meter', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'fathom', 'meter', 1143.0, 625.0, 0.0, 1.0, false},
	CldrUnit{'rod', 'meter', 12573.0, 2500.0, 0.0, 1.0, false},
	CldrUnit{'chain', 'meter', 12573.0, 625.0, 0.0, 1.0, false},
	CldrUnit{'furlong', 'meter', 25146.0, 125.0, 0.0, 1.0, false},
	CldrUnit{'mile', 'meter', 201168.0, 125.0, 0.0, 1.0, false},
	CldrUnit{'nautical-mile', 'meter', 1852.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'mile-scandinavian', 'meter', 10000.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'earth-radius', 'meter', 6378100.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'solar-radius', 'meter', 695700000.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'astronomical-unit', 'meter', 149597870700.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'light-year', 'meter', 9460730472580800.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'parsec', 'meter', 3.085677581491367e+16, 1.0, 0.0, 1.0, true},
	CldrUnit{'second', 'second', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'minute', 'second', 60.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'hour', 'second', 3600.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'day', 'second', 86400.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'day-person', 'second', 86400.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'week', 'second', 604800.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'week-person', 'second', 604800.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'fortnight', 'second', 1209600.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'month', 'year', 1.0, 12.0, 0.0, 1.0, false},
	CldrUnit{'month-person', 'year', 1.0, 12.0, 0.0, 1.0, false},
	CldrUnit{'quarter', 'year', 1.0, 4.0, 0.0, 1.0, false},
	CldrUnit{'year', 'year', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'year-person', 'year', 1.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'decade', 'year', 10.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'century', 'year', 100.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'night', 'night', 1.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'ampere', 'ampere', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'rankine', 'kelvin', 5.0, 9.0, 0.0, 1.0, false},
	CldrUnit{'fahrenheit', 'kelvin', 5.0, 9.0, 45967.0, 180.0, false},
	CldrUnit{'kelvin', 'kelvin', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'celsius', 'kelvin', 1.0, 1.0, 5463.0, 20.0, false},
	CldrUnit{'arc-second', 'revolution', 1.0, 1296000.0, 0.0, 1.0, false},
	CldrUnit{'arc-minute', 'revolution', 1.0, 21600.0, 0.0, 1.0, false},
	CldrUnit{'degree', 'revolution', 1.0, 360.0, 0.0, 1.0, false},
	CldrUnit{'radian', 'revolution', 65501488.0, 411557987.0, 0.0, 1.0, false},
	CldrUnit{'revolution', 'revolution', 1.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'item', 'item', 1.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'mole', 'item', 6.02214076e+23, 1.0, 0.0, 1.0, true},
	CldrUnit{'permyriad', 'part', 1.0, 10000.0, 0.0, 1.0, false},
	CldrUnit{'permille', 'part', 1.0, 1000.0, 0.0, 1.0, false},
	CldrUnit{'percent', 'part', 1.0, 100.0, 0.0, 1.0, false},
	CldrUnit{'karat', 'part', 1.0, 24.0, 0.0, 1.0, false},
	CldrUnit{'part', 'part', 1.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'bit', 'bit', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'byte', 'bit', 8.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'dot', 'pixel', 1.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'pixel', 'pixel', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'em', 'em', 1.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'hertz', 'revolution-per-second', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'dyne', 'kilogram-meter-per-square-second', 1.0, 100000.0, 0.0, 1.0, false},
	CldrUnit{'poundal', 'kilogram-meter-per-square-second', 17281869297.0, 125000000000.0, 0.0, 1.0, false},
	CldrUnit{'newton', 'kilogram-meter-per-square-second', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'pound-force', 'kilogram-meter-per-square-second', 8896443230521.0, 2000000000000.0, 0.0, 1.0, false},
	CldrUnit{'kilogram-force', 'kilogram-meter-per-square-second', 196133.0, 20000.0, 0.0, 1.0, false},
	CldrUnit{'pascal', 'kilogram-per-meter-square-second', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'bar', 'kilogram-per-meter-square-second', 100000.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'atmosphere', 'kilogram-per-meter-square-second', 101325.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'gasoline-energy-density', 'kilogram-per-meter-square-second', 32054108489.033012, 1.0, 0.0, 1.0, false},
	CldrUnit{'ofhg', 'kilogram-per-square-meter-square-second', 26664477483.0, 200000.0, 0.0, 1.0, false},
	CldrUnit{'electronvolt', 'kilogram-square-meter-per-square-second', 1.602177e-19, 1.0, 0.0, 1.0, false},
	CldrUnit{'joule', 'kilogram-square-meter-per-square-second', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'calorie', 'kilogram-square-meter-per-square-second', 523.0, 125.0, 0.0, 1.0, true},
	CldrUnit{'calorie-it', 'kilogram-square-meter-per-square-second', 10467.0, 2500.0, 0.0, 1.0, true},
	CldrUnit{'british-thermal-unit', 'kilogram-square-meter-per-square-second', 23722880951.0, 22500000.0, 0.0, 1.0, false},
	CldrUnit{'british-thermal-unit-it', 'kilogram-square-meter-per-square-second', 52752792631.0, 50000000.0, 0.0, 1.0, false},
	CldrUnit{'foodcalorie', 'kilogram-square-meter-per-square-second', 4184.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'therm-us', 'kilogram-square-meter-per-square-second', 105480400.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'watt', 'kilogram-square-meter-per-cubic-second', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'horsepower', 'kilogram-square-meter-per-cubic-second', 745.6998715822702, 1.0, 0.0, 1.0, false},
	CldrUnit{'solar-luminosity', 'kilogram-square-meter-per-cubic-second', 3.828e+26, 1.0, 0.0, 1.0, false},
	CldrUnit{'volt', 'kilogram-square-meter-per-cubic-second-ampere', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'ohm', 'kilogram-square-meter-per-cubic-second-square-ampere', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'coulomb', 'second-ampere', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'farad', 'pow4-second-square-ampere-per-kilogram-square-meter', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'henry', 'kilogram-square-meter-per-square-second-square-ampere', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'siemens', 'cubic-second-square-ampere-per-kilogram-square-meter', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'becquerel', 'per-second', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'gray', 'square-meter-per-square-second', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'sievert', 'square-meter-per-square-second', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'katal', 'item-per-second', 6.02214076e+23, 1.0, 0.0, 1.0, false},
	CldrUnit{'steradian', 'square-revolution', 0.025330295910584444, 1.0, 0.0, 1.0, false},
	CldrUnit{'knot', 'meter-per-second', 463.0, 900.0, 0.0, 1.0, false},
	CldrUnit{'light-speed', 'meter-per-second', 299792458.0, 1.0, 0.0, 1.0, false},
	CldrUnit{'tesla', 'kilogram-per-square-second-ampere', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'weber', 'kilogram-square-meter-per-square-second-ampere', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'g-force', 'meter-per-square-second', 196133.0, 20000.0, 0.0, 1.0, false},
	CldrUnit{'lux', 'candela-per-square-meter', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'lumen', 'candela-square-meter-per-square-meter', 1.0, 1.0, 0.0, 1.0, true},
	CldrUnit{'ofglucose', 'item-per-kilogram', 3.342742283480345e+24, 1.0, 0.0, 1.0, false},
	CldrUnit{'rin', 'meter', 1.0, 30250.0, 0.0, 1.0, false},
	CldrUnit{'sun', 'meter', 2.0, 605.0, 0.0, 1.0, false},
	CldrUnit{'shaku-length', 'meter', 4.0, 121.0, 0.0, 1.0, false},
	CldrUnit{'shaku-cloth', 'meter', 5.0, 121.0, 0.0, 1.0, false},
	CldrUnit{'ken', 'meter', 24.0, 121.0, 0.0, 1.0, false},
	CldrUnit{'jo-jp', 'meter', 40.0, 121.0, 0.0, 1.0, false},
	CldrUnit{'ri-jp', 'meter', 51840.0, 121.0, 0.0, 1.0, false},
	CldrUnit{'bu-jp', 'square-meter', 400.0, 121.0, 0.0, 1.0, false},
	CldrUnit{'se-jp', 'square-meter', 12000.0, 121.0, 0.0, 1.0, false},
	CldrUnit{'cho', 'square-meter', 1200000.0, 121.0, 0.0, 1.0, false},
	CldrUnit{'kosaji', 'cubic-meter', 1.0, 200000.0, 0.0, 1.0, false},
	CldrUnit{'osaji', 'cubic-meter', 3.0, 200000.0, 0.0, 1.0, false},
	CldrUnit{'cup-jp', 'cubic-meter', 1.0, 10000.0, 0.0, 1.0, false},
	CldrUnit{'shaku', 'cubic-meter', 2401.0, 133100000.0, 0.0, 1.0, false},
	CldrUnit{'sai', 'cubic-meter', 2401.0, 1331000000.0, 0.0, 1.0, false},
	CldrUnit{'to-jp', 'cubic-meter', 2401.0, 133100.0, 0.0, 1.0, false},
	CldrUnit{'koku', 'cubic-meter', 2401.0, 13310.0, 0.0, 1.0, false},
	CldrUnit{'fun', 'kilogram', 3.0, 8000.0, 0.0, 1.0, false},
]
