/* section scan */
/*
 * vsql_m_scan returns the number of dynamic parameters ("?") in the text of a
 * statement that are not in a literal, a delimited identifier or a comment. It
 * sets single to 1 if the statement can be a
 * <dynamic single row select statement>, which is a <query specification>.
 * This is true when the statement starts with SELECT, and does not have a
 * UNION, EXCEPT, INTERSECT, ORDER BY, OFFSET or FETCH outside of
 * parentheses.
 *
 * ISO/IEC 9075-2:2023, 20.21, <dynamic single row select statement>
 */
static int vsql_m_scan(const char *sql, int *single) {
  static const char *const words[] = {"UNION", "EXCEPT", "INTERSECT",
                                      "ORDER", "OFFSET", "FETCH"};
  int n = 0, depth = 0, first = 1, depth_comment;
  size_t i = 0, start, j, k;
  char word[10], quote;

  *single = 0;
  while (sql[i] != '\0') {
    if (sql[i] == '\'' || sql[i] == '"') {
      /* A doubled quote is the end of one string and the start of another. */
      quote = sql[i++];
      while (sql[i] != '\0' && sql[i] != quote) {
        i++;
      }
      if (sql[i] != '\0') {
        i++;
      }
    } else if (sql[i] == '/' && sql[i + 1] == '*') {
      /* A bracketed comment can contain other bracketed comments. */
      depth_comment = 1;
      i += 2;
      while (sql[i] != '\0' && depth_comment > 0) {
        if (sql[i] == '/' && sql[i + 1] == '*') {
          depth_comment++;
          i++;
        } else if (sql[i] == '*' && sql[i + 1] == '/') {
          depth_comment--;
          i++;
        }
        i++;
      }
    } else if (sql[i] == '-' && sql[i + 1] == '-') {
      while (sql[i] != '\0' && sql[i] != '\n') {
        i++;
      }
    } else if (isalpha((unsigned char)sql[i]) || sql[i] == '_') {
      start = i;
      while (isalnum((unsigned char)sql[i]) || sql[i] == '_') {
        i++;
      }
      for (j = 0; j < i - start && j < sizeof(word) - 1; j++) {
        word[j] = (char)toupper((unsigned char)sql[start + j]);
      }
      word[j] = '\0';
      if (first) {
        *single = strcmp(word, "SELECT") == 0;
        first = 0;
      } else if (depth == 0) {
        for (k = 0; k < sizeof(words) / sizeof(words[0]); k++) {
          if (strcmp(word, words[k]) == 0) {
            *single = 0;
          }
        }
      }
    } else {
      if (sql[i] == '?') {
        n++;
      } else if (sql[i] == '(') {
        depth++;
      } else if (sql[i] == ')') {
        depth--;
      }
      first = first && isspace((unsigned char)sql[i]);
      i++;
    }
  }

  return n;
}

/* section find_descriptor */
/*
 * The SQL descriptor areas of an SQL-connection. Each <SQL dynamic statement>
 * that uses one is transaction-initiating.
 *
 * ISO/IEC 9075-2:2023, 4.41.4, SQL-statements and transaction states
 */
static struct vsql_m_descriptor **
vsql_m_find_descriptor(struct vsql_m_connection *c, const char *name,
                       const void *module) {
  struct vsql_m_descriptor **d = &c->descriptors;

  while (*d != NULL &&
         ((*d)->module != module || strcmp((*d)->name, name) != 0)) {
    d = &(*d)->next;
  }

  return d;
}

/* section descriptor */
/*
 * vsql_m_descriptor returns the SQL descriptor area with the name in the
 * current SQL-connection. If there is no such area, it returns NULL (and sets
 * the status parameter): invalid SQL descriptor name.
 *
 * ISO/IEC 9075-2:2023, 20.4, <get descriptor statement>, General Rules, 1
 * ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 1
 * ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 3
 * ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 1
 * ISO/IEC 9075-2:2023, 20.12, <output using clause>, General Rules, 4.a
 */
static struct vsql_m_descriptor *
vsql_m_descriptor(char *sqlstate, const char *name, const void *module) {
  struct vsql_m_connection *c = vsql_m_connection(sqlstate);
  struct vsql_m_descriptor *d;

  if (c == NULL) {
    return NULL;
  }
  c->active = 1;

  d = *vsql_m_find_descriptor(c, name, module);
  if (d == NULL) {
    vsql_m_status(sqlstate, "33000");
  }

  return d;
}

