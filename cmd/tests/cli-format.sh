#!/bin/sh

set -e

TXT_FILE="$(mktemp)" || exit 1

# check prints the result of the query with the options, and checks that each
# line of the expected output is a whole line of it (without the prompt,
# or the \r of csv).
check() {
  expected="$1"
  shift
  printf "SELECT * FROM (VALUES (1, 'a|\"b'), (22, CAST(NULL AS VARCHAR(5)))) AS t (id, name);\n" | $VSQL cli "$@" | sed 's/^vsql> //' | tr -d '\r' > $TXT_FILE
  cat $TXT_FILE
  echo "$expected" | while IFS= read -r line; do
    grep -Fx -- "$line" $TXT_FILE
  done
}

# fails checks that the options (after the expected error) are an error.
fails() {
  expected="$1"
  shift
  if $VSQL cli "$@" < /dev/null > $TXT_FILE 2>&1; then exit 1; fi
  cat $TXT_FILE
  grep -F -- "$expected" $TXT_FILE
}

check 'ID | NAME
---+-----
22 | NULL'
check '22 | NULL' -no-column-names
if grep -Fx 'ID | NAME' $TXT_FILE; then exit 1; fi

check 'ID|NAME
1|a|"b
22|NULL' -format sqlite
check '22|-' -format sqlite -no-column-names -null -
if grep -Fx 'ID|NAME' $TXT_FILE; then exit 1; fi

check 'ID,NAME
1,"a|""b"
22,\N' -format csv -null '\N'
check '22	' -format tsv -no-column-names -null ''

check '[
  {
    "ID": 1,
    "NAME": "a|\"b"
  },
    "NAME": null' -format json
check '[{"ID":1,"NAME":"a|\"b"},{"ID":22,"NAME":null}]' -format compactjson
check '[
  [1, "a|\"b"],
  [22, null]
]' -format json -no-column-names
check '[[1,"a|\"b"],[22,null]]' -format compactjson -no-column-names

# A table right-aligns the numbers, DECFLOAT also.
printf "SELECT CAST(x AS DECFLOAT) AS d, 'a' AS s FROM (VALUES (1), (22.5)) AS t (x);\n" | $VSQL cli | sed 's/^vsql> //' > $TXT_FILE
cat $TXT_FILE
grep -Fx -- ' 1.0 | a' $TXT_FILE
grep -Fx -- '22.5 | a' $TXT_FILE

fails '-null needs -format table, csv, tsv or sqlite' -format json -null x
fails '-null needs -format table, csv, tsv or sqlite' -format compactjson -null x
fails '-format must be table, json, compactjson, csv, tsv or sqlite, not "nope"' -format nope
