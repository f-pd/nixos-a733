#!/usr/bin/env bash
# After a green mainline build, closes the failure issues it supersedes: the
# ones for this kernel version and for older ones, plus any left over with no
# version. Issues of the vendor build are not touched.
# Usage: report-success.sh <kernel-version> <run-url>
set -euo pipefail

version=${1:?report-success.sh: no kernel version given}
run_url=${2:?report-success.sh: no run URL given}

gh issue list --state open --limit 200 --json number,title \
  --jq '.[] | select(.title | test("^Build failed on Linux ([0-9]+(\\.[0-9]+)*|unknown)$")) | "\(.number) \(.title | sub("^Build failed on Linux "; ""))"' |
  while read -r number failed; do
    # Newer versions stay open: this build says nothing about them.
    if [ "$failed" != unknown ] &&
      [ "$(printf '%s\n%s\n' "$failed" "$version" | sort -V | tail -n1)" != "$version" ]; then
      continue
    fi
    gh issue close "$number" --comment "Linux $version builds again: $run_url"
    echo "Closed #$number (Linux $failed)"
  done