/* section match */
/*
 * vsql_m_matches is 1 if the data type of a host parameter matches the data
 * type of an item descriptor area:
 *
 * - type is a code from Table 28. length is the length of a CHARACTER,
 *   CHARACTER VARYING, CHARACTER LARGE OBJECT, BINARY, BINARY VARYING or
 *   BINARY LARGE OBJECT.
 * - A CHARACTER VARYING, CHARACTER LARGE OBJECT, BINARY VARYING or BINARY
 *   LARGE OBJECT target also matches a shorter item.
 * - The standard lets each implementation decide some matches. In vsql, a
 *   DOUBLE PRECISION matches a FLOAT. A character string matches a NUMERIC,
 *   DECIMAL, DECFLOAT, datetime or interval (which do not have a C data type),
 *   as its value cast to a character string.
 *
 * ISO/IEC 9075-2:2023, 20.1, Description of SQL descriptor areas, Syntax Rules, 7 and 8
 */
static int vsql_m_matches(struct vsql_m_item *item, SQLSMALLINT type,
                          SQLINTEGER length, int target) {
  SQLINTEGER t = item->number[VSQL_M_TYPE], l = item->number[VSQL_M_LENGTH];

  switch (type) {
  case SQL_CHAR:
  case SQL_VARCHAR:
    if (t == SQL_NUMERIC || t == SQL_DECIMAL || t == SQL_DECFLOAT ||
        t == SQL_DATETIME || t == SQL_INTERVAL) {
      return 1;
    }
    return t == type &&
           (l == length || (type == SQL_VARCHAR && target && length >= l));
  case SQL_CLOB:
  case SQL_BINARY:
  case SQL_VARBINARY:
  case SQL_BLOB:
    /* ISO/IEC 9075-2:2023, 20.1, Description of SQL descriptor areas, Syntax Rules, 7.b, 7.d and 7.e */
    return t == type && (l == length || (type != SQL_BINARY && target &&
                                         length >= l));
  case SQL_DOUBLE:
    return t == SQL_DOUBLE || t == SQL_FLOAT;
  }

  return t == type;
}

/* section seconds */
/*
 * vsql_m_has_seconds is 1 if a DATETIME_INTERVAL_CODE of an interval ends with
 * SECOND. Then the interval has a fractional seconds precision.
 *
 * ISO/IEC 9075-2:2023, 20.1, Description of SQL descriptor areas, General Rules, 3
 */
static int vsql_m_has_seconds(SQLINTEGER code) {
  return code == SQL_CODE_SECOND || code == SQL_CODE_DAY_TO_SECOND ||
         code == SQL_CODE_HOUR_TO_SECOND || code == SQL_CODE_MINUTE_TO_SECOND;
}

/* section items */
/*
 * vsql_m_valid is 1 if an item descriptor area is valid for a type that vsql
 * has. vsql does not have a ROW, ARRAY or MULTISET type, so LEVEL must be 0
 * (zero). A CHARACTER or CHARACTER VARYING is always in the character set of
 * the SQL-session, so vsql_m_valid does not check its CHARACTER_SET_NAME.
 *
 * ISO/IEC 9075-2:2023, 20.1, Description of SQL descriptor areas, Syntax Rules, 6
 */
