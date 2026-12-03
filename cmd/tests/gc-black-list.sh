#!/bin/sh

set -e

VSQL_FILE="$(mktemp).vsql" || exit 1
TXT_FILE="$(mktemp)" || exit 1

# Integers that are about as large as the addresses of the garbage collector's
# heap (4294967296 and up on macOS on arm64) look like pointers to it. The
# collector used to keep the pages they "point" to free (its black list), until
# there was nowhere to put a large array and it aborted with "Too many retries
# in GC_alloc_large", while inserting the rows or reading them back. See
# GC_DEFINES in scripts/amalgamation-merge.py.
(
  echo 'CREATE TABLE t (id INTEGER PRIMARY KEY, x BIGINT);'
  awk 'BEGIN {
    for (i = 0; i < 150000; i++) {
      if (i % 1000 == 0) printf "INSERT INTO t (id, x) VALUES ";
      printf "(%d, %.0f)%s", i, 4294967296 + (i % 8000) * 500000, (i % 1000 == 999) ? ";\n" : ", ";
    }
  }'
) | $VSQL in $VSQL_FILE > $TXT_FILE 2>&1 || (tail -n 5 $TXT_FILE; exit 1)

echo 'SELECT COUNT(*) FROM t;' | $VSQL cli $VSQL_FILE > $TXT_FILE 2>&1 || (tail -n 5 $TXT_FILE; exit 1)
cat $TXT_FILE
grep -E "^ *150000$" $TXT_FILE

rm $VSQL_FILE $TXT_FILE
