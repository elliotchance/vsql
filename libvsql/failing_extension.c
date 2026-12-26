/* failing_extension.c is an extension whose entry point fails. The tests
 * build it as a shared library and load it with VSQLLoadExtension (see
 * extension_dynamic_test.c). */

#include "libvsql.h"

VSQL_EXTENSION(failing_dynamic) {
  (void)ConnectionHandle;

  return 5;
}
