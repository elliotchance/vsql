#!/bin/sh

# newest-tag.sh prints "true" when the tag $1 has the highest version of the
# v* tags on origin, otherwise "false". A patch for an older minor version
# (such as v1.10.98 after v1.11.3) is released too. But it must not become the
# latest release on GitHub, or the "latest" and major version Docker images.

newest=$(git ls-remote --tags --refs origin 'v*' | sed 's|.*refs/tags/||' | sort -V | tail -1)
test -n "$newest"
if [ "$newest" = "$1" ]; then
  echo true
else
  echo false
fi
