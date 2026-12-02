/* section put */
/*
 * vsql_m_put assigns a string to a CHARACTER(length) or CHARACTER
 * VARYING(length) target. The target has (length + 1) * 4 bytes, because a
 * UTF-8 character is 4 bytes or less:
 *
 * - vsql_m_put cuts a value of more than length characters to its first length
 *   characters (never a part of a character).
 * - It pads a shorter value with spaces to length characters (not to
 *   length * 4 bytes, which is only for a character set where all of the
 *   characters have the same size).
 *
 * It returns 1 if it truncated the string (warning: string data, right
 * truncation). The value can be the target.
 *
 * ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, General Rules, 7.a-7.e
 * ISO/IEC 9075-2:2023, 9.4, Passing a value from the SQL-server to a host language, General Rules, 5.b
 * ISO/IEC 9075-2:2023, 13.5, Data type correspondences, Table 20
 * ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 6.b and 6.c
 */
static int vsql_m_put(char *target, size_t length, const char *value) {
  size_t octets = 0, characters = 0;
  int truncated;

  for (; value[octets] != '\0'; octets++) {
    if (((unsigned char)value[octets] & 0xC0) != 0x80) {
      if (characters == length) {
        break;
      }
      characters++;
    }
  }
  truncated = value[octets] != '\0';
  memmove(target, value, octets);
  for (; characters < length; characters++) {
    target[octets++] = ' ';
  }
  target[octets] = '\0';

  return truncated;
}

/* section target */
/*
 * The target of a value in the row of a <select statement: single row>. The
 * type is the SQL data type of the host parameter, and length is the length in
 * characters of a string (see vsql_m_put). max_indicator is the largest value
 * that the indicator parameter can contain, or 0 (zero) if there is no
 * indicator parameter.
 */
struct vsql_m_target {
  SQLSMALLINT type;
  SQLINTEGER length;
  SQLPOINTER value;
  SQLINTEGER max_indicator;
  SQLINTEGER indicator;
};

/* vsql_m_characters returns the number of characters that start in a piece of
 * a UTF-8 string, which can end in the middle of a character. */
static SQLINTEGER vsql_m_characters(const char *s) {
  SQLINTEGER characters = 0;

  for (; *s != '\0'; s++) {
    if (((unsigned char)*s & 0xC0) != 0x80) {
      characters++;
    }
  }

  return characters;
}

/*
 * vsql_m_assign_binary assigns a binary string to one of these targets:
 *
 * - A BINARY(L) target, which it pads with X'00' octets to L octets.
 * - A BINARY VARYING(L) or BINARY LARGE OBJECT(L) target, for which it sets
 *   the length portion.
 *
 * It cuts a value of more than L octets to its first L octets (warning: string
 * data, right truncation), and the indicator is its length in octets. For a
 * null value without an indicator parameter, it gets the value again without a
 * length. This raises data exception — null value, no indicator parameter.
 *
 * ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, General Rules, 7.h to 7.n
 * ISO/IEC 9075-2:2023, 9.4, Passing a value from the SQL-server to a host language, General Rules, 5.h.ii, 5.i and 5.j
 */
static SQLRETURN vsql_m_assign_binary(SQLHSTMT stmt, SQLSMALLINT i,
                                      struct vsql_m_target *t) {
  struct vsql_m_varbinary *v = (struct vsql_m_varbinary *)t->value;
  char *data = t->type == SQL_BINARY ? (char *)t->value : v->data;
  SQLINTEGER length = 0;
  SQLRETURN rc;

  memset(data, 0, (size_t)t->length);
  rc = SQLGetData(stmt, i, t->type, data, t->length, &length);
  if (vsql_m_failed(rc)) {
    return rc;
  }
  if (length == SQL_NULL_DATA) {
    if (t->max_indicator == 0) {
      return SQLGetData(stmt, i, t->type, data, t->length, NULL);
    }
    t->indicator = SQL_NULL_DATA;
    return rc;
  }

  if (t->type != SQL_BINARY) {
    v->length = (unsigned long)(length < t->length ? length : t->length);
  }
  if (length <= t->length) {
    t->indicator = 0;
    return rc;
  }
  if (t->max_indicator > 0 && length > t->max_indicator) {
    return VSQL_M_INDICATOR_OVERFLOW;
  }
  t->indicator = length;

  return SQL_SUCCESS_WITH_INFO;
}