static int vsql_m_valid(struct vsql_m_item *item) {
  SQLINTEGER *number = item->number;

  if (number[VSQL_M_LEVEL] != 0) {
    return 0;
  }

  switch (number[VSQL_M_TYPE]) {
  case SQL_CHAR:
  case SQL_VARCHAR:
    return number[VSQL_M_LENGTH] >= 1;
  case SQL_CLOB:
  case SQL_BINARY:
  case SQL_VARBINARY:
  case SQL_BLOB:
    /* ISO/IEC 9075-2:2023, 20.1, Description of SQL descriptor areas, Syntax Rules, 6.a and 6.c */
    return number[VSQL_M_LENGTH] >= 1;
  case SQL_INTERVAL:
    /* The leading field precision is 1 to 8, and the fractional seconds
     * precision (of an interval that ends with SECOND) is 0 to 6.
     *
     * ISO/IEC 9075-2:2023, 20.1, Description of SQL descriptor areas, Syntax Rules, 6.l */
    return number[VSQL_M_DATETIME_INTERVAL_CODE] >= SQL_CODE_YEAR &&
           number[VSQL_M_DATETIME_INTERVAL_CODE] <= SQL_CODE_MINUTE_TO_SECOND &&
           number[VSQL_M_DATETIME_INTERVAL_PRECISION] >= 1 &&
           number[VSQL_M_DATETIME_INTERVAL_PRECISION] <= 8 &&
           (!vsql_m_has_seconds(number[VSQL_M_DATETIME_INTERVAL_CODE]) ||
            (number[VSQL_M_PRECISION] >= 0 && number[VSQL_M_PRECISION] <= 6));
  case SQL_NUMERIC:
  case SQL_DECIMAL:
    return number[VSQL_M_PRECISION] >= 1 && number[VSQL_M_SCALE] >= 0 &&
           number[VSQL_M_SCALE] <= number[VSQL_M_PRECISION];
  case SQL_FLOAT:
    return number[VSQL_M_PRECISION] >= 1;
  case SQL_DECFLOAT:
    /* ISO/IEC 9075-2:2023, 20.1, Description of SQL descriptor areas, Syntax Rules, 6.h */
    return number[VSQL_M_PRECISION] == 16 || number[VSQL_M_PRECISION] == 34;
  case SQL_SMALLINT:
  case SQL_INTEGER:
  case SQL_BIGINT:
  case SQL_REAL:
  case SQL_DOUBLE:
  case SQL_BOOLEAN:
    return 1;
  case SQL_DATETIME:
    return number[VSQL_M_DATETIME_INTERVAL_CODE] >= SQL_CODE_DATE &&
           number[VSQL_M_DATETIME_INTERVAL_CODE] <= 5 &&
           number[VSQL_M_PRECISION] >= 0 && number[VSQL_M_PRECISION] <= 9;
  }

  return 0;
}

/*
 * vsql_m_items checks the first COUNT item descriptor areas of d for an
 * <input using clause> or an <output using clause>. There must be n valid item
 * descriptor areas. If not, vsql_m_items returns 0 and sets the status
 * parameter to invalid descriptor count, or to sqlstate (using clause does not
 * match dynamic parameter specifications, or target specifications).
 *
 * ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 5.a to 5.d.i
 * ISO/IEC 9075-2:2023, 20.12, <output using clause>, General Rules, 4.b to 4.e
 */
static int vsql_m_items(char *sqlstate, struct vsql_m_descriptor *d, int n,
                        const char *code) {
  int i;

  if (d->count < 0 || d->count > d->max) {
    vsql_m_status(sqlstate, "07008");
    return 0;
  }

  for (i = 0; i < d->count; i++) {
    if (!vsql_m_valid(&d->items[i])) {
      vsql_m_status(sqlstate, code);
      return 0;
    }
  }

  /* Each LEVEL is 0 (zero), so each item descriptor area is a value. */
  if (d->count != n) {
    vsql_m_status(sqlstate, code);
    return 0;
  }

  return 1;
}

/*
 * vsql_m_c_type returns the C data type of DATA (for SQLBindParameter and
 * SQLGetData), and sets size to its size in bytes. A binary string is its
 * octets (see the octets of the item). A value of a type that does not have a
 * C data type (for example, an interval, which is its literal) is a character
 * string. The string is sufficiently long for all values of the type.
 */
static SQLSMALLINT vsql_m_c_type(struct vsql_m_item *item, size_t *size) {
  SQLINTEGER *number = item->number;

  switch (number[VSQL_M_TYPE]) {
  case SQL_SMALLINT:
    *size = sizeof(SQLSMALLINT);
    return SQL_SMALLINT;
  case SQL_INTEGER:
    *size = sizeof(SQLINTEGER);
    return SQL_INTEGER;
  case SQL_BIGINT:
    *size = sizeof(SQLBIGINT);
    return SQL_BIGINT;
  case SQL_REAL:
    *size = sizeof(SQLREAL);
    return SQL_REAL;
  case SQL_FLOAT:
  case SQL_DOUBLE:
    *size = sizeof(SQLDOUBLE);
    return SQL_DOUBLE;
  case SQL_CHAR:
  case SQL_VARCHAR:
  case SQL_CLOB:
    /* A character is 4 bytes of UTF-8, or less. */
    *size = (size_t)number[VSQL_M_LENGTH] * 4 + 1;
    return SQL_CHAR;
  case SQL_BINARY:
  case SQL_VARBINARY:
  case SQL_BLOB:
    *size = (size_t)number[VSQL_M_LENGTH];
    return (SQLSMALLINT)number[VSQL_M_TYPE];
  case SQL_NUMERIC:
  case SQL_DECIMAL:
    *size = (size_t)number[VSQL_M_PRECISION] + 3;
    return SQL_CHAR;
  case SQL_DECFLOAT:
    /* A sign, the digits, a point and an exponent of 4 digits or less. */
    *size = (size_t)number[VSQL_M_PRECISION] + 10;
    return SQL_CHAR;
  }

  *size = 64;
  return SQL_CHAR;
}

