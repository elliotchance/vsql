#!/bin/sh

set -e

VSQL_FILE="$(mktemp).vsql" || exit 1
TXT_FILE="$(mktemp)" || exit 1

# -execute runs the statements and exits, without the version or a prompt, and
# without reading the input. The last statement doesn't need a semicolon, and
# -execute can be after the file.
echo 'VALUES 99;' | $VSQL cli $VSQL_FILE -execute "CREATE TABLE t (x INT); INSERT INTO t (x) VALUES (1)" > $TXT_FILE
cat $TXT_FILE
grep 'CREATE TABLE 1' $TXT_FILE
grep 'INSERT 1' $TXT_FILE
if grep -E 'vsql|99' $TXT_FILE; then exit 1; fi

# -execute can be given more than once, and they're run in order. A statement
# can end with a comment.
$VSQL cli -execute "VALUES 'a';" $VSQL_FILE -execute "SELECT x * 10 AS y FROM t -- y" > $TXT_FILE
cat $TXT_FILE
grep -x 'a' $TXT_FILE
grep -Ex ' *10' $TXT_FILE

# A -- comment can be before a semicolon.
$VSQL cli -execute "VALUES 6 -- x
; VALUES 7" > $TXT_FILE
cat $TXT_FILE
grep -Ex ' *6' $TXT_FILE
grep -Ex ' *7' $TXT_FILE

# It stops at the first statement that fails, with exit code 1.
if $VSQL cli $VSQL_FILE -execute "VALUES 1; VALUES 1 / 0; VALUES 3" > $TXT_FILE; then exit 1; fi
cat $TXT_FILE
grep 'Error 22012' $TXT_FILE
if grep -Ex ' *3' $TXT_FILE; then exit 1; fi

# Without autocommit, the SQL-transaction is committed at the end, or rolled
# back when a statement fails.
if $VSQL cli $VSQL_FILE -autocommit=false -execute "INSERT INTO t (x) VALUES (2); VALUES 1 / 0"; then exit 1; fi
$VSQL cli $VSQL_FILE -execute "INSERT INTO t (x) VALUES (3)" -autocommit=false
$VSQL cli $VSQL_FILE -execute "SELECT SUM(x) AS s FROM t" > $TXT_FILE
cat $TXT_FILE
grep -Ex ' *4' $TXT_FILE

# -execute needs a value.
if $VSQL cli $VSQL_FILE -execute 2> $TXT_FILE; then exit 1; fi
cat $TXT_FILE
grep 'Missing argument for `execute`' $TXT_FILE