/*
 * vsql_m_assign_clob assigns a character string to a CHARACTER LARGE OBJECT(L)
 * target. The target is a struct with a length portion (in characters) and a
 * data portion of L*4 octets (without a null character). It cuts a value of
 * more than L characters to its first L characters (warning: string data,
 * right truncation), and the indicator is its length in characters.
 *
 * ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, General Rules, 7.f and 7.g
 * ISO/IEC 9075-2:2023, 9.4, Passing a value from the SQL-server to a host language, General Rules, 5.h, 5.h.i and 5.h.i.1
 */
static SQLRETURN vsql_m_assign_clob(SQLHSTMT stmt, SQLSMALLINT i,
                                    struct vsql_m_target *t) {
  struct vsql_m_varbinary *v = (struct vsql_m_varbinary *)t->value;
  SQLINTEGER size = t->length * 4 + 1, length = 0, octets, characters = 0;
  char *b = (char *)malloc((size_t)size), piece[256];
  SQLRETURN rc;

  if (b == NULL) {
    return SQL_ERROR;
  }
  rc = SQLGetData(stmt, i, SQL_CHAR, b, size, &length);
  if (!vsql_m_failed(rc) && length == SQL_NULL_DATA) {
    if (t->max_indicator == 0) {
      rc = SQLGetData(stmt, i, SQL_CHAR, b, size, NULL);
    } else {
      t->indicator = SQL_NULL_DATA;
    }
    free(b);
    return rc;
  }
  if (vsql_m_failed(rc)) {
    free(b);
    return rc;
  }

  /* The first L characters. */
  for (octets = 0; b[octets] != '\0'; octets++) {
    if (((unsigned char)b[octets] & 0xC0) != 0x80) {
      if (characters == t->length) {
        break;
      }
      characters++;
    }
  }
  memcpy(v->data, b, (size_t)octets);
  v->length = (unsigned long)characters;
  characters = vsql_m_characters(b);
  free(b);

  /* Count the characters of the remaining part of a long value in pieces. */
  while (rc == SQL_SUCCESS_WITH_INFO) {
    rc = SQLGetData(stmt, i, SQL_CHAR, piece, sizeof(piece), NULL);
    if (vsql_m_failed(rc)) {
      return rc;
    }
    characters += vsql_m_characters(piece);
  }
  if (characters <= t->length) {
    t->indicator = 0;
    return rc;
  }
  if (t->max_indicator > 0 && characters > t->max_indicator) {
    return VSQL_M_INDICATOR_OVERFLOW;
  }
  t->indicator = characters;

  return SQL_SUCCESS_WITH_INFO;
}

/*
 * vsql_m_assign assigns the value of column i to the target. The indicator is
 * one of these:
 *
 * - SQL_NULL_DATA for a null value.
 * - The length in characters of a truncated string (warning: string data,
 *   right truncation).
 * - 0 (zero) for all other values.
 *
 * A null value without an indicator parameter is an exception: data exception
 * — null value, no indicator parameter. A length that is too large for the
 * indicator parameter is an exception: data exception — indicator overflow.
 *
 * SQLGetData converts the value. Thus, SQLGetData casts a value that is not
 * assignable when it gets the value, and it is not a syntax error.
 *
 * ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, Syntax Rules, 3, 4.b and 5.b
 * ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, General Rules, 3 to 6
 * ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, General Rules, 7
 * ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 13.b
 */
