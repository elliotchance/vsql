-- # CONVERT_UNIT is a vsql extension (V418-01) that converts a value from one
-- # unit to another. The names of the units are the unit identifiers of
-- # Unicode CLDR.

-- # Length, with an SI prefix (kilometer), and back.
VALUES ROW(CONVERT_UNIT(10, 'kilometer', 'mile'), CONVERT_UNIT(1, 'mile', 'kilometer'), CONVERT_UNIT(12, 'inch', 'foot'), CONVERT_UNIT(1, 'nautical-mile', 'meter'), CONVERT_UNIT(1, 'light-year', 'kilometer'));
-- COL1: 6.213711922373e0 COL2: 1.609344e0 COL3: 1e0 COL4: 1852e0 COL5: 9.46073047258e+12

-- # Mass.
VALUES ROW(CONVERT_UNIT(1, 'pound', 'kilogram'), CONVERT_UNIT(1, 'kilogram', 'pound'), CONVERT_UNIT(16, 'ounce', 'pound'), CONVERT_UNIT(2500, 'milligram', 'gram'), CONVERT_UNIT(1, 'stone', 'pound'));
-- COL1: 0.45359237e0 COL2: 2.204622621849e0 COL3: 1e0 COL4: 2.5e0 COL5: 14e0

-- # A temperature has an offset as well as a factor.
VALUES ROW(CONVERT_UNIT(100, 'celsius', 'fahrenheit'), CONVERT_UNIT(212, 'fahrenheit', 'celsius'), CONVERT_UNIT(-40, 'celsius', 'fahrenheit'), CONVERT_UNIT(0, 'kelvin', 'celsius'), CONVERT_UNIT(32, 'fahrenheit', 'kelvin'), CONVERT_UNIT(0, 'rankine', 'fahrenheit'));
-- COL1: 212e0 COL2: 100e0 COL3: -40e0 COL4: -273.15e0 COL5: 273.15e0 COL6: -459.67e0

-- # Volume, which has the base unit cubic-meter, and area.
VALUES ROW(CONVERT_UNIT(1, 'gallon', 'liter'), CONVERT_UNIT(1, 'gallon-imperial', 'liter'), CONVERT_UNIT(1, 'cubic-meter', 'liter'), CONVERT_UNIT(1000, 'cubic-centimeter', 'milliliter'), CONVERT_UNIT(1, 'acre', 'square-meter'), CONVERT_UNIT(1, 'hectare', 'square-kilometer'));
-- COL1: 3.785411784e0 COL2: 4.54609e0 COL3: 1000e0 COL4: 1000e0 COL5: 4046.8564224e0 COL6: 0.01e0

-- # Compound units, with "per", powers and a number.
VALUES ROW(CONVERT_UNIT(100, 'kilometer-per-hour', 'mile-per-hour'), CONVERT_UNIT(1, 'knot', 'kilometer-per-hour'), CONVERT_UNIT(1, 'kilowatt-hour', 'joule'), CONVERT_UNIT(1, 'meter-per-square-second', 'g-force'), CONVERT_UNIT(10, 'liter-per-100-kilometer', 'liter-per-kilometer'), CONVERT_UNIT(1, 'pow4-meter', 'pow4-centimeter'));
-- COL1: 62.137119223733e0 COL2: 1.852e0 COL3: 3.6e+06 COL4: 0.101971621298e0 COL5: 0.1e0 COL6: 1e+08

-- # Every unit after "per" divides. The CLDR units "ofhg" and "ofglucose" are
-- # only used in a product.
VALUES ROW(CONVERT_UNIT(1, 'meter-per-second-second', 'meter-per-square-second'), CONVERT_UNIT(1, 'millimeter-ofhg', 'pascal'), CONVERT_UNIT(1, 'inch-ofhg', 'kilopascal'), CONVERT_UNIT(100, 'milligram-ofglucose-per-deciliter', 'millimole-per-liter'));
-- COL1: 1e0 COL2: 133.322387415e0 COL3: 3.386388640341e0 COL4: 5.550754153213e0

-- # Binary and SI prefixes, time, angles and a CLDR base unit that is not
-- # SI (year).
VALUES ROW(CONVERT_UNIT(1, 'kibibyte', 'byte'), CONVERT_UNIT(1, 'megabit', 'kilobyte'), CONVERT_UNIT(1, 'day', 'minute'), CONVERT_UNIT(180, 'degree', 'radian'), CONVERT_UNIT(1, 'year', 'month'), CONVERT_UNIT(1, 'per-second', 'becquerel'));
-- COL1: 1024e0 COL2: 125e0 COL3: 1440e0 COL4: 3.14159265359e0 COL5: 12e0 COL6: 1e0

