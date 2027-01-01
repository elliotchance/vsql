#!/bin/sh

set -e

# Every statement that changes the file must be atomic, even if the process
# stops part way through writing it. VSQL_CRASH_AT stops the process at each
# point that writes to the write-ahead log or the database file in turn.

BASE_FILE="$(mktemp).vsql" || exit 1
VSQL_FILE="$(mktemp).vsql" || exit 1
TXT_FILE="$(mktemp)" || exit 1

A=$(head -c 300 /dev/zero | tr '\0' a)
B=$(head -c 450 /dev/zero | tr '\0' b)

echo 'CREATE TABLE t (id INT NOT NULL, s VARCHAR(500), PRIMARY KEY (id));' | $VSQL cli $BASE_FILE > /dev/null
i=0
while [ $i -lt 40 ]; do
  echo "INSERT INTO t (id, s) VALUES ($i, '$A');"
  i=$((i + 1))
done | $VSQL cli $BASE_FILE > /dev/null

# The rows get longer, so pages are split as well as changed.
crash_at=1
while true; do
  cp $BASE_FILE $VSQL_FILE
  rm -f $VSQL_FILE.wal

  if echo "UPDATE t SET s = '$B';" | VSQL_CRASH_AT=$crash_at $VSQL cli $VSQL_FILE > /dev/null 2>&1; then
    # It wasn't stopped, so every point has been tested.
    break
  fi

  # Reading recovers the file, which must contain all or none of the UPDATE.
  echo "SELECT COUNT(*) FROM t; SELECT COUNT(*) FROM t WHERE s = '$B';" | $VSQL cli $VSQL_FILE > $TXT_FILE
  total=$(grep -Ex ' *[0-9]+' $TXT_FILE | tr -d ' ' | sed -n 1p)
  changed=$(grep -Ex ' *[0-9]+' $TXT_FILE | tr -d ' ' | sed -n 2p)
  if [ "$total" != "40" ] || { [ "$changed" != "0" ] && [ "$changed" != "40" ]; }; then
    echo "crash at $crash_at: expected 40 rows with 0 or 40 changed, got: $total, $changed"
    cat $TXT_FILE
    exit 1
  fi

  # The file can still be changed.
  echo "DELETE FROM t WHERE id = 0; SELECT COUNT(*) FROM t;" | $VSQL cli $VSQL_FILE > $TXT_FILE
  grep -qEx ' *39' $TXT_FILE || { echo "crash at $crash_at: cannot change file"; cat $TXT_FILE; exit 1; }

  crash_at=$((crash_at + 1))
done

echo "tested $((crash_at - 1)) crash points"
test $crash_at -gt 10

# A ROLLBACK TO SAVEPOINT writes to the file too. The transaction either isn't
# committed at all, or it only has what was before the savepoint.
crash_at=1
while true; do
  cp $BASE_FILE $VSQL_FILE
  rm -f $VSQL_FILE.wal

  if printf "%s\n" "START TRANSACTION;" "UPDATE t SET s = 'x' WHERE id = 1;" "SAVEPOINT p;" "UPDATE t SET s = '$B';" "DELETE FROM t WHERE id = 2;" "ROLLBACK TO SAVEPOINT p;" "COMMIT;" | VSQL_CRASH_AT=$crash_at $VSQL cli $VSQL_FILE > /dev/null 2>&1; then
    finished=1
  else
    finished=0
  fi

  echo "SELECT COUNT(*) FROM t; SELECT COUNT(*) FROM t WHERE s = '$B'; SELECT COUNT(*) FROM t WHERE s = 'x';" | $VSQL cli $VSQL_FILE > $TXT_FILE
  total=$(grep -Ex ' *[0-9]+' $TXT_FILE | tr -d ' ' | sed -n 1p)
  changed=$(grep -Ex ' *[0-9]+' $TXT_FILE | tr -d ' ' | sed -n 2p)
  kept=$(grep -Ex ' *[0-9]+' $TXT_FILE | tr -d ' ' | sed -n 3p)
  if [ "$total" != "40" ] || [ "$changed" != "0" ] || { [ "$kept" != "0" ] && [ "$kept" != "1" ]; }; then
    echo "savepoint crash at $crash_at: expected 40, 0, and 0 or 1, got: $total, $changed, $kept"
    cat $TXT_FILE
    exit 1
  fi

  if [ "$finished" = "1" ]; then
    test "$kept" = "1" || { echo "savepoint: the commit was lost"; exit 1; }
    break
  fi
  crash_at=$((crash_at + 1))
