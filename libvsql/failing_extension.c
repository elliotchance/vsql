/* failing_extension.c is an extension that fails when it is enabled. The tests
 * build it as a shared library and load it with VSQLLoadExtension (see
 * extension_dynamic_test.c). */

#include "libvsql.h"

VSQL_EXTENSION(failing_dynamic) {}

VSQL_EXTENSION_ENABLE(failing_dynamic) { return 5; }
