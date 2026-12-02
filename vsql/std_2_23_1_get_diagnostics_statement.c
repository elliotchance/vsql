/* section diagnostics_text */
/*
 * The standard defines the class (or subclass) of an SQLSTATE that starts with
 * 0 to 4 or A to H. vsql defines all other classes (and subclasses).
 *
 * ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 4.b and 4.c
 */
static const char *vsql_m_origin(char c) {
  return strchr("01234ABCDEFGH", c) != NULL ? "ISO 9075" : "vsql";
}

/*
 * vsql_m_item_text returns the value of a character string item in the first
 * diagnostics area. n is the condition number, or 0 (zero) for a statement
 * information item:
 *
 * - The MESSAGE_TEXT is the message of the condition.
 * - The CONNECTION_NAME and SERVER_NAME are of the SQL-connection that raised
 *   the condition.
 * - The constraint is set only for an integrity constraint violation, and the
 *   cursor only for an invalid cursor state.
 * - The table is the table that contains the violated constraint, or the
 *   table that caused a syntax error or access rule violation (such as no
 *   such table or no such column).
 * - The column is the column that does not exist (see vsql.condition_table).
 *
 * ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 4.d, 4.f, 4.f.i, 4.f.ii.1.B, 4.h.i.1.A, 4.i, 4.m and 4.p
 */
static const char *vsql_m_item_text(int item, long long n) {
  const char *s = NULL;

  switch (item) {
  case SQL_DIAG_MORE:
    /* ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.b
     */
    return vsql_m_da.more ? "Y" : "N";
  case VSQL_M_COMMAND_FUNCTION:
    return vsql_m_da.command_function;
  case VSQL_M_DYNAMIC_FUNCTION:
    return vsql_m_da.dynamic_function;
  case SQL_DIAG_SQLSTATE:
    return vsql_m_da.conditions[n - 1].sqlstate;
  case SQL_DIAG_MESSAGE_TEXT:
    s = vsql_m_da.conditions[n - 1].message;
    break;
  case SQL_DIAG_CLASS_ORIGIN:
    return vsql_m_origin(vsql_m_da.conditions[n - 1].sqlstate[0]);
  case SQL_DIAG_SUBCLASS_ORIGIN:
    return vsql_m_origin(vsql_m_da.conditions[n - 1].sqlstate[2]);
  case SQL_DIAG_CONSTRAINT_CATALOG:
    s = vsql_m_da.conditions[n - 1].constraint_catalog;
    break;
  case SQL_DIAG_CONSTRAINT_SCHEMA:
    s = vsql_m_da.conditions[n - 1].constraint_schema;
    break;
  case SQL_DIAG_CONSTRAINT_NAME:
    s = vsql_m_da.conditions[n - 1].constraint_name;
    break;
  case SQL_DIAG_CATALOG_NAME:
    s = vsql_m_da.conditions[n - 1].catalog_name;
    break;
  case SQL_DIAG_SCHEMA_NAME:
    s = vsql_m_da.conditions[n - 1].schema_name;
    break;
  case SQL_DIAG_TABLE_NAME:
    s = vsql_m_da.conditions[n - 1].table_name;
    break;
  case SQL_DIAG_COLUMN_NAME:
    s = vsql_m_da.conditions[n - 1].column_name;
    break;
  case SQL_DIAG_CURSOR_NAME:
    /* ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules,
     * 4.e */
    if (strcmp(vsql_m_da.conditions[n - 1].sqlstate, "24000") == 0) {
      s = vsql_m_da.cursor_name;
    } else if (strcmp(vsql_m_da.conditions[n - 1].sqlstate, "01001") == 0) {
      s = vsql_m_da.conditions[n - 1].cursor_name;
    }
    break;
  case SQL_DIAG_CONNECTION_NAME:
    return vsql_m_da.connection_name;
  case SQL_DIAG_SERVER_NAME:
    s = vsql_m_da.server_name;
    break;
  }

  return s == NULL ? "" : s;
}

/* section diagnostics_number */
/*
 * vsql_m_item_number returns the value of an exact numeric item, like
 * vsql_m_item_text. NUMBER is the number of conditions of the last statement
 * that is not GET DIAGNOSTICS. TRANSACTION_ACTIVE is 1 if the current
 * SQL-connection has an active SQL-transaction.
 *
 * ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.a, 2.j, 4.n and 4.o
 */
static long long vsql_m_item_number(int item, long long n) {
  const char *s;
  long long length = 0;

  switch (item) {
  case SQL_DIAG_NUMBER:
    return vsql_m_da.number;
  case VSQL_M_COMMAND_FUNCTION_CODE:
    return vsql_m_da.command_function_code;
  case VSQL_M_DYNAMIC_FUNCTION_CODE:
    return vsql_m_da.dynamic_function_code;
  case SQL_DIAG_ROW_COUNT:
    return vsql_m_da.row_count;
  case SQL_DIAG_TRANSACTIONS_COMMITTED:
    return vsql_m_da.transactions_committed;
  case SQL_DIAG_TRANSACTIONS_ROLLED_BACK:
    return vsql_m_da.transactions_rolled_back;
  case SQL_DIAG_TRANSACTION_ACTIVE:
    return vsql_m_current != NULL && vsql_m_current->active;
  }

  s = vsql_m_da.conditions[n - 1].message;
  if (s == NULL) {
    return 0;
  }
  if (item == SQL_DIAG_MESSAGE_OCTET_LENGTH) {
    return (long long)strlen(s);
  }

  /* The MESSAGE_LENGTH is in characters, so do not count the continuation
   * bytes of UTF-8. */
  for (; *s != '\0'; s++) {
    if ((*s & 0xC0) != 0x80) {
      length++;
    }
  }

  return length;
}
