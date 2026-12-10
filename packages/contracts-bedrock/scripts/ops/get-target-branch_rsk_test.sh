#!/usr/bin/env bash
# RSK: tests the fork's base-branch override in get-target-branch.sh, which
# resolves the PR's base on GitHub Actions and rsk/develop everywhere else.
set -euo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
failed=0

# check <want> [VAR=value...]: source the script with only those variables set.
check() {
  local want="$1" got
  shift
  got="$(env -i PATH="$PATH" "$@" bash -c 'source "$1" 2> /dev/null; printf %s "$TARGET_BRANCH"' _ "$dir/get-target-branch.sh")"
  if [ "$got" = "$want" ]; then
    echo "ok    [$*] -> $got"
  else
    echo "FAIL  [$*] -> $got, want $want"
    failed=1
  fi
}

check rsk/develop
check rsk/develop GITHUB_ACTIONS=true
check rsk/feature GITHUB_ACTIONS=true GITHUB_BASE_REF=rsk/feature

exit "$failed"
