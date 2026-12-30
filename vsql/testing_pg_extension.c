/*
 * testing_pg_extension.c compiles the extension pg (libvsql/pg.c) into the
 * tests, which V builds without the Makefile of the amalgamation.
 *
 * The constructor of the extension registers it. But tcc, which builds the
 * tests in CI, does not run constructors on Linux ARM64. Thus, the tests also
 * register it. This does nothing if it is registered already.
 */
#include "testing_pg_extension.h"
#include "../libvsql/pg.c"

void vsql_test_register_pg_extension(void) { pg_extension_register(); }