done

echo "tested $((crash_at - 1)) savepoint crash points"
test $crash_at -gt 5

# FULL writes all new pages to the log before it commits. After it commits,
# recovery must finish the copy, even if it already replaced some pages.
echo "INSERT INTO t SELECT i, '$A' FROM GENERATE_SERIES(40, 399) AS s(i); DELETE FROM t WHERE MOD(id, 3) <> 0;" | $VSQL cli $BASE_FILE > /dev/null
before=$(wc -c < "$BASE_FILE")
cp "$BASE_FILE" "$VSQL_FILE"
rm -f "$VSQL_FILE.wal"
echo 'VACUUM FULL;' | $VSQL cli "$VSQL_FILE" > /dev/null
after=$(wc -c < "$VSQL_FILE")
test "$after" -lt "$before"

crash_at=1
old=0
new=0
while true; do
  cp "$BASE_FILE" "$VSQL_FILE"
  rm -f "$VSQL_FILE.wal"
  if echo 'VACUUM FULL;' | VSQL_CRASH_AT=$crash_at $VSQL cli "$VSQL_FILE" > /dev/null 2>&1; then
    break
  fi

  # Read first, so vsql recovers the file before we check its size.
  echo "SELECT COUNT(*) FROM t WHERE s = '$A'; SELECT SUM(id) FROM t;" | $VSQL cli "$VSQL_FILE" > "$TXT_FILE"
  rows=$(grep -Ex ' *[0-9]+' "$TXT_FILE" | tr -d ' ' | sed -n 1p)
  sum=$(grep -Ex ' *[0-9]+' "$TXT_FILE" | tr -d ' ' | sed -n 2p)
  if [ "$rows" != "134" ] || [ "$sum" != "26733" ]; then
    echo "VACUUM FULL crash at $crash_at: expected 134 rows and sum 26733"
    cat "$TXT_FILE"
    exit 1
  fi

  size=$(wc -c < "$VSQL_FILE")
  if [ "$size" -eq "$before" ] && [ "$new" -eq 0 ]; then
    old=$((old + 1))
  elif [ "$size" -eq "$after" ]; then
    new=$((new + 1))
  else
    echo "VACUUM FULL crash at $crash_at: unexpected file size $size"
    exit 1
  fi
  crash_at=$((crash_at + 1))
done

# Before the commit there is one stop per page and one before the commit
# frame. After it there is one before the copy, one per page and one before
# the header. The last stop is before vsql removes the log.
echo "tested $old crash points before VACUUM FULL committed and $new after"
test "$old" -gt 2
test "$new" -eq $((old + 2))

# INTO gives the file its name only after the last write. At each stop
# the source must be the same and the copy must be complete or absent.
COPY_DIR=$(mktemp -d)
trap 'rm -rf "$COPY_DIR"' EXIT
cp "$BASE_FILE" "$VSQL_FILE"
rm -f "$VSQL_FILE.wal"
echo "VACUUM INTO '/out/expected';" | $VSQL cli -fs-write-only "$COPY_DIR:/out" "$VSQL_FILE" > /dev/null
test -s "$COPY_DIR/expected"

crash_at=1
absent=0
complete=0
while true; do
  finished=0
  if echo "VACUUM INTO '/out/copy';" | VSQL_CRASH_AT=$crash_at $VSQL cli -fs-write-only "$COPY_DIR:/out" "$VSQL_FILE" > /dev/null 2>&1; then
    finished=1
  fi

  cmp "$BASE_FILE" "$VSQL_FILE"
  if [ -f "$COPY_DIR/copy" ]; then
    cmp "$COPY_DIR/expected" "$COPY_DIR/copy"
    if [ "$finished" = "1" ]; then
      break
    fi
    rm "$COPY_DIR/copy"
    complete=$((complete + 1))
  else
    test "$finished" = "0"
    test "$complete" -eq 0
    absent=$((absent + 1))
  fi
  crash_at=$((crash_at + 1))
done

echo "tested $absent crash points before VACUUM INTO gave the file its name and $complete after"
test "$absent" -gt 2
test "$complete" -gt 0
