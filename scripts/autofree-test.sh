#!/usr/bin/env bash

# autofree-test.sh TEST SHARDS JOBS runs the SQL tests that TEST (vsql/sql_test.v
# built by "make autofree-test") has, as SHARDS separate processes, JOBS at a
# time. A process that fails a test, or doesn't finish (such as when
# AddressSanitizer stops it), fails the run, and its output is printed.
#
# The tests are split into many processes, rather than the one for each CPU
# that the test itself starts, because a process that's built with -autofree
# and AddressSanitizer uses much more memory the more tests it runs.
#
# On Linux, a process also fails if LeakSanitizer finds memory that vsql didn't
# free when it exits, other than what V's runtime keeps (see
# scripts/leak-test.supp). LeakSanitizer doesn't run on macOS.

test=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
shards=$2
jobs=$3
out=$(mktemp -d)
leaks=0
if [ "$(uname)" = Linux ]; then
  leaks=1
fi
suppressions=$(cd "$(dirname "$0")" && pwd)/leak-test.supp

export test shards out leaks suppressions
seq 0 $((shards - 1)) | xargs -P "$jobs" -I{} bash -c \
  'SQL_TEST_SHARD={}/$shards SQL_TEST_OUTCOME=$out/outcome-{} ASAN_OPTIONS=detect_leaks=$leaks LSAN_OPTIONS=suppressions=$suppressions:print_suppressions=0 "$test" > "$out/log-{}" 2>&1 || true'

failed=0
for i in $(seq 0 $((shards - 1))); do
  if [ ! -f "$out/outcome-$i" ]; then
    echo "::error::Shard $i of $shards didn't finish:"
    cat "$out/log-$i"
    failed=1
  elif grep -q '^failed ' "$out/outcome-$i"; then
    echo "::error::Shard $i of $shards failed:"
    cat "$out/log-$i"
    failed=1
  elif grep -q 'ERROR: LeakSanitizer' "$out/log-$i"; then
    echo "::error::Shard $i of $shards leaked:"
    cat "$out/log-$i"
    failed=1
  fi
done

if [ $failed = 0 ]; then
  echo "All $shards shards passed."
fi
rm -rf "$out"
exit $failed
