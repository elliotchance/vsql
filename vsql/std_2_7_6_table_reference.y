%%

// ISO/IEC 9075-2:2023, 7.6, <table reference>
//
// Reference a table.

table_reference:
  table_factor { $$.v = yy_box(TableReference($1.v as TablePrimary)) }
| joined_table { $$.v = yy_box(TableReference($1.v as QualifiedJoin)) }
| parenthesized_joined_table {
    $$.v = yy_box(TableReference($1.v as QualifiedJoin))
  }

parenthesized_joined_table:
  left_paren parenthesized_joined_table right_paren {
    $$.v = $2.v
  }
| left_paren joined_table right_paren { $$.v = $2.v }

// Without a join type, it's INNER.
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 5

qualified_join:
  table_reference JOIN table_reference join_specification {
    $$.v = yy_box(new_qualified_join(yy_ref[TableReference]($1.v), JoinType.inner,
      yy_ref[TableReference]($3.v), $4.v as JoinSpecification))
  }
| table_reference join_type JOIN table_reference join_specification {
    $$.v = yy_box(new_qualified_join(yy_ref[TableReference]($1.v), $2.v as JoinType,
      yy_ref[TableReference]($4.v), $5.v as JoinSpecification))
  }

table_factor:
  table_primary { $$.v = $1.v }

table_primary:
  table_or_query_name {
    $$.v = yy_box(table_or_query_name_primary(mut yylex, $1.v as Identifier,
      Correlation{}))
  }
| table_or_query_name correlation_or_recognition {
    $$.v = yy_box(table_or_query_name_primary(mut yylex, $1.v as Identifier,
      $2.v as Correlation))
  }
| table_function {
    $$.v = yy_box(TablePrimary{
      body: $1.v as TableFunction
    })
  }
| table_function correlation_or_recognition {
    $$.v = yy_box(TablePrimary{
      body:        $1.v as TableFunction
      correlation: $2.v as Correlation
    })
  }
| derived_table {
    // ISO/IEC 9075-2:2023, 7.6, <table reference>, Format
    flag(mut yylex, vsql_derived_table_without_name)
    $$.v = $1.v
  }
| derived_table correlation_or_recognition {
    $$.v = yy_box(TablePrimary{
      body:        ($1.v as TablePrimary).body
      correlation: $2.v as Correlation
    })
  }
| data_change_delta_table {
    $$.v = yy_box(TablePrimary{
      body: $1.v as DataChangeDeltaTable
    })
  }
| data_change_delta_table correlation_or_recognition {
    $$.v = yy_box(TablePrimary{
      body:        $1.v as DataChangeDeltaTable
      correlation: $2.v as Correlation
    })
  }

correlation_or_recognition:
  correlation_name {
    $$.v = yy_box(Correlation{
      name: $1.v as Identifier
    })
  }
| AS correlation_name {
    $$.v = yy_box(Correlation{
      name: $2.v as Identifier
    })
  }
| correlation_name parenthesized_derived_column_list {
    $$.v = yy_box(Correlation{
      name:    $1.v as Identifier
      columns: $2.v as []Identifier
    })
  }
| AS correlation_name parenthesized_derived_column_list {
    $$.v = yy_box(Correlation{
      name:    $2.v as Identifier
      columns: $3.v as []Identifier
    })
  }
// The lexer can't tell that this ILIKE is a name, since it's between a value and
// a left parenthesis (see is_ilike_operator). It can't be an operator here.
| OPERATOR_ILIKE parenthesized_derived_column_list {
    $$.v = yy_box(Correlation{
      name:    new_column_identifier('ILIKE')!
      columns: $2.v as []Identifier
    })
  }

derived_table:
  table_subquery {
    // ISO/IEC 9075-2:2023, 7.6, <table reference>, Conformance Rules, 6
    flag(mut yylex, 'F591')
    $$.v = $1.v
  }

// A function call in FROM, such as GENERATE_SERIES(1, 3), is a vsql extension
// (see TableFunction). Its name can't be qualified, since "FROM a.b" is a table
// until the "(" that follows it.
table_function:
  identifier sql_argument_list {
    $$.v = yy_box(TableFunction{
      name: new_function_identifier(($1.v as IdentifierChain).identifier)!
      args: $2.v as []ValueExpression
    })
  }

table_or_query_name:
  table_name { $$.v = $1.v }

derived_column_list:
  column_name_list { $$.v = $1.v }

column_name_list:
  column_name { $$.v = yy_box([$1.v as Identifier]) }
| column_name_list comma column_name {
    $$.v = yy_append($1.v, $3.v as Identifier)
  }

// A data change delta table is the rows that an INSERT, UPDATE or DELETE
// changes. A MERGE isn't supported.

data_change_delta_table:
  result_option TABLE left_paren data_change_statement right_paren {
    // ISO/IEC 9075-2:2023, 7.6, <table reference>, Conformance Rules, 11
    flag(mut yylex, 'T495')
    $$.v = yy_box(new_data_change_delta_table($1.v as string, $4.v as Stmt))
  }

data_change_statement:
  delete_statement_searched { $$.v = $1.v }
| insert_statement { $$.v = $1.v }
| update_statement_searched { $$.v = $1.v }

result_option:
  FINAL { $$.v = 'FINAL' }
| NEW { $$.v = 'NEW' }
| OLD { $$.v = 'OLD' }

parenthesized_derived_column_list:
  left_paren derived_column_list right_paren { $$.v = $2.v }

%%