/* section allocate_descriptor */
/*
 * vsql_m_allocate_descriptor creates an SQL descriptor area. The maximum
 * <occurrences> is 32767, which is the largest item number in the SQL/CLI.
 * There is no limit to the number of SQL descriptor areas.
 *
 * ISO/IEC 9075-2:2023, 20.2, <allocate descriptor statement>, General Rules, 2
 */
static void vsql_m_allocate_descriptor(char *sqlstate, const char *name,
                                       const void *module, long long max) {
  struct vsql_m_connection *c = vsql_m_connection(sqlstate);
  struct vsql_m_descriptor *d;

  if (c == NULL) {
    return;
  }
  c->active = 1;

  /* ISO/IEC 9075-2:2023, 20.2, <allocate descriptor statement>, General Rules, 3 */
  if (max < 1 || max > 32767) {
    vsql_m_status(sqlstate, "07009");
    return;
  }

  /* ISO/IEC 9075-2:2023, 20.2, <allocate descriptor statement>, General Rules, 4.a */
  if (*vsql_m_find_descriptor(c, name, module) != NULL) {
    vsql_m_status(sqlstate, "33000");
    return;
  }

  /* LEVEL (and all other components) is 0 (zero).
   *
   * ISO/IEC 9075-2:2023, 20.2, <allocate descriptor statement>, General Rules, 4.b */
  d = (struct vsql_m_descriptor *)calloc(1, sizeof(struct vsql_m_descriptor));
  if (d != NULL) {
    d->items =
        (struct vsql_m_item *)calloc((size_t)max, sizeof(struct vsql_m_item));
  }
  if (d == NULL || d->items == NULL) {
    free(d);
    vsql_m_status(sqlstate, "HY001");
    return;
  }
  d->module = module;
  d->name = name;
  d->max = (SQLINTEGER)max;
  d->next = c->descriptors;
  c->descriptors = d;
  vsql_m_status(sqlstate, "00000");
}

/* section deallocate_descriptor */
/* ISO/IEC 9075-2:2023, 20.3, <deallocate descriptor statement>, General Rules, 1.a and 1.b */
static void vsql_m_deallocate_descriptor(char *sqlstate, const char *name,
                                         const void *module) {
  struct vsql_m_connection *c = vsql_m_connection(sqlstate);
  struct vsql_m_descriptor **d, *next;

  if (c == NULL) {
    return;
  }
  c->active = 1;

  d = vsql_m_find_descriptor(c, name, module);
  if (*d == NULL) {
    vsql_m_status(sqlstate, "33000");
    return;
  }
  next = (*d)->next;
  vsql_m_free_descriptor(*d);
  *d = next;
  vsql_m_status(sqlstate, "00000");
}

/* section get_item */
/*
 * vsql_m_get_item returns item descriptor area n for a
 * <get descriptor statement>, or NULL (and sets the status parameter). data is
 * the type (a code from Table 28) and length of the target of DATA, or 0
 * (zero) if the statement does not get DATA. indicator is 1 if the statement
 * also gets INDICATOR. The targets do not change when there is an exception
 * condition.
 *
 * ISO/IEC 9075-2:2023, 20.4, <get descriptor statement>, General Rules, 6
 */
