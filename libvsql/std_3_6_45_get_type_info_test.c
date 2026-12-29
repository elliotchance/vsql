#include "test.h"

/* 6.45 GetTypeInfo */

UTEST_F(db, 6_45_get_type_info) {
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_ALL_TYPES));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 2),
               "1,2,3,4,5,6,7,8,12,16,25,26,30,40,60,61,91,92,93,94,95,101,"
               "102,103,104,105,106,107,108,109,110,111,112,113");

  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_ALL_TYPES));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "CHARACTER,NUMERIC,DECIMAL,INTEGER,SMALLINT,FLOAT,REAL,DOUBLE "
               "PRECISION,CHARACTER VARYING,BOOLEAN,BIGINT,DECFLOAT,BINARY "
               "LARGE OBJECT,CHARACTER LARGE OBJECT,BINARY,BINARY VARYING,DATE,"
               "TIME,TIMESTAMP,TIME WITH TIME ZONE,TIMESTAMP WITH TIME "
               "ZONE,INTERVAL YEAR,INTERVAL "
               "MONTH,INTERVAL DAY,INTERVAL HOUR,INTERVAL MINUTE,INTERVAL "
               "SECOND,INTERVAL YEAR TO MONTH,INTERVAL DAY TO HOUR,INTERVAL "
               "DAY TO MINUTE,INTERVAL DAY TO SECOND,INTERVAL HOUR TO "
               "MINUTE,INTERVAL HOUR TO SECOND,INTERVAL MINUTE TO SECOND");
}

UTEST_F(db, 6_45_get_type_info_one) {
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_TYPE_DATE));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "DATE '");
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_VARCHAR));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 6), "LENGTH");
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_NUMERIC));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 15), "1000");
}

/* DECFLOAT, BINARY and BINARY VARYING have rows with their codes in dynamic
 * SQL. */
UTEST_F(db, 6_45_get_type_info_decfloat_binary) {
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_DECFLOAT));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "DECFLOAT");
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_BINARY));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "BINARY");
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_VARBINARY));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "BINARY VARYING");
}

/* A data type that vsql does not support has no rows. */
UTEST_F(db, 6_45_get_type_info_unsupported) {
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, 50));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "");
  VSQL_ASSERT_ERROR(SQLGetTypeInfo(utest_fixture->stmt, 999));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY004");
}
