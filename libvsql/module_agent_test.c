#include "test.h"

/* vsql_module_agent is not part of the SQL/CLI. */

/* The SQL-agent of the SQL-client modules is always at the same place. */
UTEST(libvsql, module_agent) {
  void **agent = vsql_module_agent();

  ASSERT_TRUE(agent != NULL);
  EXPECT_TRUE(vsql_module_agent() == agent);
}
