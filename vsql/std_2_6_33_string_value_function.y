%%

// ISO/IEC 9075-2:2023, 6.33, <string value function>
//
// Specify a function yielding a value of type character string or binary
// string.

string_value_function:
  character_value_function { $$.v = $1.v }

character_value_function:
  character_substring_function {
    $$.v = yy_box(CharacterValueFunction($1.v as CharacterSubstringFunction))
  }
| regular_expression_substring_function {
    $$.v = yy_box(CharacterValueFunction($1.v as RegularExpressionSubstringFunction))
  }
| fold { $$.v = yy_box(CharacterValueFunction($1.v as RoutineInvocation)) }
| character_overlay_function {
    // ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 3 and 4
    flag(mut yylex, 'T312')
    $$.v = yy_box(CharacterValueFunction($1.v as OverlayFunction))
  }
| trim_function { $$.v = yy_box(CharacterValueFunction($1.v as TrimFunction)) }
| multi_character_trim_function {
    $$.v = yy_box(CharacterValueFunction($1.v as MultiCharacterTrimFunction))
  }
| pad_function { $$.v = yy_box(CharacterValueFunction($1.v as PadFunction)) }
| character_translation {
    $$.v = yy_box(CharacterValueFunction($1.v as RoutineInvocation))
  }

// Without USING, it's USING CHARACTERS for a character string (see
// CharacterSubstringFunction). A binary string can't have USING.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 6

character_substring_function:
  SUBSTRING left_paren character_value_expression FROM start_position
  right_paren {
    $$.v = yy_box(new_character_substring_function(yy_ref[CharacterValueExpression]($3.v),
      yy_ref[NumericValueExpression]($5.v), none, ''))
  }
| SUBSTRING left_paren character_value_expression FROM start_position FOR
  string_length right_paren {
    $$.v = yy_box(new_character_substring_function(yy_ref[CharacterValueExpression]($3.v),
      yy_ref[NumericValueExpression]($5.v), yy_ref[NumericValueExpression]($7.v), ''))
  }
| SUBSTRING left_paren character_value_expression FROM start_position USING
  char_length_units right_paren {
    $$.v = yy_box(new_character_substring_function(yy_ref[CharacterValueExpression]($3.v),
      yy_ref[NumericValueExpression]($5.v), none, $7.v as string))
  }
| SUBSTRING left_paren character_value_expression FROM start_position FOR
  string_length USING char_length_units right_paren {
    $$.v = yy_box(new_character_substring_function(yy_ref[CharacterValueExpression]($3.v),
      yy_ref[NumericValueExpression]($5.v), yy_ref[NumericValueExpression]($7.v),
      $9.v as string))
  }

// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 2
regular_expression_substring_function:
  SUBSTRING left_paren character_value_expression SIMILAR
  character_value_expression ESCAPE escape_character right_paren {
    flag(mut yylex, 'T581')
    $$.v = yy_box(new_regular_expression_substring_function(
      yy_ref[CharacterValueExpression]($3.v), yy_ref[CharacterValueExpression]($5.v),
      yy_ref[CharacterValueExpression]($7.v)))
  }

fold:
  UPPER left_paren character_value_expression right_paren {
    $$.v = yy_box(RoutineInvocation{function_name: 'UPPER', args: [
      ValueExpression(CommonValueExpression($3.v as CharacterValueExpression))]})
  }
| LOWER left_paren character_value_expression right_paren {
    $$.v = yy_box(RoutineInvocation{function_name: 'LOWER', args: [
      ValueExpression(CommonValueExpression($3.v as CharacterValueExpression))]})
  }

// Without USING, it's USING CHARACTERS for a character string, and a binary
// string can't have USING (like SUBSTRING).
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 17

character_overlay_function:
  OVERLAY left_paren character_value_expression PLACING
  character_value_expression FROM start_position right_paren {
    $$.v = yy_box(new_overlay_function(yy_ref[CharacterValueExpression]($3.v),
      yy_ref[CharacterValueExpression]($5.v), yy_ref[NumericValueExpression]($7.v), none,
      ''))
  }
| OVERLAY left_paren character_value_expression PLACING
  character_value_expression FROM start_position FOR string_length
  right_paren {
    $$.v = yy_box(new_overlay_function(yy_ref[CharacterValueExpression]($3.v),
      yy_ref[CharacterValueExpression]($5.v), yy_ref[NumericValueExpression]($7.v),
      yy_ref[NumericValueExpression]($9.v), ''))
  }
| OVERLAY left_paren character_value_expression PLACING
  character_value_expression FROM start_position USING char_length_units
  right_paren {
    $$.v = yy_box(new_overlay_function(yy_ref[CharacterValueExpression]($3.v),
      yy_ref[CharacterValueExpression]($5.v), yy_ref[NumericValueExpression]($7.v), none,
      $9.v as string))
  }