static struct vsql_m_item *vsql_m_get_item(char *sqlstate, const char *name,
                                           const void *module, long long n,
                                           SQLSMALLINT data, SQLINTEGER length,
                                           int indicator) {
  struct vsql_m_descriptor *d = vsql_m_descriptor(sqlstate, name, module);
  struct vsql_m_item *item;

  if (d == NULL) {
    return NULL;
  }

  /* ISO/IEC 9075-2:2023, 20.4, <get descriptor statement>, General Rules, 2
   */
  if (n < 1 || n > d->max) {
    vsql_m_status(sqlstate, "07009");
    return NULL;
  }

  /* ISO/IEC 9075-2:2023, 20.4, <get descriptor statement>, General Rules, 3
   */
  if (n > d->count) {
    vsql_m_status(sqlstate, "02000");
    return NULL;
  }

  item = &d->items[n - 1];
  if (data != 0) {
    /* ISO/IEC 9075-2:2023, 20.4, <get descriptor statement>, General Rules, 4 */
    if (!vsql_m_matches(item, data, length, 1)) {
      vsql_m_status(sqlstate, "22005");
      return NULL;
    }

    /* ISO/IEC 9075-2:2023, 20.4, <get descriptor statement>, General Rules, 5.c */
    if (item->number[VSQL_M_INDICATOR] < 0 && !indicator) {
      vsql_m_status(sqlstate, "22002");
      return NULL;
    }
  }

  return item;
}

/* section get_data */
/*
 * vsql_m_get_data assigns DATA to the target, which has the data type type and
 * length (in characters, for a string, see vsql_m_put). It does not assign a
 * null or undefined value. It returns 1 if it truncated a string. A binary
 * string always fits, because the data types match:
 *
 * - It pads a BINARY(L) with X'00' to L octets.
 * - It sets the length portion of a BINARY VARYING(L) or BINARY LARGE
 *   OBJECT(L).
 * - It sets the length portion of a CHARACTER LARGE OBJECT(L), in characters
 *   (its data portion has no null character).
 *
 * ISO/IEC 9075-2:2023, 20.4, <get descriptor statement>, General Rules, 7.b.ii
 */
static int vsql_m_get_data(struct vsql_m_item *item, void *target,
                           SQLSMALLINT type, size_t length) {
  struct vsql_m_varbinary *v = (struct vsql_m_varbinary *)target;

  if (item->data == NULL || item->number[VSQL_M_INDICATOR] < 0) {
    return 0;
  }

  switch (type) {
  case SQL_BINARY:
    memset(target, 0, length);
    memcpy(target, item->data, (size_t)item->octets);
    return 0;
  case SQL_VARBINARY:
  case SQL_BLOB:
    v->length = (unsigned long)item->octets;
    memcpy(v->data, item->data, (size_t)item->octets);
    return 0;
  case SQL_CLOB:
    v->length = 0;
    for (length = 0; ((char *)item->data)[length] != '\0'; length++) {
      if ((((unsigned char *)item->data)[length] & 0xC0) != 0x80) {
        v->length++;
      }
    }
    memcpy(v->data, item->data, length);
    return 0;
  case SQL_SMALLINT:
    *(short *)target = *(SQLSMALLINT *)item->data;
    return 0;
  case SQL_INTEGER:
    *(long *)target = *(SQLINTEGER *)item->data;
    return 0;
  case SQL_BIGINT:
    *(long long *)target = *(SQLBIGINT *)item->data;
    return 0;
  case SQL_REAL:
    *(float *)target = *(SQLREAL *)item->data;
    return 0;
  case SQL_DOUBLE:
    *(double *)target = *(SQLDOUBLE *)item->data;
    return 0;
  case SQL_BOOLEAN:
    *(long *)target = strcmp((char *)item->data, "TRUE") == 0;
    return 0;
  }

  return vsql_m_put((char *)target, length, (char *)item->data);
}

/* section set_count */
/* vsql_m_set_count sets COUNT for a <set descriptor statement>.
 *
 * ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 5 */
static void vsql_m_set_count(char *sqlstate, const char *name,
                             const void *module, long long count) {
  struct vsql_m_descriptor *d = vsql_m_descriptor(sqlstate, name, module);

  if (d == NULL) {
    return;
  }
  if (count != (SQLINTEGER)count) {
    vsql_m_status(sqlstate, "22003");
    return;
  }
  d->count = (SQLINTEGER)count;
  vsql_m_status(sqlstate, "00000");
}

