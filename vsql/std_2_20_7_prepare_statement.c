/* section prepared */
/*
 * The prepared statements of the module in an SQL-connection (the
 * SQL-session).
 *
 * ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 10
 */
static struct vsql_m_prepared **
vsql_m_find_prepared(struct vsql_m_connection *c, const char *name) {
  struct vsql_m_prepared **p = &c->prepared;

  while (*p != NULL &&
         ((*p)->module != &vsql_m_own || strcmp((*p)->name, name) != 0)) {
    p = &(*p)->next;
  }

  return p;
}

/*
 * vsql_m_deallocate destroys the prepared statement *p. If a dynamic cursor
 * that the module declares for it is open, it returns 0 (and sets the status
 * parameter): invalid cursor state. A CLI statement does not let you set its
 * attributes while its cursor is open. Thus, vsql_m_deallocate sets the
 * holdability to the same value to find if the cursor is open. A closed dynamic
 * cursor has no cursor instance until the next OPEN (with the statement that
 * is prepared then).
 *
 * ISO/IEC 9075-2:2023, 20.9, <deallocate prepared statement>, General Rules, 2 and 3
 */
static int vsql_m_deallocate(char *sqlstate, struct vsql_m_connection *c,
                             struct vsql_m_prepared **p) {
  SQLHSTMT *cursors = vsql_m_cursors(c);
  struct vsql_m_prepared *next;
  SQLINTEGER holdable;
  int i;

  for (i = 0; cursors != NULL && i < vsql_m_cursor_count; i++) {
    if (cursors[i] != 0 && vsql_m_cursor_statements[i] != NULL &&
        strcmp(vsql_m_cursor_statements[i], (*p)->name) == 0 &&
        !vsql_m_failed(SQLGetStmtAttr(cursors[i], SQL_ATTR_CURSOR_HOLDABLE,
                                      &holdable, 0, NULL)) &&
        vsql_m_failed(SQLSetStmtAttr(cursors[i], SQL_ATTR_CURSOR_HOLDABLE,
                                     &holdable, 0))) {
      vsql_m_status(sqlstate, "24000");
      vsql_m_da.cursor_name = vsql_m_cursor_names[i];
      return 0;
    }
  }

  next = (*p)->next;
  vsql_m_free_prepared(*p);
  *p = next;

  return 1;
}

/* section prepared_statement */
/*
 * vsql_m_prepared_statement returns the prepared statement with the name in the
 * current SQL-connection. If there is no such statement, it returns NULL (and
 * sets the status parameter): invalid SQL statement name.
 *
 * ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 1
 * ISO/IEC 9075-2:2023, 20.13, <execute statement>, General Rules, 1
 * ISO/IEC 9075-2:2023, 20.19, <dynamic open statement>, General Rules, 1.a.i
 */
static struct vsql_m_prepared *vsql_m_prepared_statement(char *sqlstate,
                                                         const char *name) {
  struct vsql_m_connection *c = vsql_m_connection(sqlstate);
  struct vsql_m_prepared *p;

  if (c == NULL) {
    return NULL;
  }

  p = *vsql_m_find_prepared(c, name);
  if (p == NULL) {
    vsql_m_status(sqlstate, "26000");
  }

  return p;
}

/* section prepare */
/*
 * vsql_m_prepare is a <prepare statement>. SQLPrepare prepares the statement.
 * It checks that the statement is a <preparable statement> (and that it does
 * not have a <simple comment>). vsql cannot prepare START TRANSACTION, COMMIT
 * and ROLLBACK, because the SQL/CLI does them only with SQLStartTran and
 * SQLEndTran.
 *
 * ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 6.c and 10
 */
static void vsql_m_prepare(char *sqlstate, const char *name, const char *sql) {
  struct vsql_m_connection *c = vsql_m_connection(sqlstate);
  struct vsql_m_prepared **p, *prepared;
  SQLRETURN rc;

  if (c == NULL) {
    return;
  }

  /* Deallocate a prepared statement with the same name.
   *
   * ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 9 */
  p = vsql_m_find_prepared(c, name);
  if (*p != NULL && !vsql_m_deallocate(sqlstate, c, p)) {
    return;
  }

  prepared =
      (struct vsql_m_prepared *)calloc(1, sizeof(struct vsql_m_prepared));
  if (prepared != NULL) {
    vsql_m_copy(&prepared->sql, sql);
  }
  if (prepared == NULL || prepared->sql == NULL) {
    free(prepared);
    vsql_m_status(sqlstate, "HY001");
    return;
  }

  rc = SQLAllocHandle(SQL_HANDLE_STMT, c->dbc, &prepared->stmt);
  if (vsql_m_failed(rc)) {
    vsql_m_diag(sqlstate, rc, SQL_HANDLE_DBC, c->dbc);
    free(prepared->sql);
    free(prepared);
    return;
  }

  /* The <prepare statement> is transaction-initiating, because the statement
   * is transaction-initiating.
   *
   * ISO/IEC 9075-2:2023, 4.41.4, SQL-statements and transaction states */
  c->active = 1;
  rc = SQLPrepare(prepared->stmt, (SQLCHAR *)sql, SQL_NTS);
  vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, prepared->stmt);
  if (vsql_m_failed(rc)) {
    vsql_m_free_prepared(prepared);
    return;
  }
  SQLGetDiagField(SQL_HANDLE_STMT, prepared->stmt, 0, SQL_DIAG_DYNAMIC_FUNCTION,
                  prepared->dynamic_function,
                  sizeof(prepared->dynamic_function), NULL);
  SQLGetDiagField(SQL_HANDLE_STMT, prepared->stmt, 0,
                  SQL_DIAG_DYNAMIC_FUNCTION_CODE,
                  &prepared->dynamic_function_code, 0, NULL);

  prepared->module = &vsql_m_own;
  prepared->name = name;
  prepared->next = c->prepared;
  c->prepared = prepared;
}