| OVERLAY left_paren character_value_expression PLACING
  character_value_expression FROM start_position FOR string_length USING
  char_length_units right_paren {
    $$.v = yy_box(new_overlay_function(yy_ref[CharacterValueExpression]($3.v),
      yy_ref[CharacterValueExpression]($5.v), yy_ref[NumericValueExpression]($7.v),
      yy_ref[NumericValueExpression]($9.v), $11.v as string))
  }

// TRANSLATE with three arguments replaces single characters (V404-18, see
// func_translate). It's told apart from the standard's <character
// transliteration>, TRANSLATE(s USING name), by the comma. vsql doesn't
// support <character transliteration> (F695), so that's a syntax error.
character_translation:
  TRANSLATE left_paren character_value_expression comma
  character_value_expression comma character_value_expression right_paren {
    $$.v = yy_box(RoutineInvocation{function_name: 'TRANSLATE', args: [
      ValueExpression(CommonValueExpression($3.v as CharacterValueExpression)),
      ValueExpression(CommonValueExpression($5.v as CharacterValueExpression)),
      ValueExpression(CommonValueExpression($7.v as CharacterValueExpression)),
    ]})
  }

trim_function:
  TRIM left_paren trim_operands right_paren { $$.v = $3.v }

// Without a trim specification it's BOTH, and without a trim character it's a
// space, or X'00' for a binary string (see TrimFunction). vsql also allows FROM
// without either (V404-01).
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 14.a

trim_operands:
  trim_source {
    $$.v = yy_box(new_trim_function('BOTH', none, yy_ref[CharacterValueExpression]($1.v)))
  }
| FROM trim_source {
    flag(mut yylex, vsql_trim_only_from)
    $$.v = yy_box(new_trim_function('BOTH', none, yy_ref[CharacterValueExpression]($2.v)))
  }
| trim_specification FROM trim_source {
    $$.v = yy_box(new_trim_function($1.v as string, none, yy_ref[CharacterValueExpression]($3.v)))
  }
| trim_character FROM trim_source {
    $$.v = yy_box(new_trim_function('BOTH', yy_ref[CharacterValueExpression]($1.v), yy_ref[CharacterValueExpression]($3.v)))
  }
| trim_specification trim_character FROM trim_source   {
    $$.v = yy_box(new_trim_function($1.v as string, yy_ref[CharacterValueExpression]($2.v), yy_ref[CharacterValueExpression]($4.v)))
  }

trim_source:
  character_value_expression { $$.v = $1.v }

// Without a trim character it's a space.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 15.b.ii.1
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 20
multi_character_trim_function:
  multi_character_trim left_paren trim_source right_paren {
    flag(mut yylex, 'T056')
    $$.v = yy_box(new_multi_character_trim_function($1.v as string, yy_ref[CharacterValueExpression]($3.v),
      none))
  }
| multi_character_trim left_paren trim_source comma trim_character right_paren {
    flag(mut yylex, 'T056')
    $$.v = yy_box(new_multi_character_trim_function($1.v as string, yy_ref[CharacterValueExpression]($3.v),
      yy_ref[CharacterValueExpression]($5.v)))
  }

multi_character_trim:
  BTRIM { $$.v = $1.v as string }
| LTRIM { $$.v = $1.v as string }
| RTRIM { $$.v = $1.v as string }

// Without a padding character it's a space.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 16.a
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 19
pad_function:
  pad left_paren character_value_expression comma numeric_value_expression
  right_paren {
    flag(mut yylex, 'T055')
    $$.v = yy_box(new_pad_function($1.v as string, yy_ref[CharacterValueExpression]($3.v),
      yy_ref[NumericValueExpression]($5.v), none))
  }
| pad left_paren character_value_expression comma numeric_value_expression comma
  character_value_expression right_paren {
    flag(mut yylex, 'T055')
    $$.v = yy_box(new_pad_function($1.v as string, yy_ref[CharacterValueExpression]($3.v),
      yy_ref[NumericValueExpression]($5.v), yy_ref[CharacterValueExpression]($7.v)))
  }

pad:
  LPAD { $$.v = $1.v as string }
| RPAD { $$.v = $1.v as string }

trim_specification:
  LEADING { $$.v = $1.v as string }
| TRAILING { $$.v = $1.v as string }
| BOTH { $$.v = $1.v as string }

trim_character:
  character_value_expression { $$.v = $1.v }

start_position:
  numeric_value_expression { $$.v = $1.v }

string_length:
  numeric_value_expression { $$.v = $1.v }

%%