/* section set_item */
/*
 * vsql_m_set_item returns item descriptor area n for a
 * <set descriptor statement>, or NULL (and sets the status parameter). A
 * component that the statement set before an exception condition keeps its
 * value.
 *
 * ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 7
 */
static struct vsql_m_item *vsql_m_set_item(char *sqlstate, const char *name,
                                           const void *module, long long n) {
  struct vsql_m_descriptor *d = vsql_m_descriptor(sqlstate, name, module);

  if (d == NULL) {
    return NULL;
  }

  /* ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 2
   */
  if (n < 1 || n > d->max) {
    vsql_m_status(sqlstate, "07009");
    return NULL;
  }

  return &d->items[n - 1];
}

/* section set_number */
/*
 * vsql_m_set_number sets an exact numeric component of an item descriptor
 * area. After this, DATA is undefined. If it cannot set the value, it returns 0
 * (and sets the status parameter).
 *
 * ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 3 and 4.e
 */
static int vsql_m_set_number(char *sqlstate, struct vsql_m_item *item,
                             int component, long long value) {
  SQLINTEGER *number = item->number, level;

  free(item->data);
  item->data = NULL;
  if (value != (SQLINTEGER)value) {
    vsql_m_status(sqlstate, "22003");
    return 0;
  }

  switch (component) {
  case VSQL_M_LEVEL:
    /* vsql does not have a ROW, ARRAY or MULTISET type, so LEVEL can be only
     * 0 (zero) for all item descriptor areas.
     *
     * ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 4.b.i to 5.b.iii */
    if (value != 0) {
      vsql_m_status(sqlstate, "0700E");
      return 0;
    }
    break;
  case VSQL_M_TYPE:
    /* Set the other components (but not LEVEL) to 0 (zero). Thus, SCALE is 0
     * (zero), and the PRECISION of a datetime is 0 (zero). The defaults are:
     *
     * - PRECISION: 18 for a NUMERIC or DECIMAL, 34 for a DECFLOAT, and 53
     *   for a FLOAT.
     * - LENGTH: 1 (one) for a string or binary string. A string is also in
     *   the character set INFORMATION_SCHEMA.UTF8.
     * - DATETIME_INTERVAL_PRECISION: 2 for an interval.
     *
     * ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 4.c.i to 5.c.iii */
    level = number[VSQL_M_LEVEL];
    vsql_m_reset_item(item);
    number[VSQL_M_LEVEL] = level;
    if (value == SQL_CHAR || value == SQL_VARCHAR || value == SQL_CLOB) {
      number[VSQL_M_LENGTH] = 1;
      vsql_m_copy(&item->string[VSQL_M_CHARACTER_SET_SCHEMA],
                  "INFORMATION_SCHEMA");
      vsql_m_copy(&item->string[VSQL_M_CHARACTER_SET_NAME], "UTF8");
    } else if (value == SQL_BINARY || value == SQL_VARBINARY ||
               value == SQL_BLOB) {
      /* ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 4.c.iii.3 */
      number[VSQL_M_LENGTH] = 1;
    } else if (value == SQL_INTERVAL) {
      /* ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 4.c.iii.6 */
      number[VSQL_M_DATETIME_INTERVAL_PRECISION] = 2;
    } else if (value == SQL_NUMERIC || value == SQL_DECIMAL) {
      number[VSQL_M_PRECISION] = 18;
    } else if (value == SQL_DECFLOAT) {
      /* ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 4.c.iii.8 */
      number[VSQL_M_PRECISION] = 34;
    } else if (value == SQL_FLOAT) {
      number[VSQL_M_PRECISION] = 53;
    }
    break;
  case VSQL_M_DATETIME_INTERVAL_CODE:
    /* The PRECISION of an interval that ends with SECOND is 6, and its
     * DATETIME_INTERVAL_PRECISION is 2.
     *
     * ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 4.d.ii, 4.d.ii.1, 4.d.ii.2 and 4.d.ii.3 */
    if (number[VSQL_M_TYPE] == SQL_INTERVAL) {
      if (value < SQL_CODE_YEAR || value > SQL_CODE_MINUTE_TO_SECOND) {
        vsql_m_status(sqlstate, "0700F");
        return 0;
      }
      number[VSQL_M_PRECISION] = vsql_m_has_seconds((SQLINTEGER)value) ? 6 : 0;
      number[VSQL_M_DATETIME_INTERVAL_PRECISION] = 2;
      break;
    }

    /* ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 4.d.i and 4.d.iii */
    if (number[VSQL_M_TYPE] != SQL_DATETIME || value < SQL_CODE_DATE ||
        value > 5) {
      vsql_m_status(sqlstate, "0700F");
      return 0;
    }
    number[VSQL_M_PRECISION] = value == 3 || value == 5 ? 6 : 0;
    break;
  }
  number[component] = (SQLINTEGER)value;

  return 1;
}