/* section deallocate_prepare */
/* ISO/IEC 9075-2:2023, 20.9, <deallocate prepared statement> */
static void vsql_m_deallocate_prepare(char *sqlstate, const char *name) {
  struct vsql_m_connection *c = vsql_m_connection(sqlstate);
  struct vsql_m_prepared **p;

  if (c == NULL) {
    return;
  }
  c->active = 1;

  /* ISO/IEC 9075-2:2023, 20.9, <deallocate prepared statement>, General Rules, 1 */
  p = vsql_m_find_prepared(c, name);
  if (*p == NULL) {
    vsql_m_status(sqlstate, "26000");
    return;
  }

  if (vsql_m_deallocate(sqlstate, c, p)) {
    vsql_m_status(sqlstate, "00000");
  }
}

/* section describe */
/*
 * vsql_m_describe_column sets the item descriptor area to the description of
 * a column, from the IRD of the prepared statement:
 *
 * - In the IRD, the type of a datetime or an interval is the concise data type
 *   (such as SQL_TYPE_DATE or SQL_INTERVAL_YEAR). In the item, TYPE is
 *   SQL_DATETIME or SQL_INTERVAL, and DATETIME_INTERVAL_CODE and
 *   DATETIME_INTERVAL_PRECISION have the details.
 * - LEVEL is 0 (zero), and a collation that is not set is the zero-length
 *   string.
 * - The PRECISION of a DECFLOAT is its precision in decimal digits.
 * - The LENGTH and OCTET_LENGTH of a binary string are its (maximum) length in
 *   octets.
 *
 * ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 7
 * ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 7.d.ii
 * ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 7.d.v
 * ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 7.d.vii
 */
static void vsql_m_describe_column(SQLHSTMT stmt, SQLSMALLINT column,
                                   struct vsql_m_item *item) {
  static const int numbers[][2] = {
      {SQL_DESC_TYPE, VSQL_M_TYPE},
      {SQL_DESC_DATETIME_INTERVAL_CODE, VSQL_M_DATETIME_INTERVAL_CODE},
      {SQL_DESC_DATETIME_INTERVAL_PRECISION,
       VSQL_M_DATETIME_INTERVAL_PRECISION},
      {SQL_DESC_LENGTH, VSQL_M_LENGTH},
      {SQL_DESC_OCTET_LENGTH, VSQL_M_OCTET_LENGTH},
      {SQL_DESC_PRECISION, VSQL_M_PRECISION},
      {SQL_DESC_SCALE, VSQL_M_SCALE},
      {SQL_DESC_NULLABLE, VSQL_M_NULLABLE},
      {SQL_DESC_UNNAMED, VSQL_M_UNNAMED},
      {SQL_DESC_KEY_MEMBER, VSQL_M_KEY_MEMBER}};
  static const int strings[][2] = {
      {SQL_DESC_NAME, VSQL_M_NAME},
      {SQL_DESC_CHARACTER_SET_CATALOG, VSQL_M_CHARACTER_SET_CATALOG},
      {SQL_DESC_CHARACTER_SET_SCHEMA, VSQL_M_CHARACTER_SET_SCHEMA},
      {SQL_DESC_CHARACTER_SET_NAME, VSQL_M_CHARACTER_SET_NAME},
      {SQL_DESC_COLLATION_CATALOG, VSQL_M_COLLATION_CATALOG},
      {SQL_DESC_COLLATION_SCHEMA, VSQL_M_COLLATION_SCHEMA},
      {SQL_DESC_COLLATION_NAME, VSQL_M_COLLATION_NAME}};
  SQLINTEGER value;
  char s[129];
  size_t i;

  vsql_m_reset_item(item);
  for (i = 0; i < sizeof(numbers) / sizeof(numbers[0]); i++) {
    value = 0;
    SQLColAttribute(stmt, column, (SQLSMALLINT)numbers[i][0], NULL, 0, NULL,
                    &value);
    item->number[numbers[i][1]] = value;
  }
  for (i = 0; i < sizeof(strings) / sizeof(strings[0]); i++) {
    s[0] = '\0';
    SQLColAttribute(stmt, column, (SQLSMALLINT)strings[i][0], (SQLCHAR *)s,
                    (SQLSMALLINT)sizeof(s), NULL, NULL);
    if (s[0] != '\0') {
      vsql_m_copy(&item->string[strings[i][1]], s);
    }
  }

  if (item->number[VSQL_M_TYPE] >= SQL_TYPE_DATE &&
      item->number[VSQL_M_TYPE] <= SQL_TYPE_TIMESTAMP_WITH_TIMEZONE) {
    item->number[VSQL_M_TYPE] = SQL_DATETIME;
  }
  if (item->number[VSQL_M_TYPE] >= SQL_INTERVAL_YEAR &&
      item->number[VSQL_M_TYPE] <= SQL_INTERVAL_MINUTE_TO_SECOND) {
    item->number[VSQL_M_TYPE] = SQL_INTERVAL;
  }
}

