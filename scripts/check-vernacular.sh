#!/bin/bash

# check-vernacular.sh checks that the comments of the code, and the pages of
# the documentation that have the marker below, follow Simplified Technical
# English (ASD-STE100), with vernacular
# (https://github.com/elliotchance/vernacular). The first argument is the
# vernacular binary (the default is "vernacular" on the PATH).
#
# vernacular reports two types of problem. A warning is a guess that a person
# must check, so warnings do not fail the check. An error fails the check.

set -euo pipefail

vernacular=${1:-vernacular}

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

if [ "$status" -eq 1 ]; then
  echo "vernacular reports these problems (see docs/contributing.rst):"
  echo "$report" | grep -E '^[^ :]+:[0-9]+:[0-9]+: ' | grep -v ' (warning): ' || true
  exit 1
fi

echo "vernacular: $(echo "$report" | tail -1)"
