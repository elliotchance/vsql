%%

cast_specification:
  CAST left_paren cast_operand AS cast_target right_paren {
	  $$.v = yy_box(new_cast_specification(yy_ref[CastOperand]($3.v), $5.v as Type))
  }
// A <cast template> (FORMAT) is T839.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Conformance Rules, 5
| CAST left_paren cast_operand AS cast_target FORMAT cast_template right_paren {
    flag(mut yylex, 'T839')
    template := parse_datetime_template(($7.v as Value).string_value())!
    for feature in template.features() {
      flag(mut yylex, feature)
    }
    $$.v = yy_box(CastSpecification{
      ...new_cast_specification(yy_ref[CastOperand]($3.v), $5.v as Type)
      template: template
    })
  }

cast_operand:
  value_expression { $$.v = yy_box(CastOperand($1.v as ValueExpression)) }
| implicitly_typed_value_specification {
    $$.v = yy_box(CastOperand($1.v as NullSpecification))
  }

cast_target:
  data_type { $$.v = $1.v }

cast_template:
  character_string_literal { $$.v = $1.v }

// pg_cast is the PostgreSQL shorthand for a CAST (V303-01): "x::type" is
// "CAST(x AS type)". Like PostgreSQL, it applies to the value expression
// primary before it, so "-1::INT" is "-CAST(1 AS INT)" and "x::INT::BIGINT"
// casts twice.
pg_cast:
  value_expression_primary OPERATOR_DOUBLE_COLON cast_target {
    flag(mut yylex, vsql_double_colon_cast)
    operand := new_ref(CastOperand(ValueExpression(CommonValueExpression(DatetimePrimary($1.v as ValueExpressionPrimary)))))
    $$.v = yy_box(new_cast_specification(operand, $3.v as Type))
  }
| null_specification OPERATOR_DOUBLE_COLON cast_target {
    flag(mut yylex, vsql_double_colon_cast)
    operand := new_ref(CastOperand($1.v as NullSpecification))
    $$.v = yy_box(new_cast_specification(operand, $3.v as Type))
  }

%%