/*
 * vsql_m_describe is a <describe output statement>. A statement that is not a
 * <dynamic select statement> has no output dynamic parameters, so its COUNT is
 * 0 (zero).
 *
 * ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 5.b and 5.c
 */
static void vsql_m_describe(char *sqlstate, const char *statement,
                            const char *name, const void *module) {
  struct vsql_m_prepared *p = vsql_m_prepared_statement(sqlstate, statement);
  struct vsql_m_descriptor *d;
  SQLSMALLINT columns = 0, i, key_type = 0;
  SQLHDESC ird = 0;

  if (p == NULL) {
    return;
  }
  d = vsql_m_descriptor(sqlstate, name, module);
  if (d == NULL) {
    return;
  }

  /* ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 6.a to 6.c */
  SQLNumResultCols(p->stmt, &columns);
  d->count = columns;
  d->top_level_count = columns;
  strcpy(d->dynamic_function, p->dynamic_function);
  d->dynamic_function_code = p->dynamic_function_code;

  /* ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 6.d */
  SQLGetStmtAttr(p->stmt, SQL_ATTR_IMP_ROW_DESC, &ird, 0, NULL);
  SQLGetDescField(ird, 0, SQL_DESC_KEY_TYPE, &key_type, 0, NULL);
  d->key_type = key_type;

  /* ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 6.e and 6.f */
  if (columns > d->max) {
    vsql_m_status(sqlstate, "01005");
    return;
  }

  for (i = 1; i <= columns; i++) {
    vsql_m_describe_column(p->stmt, i, &d->items[i - 1]);
  }
  vsql_m_status(sqlstate, "00000");
}

/* section describe_input */
/*
 * vsql_m_describe_parameter sets the item descriptor area to the description
 * of dynamic parameter i, from the IPD of the prepared statement. SQLPrepare
 * sets the IPD. As for a column (see vsql_m_describe_column), TYPE is
 * SQL_DATETIME for a datetime and SQL_INTERVAL for an interval. A dynamic
 * parameter is nullable and unnamed, its NAME is the zero-length string, and
 * it is never a KEY_MEMBER.
 *
 * ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 7.c.ii
 */
static void vsql_m_describe_parameter(SQLHDESC ipd, SQLSMALLINT i,
                                      struct vsql_m_item *item) {
  /* The field, the item component, and 1 if the field is an SQLSMALLINT. */
  static const int numbers[][3] = {
      {SQL_DESC_TYPE, VSQL_M_TYPE, 1},
      {SQL_DESC_DATETIME_INTERVAL_CODE, VSQL_M_DATETIME_INTERVAL_CODE, 1},
      {SQL_DESC_DATETIME_INTERVAL_PRECISION, VSQL_M_DATETIME_INTERVAL_PRECISION,
       0},
      {SQL_DESC_LENGTH, VSQL_M_LENGTH, 0},
      {SQL_DESC_OCTET_LENGTH, VSQL_M_OCTET_LENGTH, 0},
      {SQL_DESC_PRECISION, VSQL_M_PRECISION, 1},
      {SQL_DESC_SCALE, VSQL_M_SCALE, 1},
      {SQL_DESC_NULLABLE, VSQL_M_NULLABLE, 1},
      {SQL_DESC_UNNAMED, VSQL_M_UNNAMED, 1}};
  static const int strings[][2] = {
      {SQL_DESC_CHARACTER_SET_CATALOG, VSQL_M_CHARACTER_SET_CATALOG},
      {SQL_DESC_CHARACTER_SET_SCHEMA, VSQL_M_CHARACTER_SET_SCHEMA},
      {SQL_DESC_CHARACTER_SET_NAME, VSQL_M_CHARACTER_SET_NAME},
      {SQL_DESC_COLLATION_CATALOG, VSQL_M_COLLATION_CATALOG},
      {SQL_DESC_COLLATION_SCHEMA, VSQL_M_COLLATION_SCHEMA},
      {SQL_DESC_COLLATION_NAME, VSQL_M_COLLATION_NAME}};
  SQLSMALLINT small;
  SQLINTEGER value;
  char s[129];
  size_t j;

  vsql_m_reset_item(item);
  for (j = 0; j < sizeof(numbers) / sizeof(numbers[0]); j++) {
    small = 0;
    value = 0;
    if (numbers[j][2]) {
      SQLGetDescField(ipd, i, (SQLSMALLINT)numbers[j][0], &small, 0, NULL);
      value = small;
    } else {
      SQLGetDescField(ipd, i, (SQLSMALLINT)numbers[j][0], &value, 0, NULL);
    }
    item->number[numbers[j][1]] = value;
  }
  for (j = 0; j < sizeof(strings) / sizeof(strings[0]); j++) {
    s[0] = '\0';
    SQLGetDescField(ipd, i, (SQLSMALLINT)strings[j][0], s,
                    (SQLINTEGER)sizeof(s), NULL);
    if (s[0] != '\0') {
      vsql_m_copy(&item->string[strings[j][1]], s);
    }
  }
  item->number[VSQL_M_KEY_MEMBER] = 0;

  if (item->number[VSQL_M_TYPE] >= SQL_TYPE_DATE &&
      item->number[VSQL_M_TYPE] <= SQL_TYPE_TIMESTAMP_WITH_TIMEZONE) {
    item->number[VSQL_M_TYPE] = SQL_DATETIME;
  }
  if (item->number[VSQL_M_TYPE] >= SQL_INTERVAL_YEAR &&
      item->number[VSQL_M_TYPE] <= SQL_INTERVAL_MINUTE_TO_SECOND) {
    item->number[VSQL_M_TYPE] = SQL_INTERVAL;
  }
}