static SQLRETURN vsql_m_assign(SQLHSTMT stmt, SQLSMALLINT i,
                               struct vsql_m_target *t) {
  SQLINTEGER *indicator = t->max_indicator > 0 ? &t->indicator : NULL;
  SQLINTEGER characters;
  SQLINTEGER integer;
  SQLRETURN rc;
  char b[256];

  /*
   * Get an INTEGER as an SQLINTEGER (so that a value that is out of the range
   * of INTEGER is an exception), and copy it to the long, which can be wider.
   *
   * ISO/IEC 9075-2:2023, 13.5, Data type correspondences, Table 20
   */
  if (t->type == SQL_INTEGER) {
    rc = SQLGetData(stmt, i, SQL_INTEGER, &integer, 0, indicator);
    if (!vsql_m_failed(rc) && (indicator == NULL || *indicator >= 0)) {
      *(long *)t->value = integer;
      t->indicator = 0;
    }
    return rc;
  }

  /*
   * Get a BOOLEAN as 'TRUE' or 'FALSE'. In C, it is 1 or 0.
   *
   * ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, General Rules, 7.p
   * ISO/IEC 9075-2:2023, 9.4, Passing a value from the SQL-server to a host language, General Rules, 5.g.ii
   */
  if (t->type == SQL_BOOLEAN) {
    rc = SQLGetData(stmt, i, SQL_CHAR, b, sizeof(b), indicator);
    if (!vsql_m_failed(rc) && (indicator == NULL || *indicator >= 0)) {
      *(long *)t->value = strcmp(b, "TRUE") == 0;
      t->indicator = 0;
    }
    return rc;
  }

  if (t->type == SQL_BINARY || t->type == SQL_VARBINARY ||
      t->type == SQL_BLOB) {
    return vsql_m_assign_binary(stmt, i, t);
  }
  if (t->type == SQL_CLOB) {
    return vsql_m_assign_clob(stmt, i, t);
  }

  if (t->type != SQL_CHAR && t->type != SQL_VARCHAR) {
    return SQLGetData(stmt, i, t->type, t->value, 0, indicator);
  }

  /*
   * Get a string into all of the target, which can hold all values of length
   * characters. Then cut it to length characters. Pad a CHARACTER(L) or
   * CHARACTER VARYING(L) with spaces to its length.
   *
   * ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, General Rules, 7.c and 7.e
   * ISO/IEC 9075-2:2023, 9.4, Passing a value from the SQL-server to a host language, General Rules, 5.b and 5.l
   */
  rc = SQLGetData(stmt, i, SQL_CHAR, t->value, (t->length + 1) * 4, indicator);
  if (vsql_m_failed(rc) || (indicator != NULL && *indicator < 0)) {
    return rc;
  }
  characters = vsql_m_characters((char *)t->value);
  if (!vsql_m_put((char *)t->value, (size_t)t->length, (char *)t->value)) {
    t->indicator = 0;
    return rc;
  }
  if (indicator == NULL) {
    return SQL_SUCCESS_WITH_INFO;
  }

  /*
   * The target holds only the start of a long value. Thus, count the
   * characters of the remaining part of the value in pieces.
   *
   * ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, General Rules, 5.a and 6.a
   */
  while (rc == SQL_SUCCESS_WITH_INFO) {
    rc = SQLGetData(stmt, i, SQL_CHAR, b, sizeof(b), NULL);
    if (vsql_m_failed(rc)) {
      return rc;
    }
    characters += vsql_m_characters(b);
  }
  if (characters > t->max_indicator) {
    return VSQL_M_INDICATOR_OVERFLOW;
  }
  t->indicator = characters;

  return SQL_SUCCESS_WITH_INFO;
}

/*
 * vsql_m_assign_row assigns the values of the current row of stmt (rc is the
 * return code of the fetch) to the targets. The targets are host parameters
 * (or embedded variables of the implied module). It sets truncated to 1 if it
 * truncated a string.
 *
 * ISO/IEC 9075-2:2023, 14.5, <fetch statement>, Syntax Rules, 9.b.iv and 9.b.v
 * ISO/IEC 9075-2:2023, 14.5, <fetch statement>, General Rules, 5.b
 */
