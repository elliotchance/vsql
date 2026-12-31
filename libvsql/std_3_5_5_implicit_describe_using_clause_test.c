#include "test.h"

/* 5.5 Implicit DESCRIBE USING clause */

/* key_member is the KEY_MEMBER of a column, from ColAttribute. */
static SQLINTEGER key_member(SQLHSTMT stmt, SQLSMALLINT column) {
  SQLINTEGER value = -1;

  SQLColAttribute(stmt, column, SQL_DESC_KEY_MEMBER, NULL, 0, NULL, &value);
  return value;
}

/* KEY_TYPE is 1 (one) when the select list has the primary key of the result.
 * Then, each column of that key has a KEY_MEMBER of 1 (one). Prepare sets
 * these values. */
UTEST_F(db, 5_5_implicit_describe_key_type_primary_key) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLHDESC ird = stmt_desc(stmt, SQL_ATTR_IMP_ROW_DESC);

  VSQL_ASSERT_EXEC(stmt, "00000",
                   "CREATE TABLE t (a INT, b INT NOT NULL, "
                   "c VARCHAR(10), PRIMARY KEY (c, a), UNIQUE (b))");

  VSQL_ASSERT_SUCCESS(
      SQLPrepare(stmt, (SQLCHAR *)"SELECT * FROM t WHERE b > 0", SQL_NTS));
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_KEY_TYPE), 1);
  EXPECT_EQ(key_member(stmt, 1), 1);
  EXPECT_EQ(key_member(stmt, 2), 0);
  EXPECT_EQ(key_member(stmt, 3), 1);
  EXPECT_EQ(desc_short(ird, 3, SQL_DESC_KEY_MEMBER), 1);

  /* Only the first reference to a column is part of the key. */
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT a, c, a + 1, a FROM t AS x");
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_KEY_TYPE), 1);
  EXPECT_EQ(key_member(stmt, 1), 1);
  EXPECT_EQ(key_member(stmt, 2), 1);
  EXPECT_EQ(key_member(stmt, 3), 0);
  EXPECT_EQ(key_member(stmt, 4), 0);
}

/* Without the primary key, a UNIQUE whose columns are NOT NULL is the
 * preferred key (2). */
UTEST_F(db, 5_5_implicit_describe_key_type_preferred_key) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLHDESC ird = stmt_desc(stmt, SQL_ATTR_IMP_ROW_DESC);

  VSQL_ASSERT_EXEC(stmt, "00000",
                   "CREATE TABLE t (a INT PRIMARY KEY, b INT NOT NULL, "
                   "c INT, UNIQUE (b), UNIQUE (c))");

  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT c, b FROM t");
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_KEY_TYPE), 2);
  EXPECT_EQ(key_member(stmt, 1), 0);
  EXPECT_EQ(key_member(stmt, 2), 1);
}

/* There is no known key for a join, a grouped query, or a column that can be
 * NULL. */
UTEST_F(db, 5_5_implicit_describe_key_type_none) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLHDESC ird = stmt_desc(stmt, SQL_ATTR_IMP_ROW_DESC);

  VSQL_ASSERT_EXEC(stmt, "00000",
                   "CREATE TABLE t (a INT PRIMARY KEY, c INT, UNIQUE (c))");

  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT c FROM t");
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_KEY_TYPE), 0);
  EXPECT_EQ(key_member(stmt, 1), 0);

  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT a FROM t GROUP BY a");
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_KEY_TYPE), 0);
  EXPECT_EQ(key_member(stmt, 1), 0);

  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_EXEC(stmt, "00000",
                   "SELECT x.a, y.a FROM t AS x JOIN t AS y ON TRUE");
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_KEY_TYPE), 0);
  EXPECT_EQ(key_member(stmt, 1), 0);
  EXPECT_EQ(key_member(stmt, 2), 0);
}

/* Prepare describes each "?" of a CALL with the mode, the position and the type
 * of its SQL parameter. */
UTEST_F(db, 5_5_describe_call_parameters) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLHDESC ipd = stmt_desc(stmt, SQL_ATTR_IMP_PARAM_DESC);
  char name[20] = "";

  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt, "00000",
                   "CREATE PROCEDURE p(IN a INTEGER, INOUT b VARCHAR(7), "
                   "OUT c SMALLINT) SPECIFIC p_modes READS SQL DATA "
                   "SELECT x, 'b' INTO c, b FROM t WHERE x = a");
  VSQL_ASSERT_SUCCESS(SQLPrepare(
      stmt, (SQLCHAR *)"CALL p(CAST(? AS INTEGER) + ?, ?, ?)", SQL_NTS));
  EXPECT_EQ(desc_short(ipd, 0, SQL_DESC_COUNT), 4);
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_PARAMETER_MODE), SQL_PARAM_MODE_IN);
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_PARAMETER_ORDINAL_POSITION), 1);
  EXPECT_EQ(desc_short(ipd, 2, SQL_DESC_PARAMETER_ORDINAL_POSITION), 1);
  EXPECT_EQ(desc_short(ipd, 3, SQL_DESC_PARAMETER_MODE), SQL_PARAM_MODE_INOUT);
  EXPECT_EQ(desc_short(ipd, 3, SQL_DESC_PARAMETER_ORDINAL_POSITION), 2);
  EXPECT_EQ(desc_short(ipd, 3, SQL_DESC_TYPE), SQL_VARCHAR);
  EXPECT_EQ(desc_int(ipd, 3, SQL_DESC_LENGTH), 7);
  EXPECT_EQ(desc_short(ipd, 4, SQL_DESC_PARAMETER_MODE), SQL_PARAM_MODE_OUT);
  EXPECT_EQ(desc_short(ipd, 4, SQL_DESC_PARAMETER_ORDINAL_POSITION), 3);
  EXPECT_EQ(desc_short(ipd, 4, SQL_DESC_TYPE), SQL_SMALLINT);
  VSQL_ASSERT_SUCCESS(SQLGetDescField(ipd, 4, SQL_DESC_PARAMETER_SPECIFIC_NAME,
                                      name, sizeof(name), NULL));
  EXPECT_STREQ(name, "P_MODES");

  /* If the procedure does not exist, Execute is the error. */
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt, (SQLCHAR *)"CALL missing(?)", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLExecute(stmt));
  VSQL_ASSERT_STATE(stmt, "42883");
}