/*
 * vsql_m_describe_input is a <describe input statement>. Each "?" is one
 * input dynamic parameter, and no dynamic parameter has subordinate
 * descriptors.
 *
 * ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 5.a and 6.f.i.1
 */
static void vsql_m_describe_input(char *sqlstate, const char *statement,
                                  const char *name, const void *module) {
  struct vsql_m_prepared *p = vsql_m_prepared_statement(sqlstate, statement);
  struct vsql_m_descriptor *d;
  SQLSMALLINT params = 0, i;
  SQLHDESC ipd = 0;

  if (p == NULL) {
    return;
  }
  d = vsql_m_descriptor(sqlstate, name, module);
  if (d == NULL) {
    return;
  }

  /* ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 6.a to 6.c */
  SQLGetStmtAttr(p->stmt, SQL_ATTR_IMP_PARAM_DESC, &ipd, 0, NULL);
  SQLGetDescField(ipd, 0, SQL_DESC_COUNT, &params, 0, NULL);
  d->count = params;
  d->top_level_count = params;
  strcpy(d->dynamic_function, p->dynamic_function);
  d->dynamic_function_code = p->dynamic_function_code;

  /* ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 6.e and 6.f */
  if (params > d->max) {
    vsql_m_status(sqlstate, "01005");
    return;
  }

  for (i = 1; i <= params; i++) {
    vsql_m_describe_parameter(ipd, i, &d->items[i - 1]);
  }
  vsql_m_status(sqlstate, "00000");
}

/* section input */
/*
 * An <input using clause> is the host parameters (n of them) or an SQL
 * descriptor area. n is -1 when there is no <input using clause>.
 *
 * ISO/IEC 9075-2:2023, 20.11, <input using clause>
 */
struct vsql_m_input {
  int n;
  struct vsql_m_param *params;
  const char *descriptor;
  const void *module;
};

/* vsql_m_bind_item binds DATA of an item descriptor area to dynamic parameter
 * i, or the null value if INDICATOR is negative. It binds the value as its own
 * type. When vsql executes the statement, it casts the value to the type of
 * the dynamic parameter (see PreparedStmt.with_parameters).
 *
 * An interval is its concise data type (such as SQL_INTERVAL_YEAR).
 * SQLBindParameter calculates its leading field precision from its length in
 * positions (the ColumnSize). Thus, the ColumnSize is the sum of these (see
 * ISO/IEC 9075-3:2003, 6.6, BindParameter, General Rules, 18.b):
 *
 * - The leading field precision.
 * - The length of the fields after the leading field (with their separators).
 * - The fractional seconds and a period.
 * - 1 for the sign of the value, if it has a sign.
 *
 * ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 6.b.i */
static SQLRETURN vsql_m_bind_item(SQLHSTMT stmt, SQLSMALLINT i,
                                  struct vsql_m_item *item) {
  SQLINTEGER *number = item->number, size = 0, code;
  SQLSMALLINT type = (SQLSMALLINT)number[VSQL_M_TYPE], c,
              digits = (SQLSMALLINT)number[VSQL_M_SCALE];
  size_t buffer;

  c = vsql_m_c_type(item, &buffer);
  if (type == SQL_DATETIME) {
    type = (SQLSMALLINT)(SQL_TYPE_DATE - SQL_CODE_DATE +
                         number[VSQL_M_DATETIME_INTERVAL_CODE]);
  }
  if (type == SQL_CHAR || type == SQL_VARCHAR || type == SQL_CLOB ||
      type == SQL_BINARY || type == SQL_VARBINARY || type == SQL_BLOB) {
    size = number[VSQL_M_LENGTH];
  } else if (type == SQL_INTERVAL) {
    code = number[VSQL_M_DATETIME_INTERVAL_CODE];
    type = (SQLSMALLINT)(SQL_INTERVAL_YEAR - SQL_CODE_YEAR + code);
    size = number[VSQL_M_DATETIME_INTERVAL_PRECISION];
    if (code == SQL_CODE_DAY_TO_SECOND) {
      size += 9;
    } else if (code == SQL_CODE_DAY_TO_MINUTE ||
               code == SQL_CODE_HOUR_TO_SECOND) {
      size += 6;
    } else if (code == SQL_CODE_YEAR_TO_MONTH || code == SQL_CODE_DAY_TO_HOUR ||
               code == SQL_CODE_HOUR_TO_MINUTE ||
               code == SQL_CODE_MINUTE_TO_SECOND) {
      size += 3;
    }
    digits = 0;
    if (vsql_m_has_seconds(code)) {
      digits = (SQLSMALLINT)number[VSQL_M_PRECISION];
      size += digits > 0 ? digits + 1 : 0;
    }
    if (item->data != NULL &&
        (*(char *)item->data == '+' || *(char *)item->data == '-')) {
      size++;
    }
  } else if (type != SQL_BOOLEAN) {
    size = number[VSQL_M_PRECISION];
  }
  item->length = number[VSQL_M_INDICATOR] < 0 ? SQL_NULL_DATA
                 : c == SQL_CHAR              ? SQL_NTS
                 : c == SQL_BINARY || c == SQL_VARBINARY || c == SQL_BLOB
                     ? item->octets
                     : 0;

  return SQLBindParameter(stmt, i, SQL_PARAM_MODE_IN, c, type, size, digits,
                          item->data == NULL ? &item->length : item->data, 0,
                          &item->length);
}