/* section set_string */
/* vsql_m_set_string sets a character string component. After this, DATA is
 * undefined.
 *
 * ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 3 and 4.e */
static int vsql_m_set_string(struct vsql_m_item *item, int component,
                             const char *value) {
  free(item->data);
  item->data = NULL;
  vsql_m_copy(&item->string[component], value);

  return 1;
}

/* section set_data */
/*
 * vsql_m_set_data sets DATA to the value of a host parameter, which has the
 * data type type and length (for a string or binary string). If the type does
 * not match the data type of the item, it returns 0 (and sets the status
 * parameter): data exception — error in assignment. The value is:
 *
 * - For a BINARY(L), L octets.
 * - For a BINARY VARYING(L) or BINARY LARGE OBJECT(L), the octets of its data
 *   portion (L or less).
 * - For a CHARACTER LARGE OBJECT(L), the characters of its data portion (L or
 *   less), which DATA has as a C string.
 *
 * ISO/IEC 9075-2:2023, 20.5, <set descriptor statement>, General Rules, 4.a.iii and 4.a.iv
 */
static int vsql_m_set_data(char *sqlstate, struct vsql_m_item *item,
                           SQLSMALLINT type, SQLINTEGER length,
                           const void *value) {
  const struct vsql_m_varbinary *v = (const struct vsql_m_varbinary *)value;
  size_t size = 0;
  SQLINTEGER integer, characters = 0;

  if (!vsql_m_matches(item, type, length, 0)) {
    vsql_m_status(sqlstate, "22005");
    return 0;
  }
  item->octets = 0;

  /* A BOOLEAN is 1 or 0 in C, and 'TRUE' or 'FALSE' in DATA. */
  if (type == SQL_BOOLEAN) {
    value = *(const long *)value ? "TRUE" : "FALSE";
    type = SQL_CHAR;
  }

  switch (type) {
  case SQL_SMALLINT:
    size = sizeof(short);
    break;
  case SQL_INTEGER:
    /* DATA is an SQLINTEGER (see vsql_m_c_type), and a long can be wider. */
    if (*(const long *)value != (SQLINTEGER)*(const long *)value) {
      vsql_m_status(sqlstate, "22003");
      return 0;
    }
    integer = (SQLINTEGER)*(const long *)value;
    value = &integer;
    size = sizeof(integer);
    break;
  case SQL_BIGINT:
    size = sizeof(long long);
    break;
  case SQL_REAL:
    size = sizeof(float);
    break;
  case SQL_DOUBLE:
    size = sizeof(double);
    break;
  case SQL_BINARY:
    item->octets = length;
    size = (size_t)length;
    break;
  case SQL_VARBINARY:
  case SQL_BLOB:
    item->octets = v->length < (unsigned long)length ? (SQLINTEGER)v->length
                                                      : length;
    value = v->data;
    size = (size_t)item->octets;
    break;
  case SQL_CLOB:
    /* The octets of the first characters (as many as the length portion,
     * and length or less), then the null character. */
    for (; size < (size_t)length * 4; size++) {
      if (((unsigned char)v->data[size] & 0xC0) != 0x80) {
        if ((unsigned long)characters == v->length || characters == length) {
          break;
        }
        characters++;
      }
    }
    item->data = realloc(item->data, size + 1);
    if (item->data == NULL) {
      vsql_m_status(sqlstate, "HY001");
      return 0;
    }
    memcpy(item->data, v->data, size);
    ((char *)item->data)[size] = '\0';
    return 1;
  default:
    size = strlen((const char *)value) + 1;
  }

  free(item->data);
  /* A zero-length binary string also has DATA. */
  item->data = malloc(size + 1);
  if (item->data == NULL) {
    vsql_m_status(sqlstate, "HY001");
    return 0;
  }
  memcpy(item->data, value, size);

  return 1;
}
