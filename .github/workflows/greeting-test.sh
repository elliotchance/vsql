#!/bin/sh

# greeting-test.sh builds vsql and libvsql with the greeting extension
# (libvsql/greeting.c) compiled into them, from the amalgamation zip, as
# docs/language-c.rst shows. Then it checks that the connections of the vsql
# command and of a C program have the function and the virtual table of the
# extension after SET EXTENSIONS enables it. Then it builds vsql again without
# the extension, and checks that -extension loads it from a shared library.

set -e

ZIP="$1"
DIR="${RUNNER_TEMP:-/tmp}/greeting-test"
rm -rf "$DIR"
mkdir -p "$DIR"
unzip -q "$ZIP" -d "$DIR"
AMALGAMATION="$(echo "$DIR"/vsql-*-amalgamation)"

make -C "$AMALGAMATION" vsql libvsql EXTENSIONS=greeting.c

printf "SET EXTENSIONS ENABLE 'greeting';\nVALUES hello();\nSELECT price FROM produce;\nSHOW EXTENSIONS;\n" | "$AMALGAMATION/bin/vsql" cli :memory: > "$DIR/out.txt"
cat "$DIR/out.txt"
grep -q '^hello$' "$DIR/out.txt"
grep -q '^ *42$' "$DIR/out.txt"
grep -q 'greeting *| *1\.0\.0 .*STATIC' "$DIR/out.txt"

cc -std=c99 -pedantic-errors -Wall -Wextra -Werror -I"$AMALGAMATION" \
  libvsql/test.c libvsql/greeting_test.c -pthread \
  -L"$AMALGAMATION/bin" -lvsql -Wl,-rpath,"$AMALGAMATION/bin" \
  -o "$DIR/greeting-test"
"$DIR/greeting-test"

# The dynamic extension, with a vsql that does not have it compiled in.
make -C "$AMALGAMATION" clean
make -C "$AMALGAMATION" vsql
make -C "$AMALGAMATION" extension EXTENSIONS=greeting.c
EXTENSION="$(echo "$AMALGAMATION"/bin/greeting.*)"

if echo "VALUES hello();" | "$AMALGAMATION/bin/vsql" cli :memory: | grep -q '^hello$'; then exit 1; fi

printf "VALUES hello();\nSELECT price FROM produce;\nSHOW EXTENSIONS;\n" | "$AMALGAMATION/bin/vsql" cli -extension "$EXTENSION" :memory: > "$DIR/out.txt"
cat "$DIR/out.txt"
grep -q '^hello$' "$DIR/out.txt"
grep -q '^ *42$' "$DIR/out.txt"
grep -q 'greeting *| *1\.0\.0.*DYNAMIC' "$DIR/out.txt"