/*
 * vsql_m_bind binds the <input using clause> to the dynamic parameters of a
 * statement that vsql prepared from sql. If they do not match, it returns 0
 * (and sets the status parameter).
 *
 * ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 2 and 3
 */
static int vsql_m_bind(char *sqlstate, SQLHSTMT stmt, const char *sql,
                       struct vsql_m_input *in) {
  struct vsql_m_descriptor *d;
  SQLRETURN rc = SQL_SUCCESS;
  int single, n = vsql_m_scan(sql, &single), i;

  if (in->descriptor != NULL) {
    /* ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 5 and 5.d.ii */
    d = vsql_m_descriptor(sqlstate, in->descriptor, in->module);
    if (d == NULL || !vsql_m_items(sqlstate, d, n, "07001")) {
      return 0;
    }
    for (i = 0; i < n && !vsql_m_failed(rc); i++) {
      if (d->items[i].data == NULL &&
          d->items[i].number[VSQL_M_INDICATOR] >= 0) {
        vsql_m_status(sqlstate, "07001");
        return 0;
      }
      rc = vsql_m_bind_item(stmt, (SQLSMALLINT)(i + 1), &d->items[i]);
    }
  } else if (in->n < 0) {
    /* ISO/IEC 9075-2:2023, 20.13, <execute statement>, General Rules, 5
     * ISO/IEC 9075-2:2023, 20.19, <dynamic open statement>, General Rules, 3
     */
    if (n > 0) {
      vsql_m_status(sqlstate, "07004");
      return 0;
    }
  } else {
    /* ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 4
     */
    if (in->n != n) {
      vsql_m_status(sqlstate, "07001");
      return 0;
    }
    rc = vsql_m_bind_params(stmt, n, in->params);
  }

  if (vsql_m_failed(rc)) {
    vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, stmt);
    return 0;
  }

  return 1;
}

/* section output */
/*
 * An <output using clause> is the targets (n of them) or an SQL descriptor
 * area. n is -1 when there is no <output using clause>.
 *
 * ISO/IEC 9075-2:2023, 20.12, <output using clause>
 */
struct vsql_m_output {
  int n;
  struct vsql_m_target *targets;
  const char *descriptor;
  const void *module;
};

/*
 * vsql_m_cut returns the position in a UTF-8 string where a cut gives length
 * characters or less.
 */
static char *vsql_m_cut(char *s, SQLINTEGER length) {
  for (; *s != '\0'; s++) {
    if (((unsigned char)*s & 0xC0) != 0x80 && length-- == 0) {
      break;
    }
  }

  return s;
}

/*
 * vsql_m_get_column sets DATA, INDICATOR, RETURNED_LENGTH and
 * RETURNED_OCTET_LENGTH of the item descriptor area from the value of column
 * i. It casts the value to the data type of the item. It pads a CHARACTER with
 * spaces to its length. The returned lengths are one of these:
 *
 * - If the item is a CHARACTER VARYING (or BINARY VARYING), the lengths of the
 *   assigned value.
 * - If the column is a CHARACTER VARYING and the item is not, the lengths of
 *   the value of the column. This is also true when the value does not fit, or
 *   when the item is not a string.
 * - If the column is a BINARY VARYING and the item is a BINARY, the length of
 *   the value of the column.
 * - If not, the lengths do not change.
 *
 * vsql_m_get_column cuts a string to LENGTH characters, like a
 * <cast specification>. Thus, the result is a warning (string data, right
 * truncation) only if a removed character is not a space. This includes the
 * remaining part of a value that did not fit DATA. vsql_m_get_column reads
 * (and discards) that part to check it.
 *
 * ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11.d and 12.d
 * ISO/IEC 9075-2:2023, 20.12, <output using clause>, General Rules, 5.d.ii and 5.e.i
 */
