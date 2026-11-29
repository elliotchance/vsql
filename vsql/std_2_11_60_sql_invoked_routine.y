%%

// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
//
// Only a <schema function> whose <routine body> is an <external body
// reference> is parsed, which is how a C function is registered (see
// std_2_11_60_sql_invoked_routine.v). The rules are a subset of the standard's,
// so anything that's parsed is valid syntax, and the Syntax Rules are checked by
// new_schema_function.

schema_function:
  CREATE sql_invoked_function { $$.v = $2.v }

sql_invoked_function:
  function_specification routine_body {
    $$.v = yy_box(Stmt(new_schema_function($1.v as SchemaFunction,
      $2.v as ExternalBodyReference)!))
  }

sql_parameter_declaration_list:
  left_paren right_paren { $$.v = yy_box([]SqlParameterDeclaration{}) }
| left_paren sql_parameter_declarations right_paren { $$.v = $2.v }

sql_parameter_declarations:
  sql_parameter_declaration { $$.v = yy_box([$1.v as SqlParameterDeclaration]) }
| sql_parameter_declarations comma sql_parameter_declaration {
    $$.v = yy_append($1.v, $3.v as SqlParameterDeclaration)
  }

sql_parameter_declaration:
  parameter_type { $$.v = yy_box(SqlParameterDeclaration{typ: $1.v as Type}) }
| sql_parameter_name parameter_type {
    $$.v = yy_box(SqlParameterDeclaration{name: $1.v as string, typ: $2.v as Type})
  }

sql_parameter_name:
  identifier {
    $$.v = new_function_identifier(($1.v as IdentifierChain).identifier)!.entity_name
  }

parameter_type:
  data_type { $$.v = $1.v }

function_specification:
  FUNCTION schema_qualified_routine_name sql_parameter_declaration_list returns_clause routine_characteristics {
    $$.v = yy_box(SchemaFunction{
      name:            $2.v as Identifier
      parameters:      $3.v as []SqlParameterDeclaration
      return_type:     $4.v as Type
      characteristics: $5.v as []RoutineCharacteristic
    })
  }

schema_qualified_routine_name:
  schema_qualified_name {
    $$.v = yy_box(new_function_identifier(($1.v as IdentifierChain).identifier)!)
  }

routine_characteristics:
  { $$.v = yy_box([]RoutineCharacteristic{}) }
| routine_characteristics routine_characteristic {
    $$.v = yy_append($1.v, $2.v as RoutineCharacteristic)
  }

routine_characteristic:
  language_clause { $$.v = $1.v }
| parameter_style_clause { $$.v = $1.v }
| SPECIFIC specific_name {
    $$.v = yy_box(RoutineCharacteristic{kind: .specific, value: $2.v as string})
  }
| deterministic_characteristic { $$.v = $1.v }
| sql_data_access_indication { $$.v = $1.v }
| null_call_clause { $$.v = $1.v }

specific_name:
  schema_qualified_name { $$.v = ($1.v as IdentifierChain).identifier }

// ISO/IEC 9075-2:2023, 10.2, <language clause>
language_clause:
  LANGUAGE language_name {
    flag_if(mut yylex, ($2.v as string) == 'C', 'B122')
    $$.v = yy_box(RoutineCharacteristic{kind: .language, value: $2.v as string})
  }

language_name:
  ADA { $$.v = 'ADA' }
| C { $$.v = 'C' }
| COBOL { $$.v = 'COBOL' }
| FORTRAN { $$.v = 'FORTRAN' }
| M { $$.v = 'M' }
| MUMPS { $$.v = 'MUMPS' }
| PASCAL { $$.v = 'PASCAL' }
| PLI { $$.v = 'PLI' }
| SQL { $$.v = 'SQL' }

parameter_style_clause:
  PARAMETER STYLE parameter_style {
    $$.v = yy_box(RoutineCharacteristic{kind: .parameter_style, value: $3.v as string})
  }

parameter_style:
  SQL { $$.v = 'SQL' }
| GENERAL { $$.v = 'GENERAL' }

deterministic_characteristic:
  DETERMINISTIC {
    $$.v = yy_box(RoutineCharacteristic{kind: .deterministic, value: 'DETERMINISTIC'})
  }
| NOT DETERMINISTIC {
    $$.v = yy_box(RoutineCharacteristic{kind: .deterministic, value: 'NOT DETERMINISTIC'})
  }

sql_data_access_indication:
  NO SQL { $$.v = yy_box(RoutineCharacteristic{kind: .sql_data_access, value: 'NO SQL'}) }
| CONTAINS SQL {
    $$.v = yy_box(RoutineCharacteristic{kind: .sql_data_access, value: 'CONTAINS SQL'})
  }
| READS SQL DATA {
    $$.v = yy_box(RoutineCharacteristic{kind: .sql_data_access, value: 'READS SQL DATA'})
  }
| MODIFIES SQL DATA {
    $$.v = yy_box(RoutineCharacteristic{kind: .sql_data_access, value: 'MODIFIES SQL DATA'})
  }

null_call_clause:
  RETURNS NULL ON NULL INPUT {
    $$.v = yy_box(RoutineCharacteristic{kind: .null_call, value: 'RETURNS NULL ON NULL INPUT'})
  }
| CALLED ON NULL INPUT {
    $$.v = yy_box(RoutineCharacteristic{kind: .null_call, value: 'CALLED ON NULL INPUT'})
  }

returns_clause:
  RETURNS returns_type { $$.v = $2.v }

returns_type:
  returns_data_type { $$.v = $1.v }

returns_data_type:
  data_type { $$.v = $1.v }

routine_body:
  external_body_reference { $$.v = $1.v }

external_body_reference:
  EXTERNAL external_routine_name_option parameter_style_option external_security_option {
    $$.v = yy_box(ExternalBodyReference{
      name:            $2.v as string
      parameter_style: $3.v as string
      security:        $4.v as string
    })
  }

external_routine_name_option:
  { $$.v = '' }
| NAME external_routine_name { $$.v = $2.v }

external_routine_name:
  identifier {
    $$.v = new_function_identifier(($1.v as IdentifierChain).identifier)!.entity_name
  }
| character_string_literal { $$.v = ($1.v as Value).string_value() }

parameter_style_option:
  { $$.v = '' }
| PARAMETER STYLE parameter_style { $$.v = $3.v }

external_security_option:
  { $$.v = '' }
| external_security_clause {
    flag(mut yylex, 'T323')
    $$.v = $1.v
  }

external_security_clause:
  EXTERNAL SECURITY DEFINER { $$.v = 'DEFINER' }
| EXTERNAL SECURITY INVOKER { $$.v = 'INVOKER' }
| EXTERNAL SECURITY IMPLEMENTATION DEFINED { $$.v = 'IMPLEMENTATION DEFINED' }

%%