static SQLRETURN vsql_m_assign_row(SQLHSTMT stmt, SQLRETURN rc, int m,
                                   struct vsql_m_target *targets,
                                   int *truncated) {
  int i;

  for (i = 0; i < m && (rc == SQL_SUCCESS || rc == SQL_SUCCESS_WITH_INFO);
       i++) {
    rc = vsql_m_assign(stmt, (SQLSMALLINT)(i + 1), &targets[i]);
    if (rc == SQL_SUCCESS_WITH_INFO) {
      *truncated = 1;
    }
  }

  return rc;
}

/* section assigned */
/*
 * vsql_m_assigned sets the status parameter after the assignment of the values
 * of a row. The first diagnostics area keeps the conditions of the execution of
 * the statement. A truncated value adds one more condition.
 */
static void vsql_m_assigned(char *sqlstate, int truncated) {
  if (truncated) {
    vsql_m_raise("01004", vsql_m_message("01004"));
  }
  if (vsql_m_da.number > 0) {
    vsql_m_sqlstate(sqlstate, vsql_m_da.conditions[0].sqlstate);
  } else {
    vsql_m_sqlstate(sqlstate, truncated ? "01004" : "00000");
  }
}

/* section select */
/*
 * vsql_m_select executes the query and assigns the values of its only row to
 * the targets. It returns 1 if it assigned the values.
 */
static int vsql_m_select(char *sqlstate, const char *sql, int n,
                         struct vsql_m_param *params, int m,
                         struct vsql_m_target *targets) {
  SQLHSTMT stmt;
  SQLSMALLINT columns;
  SQLRETURN rc;
  int truncated = 0;

  if (!vsql_m_run(sqlstate, sql, n, params, &stmt)) {
    return 0;
  }

  /*
   * The number of columns must be the number of targets. The two numbers can
   * be different only when the select list has an asterisk. Then the result
   * is: dynamic SQL error — using clause does not match target
   * specifications.
   *
   * ISO/IEC 9075-2:2023, 14.7, <select statement: single row>, Syntax Rules, 3.b.i
   */
  rc = SQLNumResultCols(stmt, &columns);
  if (!vsql_m_failed(rc) && columns != m) {
    vsql_m_status(sqlstate, "07002");
    SQLFreeHandle(SQL_HANDLE_STMT, stmt);
    return 0;
  }

  /*
   * If there is no row, the completion condition is: no data.
   *
   * ISO/IEC 9075-2:2023, 14.7, <select statement: single row>, General Rules, 2.b and 3
   */
  if (!vsql_m_failed(rc)) {
    rc = SQLFetch(stmt);
  }

  /*
   * If not, assign the values in the row to the targets.
   *
   * ISO/IEC 9075-2:2023, 14.7, <select statement: single row>, General Rules, 2.c and 4
   */
  rc = vsql_m_assign_row(stmt, rc, m, targets, &truncated);

  if (vsql_m_failed(rc) || rc == SQL_NO_DATA) {
    vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, stmt);
    SQLFreeHandle(SQL_HANDLE_STMT, stmt);
    return 0;
  }

  /*
   * If there is more than one row, the exception condition is: cardinality
   * violation. The values of the first row are already in the targets.
   *
   * ISO/IEC 9075-2:2023, 14.7, <select statement: single row>, General Rules, 2.a
   */
  rc = SQLFetch(stmt);
  if (rc == SQL_NO_DATA) {
    vsql_m_assigned(sqlstate, truncated);
  } else if (vsql_m_failed(rc)) {
    vsql_m_diag(sqlstate, rc, SQL_HANDLE_STMT, stmt);
  } else {
    vsql_m_status(sqlstate, "21000");
  }
  SQLFreeHandle(SQL_HANDLE_STMT, stmt);

  return 1;
}