static SQLRETURN vsql_m_get_column(SQLHSTMT stmt, SQLSMALLINT i,
                                   struct vsql_m_item *item) {
  SQLINTEGER *number = item->number, length = 0, column_type = 0;
  SQLINTEGER characters = 0, octets = 0;
  size_t size;
  SQLSMALLINT c = vsql_m_c_type(item, &size);
  char *data = (char *)malloc(size), piece[256], *s;
  SQLRETURN rc;

  if (data == NULL) {
    return SQL_ERROR;
  }

  /*
   * If the item is not a CHARACTER VARYING, read the value of a CHARACTER
   * VARYING column first, to get its lengths. This must occur first, because
   * after a truncation below, the next read starts at the cut, not at the
   * start of the value. An error here is also an error for the same value
   * below.
   */
  if (number[VSQL_M_TYPE] != SQL_VARCHAR && number[VSQL_M_TYPE] != SQL_CLOB) {
    SQLColAttribute(stmt, i, SQL_DESC_TYPE, NULL, 0, NULL, &column_type);
  }

  /* A CHARACTER LARGE OBJECT (or BINARY LARGE OBJECT) has a length like a
   * CHARACTER VARYING (or BINARY VARYING). */
  if (column_type == SQL_CLOB) {
    column_type = SQL_VARCHAR;
  }
  if (column_type == SQL_BLOB) {
    column_type = SQL_VARBINARY;
  }
  if (column_type == SQL_VARCHAR) {
    do {
      piece[0] = '\0';
      rc = SQLGetData(stmt, i, SQL_CHAR, piece, sizeof(piece), NULL);
      characters += vsql_m_characters(piece);
      octets += (SQLINTEGER)strlen(piece);
    } while (rc == SQL_SUCCESS_WITH_INFO);
  }

  memset(data, 0, size);
  rc = SQLGetData(stmt, i, c, data, (SQLINTEGER)size, &length);
  if (vsql_m_failed(rc)) {
    free(data);
    return rc;
  }
  free(item->data);
  item->data = data;
  number[VSQL_M_INDICATOR] = length == SQL_NULL_DATA ? -1 : 0;
  if (length == SQL_NULL_DATA) {
    return rc;
  }

  /*
   * Cut a binary string to LENGTH octets (with a warning, like a
   * <cast specification>), and pad a BINARY with X'00' to LENGTH octets.
   *
   * ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 13.a and 13.b
   */
  if (c == SQL_BINARY || c == SQL_VARBINARY || c == SQL_BLOB) {
    item->octets = c == SQL_BINARY || length > (SQLINTEGER)size
                       ? (SQLINTEGER)size
                       : length;
    if (c != SQL_BINARY) {
      number[VSQL_M_RETURNED_LENGTH] = item->octets;
      number[VSQL_M_RETURNED_OCTET_LENGTH] = item->octets;
    } else if (column_type == SQL_VARBINARY) {
      number[VSQL_M_RETURNED_LENGTH] = length;
      number[VSQL_M_RETURNED_OCTET_LENGTH] = length;
    }
    return rc;
  }

  if (number[VSQL_M_TYPE] == SQL_CHAR || number[VSQL_M_TYPE] == SQL_VARCHAR ||
      number[VSQL_M_TYPE] == SQL_CLOB) {
    int truncated = 0;

    while (rc == SQL_SUCCESS_WITH_INFO) {
      piece[0] = '\0';
      rc = SQLGetData(stmt, i, SQL_CHAR, piece, sizeof(piece), NULL);
      truncated |= piece[strspn(piece, " ")] != '\0';
    }
    s = vsql_m_cut(data, number[VSQL_M_LENGTH]);
    truncated |= s[strspn(s, " ")] != '\0';
    *s = '\0';
    rc = truncated ? SQL_SUCCESS_WITH_INFO : SQL_SUCCESS;
  }
  if (number[VSQL_M_TYPE] == SQL_CHAR) {
    SQLINTEGER padded = vsql_m_characters(data);

    s = data + strlen(data);
    for (; padded < number[VSQL_M_LENGTH]; padded++) {
      *s++ = ' ';
    }
    *s = '\0';
  }
  if (number[VSQL_M_TYPE] == SQL_VARCHAR || number[VSQL_M_TYPE] == SQL_CLOB) {
    characters = vsql_m_characters(data);
    octets = (SQLINTEGER)strlen(data);
    column_type = SQL_VARCHAR;
  }
  if (column_type == SQL_VARCHAR) {
    number[VSQL_M_RETURNED_LENGTH] = characters;
    number[VSQL_M_RETURNED_OCTET_LENGTH] = octets;
  }

  return rc;
}

/*
 * vsql_m_into assigns the values of the current row of stmt (rc is the return
 * code of the fetch) to the <output using clause>. It returns 1 if it assigned
 * the values. If not, it sets the status parameter (no data is not an
 * assignment).
 *
 * ISO/IEC 9075-2:2023, 20.12, <output using clause>, General Rules, 1 and 2.a
 * ISO/IEC 9075-2:2023, 20.20, <dynamic fetch statement>, General Rules, 4 and 5
 */
