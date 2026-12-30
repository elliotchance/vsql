// testing_pg_extension.h declares the function of testing_pg_extension.c for
// the C that V generates. GCC 14 and clang 16 (and later) do not compile a call
// of a function that has no declaration.

void vsql_test_register_pg_extension(void);
