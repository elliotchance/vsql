#!/bin/sh

set -e

# A whole run of speedtest1 takes minutes, even at -size 1, so only its options
# are tested here.
expect_error() {
  message=$1
  shift
  if output=$($VSQL bench "$@" 2>&1); then
    echo "expected an error from: bench $*"
    exit 1
  fi
  case "$output" in
    *"$message"*) ;;
    *)
      echo "$output"
      exit 1
      ;;
  esac
}

expect_error 'unknown suite: foo' -suite foo
expect_error '-duration can not be used with -suite speedtest1' -suite speedtest1 -duration 1
expect_error '-size must be at least 1' -suite speedtest1 -size -1
expect_error 'unknown isolation level: foo' -suite speedtest1 -isolation foo
expect_error 'page size 16 must be more than 16' -suite big -page-size 16

# A file keeps the page size that it was created with.
FILE="$(mktemp).vsql"
$VSQL bench -file "$FILE" -suite big -size 10 -page-size 4096 | grep '^page_size=4096$'
expect_error '-page-size can not be used with a -file that exists' \
  -file "$FILE" -suite big -page-size 4096