static int vsql_m_into(char *sqlstate, SQLHSTMT stmt, SQLRETURN rc,
                       struct vsql_m_output *out) {
  struct vsql_m_descriptor *d;
  SQLSMALLINT columns = 0;
  int i, truncated = 0;

  if (!vsql_m_failed(rc) && rc != SQL_NO_DATA) {
    rc = SQLNumResultCols(stmt, &columns);
  }
  if (vsql_m_failed(rc) || rc == SQL_NO_DATA) {
    vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, stmt);
    return 0;
  }

  if (out->descriptor == NULL) {
    /* ISO/IEC 9075-2:2023, 20.12, <output using clause>, General Rules, 3 and 5.e.ii */
    if (out->n != columns) {
      vsql_m_status(sqlstate, "07002");
      return 0;
    }
    rc = vsql_m_assign_row(stmt, rc, out->n, out->targets, &truncated);
  } else {
    /* ISO/IEC 9075-2:2023, 20.12, <output using clause>, General Rules, 4
     */
    d = vsql_m_descriptor(sqlstate, out->descriptor, out->module);
    if (d == NULL || !vsql_m_items(sqlstate, d, columns, "07002")) {
      return 0;
    }
    for (i = 0; i < columns && !vsql_m_failed(rc); i++) {
      rc = vsql_m_get_column(stmt, (SQLSMALLINT)(i + 1), &d->items[i]);
      if (rc == SQL_SUCCESS_WITH_INFO) {
        truncated = 1;
      }
    }
  }

  if (vsql_m_failed(rc)) {
    vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, stmt);
    return 0;
  }
  vsql_m_assigned(sqlstate, truncated);

  return 1;
}

/* section execute_prepared */
/*
 * vsql_m_execute_prepared is an <execute statement>. An EXECUTE of a
 * <dynamic select statement> is permitted only if it is a
 * <dynamic single row select statement>, with an <output using clause>. Other
 * statements have no output dynamic parameters. It returns 1 if it assigned
 * the values of a row.
 *
 * ISO/IEC 9075-2:2023, 20.12, <output using clause>, General Rules, 2.b
 * ISO/IEC 9075-2:2023, 20.13, <execute statement>, General Rules, 2 and 7
 * ISO/IEC 9075-2:2023, 20.13, <execute statement>, General Rules, 10
 */
static int vsql_m_execute_prepared(char *sqlstate, const char *name,
                                   struct vsql_m_input *in,
                                   struct vsql_m_output *out) {
  struct vsql_m_prepared *p = vsql_m_prepared_statement(sqlstate, name);
  struct vsql_m_descriptor *d;
  SQLSMALLINT columns = 0;
  SQLRETURN rc;
  int single, assigned;

  if (p == NULL) {
    return 0;
  }
  strcpy(vsql_m_da.dynamic_function, p->dynamic_function);
  vsql_m_da.dynamic_function_code = p->dynamic_function_code;

  vsql_m_scan(p->sql, &single);
  SQLNumResultCols(p->stmt, &columns);
  if (columns > 0) {
    /* ISO/IEC 9075-2:2023, 20.13, <execute statement>, General Rules, 3.a and 3.b */
    if (!single) {
      vsql_m_status(sqlstate, "07003");
      return 0;
    }

    /* ISO/IEC 9075-2:2023, 20.13, <execute statement>, General Rules, 6 */
    if (out->n < 0 && out->descriptor == NULL) {
      vsql_m_status(sqlstate, "07007");
      return 0;
    }
    strcpy(vsql_m_da.dynamic_function, "SELECT");
    vsql_m_da.dynamic_function_code = 41;
  } else if (out->descriptor != NULL) {
    d = vsql_m_descriptor(sqlstate, out->descriptor, out->module);
    if (d == NULL || !vsql_m_items(sqlstate, d, 0, "07002")) {
      return 0;
    }
  } else if (out->n > 0) {
    vsql_m_status(sqlstate, "07002");
    return 0;
  }

  if (!vsql_m_bind(sqlstate, p->stmt, p->sql, in)) {
    return 0;
  }

  /* The statement starts an SQL-transaction, if it is not a
   * <set transaction statement> (75).
   *
   * ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 10
   * ISO/IEC 9075-2:2023, 20.13, <execute statement>, General Rules, 9 */
  if (p->dynamic_function_code != 75) {
    vsql_m_current->active = 1;
  }
  rc = SQLExecute(p->stmt);
  if (!vsql_m_failed(rc)) {
    SQLGetDiagField(SQL_HANDLE_STMT, p->stmt, 0, SQL_DIAG_ROW_COUNT,
                    &vsql_m_da.row_count, 0, NULL);
  }
  vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, p->stmt);
  if (columns == 0 || vsql_m_failed(rc)) {
    return 0;
  }

  /* There must be one row.
   *
   * ISO/IEC 9075-2:2023, 20.21, <dynamic single row select statement>, General Rules, 2.a and 2.b */
  assigned = vsql_m_into(sqlstate, p->stmt, SQLFetch(p->stmt), out);
  if (assigned) {
    rc = SQLFetch(p->stmt);
    if (rc == SQL_SUCCESS || rc == SQL_SUCCESS_WITH_INFO) {
      vsql_m_status(sqlstate, "21000");
    } else if (rc != SQL_NO_DATA) {
      vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, p->stmt);
    }
  }
  SQLCloseCursor(p->stmt);

  return assigned;
}

/* section execute_immediate */
/*
 * vsql_m_execute_immediate is an <execute immediate statement>, which prepares
 * and executes a statement, without a prepared statement. If the statement is
 * a query, or has a dynamic parameter, the result is: syntax error or access
 * rule violation.
 *
 * ISO/IEC 9075-2:2023, 20.14, <execute immediate statement>, General Rules, 1 to 3
 */
