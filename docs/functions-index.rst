.. vernacular: checked

Functions
=========

:doc:`functions` has each function of vsql. It shows the types that each
function accepts, what it returns, and how it compares to the SQL standard and
to other databases.

If you know the functions of another database or of a spreadsheet,
:doc:`compatibility` shows how to write each of them in vsql.

To add a function that is not built in, see :ref:`language-v:Custom Functions`.

.. toctree::
   :maxdepth: 2

   functions.rst
   compatibility.rst

Function Index
--------------

This table has each function, in alphabetical order. A function in italics is
another name for a function, and does the same thing. ``VSQL.FUNCTIONS`` (see
:doc:`vsql-schema`) has the same descriptions:

.. list-table::
   :header-rows: 1
   :widths: 25 50 25

   * - Function
     - Description
     - Category
   * - :ref:`ABS <functions-arithmetic:ABS>`
     - Absolute value
     - Arithmetic
   * - :ref:`ACOS <functions-trigonometric:ACOS>`
     - Inverse (arc) cosine
     - Trigonometric
   * - :ref:`ACOSH <functions-trigonometric:ACOSH>`
     - Inverse hyperbolic cosine
     - Trigonometric
   * - :ref:`AGE <functions-date-and-time:AGE>`
     - Years and months between two timestamps
     - Date and Time
   * - :ref:`ANY <functions-aggregate:ANY>`
     - ``TRUE`` if any value is ``TRUE``
     - Aggregate
   * - :ref:`ANY_VALUE <functions-aggregate:ANY_VALUE>`
     - Any one value of the group
     - Aggregate
   * - :ref:`APPEND_FILE <functions-file:APPEND_FILE>`
     - Add text to the end of a file
     - File
   * - :ref:`ARG_MAX <functions-aggregate:ARG_MAX>`
     - Value of the row with the highest key
     - Aggregate
   * - :ref:`ARG_MIN <functions-aggregate:ARG_MIN>`
     - Value of the row with the lowest key
     - Aggregate
   * - :ref:`ASIN <functions-trigonometric:ASIN>`
     - Inverse (arc) sine
     - Trigonometric
   * - :ref:`ASINH <functions-trigonometric:ASINH>`
     - Inverse hyperbolic sine
     - Trigonometric
   * - :ref:`ATAN <functions-trigonometric:ATAN>`
     - Inverse (arc) tangent
     - Trigonometric
   * - :ref:`ATAN2 <functions-trigonometric:ATAN2>`
     - Angle of the point (X, Y) from the x axis
     - Trigonometric
   * - :ref:`ATANH <functions-trigonometric:ATANH>`
     - Inverse hyperbolic tangent
     - Trigonometric
   * - :ref:`AVG <functions-aggregate:AVG>`
     - Average value
     - Aggregate
   * - :ref:`BASE64_TO_BINARY <functions-encoding:BASE64_TO_BINARY>`
     - Convert base64 text to a binary string
     - Encoding
   * - :ref:`BASE_TO_INTEGER <functions-number-base:BASE_TO_INTEGER>`
     - Read an integer in a radix from 2 to 36
     - Number Base
   * - :ref:`BINARY_TO_BASE64 <functions-encoding:BINARY_TO_BASE64>`
     - Convert a binary string to base64 text
     - Encoding
   * - :ref:`BINARY_TO_HEX <functions-encoding:BINARY_TO_HEX>`
     - Convert a binary string to hexadecimal digits
     - Encoding
   * - :ref:`BINARY_TO_IP <functions-ip:BINARY_TO_IP>`
     - Convert 4 or 16 octets to an IP address string
     - IP Address
   * - :ref:`BINARY_TO_TEXT <functions-encoding:BINARY_TO_TEXT>`
     - Convert UTF-8 octets to text
     - Encoding
   * - :ref:`BINARY_TO_UUID <functions-uuid:BINARY_TO_UUID>`
     - Convert 16 octets to a UUID string
     - UUID
   * - :ref:`BIT_AND <functions-aggregate:BIT_AND>`
     - Bitwise AND of the values
     - Aggregate
   * - :ref:`BIT_OR <functions-aggregate:BIT_OR>`
     - Bitwise OR of the values
     - Aggregate
   * - :ref:`BIT_XOR <functions-aggregate:BIT_XOR>`
     - Bitwise exclusive OR of the values
     - Aggregate
   * - :ref:`BTRIM <functions-string:BTRIM>`
     - Remove characters from both ends of a string
     - String
   * - :ref:`BUILD_COMMIT <functions-build:BUILD_COMMIT>`
     - Git commit of the vsql release
     - Build
   * - :ref:`BUILD_C_COMPILER <functions-build:BUILD_C_COMPILER>`
     - C compiler that compiled vsql
     - Build
   * - :ref:`BUILD_DATE <functions-build:BUILD_DATE>`
     - Date that vsql was compiled
     - Build
   * - :ref:`BUILD_VERSION <functions-build:BUILD_VERSION>`
     - Release of vsql
     - Build
   * - :ref:`BUILD_V_COMMIT <functions-build:BUILD_V_COMMIT>`
     - Commit of the V compiler
     - Build
   * - :ref:`BUILD_V_VERSION <functions-build:BUILD_V_VERSION>`
     - Version of the V compiler
     - Build
   * - :ref:`CBRT <functions-exponent-and-logarithm:CBRT>`
     - Cube root
     - Exponent and Logarithm
   * - :ref:`CEIL <functions-rounding:CEIL>`
     - Round up to an integer
     - Rounding
   * - :alias:`CEILING <functions-rounding:CEILING>`
     - Same as ``CEIL``
     - Rounding
   * - :alias:`CHARACTER_LENGTH <functions-string:CHARACTER_LENGTH>`
     - Same as ``CHAR_LENGTH``
     - String
   * - :ref:`CHAR_LENGTH <functions-string:CHAR_LENGTH>`
     - Number of characters in a string
     - String
   * - :ref:`CHR <functions-encoding:CHR>`
     - Character with a Unicode code point
     - Encoding
   * - :ref:`COALESCE <functions-conditional:COALESCE>`
     - First value that is not ``NULL``
     - Conditional
   * - :ref:`COMPRESS <functions-compression:COMPRESS>`
     - Compress a binary string with gzip
     - Compression
   * - :ref:`CONCAT <functions-string:CONCAT>`
     - Join strings, skipping ``NULL``
     - String
   * - :ref:`CONCAT_WS <functions-string:CONCAT_WS>`
     - Join strings with a separator, skipping ``NULL``
     - String
   * - :ref:`CONVERT <functions-string:CONVERT>`
     - Convert the encoding of a string
     - String
   * - :ref:`CONVERT_UNIT <functions-units:CONVERT_UNIT>`
     - Convert a value between units of measure
     - Unit
   * - :ref:`CORR <functions-statistical:CORR>`
     - Correlation coefficient
     - Statistical
   * - :ref:`COS <functions-trigonometric:COS>`
     - Cosine
     - Trigonometric
   * - :ref:`COSH <functions-trigonometric:COSH>`
     - Hyperbolic cosine
     - Trigonometric
   * - :ref:`COUNT <functions-aggregate:COUNT>`
     - Number of rows or values
     - Aggregate
   * - :ref:`COVAR_POP <functions-statistical:COVAR_POP>`
     - Population covariance
     - Statistical
   * - :ref:`COVAR_SAMP <functions-statistical:COVAR_SAMP>`
     - Sample covariance
     - Statistical
   * - :ref:`CUME_DIST <functions-aggregate:CUME_DIST>`
     - Cumulative distribution of a hypothetical row
     - Aggregate
   * - :ref:`CURRENT_CATALOG <functions-session:CURRENT_CATALOG>`
     - Name of the current catalog
     - Session
   * - :ref:`CURRENT_DATE <functions-date-and-time:CURRENT_DATE>`
     - Current date
     - Date and Time
   * - :ref:`CURRENT_SCHEMA <functions-session:CURRENT_SCHEMA>`
     - Name of the current schema
     - Session
   * - :ref:`CURRENT_TIME <functions-date-and-time:CURRENT_TIME>`
     - Current time with the time zone
     - Date and Time
   * - :ref:`CURRENT_TIMESTAMP <functions-date-and-time:CURRENT_TIMESTAMP>`
     - Current date and time with the time zone
     - Date and Time
   * - :ref:`CURRVAL <functions-sequences:CURRVAL>`
     - Last value of a sequence in this session
     - Sequence
   * - :ref:`DATE_TRUNC <functions-date-and-time:DATE_TRUNC>`
     - Round a datetime down to the start of a unit
     - Date and Time
   * - :ref:`DECOMPRESS <functions-compression:DECOMPRESS>`
     - Decompress a gzip binary string
     - Compression
   * - :ref:`DECRYPT <functions-encryption:DECRYPT>`
     - Decrypt the data of ENCRYPT with a key
     - Encryption
   * - :ref:`DECRYPT_AES <functions-encryption:DECRYPT_AES>`
     - Decrypt the base64 text of ENCRYPT_AES
     - Encryption
   * - :ref:`DEGREES <functions-trigonometric:DEGREES>`
     - Radians to degrees
     - Trigonometric
   * - :ref:`DELETE_FILE <functions-file:DELETE_FILE>`
     - Delete a file
     - File
   * - :ref:`DENSE_RANK <functions-aggregate:DENSE_RANK>`
     - Rank of a hypothetical row, without gaps
     - Aggregate
   * - :ref:`DIAGNOSTICS <functions-diagnostics:DIAGNOSTICS>`
     - Any item of the diagnostics area of the previous statement
     - Diagnostics
   * - :ref:`DIR_EXISTS <functions-file:DIR_EXISTS>`
     - If a directory exists
     - File
   * - :ref:`ENCRYPT <functions-encryption:ENCRYPT>`
     - Encrypt a value with a key and a method
     - Encryption
   * - :ref:`ENCRYPT_AES <functions-encryption:ENCRYPT_AES>`
     - Encrypt text with AES_256_GCM as base64
     - Encryption
   * - :ref:`ENDS_WITH <functions-string:ENDS_WITH>`
     - Whether a string ends with a suffix
     - String
   * - :ref:`ERF <functions-error-and-gamma:ERF>`
     - Error function
     - Error and Gamma
   * - :ref:`ERFC <functions-error-and-gamma:ERFC>`
     - Complementary error function
     - Error and Gamma
   * - :ref:`ERROR <functions-utility:ERROR>`
     - Fail the statement with a message
     - Utility
   * - :ref:`EVERY <functions-aggregate:EVERY>`
     - ``TRUE`` if every value is ``TRUE``
     - Aggregate
   * - :ref:`EXP <functions-exponent-and-logarithm:EXP>`
     - *e* raised to a power
     - Exponent and Logarithm
   * - :ref:`EXPLAIN <functions-diagnostics:EXPLAIN>`
     - The plan of a statement
     - Diagnostics
   * - :ref:`EXTRACT <functions-date-and-time:EXTRACT>`
     - One field of a datetime
     - Date and Time
   * - :ref:`FACTORIAL <functions-arithmetic:FACTORIAL>`
     - Factorial of an integer
     - Arithmetic
   * - :ref:`FILE_EXISTS <functions-file:FILE_EXISTS>`
     - If a file exists
     - File
   * - :ref:`FILE_SIZE <functions-file:FILE_SIZE>`
     - Size of a file in octets
     - File
   * - :ref:`FLOOR <functions-rounding:FLOOR>`
     - Round down to an integer
     - Rounding
   * - :ref:`FORMAT <functions-string:FORMAT>`
     - Build a string from a template
     - String
   * - :ref:`FORMAT_SIZE <functions-utility:FORMAT_SIZE>`
     - Format a number of bytes as a size
     - Utility
   * - :ref:`GAMMA <functions-error-and-gamma:GAMMA>`
     - Gamma function
     - Error and Gamma
   * - :ref:`GCD <functions-arithmetic:GCD>`
     - Greatest common divisor
     - Arithmetic
   * - :ref:`GENERATE_SERIES <functions-series:GENERATE_SERIES>`
     - Rows from a start to a stop, by a step
     - Series
   * - :ref:`GENERATE_UUID_V4 <functions-uuid:GENERATE_UUID_V4>`
     - Generate a random (version 4) UUID
     - UUID
   * - :ref:`GENERATE_UUID_V7 <functions-uuid:GENERATE_UUID_V7>`
     - Generate a time-ordered (version 7) UUID
     - UUID
   * - :ref:`GREATEST <functions-conditional:GREATEST>`
     - Greatest of the values
     - Conditional
   * - :ref:`HASH <functions-hash:HASH>`
     - Digest of a value with a hash method
     - Hash
   * - :ref:`HEX_TO_BINARY <functions-encoding:HEX_TO_BINARY>`
     - Convert hexadecimal digits to a binary string
     - Encoding
   * - :ref:`HEX_TO_INTEGER <functions-number-base:HEX_TO_INTEGER>`
     - Read a hexadecimal integer
     - Number Base
   * - :ref:`IF <functions-conditional:IF>`
     - One value if a condition is true, otherwise another
     - Conditional
   * - :ref:`INITCAP <functions-string:INITCAP>`
     - Capitalize the first letter of each word
     - String
   * - :ref:`INTEGER_TO_BASE <functions-number-base:INTEGER_TO_BASE>`
     - Write an integer in a radix from 2 to 36
     - Number Base
   * - :ref:`INTEGER_TO_HEX <functions-number-base:INTEGER_TO_HEX>`
     - Write an integer in hexadecimal
     - Number Base
   * - :ref:`IP_IN_RANGE <functions-ip:IP_IN_RANGE>`
     - Whether an IP address is in a CIDR range
     - IP Address
   * - :ref:`IP_TO_BINARY <functions-ip:IP_TO_BINARY>`
     - Convert an IP address string to 4 or 16 octets
     - IP Address
   * - :ref:`IS_IPV4 <functions-ip:IS_IPV4>`
     - Whether a string is an IPv4 address
     - IP Address
   * - :ref:`IS_IPV6 <functions-ip:IS_IPV6>`
     - Whether a string is an IPv6 address
     - IP Address
   * - :ref:`JSON <functions-json:JSON>`
     - Parse JSON text
     - JSON
   * - :ref:`JSON_ARRAY <functions-json:JSON_ARRAY>`
     - Make a JSON array
     - JSON
   * - :ref:`JSON_ARRAYAGG <functions-json:JSON_ARRAYAGG>`
     - Make a JSON array of the values of a group
     - JSON
   * - :ref:`JSON_EXISTS <functions-json:JSON_EXISTS>`
     - Whether an SQL/JSON path finds an item
     - JSON
   * - :ref:`JSON_OBJECT <functions-json:JSON_OBJECT>`
     - Make a JSON object
     - JSON
   * - :ref:`JSON_OBJECTAGG <functions-json:JSON_OBJECTAGG>`
     - Make a JSON object of the members of a group
     - JSON
   * - :ref:`JSON_QUERY <functions-json:JSON_QUERY>`
     - The JSON value that an SQL/JSON path finds
     - JSON
   * - :ref:`JSON_SCALAR <functions-json:JSON_SCALAR>`
     - Make a JSON scalar from a value
     - JSON
   * - :ref:`JSON_SERIALIZE <functions-json:JSON_SERIALIZE>`
     - JSON text of a JSON value
     - JSON
   * - :ref:`JSON_TABLE <functions-json:JSON_TABLE>`
     - A table of the items that an SQL/JSON path finds
     - JSON
   * - :ref:`JSON_VALUE <functions-json:JSON_VALUE>`
     - The scalar that an SQL/JSON path finds
     - JSON
   * - :ref:`LASTVAL <functions-sequences:LASTVAL>`
     - Last value taken from any sequence in this session
     - Sequence
   * - :ref:`LAST_DAY <functions-date-and-time:LAST_DAY>`
     - Last day of the month of a date
     - Date and Time
   * - :ref:`LCM <functions-arithmetic:LCM>`
     - Least common multiple
     - Arithmetic
   * - :ref:`LEAST <functions-conditional:LEAST>`
     - Least of the values
     - Conditional
   * - :ref:`LEFT <functions-string:LEFT>`
     - First characters or octets of a string
     - String
   * - :ref:`LENGTH <functions-string:LENGTH>`
     - Number of characters in a string, or bytes in a binary string
     - String
   * - :ref:`LEVENSHTEIN <functions-fuzzy-matching:LEVENSHTEIN>`
     - Edit distance between two strings
     - Fuzzy Matching
   * - :ref:`LGAMMA <functions-error-and-gamma:LGAMMA>`
     - Natural logarithm of the gamma function
     - Error and Gamma
   * - :ref:`LIKE_ESCAPE <functions-quoting-and-escaping:LIKE_ESCAPE>`
     - Escape the special characters of a LIKE pattern
     - Quoting and Escaping
   * - :ref:`LISTAGG <functions-aggregate:LISTAGG>`
     - Join the group's strings into one
     - Aggregate
   * - :ref:`LN <functions-exponent-and-logarithm:LN>`
     - Natural logarithm
     - Exponent and Logarithm
   * - :ref:`LOCALTIME <functions-date-and-time:LOCALTIME>`
     - Current time without a time zone
     - Date and Time
   * - :ref:`LOCALTIMESTAMP <functions-date-and-time:LOCALTIMESTAMP>`
     - Current date and time without a time zone
     - Date and Time
   * - :ref:`LOG <functions-exponent-and-logarithm:LOG>`
     - Logarithm in any base
     - Exponent and Logarithm
   * - :ref:`LOG10 <functions-exponent-and-logarithm:LOG10>`
     - Logarithm in base 10
     - Exponent and Logarithm
   * - :ref:`LOWER <functions-string:LOWER>`
     - Convert a string to lower case
     - String
   * - :ref:`LPAD <functions-string:LPAD>`
     - Pad the start of a string
     - String
   * - :ref:`LTRIM <functions-string:LTRIM>`
     - Remove characters from the start of a string
     - String
   * - :ref:`MAKE_DATE <functions-date-and-time:MAKE_DATE>`
     - Date from its year, month and day
     - Date and Time
   * - :ref:`MAKE_DIR <functions-file:MAKE_DIR>`
     - Create a directory
     - File
   * - :ref:`MAKE_INTERVAL <functions-date-and-time:MAKE_INTERVAL>`
     - Build an interval from numbers
     - Date and Time
   * - :ref:`MAKE_TIME <functions-date-and-time:MAKE_TIME>`
     - Time from its hour, minute and second
     - Date and Time
   * - :ref:`MAKE_TIMESTAMP <functions-date-and-time:MAKE_TIMESTAMP>`
     - Timestamp from its fields
     - Date and Time
   * - :ref:`MAKE_TIMESTAMPTZ <functions-date-and-time:MAKE_TIMESTAMPTZ>`
     - Timestamp with a time zone from its fields
     - Date and Time
   * - :ref:`MAX <functions-aggregate:MAX>`
     - Maximum value
     - Aggregate
   * - :ref:`MD5 <functions-hash:MD5>`
     - MD5 digest in hexadecimal
     - Hash
   * - :ref:`MEDIAN <functions-aggregate:MEDIAN>`
     - Middle value
     - Aggregate
   * - :ref:`MESSAGE_TEXT <functions-diagnostics:MESSAGE_TEXT>`
     - Message of an error or warning of the previous statement
     - Diagnostics
   * - :ref:`MIN <functions-aggregate:MIN>`
     - Minimum value
     - Aggregate
   * - :ref:`MIN_SCALE <functions-rounding:MIN_SCALE>`
     - Fewest decimal places a number needs
     - Rounding
   * - :ref:`MOD <functions-arithmetic:MOD>`
     - Remainder of a division
     - Arithmetic
   * - :ref:`MODE <functions-aggregate:MODE>`
     - Most frequent value
     - Aggregate
   * - :ref:`NORMALIZE <functions-string:NORMALIZE>`
     - Unicode normalization
     - String
   * - :ref:`NOW <functions-date-and-time:NOW>`
     - Wall clock time when it is called
     - Date and Time
   * - :ref:`NULLIF <functions-conditional:NULLIF>`
     - ``NULL`` if two values are equal
     - Conditional
   * - :ref:`OCCURRENCES_REGEX <functions-string:OCCURRENCES_REGEX>`
     - How many times a regular expression matches
     - String
   * - :ref:`OCTET_LENGTH <functions-string:OCTET_LENGTH>`
     - Length of a string in bytes
     - String
   * - :ref:`OVERLAY <functions-string:OVERLAY>`
     - Replace part of a string
     - String
   * - :ref:`PARSE_SIZE <functions-utility:PARSE_SIZE>`
     - Convert a size to a number of bytes
     - Utility
   * - :ref:`PERCENTILE_CONT <functions-aggregate:PERCENTILE_CONT>`
     - Interpolated value at a fraction of the sorted values
     - Aggregate
   * - :ref:`PERCENTILE_DISC <functions-aggregate:PERCENTILE_DISC>`
     - Value at a fraction of the sorted values
     - Aggregate
   * - :ref:`PERCENT_RANK <functions-aggregate:PERCENT_RANK>`
     - Relative rank of a hypothetical row
     - Aggregate
   * - :ref:`PI <functions-trigonometric:PI>`
     - The constant π
     - Trigonometric
   * - :ref:`POSITION <functions-string:POSITION>`
     - Where a string first appears in another
     - String
   * - :ref:`POSITION_REGEX <functions-string:POSITION_REGEX>`
     - Where a regular expression matches
     - String
   * - :ref:`POWER <functions-exponent-and-logarithm:POWER>`
     - A number raised to a power
     - Exponent and Logarithm
   * - :ref:`PRODUCT <functions-aggregate:PRODUCT>`
     - Every value multiplied together
     - Aggregate
   * - :ref:`QUOTE <functions-quoting-and-escaping:QUOTE>`
     - An SQL literal for a value
     - Quoting and Escaping
   * - :ref:`QUOTE_IDENT <functions-quoting-and-escaping:QUOTE_IDENT>`
     - A delimited identifier for a name
     - Quoting and Escaping
   * - :ref:`RADIANS <functions-trigonometric:RADIANS>`
     - Degrees to radians
     - Trigonometric
   * - :ref:`RANDOM <functions-random:RANDOM>`
     - Random number from 0 to less than 1, or in a range
     - Random
   * - :ref:`RANDOM_BINARY <functions-random:RANDOM_BINARY>`
     - Random bytes
     - Random
   * - :ref:`RANDOM_NORMAL <functions-random:RANDOM_NORMAL>`
     - Normally distributed random number
     - Random
   * - :ref:`RANK <functions-aggregate:RANK>`
     - Rank of a hypothetical row
     - Aggregate
   * - :ref:`READ_DIR <functions-file:READ_DIR>`
     - Files and directories in a directory
     - File
   * - :ref:`READ_FILE <functions-file:READ_FILE>`
     - Text of a file
     - File
   * - :ref:`REGR_AVGX <functions-statistical:REGR_AVGX>`
     - Average of X
     - Statistical
   * - :ref:`REGR_AVGY <functions-statistical:REGR_AVGY>`
     - Average of Y
     - Statistical
   * - :ref:`REGR_COUNT <functions-statistical:REGR_COUNT>`
     - Number of rows where X and Y are not ``NULL``
     - Statistical
   * - :ref:`REGR_INTERCEPT <functions-statistical:REGR_INTERCEPT>`
     - Y intercept of the least-squares line
     - Statistical
   * - :ref:`REGR_R2 <functions-statistical:REGR_R2>`
     - Coefficient of determination
     - Statistical
   * - :ref:`REGR_SLOPE <functions-statistical:REGR_SLOPE>`
     - Slope of the least-squares line
     - Statistical
   * - :ref:`REGR_SXX <functions-statistical:REGR_SXX>`
     - Sum of squares of X
     - Statistical
   * - :ref:`REGR_SXY <functions-statistical:REGR_SXY>`
     - Sum of products of X and Y
     - Statistical
   * - :ref:`REGR_SYY <functions-statistical:REGR_SYY>`
     - Sum of squares of Y
     - Statistical
   * - :ref:`REMOVE_DIR <functions-file:REMOVE_DIR>`
     - Remove an empty directory
     - File
   * - :ref:`REPEAT <functions-string:REPEAT>`
     - Repeat a string
     - String
   * - :ref:`REPLACE <functions-string:REPLACE>`
     - Replace every occurrence in a string
     - String
   * - :ref:`RETURNED_SQLSTATE <functions-diagnostics:RETURNED_SQLSTATE>`
     - SQLSTATE of an error or warning of the previous statement
     - Diagnostics
   * - :ref:`REVERSE <functions-string:REVERSE>`
     - Characters or octets in the opposite order
     - String
   * - :ref:`RIGHT <functions-string:RIGHT>`
     - Last characters or octets of a string
     - String
   * - :ref:`ROUND <functions-rounding:ROUND>`
     - Round to the nearest integer or decimal place
     - Rounding
   * - :ref:`ROW_COUNT <functions-diagnostics:ROW_COUNT>`
     - Rows changed by the previous statement
     - Diagnostics
   * - :ref:`RPAD <functions-string:RPAD>`
     - Pad the end of a string
     - String
   * - :ref:`RTRIM <functions-string:RTRIM>`
     - Remove characters from the end of a string
     - String
   * - :ref:`SHA1 <functions-hash:SHA1>`
     - SHA-1 digest in hexadecimal
     - Hash
   * - :ref:`SHA256 <functions-hash:SHA256>`
     - SHA-256 digest in hexadecimal
     - Hash
   * - :ref:`SHA512 <functions-hash:SHA512>`
     - SHA-512 digest in hexadecimal
     - Hash
   * - :ref:`SIGN <functions-arithmetic:SIGN>`
     - Sign of a number: -1, 0 or 1
     - Arithmetic
   * - :ref:`SIMILAR_ESCAPE <functions-quoting-and-escaping:SIMILAR_ESCAPE>`
     - Escape the special characters of a SIMILAR TO pattern
     - Quoting and Escaping
   * - :ref:`SIN <functions-trigonometric:SIN>`
     - Sine
     - Trigonometric
   * - :ref:`SINH <functions-trigonometric:SINH>`
     - Hyperbolic sine
     - Trigonometric
   * - :ref:`SLEEP <functions-utility:SLEEP>`
     - Wait for a number of seconds
     - Utility
   * - :alias:`SOME <functions-aggregate:SOME>`
     - Same as ``ANY``
     - Aggregate
   * - :ref:`SOUNDEX <functions-fuzzy-matching:SOUNDEX>`
     - Code for how a name sounds in English
     - Fuzzy Matching
   * - :ref:`SPLIT_PART <functions-string:SPLIT_PART>`
     - Nth part of a string split on a delimiter
     - String
   * - :ref:`SQRT <functions-exponent-and-logarithm:SQRT>`
     - Square root
     - Exponent and Logarithm
   * - :ref:`STARTS_WITH <functions-string:STARTS_WITH>`
     - Whether a string starts with a prefix
     - String
   * - :ref:`STDDEV_POP <functions-statistical:STDDEV_POP>`
     - Population standard deviation
     - Statistical
   * - :ref:`STDDEV_SAMP <functions-statistical:STDDEV_SAMP>`
     - Sample standard deviation
     - Statistical
   * - :ref:`SUBSTRING <functions-string:SUBSTRING>`
     - Part of a string
     - String
   * - :ref:`SUBSTRING_REGEX <functions-string:SUBSTRING_REGEX>`
     - The part of a string that a regular expression matches
     - String
   * - :ref:`SUM <functions-aggregate:SUM>`
     - Sum of the values
     - Aggregate
   * - :ref:`TAN <functions-trigonometric:TAN>`
     - Tangent
     - Trigonometric
   * - :ref:`TANH <functions-trigonometric:TANH>`
     - Hyperbolic tangent
     - Trigonometric
   * - :ref:`TEXT_TO_BINARY <functions-encoding:TEXT_TO_BINARY>`
     - Convert text to its UTF-8 octets
     - Encoding
   * - :ref:`TO_TIMESTAMP <functions-date-and-time:TO_TIMESTAMP>`
     - Timestamp from a Unix epoch
     - Date and Time
   * - :ref:`TRANSACTION_ACTIVE <functions-diagnostics:TRANSACTION_ACTIVE>`
     - Whether a transaction is active after the previous statement
     - Diagnostics
   * - :ref:`TRANSLATE <functions-string:TRANSLATE>`
     - Replace or remove single characters
     - String
   * - :ref:`TRANSLATE_REGEX <functions-string:TRANSLATE_REGEX>`
     - Replace the matches of a regular expression
     - String
   * - :ref:`TRIM <functions-string:TRIM>`
     - Remove a character from the ends of a string
     - String
   * - :ref:`TRIM_SCALE <functions-rounding:TRIM_SCALE>`
     - Number without trailing zero decimal places
     - Rounding
   * - :ref:`TRUNC <functions-rounding:TRUNC>`
     - Truncate towards zero
     - Rounding
   * - :ref:`TYPEOF <functions-utility:TYPEOF>`
     - Declared type of an expression
     - Utility
   * - :ref:`UNICODE <functions-encoding:UNICODE>`
     - Unicode code point of a character
     - Encoding
   * - :ref:`UNQUOTE_IDENT <functions-quoting-and-escaping:UNQUOTE_IDENT>`
     - The name of one part of an identifier
     - Quoting and Escaping
   * - :ref:`UPPER <functions-string:UPPER>`
     - Convert a string to upper case
     - String
   * - :ref:`UUID_TO_BINARY <functions-uuid:UUID_TO_BINARY>`
     - Convert a UUID string to 16 octets
     - UUID
   * - :ref:`VAR_POP <functions-statistical:VAR_POP>`
     - Population variance
     - Statistical
   * - :ref:`VAR_SAMP <functions-statistical:VAR_SAMP>`
     - Sample variance
     - Statistical
   * - :ref:`WIDTH_BUCKET <functions-arithmetic:WIDTH_BUCKET>`
     - Which equal-width bucket a value is in
     - Arithmetic
   * - :ref:`WRITE_FILE <functions-file:WRITE_FILE>`
     - Write text to a file
     - File
