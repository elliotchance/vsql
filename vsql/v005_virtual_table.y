%%

// CREATE VIRTUAL TABLE isn't part of the standard (see v005_virtual_table.v).
// It only has the name and type of each column, since the rows are provided by
// a function, so a constraint, DEFAULT, generated or identity column, LIKE or
// AS <subquery> is a syntax error.
virtual_table_definition:
  CREATE VIRTUAL TABLE table_name left_paren virtual_column_definitions right_paren {
    flag(mut yylex, vsql_create_virtual_table)
    $$.v = yy_box(Stmt(TableDefinition{
      table_name:     $4.v as Identifier
      table_elements: $6.v as []TableElement
      is_virtual:     true
    }))
  }

virtual_column_definitions:
  virtual_column_definition { $$.v = yy_box([$1.v as TableElement]) }
| virtual_column_definitions comma virtual_column_definition {
    $$.v = yy_append($1.v, $3.v as TableElement)
  }

virtual_column_definition:
  column_name data_type {
    $$.v = yy_box(TableElement(Column{name: $1.v as Identifier, typ: $2.v as Type}))
  }

%%
