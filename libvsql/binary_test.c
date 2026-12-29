#include "test.h"

/*
 * BINARY and BINARY VARYING are not in SQL/CLI 2003. Thus, their codes are
 * SQL_BINARY (60) and SQL_VARBINARY (61), which are their codes in dynamic SQL
 * (Table 30 of Part 2). The C data type of both is an array of octets, with a
 * length in octets.
 */

UTEST_F(db, binary_describe_col) {
  struct column col;
  SQLHDESC ird;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a BINARY(3), b VARBINARY(10))");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT a, b FROM t");
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 1, &col));
  EXPECT_EQ(col.type, SQL_BINARY);
  EXPECT_EQ(col.size, 3);
  EXPECT_EQ(col.digits, 0);
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 2, &col));
  EXPECT_EQ(col.type, SQL_VARBINARY);
  EXPECT_EQ(col.size, 10);

  ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);
  EXPECT_EQ(desc_short(ird, 1, SQL_DESC_TYPE), SQL_BINARY);
  EXPECT_EQ(desc_int(ird, 1, SQL_DESC_LENGTH), 3);
  EXPECT_EQ(desc_int(ird, 1, SQL_DESC_OCTET_LENGTH), 3);
  EXPECT_EQ(desc_short(ird, 2, SQL_DESC_TYPE), SQL_VARBINARY);
  EXPECT_EQ(desc_int(ird, 2, SQL_DESC_LENGTH), 10);
}

/* The octets are retrieved without a null terminator, in pieces if the buffer
 * is too small. */
UTEST_F(db, binary_get_data) {
  unsigned char b[10];
  SQLINTEGER len = 0;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES (X'0001FF', CAST(X'0A' AS BINARY(3)))");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  memset(b, 7, sizeof(b));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_VARBINARY, b, sizeof(b), &len));
  EXPECT_EQ(len, 3);
  EXPECT_EQ(memcmp(b, "\x00\x01\xff\x07", 4), 0);

  /* A BINARY is padded with X'00', and SQL_DEFAULT can retrieve it. */
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 2, SQL_DEFAULT, b, sizeof(b), &len));
  EXPECT_EQ(len, 3);
  EXPECT_EQ(memcmp(b, "\x0a\x00\x00", 3), 0);

  /* In pieces, each up to the length of the buffer. */
  VSQL_ASSERT_SUCCESS_WITH_INFO(
      SQLGetData(utest_fixture->stmt, 1, SQL_BINARY, b, 2, &len));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "01004");
  EXPECT_EQ(len, 3);
  EXPECT_EQ(memcmp(b, "\x00\x01", 2), 0);

  /* SQLGetData must retrieve the rest as a binary string. */
  VSQL_ASSERT_ERROR(SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, b, 2, &len));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");
}

UTEST_F(db, binary_get_data_pieces) {
  unsigned char b[10];
  SQLINTEGER len = 0;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES X'0001FF'");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS_WITH_INFO(
      SQLGetData(utest_fixture->stmt, 1, SQL_BINARY, b, 2, &len));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_BINARY, b, 2, &len));
  EXPECT_EQ(len, 1);
  EXPECT_EQ(b[0], 0xff);

  /* The buffer must have room for at least one octet. */
  VSQL_ASSERT_ERROR(SQLGetData(utest_fixture->stmt, 1, SQL_BINARY, b, 0, &len));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
}

/* SQLGetData can retrieve a binary string only as a binary string, and a
 * binary string only from a binary string. */
UTEST_F(db, binary_get_data_restricted) {
  char s[10];
  unsigned char b[10];

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES (X'00', 'a')");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07006");
  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, 2, SQL_BINARY, b, sizeof(b), NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07006");
}

UTEST_F(db, binary_bind_col) {
  unsigned char b[4];
  SQLINTEGER len = 0;

  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 1, SQL_VARBINARY, b, sizeof(b), &len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES X'CAFE'");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  EXPECT_EQ(len, 2);
  EXPECT_EQ(memcmp(b, "\xca\xfe", 2), 0);
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));

  /* A value that does not fit is truncated. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES X'0102030405'");
  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "01004");
  EXPECT_EQ(len, 5);
  EXPECT_EQ(memcmp(b, "\x01\x02\x03\x04", 4), 0);
}

/* The length of a binary string parameter is StrLen_or_Ind, or BufferLength
 * if that is a null pointer. A X'00' octet is part of the value. */