static void vsql_m_execute_immediate(char *sqlstate, const char *sql) {
  struct vsql_m_connection *c = vsql_m_connection(sqlstate);
  SQLSMALLINT columns = 0;
  SQLHSTMT stmt;
  SQLRETURN rc;
  int single;

  if (c == NULL) {
    return;
  }
  if (vsql_m_scan(sql, &single) > 0) {
    vsql_m_status(sqlstate, "42000");
    return;
  }

  rc = SQLAllocHandle(SQL_HANDLE_STMT, c->dbc, &stmt);
  if (vsql_m_failed(rc)) {
    vsql_m_diag(sqlstate, rc, SQL_HANDLE_DBC, c->dbc);
    return;
  }

  rc = SQLPrepare(stmt, (SQLCHAR *)sql, SQL_NTS);
  if (!vsql_m_failed(rc)) {
    SQLGetDiagField(SQL_HANDLE_STMT, stmt, 0, SQL_DIAG_DYNAMIC_FUNCTION,
                    vsql_m_da.dynamic_function,
                    sizeof(vsql_m_da.dynamic_function), NULL);
    SQLGetDiagField(SQL_HANDLE_STMT, stmt, 0, SQL_DIAG_DYNAMIC_FUNCTION_CODE,
                    &vsql_m_da.dynamic_function_code, 0, NULL);
    rc = SQLNumResultCols(stmt, &columns);
  }
  if (!vsql_m_failed(rc) && columns > 0) {
    vsql_m_status(sqlstate, "42000");
    SQLFreeHandle(SQL_HANDLE_STMT, stmt);
    return;
  }

  /* The statement starts an SQL-transaction, if it is not a
   * <set transaction statement> (75).
   *
   * ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 10
   */
  if (!vsql_m_failed(rc)) {
    if (vsql_m_da.dynamic_function_code != 75) {
      c->active = 1;
    }
    rc = SQLExecute(stmt);
  }
  if (!vsql_m_failed(rc)) {
    SQLGetDiagField(SQL_HANDLE_STMT, stmt, 0, SQL_DIAG_ROW_COUNT,
                    &vsql_m_da.row_count, 0, NULL);
  }
  vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, stmt);
  SQLFreeHandle(SQL_HANDLE_STMT, stmt);
}

/* section open_dynamic */
/*
 * vsql_m_open_dynamic opens the dynamic cursor i, which the module declares for
 * a prepared statement. The CLI statement of the cursor prepares the statement
 * again. Thus, the cursor stays the same if a later PREPARE changes the
 * prepared statement, and more than one cursor can use the same prepared
 * statement. The cursor is updatable if its query is updatable.
 *
 * ISO/IEC 9075-2:2023, 20.19, <dynamic open statement>, General Rules, 4 to 7
 * ISO/IEC 9075-2:2023, 15.1, Effect of opening a cursor, General Rules, 4.b
 */
static void vsql_m_open_dynamic(char *sqlstate, int i, const char *name,
                                int hold, const char *statement,
                                struct vsql_m_input *in) {
  struct vsql_m_prepared *p = vsql_m_prepared_statement(sqlstate, statement);
  SQLSMALLINT columns = 0;
  SQLHSTMT stmt;
  SQLRETURN rc;

  if (p == NULL) {
    return;
  }

  /* ISO/IEC 9075-2:2023, 20.19, <dynamic open statement>, General Rules, 1.a.ii */
  SQLNumResultCols(p->stmt, &columns);
  if (columns == 0) {
    vsql_m_status(sqlstate, "07005");
    return;
  }

  stmt = vsql_m_cursor(sqlstate, i, name, hold);
  if (stmt == 0) {
    return;
  }

  /* A cursor that is already open is an invalid cursor state (from libvsql).
   * If not, and the cursor does not open, free the CLI statement, like
   * vsql_m_open_cursor. */
  rc = SQLPrepare(stmt, (SQLCHAR *)p->sql, SQL_NTS);
  if (vsql_m_failed(rc)) {
    vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, stmt);
    if (strcmp(sqlstate, "24000") == 0) {
      return;
    }
  } else if (vsql_m_bind(sqlstate, stmt, p->sql, in)) {
    vsql_m_current->active = 1;
    rc = SQLExecute(stmt);
    vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, stmt);
    if (!vsql_m_failed(rc)) {
      return;
    }
  }

  SQLFreeHandle(SQL_HANDLE_STMT, stmt);
  vsql_m_cursors(vsql_m_current)[i] = 0;
}

/* section fetch_dynamic */
/*
 * vsql_m_fetch_dynamic moves the dynamic cursor i to the next row and assigns
 * its values to the <output using clause>. It returns 1 if it assigned them.
 *
 * ISO/IEC 9075-2:2023, 20.20, <dynamic fetch statement>, General Rules, 2 and 3
 */
static int vsql_m_fetch_dynamic(char *sqlstate, int i,
                                struct vsql_m_output *out) {
  SQLHSTMT stmt = vsql_m_cursor(sqlstate, i, NULL, 0);

  return stmt != 0 && vsql_m_into(sqlstate, stmt, SQLFetch(stmt), out);
}
