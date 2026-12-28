#!/bin/bash

# amalgamation-ready.sh tells the release job if it can make the amalgamation,
# which needs the C from each OS and architecture. It writes "ready=true" or
# "ready=false" to $GITHUB_OUTPUT. The current folder has the artifacts of the
# run, and LINUX, MACOS and WINDOWS are the results of those jobs.
#
# The amalgamation is ready when every job passed. It is also ready when the
# only problem is that GitHub had no runner for a macOS job. Then the C comes
# from the macOS job of the other architecture (fallback-amalgamation-macos-*),
# and this script moves it to where the C of the missing job goes.
#
# A job with no runner is cancelled and has no steps. A job that started and
# then failed (or reached its time limit) has steps. There is no amalgamation
# for that job, because the problem can be in vsql.

set -euo pipefail

ready() {
  echo "ready=$1" >> "$GITHUB_OUTPUT"
  exit 0
}

if [ "$LINUX" != success ] || [ "$WINDOWS" != success ]; then
  echo "A Linux or Windows job did not pass, so there is no amalgamation."
  ready false
fi

if [ "$MACOS" = success ]; then
  ready true
fi

# If GitHub does not answer, the zips are still released.
if ! jobs=$(.github/workflows/retry.sh gh api \
  "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/jobs?filter=latest&per_page=100" \
  --jq '.jobs[] | select(.name | startswith("macOS (")) | "\(.conclusion) \(.steps | length) \(.name)"'); then
  echo "::warning::GitHub did not list the jobs, so there is no amalgamation"
  ready false
fi
echo "$jobs"

for job in "amd64 macOS (x86-64)" "arm64 macOS (ARM64)"; do
  arch=${job%% *}
  name=${job#* }
  line=$(grep -F " $name" <<< "$jobs" || true)
  read -r conclusion steps _ <<< "$line"

  if [ "$conclusion" = success ]; then
    continue
  fi
  if [ "$conclusion" != cancelled ] || [ "$steps" != 0 ]; then
    echo "$name did not pass, so there is no amalgamation."
    ready false
  fi
  if [ ! -d "fallback-amalgamation-macos-$arch" ]; then
    echo "$name had no runner, and there is no other C for it, so there is no amalgamation."
    ready false
  fi

  echo "::warning::$name had no runner, so its C in the amalgamation is from the other macOS job and isn't tested"
  rm -rf "amalgamation-macos-$arch"
  mv "fallback-amalgamation-macos-$arch" "amalgamation-macos-$arch"
done

ready true