UTEST_F(db, binary_bind_parameter) {
  unsigned char in[] = {0x00, 0x01, 0xff}, out[10];
  SQLINTEGER in_len = 2, len = 0;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_VARBINARY,
                                       SQL_VARBINARY, 10, 0, in, 0, &in_len));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 2,
                                       SQL_PARAM_MODE_IN, SQL_BINARY,
                                       SQL_BINARY, 4, 0, in, sizeof(in), NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES (CAST(? AS VARBINARY(10)), CAST(? AS BINARY(4)))");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_BINARY, out, sizeof(out), &len));
  EXPECT_EQ(len, 2);
  EXPECT_EQ(memcmp(out, "\x00\x01", 2), 0);
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 2, SQL_BINARY, out, sizeof(out), &len));
  EXPECT_EQ(len, 4);
  EXPECT_EQ(memcmp(out, "\x00\x01\xff\x00", 4), 0);
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));

  /* The length can be SQL_NTS, which is the octets before X'00'. */
  in_len = SQL_NTS;
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES (CAST(? AS VARBINARY(10)), CAST(? AS BINARY(4)))");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_BINARY, out, sizeof(out), &len));
  EXPECT_EQ(len, 0);
}

/* The length of a binary string parameter must be greater than 0 (zero) or
 * SQL_NTS, the same as a character string. Thus, an empty string of the two
 * kinds must be a null terminated string. */
UTEST_F(db, binary_bind_parameter_empty) {
  unsigned char in[] = {0x00, 0x01};
  SQLINTEGER in_len = 0, len = 0;
  char out[4];

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_BINARY,
                                       SQL_VARBINARY, 4, 0, in, 0, &in_len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001",
                   "VALUES CAST(? AS VARBINARY(4))");

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR,
                                       4, 0, (SQLPOINTER) "ab", 0, &in_len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001",
                   "VALUES CAST(? AS VARCHAR(4))");

  /* A character large object and a binary large object are the same. */
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CLOB, SQL_CLOB, 4,
                                       0, (SQLPOINTER) "ab", 0, &in_len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001",
                   "VALUES CHAR_LENGTH(CAST(? AS CLOB(4)))");
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_BLOB, SQL_BLOB, 4,
                                       0, in, 0, &in_len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07001", "VALUES CAST(? AS BLOB(4))");

  /* With SQL_NTS, a binary string ends at the first X'00'. */
  in_len = SQL_NTS;
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_BINARY,
                                       SQL_VARBINARY, 4, 0, in, 0, &in_len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES CAST(? AS VARBINARY(4))");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_BINARY, out, sizeof(out), &len));
  EXPECT_EQ(len, 0);
}

/* A binary string parameter is inserted into a binary string column, and only
 * a binary string can be. */
UTEST_F(db, binary_bind_parameter_insert) {
  unsigned char in[] = {0xab, 0xcd}, out[4];
  SQLINTEGER in_len = 2, len = 0;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (b VARBINARY(4))");
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_BINARY,
                                       SQL_VARBINARY, 4, 0, in, 0, &in_len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (b) VALUES (?)");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_UNBIND_PARAMETERS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT b FROM t");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_BINARY, out, sizeof(out), &len));
  EXPECT_EQ(len, 2);
  EXPECT_EQ(memcmp(out, "\xab\xcd", 2), 0);
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR,
                                       4, 0, (SQLPOINTER) "ab", 0, NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07006",
                   "INSERT INTO t (b) VALUES (?)");

  /* A binary string cannot be cast to a character string. */
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_BINARY,
                                       SQL_VARCHAR, 4, 0, in, 0, &in_len));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07006",
                   "VALUES CAST(? AS VARCHAR(4))");
}

/* SQLPutData can give a binary string in pieces. */
UTEST_F(db, binary_put_data) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, len = 0;
  unsigned char b[10];
  SQLPOINTER p;

  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_VARBINARY,
                       SQL_VARBINARY, 10, 0, b, sizeof(b), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS VARBINARY(10))"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(
      SQLPutData(utest_fixture->stmt, (SQLPOINTER) "\x01\x00", 2));
  VSQL_ASSERT_SUCCESS(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "\x02", 1));

  /* The length cannot be negative. */
  VSQL_ASSERT_ERROR(
      SQLPutData(utest_fixture->stmt, (SQLPOINTER) "\x02", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY024");

  VSQL_ASSERT_SUCCESS(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_VARBINARY, b, sizeof(b), &len));
  EXPECT_EQ(len, 3);
  EXPECT_EQ(memcmp(b, "\x01\x00\x02", 3), 0);
}

UTEST_F(db, binary_ipd_type) {
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);
  SQLHDESC apd = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_PARAM_DESC);

  /* Setting TYPE sets the default LENGTH, which is the maximum length. */
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_BINARY), 0));
  EXPECT_EQ(desc_int(ipd, 1, SQL_DESC_LENGTH), 10485760);
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_VARBINARY), 0));
  EXPECT_EQ(desc_int(ipd, 1, SQL_DESC_LENGTH), 10485760);

  /* The LENGTH must be at least 1 (one) when the DATA_POINTER is set. */
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_LENGTH, INTEGER_VALUE(0), 0));
  VSQL_ASSERT_ERROR(
      SQLSetDescField(ipd, 1, SQL_DESC_DATA_POINTER, (SQLPOINTER) "1", 0));
  VSQL_ASSERT_STATE(ipd, "HY021");

  /* Both are application data types. */
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(apd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_BINARY), 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(apd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_VARBINARY), 0));
}
