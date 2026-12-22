#!/bin/sh

set -e

VSQL_FILE="$(mktemp).vsql" || exit 1
TXT_FILE="$(mktemp)" || exit 1

# Without a file, the database is in memory.
echo 'VALUES CURRENT_CATALOG;' | $VSQL cli > $TXT_FILE
cat $TXT_FILE
grep ':memory:' $TXT_FILE

# A statement ends with a semicolon, so it can be over many lines. One without
# a semicolon at the end of the input is a syntax error.
printf "CREATE TABLE t\n  (x INT);\nINSERT INTO t (x) /* ; */\nVALUES (1);\nVALUES 2" | $VSQL cli $VSQL_FILE > $TXT_FILE
cat $TXT_FILE
grep 'CREATE TABLE 1' $TXT_FILE
grep 'INSERT 1' $TXT_FILE
grep 'Error 42601: syntax error: a direct SQL statement is one statement that ends with a semicolon' $TXT_FILE

# A -- comment can be before the semicolon, on the line before it.
printf "VALUES 5 -- x\n;\n" | $VSQL cli > $TXT_FILE
cat $TXT_FILE
grep -Ex ' *5' $TXT_FILE
if grep -E 'Error|panic' $TXT_FILE; then exit 1; fi

# A comment that does not end hides the semicolon. The error is from the lexer.
echo 'VALUES 4/*2;' | $VSQL cli > $TXT_FILE
cat $TXT_FILE
grep 'Error 42601: syntax error: unterminated comment: /\*2$' $TXT_FILE

# A statement that is only white space and comments does nothing, including
# one at the end of the input without a semicolon.
printf "/* x */ ;\n-- y\n;\n ;\nVALUES 3;\n/* z */" | $VSQL cli $VSQL_FILE > $TXT_FILE
cat $TXT_FILE
grep -Ex ' *3' $TXT_FILE
if grep -E 'Error|panic' $TXT_FILE; then exit 1; fi

# There's no autocommit: the SQL-transaction stays active until a COMMIT or the
# end of the input, so another process can't see the row before then.
(printf "INSERT INTO t (x) VALUES (2);\n"; sleep 3) | $VSQL cli -autocommit=false $VSQL_FILE &
sleep 1
echo 'SELECT * FROM t WHERE x = 2;' | $VSQL cli $VSQL_FILE > $TXT_FILE
cat $TXT_FILE
grep 'Notice 02000: no data' $TXT_FILE
wait

echo 'SELECT * FROM t WHERE x = 2;' | $VSQL cli $VSQL_FILE > $TXT_FILE
cat $TXT_FILE
grep -Ex ' *2' $TXT_FILE

# CONNECT TO opens another file, which is a different SQL-server.
OTHER_FILE="$(mktemp).vsql" || exit 1
printf "CONNECT TO '$OTHER_FILE' AS 'other';\nSELECT * FROM t;\nSET CONNECTION DEFAULT;\nDISCONNECT 'other';\nSELECT * FROM t;\n" | $VSQL cli $VSQL_FILE > $TXT_FILE
cat $TXT_FILE
grep 'CONNECT' $TXT_FILE
grep 'Error 42P01' $TXT_FILE
grep 'DISCONNECT' $TXT_FILE
grep -Ex ' *2' $TXT_FILE

# With autocommit, a statement on another connection is a part of the active
# transaction. It is not committed by itself, so the ROLLBACK removes the table.
BRANCH_FILE="$(mktemp).vsql" || exit 1
printf "START TRANSACTION;\nCONNECT TO '$BRANCH_FILE' AS 'b';\nCREATE TABLE b (x INT);\nDISCONNECT CURRENT;\nSET CONNECTION DEFAULT;\nROLLBACK;\n" | $VSQL cli $VSQL_FILE > $TXT_FILE
cat $TXT_FILE
grep 'Error 25001' $TXT_FILE
grep 'ROLLBACK' $TXT_FILE
echo 'SELECT * FROM b;' | $VSQL cli $BRANCH_FILE > $TXT_FILE
cat $TXT_FILE
grep 'Error 42P01' $TXT_FILE