-- # The case of a name is not important. The value can be any number type.
VALUES ROW(CONVERT_UNIT(1, 'KiloMeter', 'METER'), CONVERT_UNIT(CAST(1.5 AS DECIMAL(3, 1)), 'Foot', 'inch'), CONVERT_UNIT(CAST(2 AS SMALLINT), 'minute', 'second'), CONVERT_UNIT(CAST(1 AS REAL), 'yard', 'foot'));
-- COL1: 1000e0 COL2: 18e0 COL3: 120e0 COL4: 3e0

-- # Only a simple unit has an offset, so a temperature in a compound unit is
-- # only a factor.
VALUES ROW(CONVERT_UNIT(1, 'celsius-per-second', 'kelvin-per-second'), CONVERT_UNIT(1, 'fahrenheit-per-second', 'kelvin-per-second'));
-- COL1: 1e0 COL2: 0.555555555556e0

-- # The result is always a DOUBLE PRECISION.
/* types */
VALUES CONVERT_UNIT(1, 'meter', 'meter');
-- COL1: 1e0 (DOUBLE PRECISION)

-- # An unknown unit is an error, including a prefix on a unit that is not
-- # prefixable, a power or "per" without a unit, and "and".
VALUES CONVERT_UNIT(1, 'kilometre', 'mile');
VALUES CONVERT_UNIT(1, 'meter', 'km');
VALUES CONVERT_UNIT(1, 'kilomile', 'meter');
VALUES CONVERT_UNIT(1, 'per', 'meter');
VALUES CONVERT_UNIT(1, 'square', 'meter');
VALUES CONVERT_UNIT(1, 'meter-per', 'meter');
VALUES CONVERT_UNIT(1, 'meter-per-per-second', 'meter');
VALUES CONVERT_UNIT(1, 'foot-and-inch', 'meter');
VALUES CONVERT_UNIT(1, 'pow16-meter', 'meter');
VALUES CONVERT_UNIT(1, 'liter-per-0-kilometer', 'meter');
VALUES CONVERT_UNIT(1, 'beaufort', 'knot');
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: kilometre
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: km
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: kilomile
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: per
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: square
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: meter-per
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: meter-per-per-second
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: foot-and-inch
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: pow16-meter
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: liter-per-0-kilometer
-- error 22023: invalid parameter value: CONVERT_UNIT: unknown unit: beaufort

-- # Units that have different base units are an error.
VALUES CONVERT_UNIT(1, 'kilometer', 'second');
VALUES CONVERT_UNIT(1, 'square-meter', 'meter');
VALUES CONVERT_UNIT(1, 'meter-per-second', 'meter-second');
VALUES CONVERT_UNIT(1, 'month', 'day');
VALUES CONVERT_UNIT(1, 'meter', 'meter-second');
-- error 22023: invalid parameter value: CONVERT_UNIT: cannot convert kilometer to second
-- error 22023: invalid parameter value: CONVERT_UNIT: cannot convert square-meter to meter
-- error 22023: invalid parameter value: CONVERT_UNIT: cannot convert meter-per-second to meter-second
-- error 22023: invalid parameter value: CONVERT_UNIT: cannot convert month to day
-- error 22023: invalid parameter value: CONVERT_UNIT: cannot convert meter to meter-second

-- # A result that is too large for a DOUBLE PRECISION is an error.
VALUES CONVERT_UNIT(1e308, 'kilometer', 'millimeter');
-- error 22003: numeric value out of range

-- # NULL in any argument is NULL.
VALUES ROW(CONVERT_UNIT(CAST(NULL AS DOUBLE PRECISION), 'meter', 'foot'), CONVERT_UNIT(1, CAST(NULL AS VARCHAR(10)), 'foot'), CONVERT_UNIT(1, 'meter', CAST(NULL AS VARCHAR(10))));
-- COL1: NULL COL2: NULL COL3: NULL

-- # CONVERT_UNIT is flagged as V418-01.
/* flags */
VALUES CONVERT_UNIT(10, 'kilometer', 'mile');
-- #flags F641, F661, V418-01
-- COL1: 6.213711922373e0
