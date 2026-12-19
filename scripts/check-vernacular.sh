#!/bin/bash

# check-vernacular.sh checks that the comments of the code, and the pages of
# the documentation that have the marker below, follow Simplified Technical
# English (ASD-STE100), with vernacular
# (https://github.com/elliotchance/vernacular). The first argument is the
# vernacular binary (the default is "vernacular" on the PATH).
#
# vernacular reports two types of problem. A warning is a guess that a person
# must check, so warnings do not fail the check. An error fails the check,
# unless vernacular.baseline has it. vernacular.baseline has the errors that
# are false positives (bugs of vernacular). A baseline entry is the file and
# the message, without the line and column, so that an entry stays correct
# when the lines above it change.
#
# An entry of the baseline that vernacular does not report also fails the
# check, so that you remove it when you change the comment, or when a new
# version of vernacular fixes the bug.

set -euo pipefail

vernacular=${1:-vernacular}
baseline=vernacular.baseline

# The files are the source code of vsql. libvsql/utest.h is the vendored
# utest.h (https://github.com/sheredom/utest.h), so it is not checked.
files=$(git ls-files 'app/*.v' 'cmd/*.v' 'examples/*.v' 'libvsql/*.v' \
  'libvsql/*.c' 'libvsql/*.h' 'scripts/*.vsh' 'vorm/*.v' 'vsql/*.v' \
  'vsql/*.c' 'vsql/*.h' | grep -v '^libvsql/utest\.h$')

# A page of the documentation is checked only when its first line is the
# comment ".. vernacular: checked". The pages get this line one section at a
# time, after a person examines them (see docs/contributing.rst).
docs=$(git ls-files 'docs/*.rst' | while IFS= read -r page; do
  if [ "$(head -1 "$page")" = '.. vernacular: checked' ]; then
    echo "$page"
  fi
done)
files="$files $docs"

# vernacular gives 0 for no problems (or only warnings), 1 for errors and 2
# when it cannot read a file or its settings.
status=0
report=$("$vernacular" $files) || status=$?
if [ "$status" -gt 1 ]; then
  echo "$report"
  exit "$status"
fi

errors=$(echo "$report" | grep -E '^[^ :]+:[0-9]+:[0-9]+: ' | grep -v ' (warning): ' || true)
actual=$(echo "$errors" | sed -E 's/^([^:]+):[0-9]+:[0-9]+: /\1: /' | grep -v '^$' | sort || true)
expected=$(grep -v -e '^#' -e '^$' "$baseline" | sort || true)

new=$(comm -23 <(echo "$actual") <(echo "$expected") | grep -v '^$' || true)
fixed=$(comm -13 <(echo "$actual") <(echo "$expected") | grep -v '^$' || true)

if [ -n "$new" ]; then
  echo "vernacular reports these problems (see docs/contributing.rst):"
  while IFS= read -r line; do
    file=${line%%: *}
    message=${line#*: }
    echo "$errors" | grep -F "$file:" | grep -F ": $message" || true
  done <<< "$new"
  echo
fi

if [ -n "$fixed" ]; then
  echo "vernacular no longer reports these problems, so remove them from $baseline:"
  echo "$fixed"
  echo
fi

if [ -n "$new" ] || [ -n "$fixed" ]; then
  exit 1
fi

echo "vernacular: $(echo "$report" | tail -1)"
