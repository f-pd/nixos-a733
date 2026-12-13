#!/usr/bin/env bash
# The release candidate report: one issue per finished build of develop,
# opened once with everything in it (what the build applied, what it left
# out, the device tree check, the checks and whether it was released), then
# closed. Opening it mentions the owner, so each build reaches him as one
# email. Builds cancelled by a newer push get no issue.
#
# Usage:
#   rc.sh report <sha> <kernel-version> <markdown-file>   prints the issue number
set -euo pipefail

owner=fulgidus

case ${1:-} in
report)
  sha=${2:?no commit}
  kernel=${3:?no kernel version}
  report=${4:?no file}
  title="Release candidate: develop@${sha:0:7}, Linux $kernel"
  # A re-run of the same build reports on the issue it already opened.
  number=$(gh issue list --state all --limit 200 --json number,title \
    --jq ".[] | select(.title == \"$title\") | .number" | head -n1)
  if [ -n "$number" ]; then
    gh issue comment "$number" --body-file "$report" > /dev/null
    echo "$number"
    exit 0
  fi
  last=$(git describe --tags --abbrev=0 origin/main 2>/dev/null || echo origin/main)
  body=$(mktemp)
  {
    echo "@$owner: build of \`develop\` at $sha with Linux $kernel."
    echo
    echo "Changes since $last:"
    echo
    # -n, not head: head closes the pipe early and pipefail ends the script.
    git log -n 50 --no-merges --format='- `%h` %s' "origin/main..$sha"
    echo
    cat "$report"
  } > "$body"
  url=$(gh issue create --title "$title" --label release --body-file "$body" 2> /dev/null \
    || gh issue create --title "$title" --body-file "$body")
  number=${url##*/}
  gh issue close "$number" > /dev/null
  echo "$number"
  ;;
*)
  echo "usage: rc.sh report <sha> <kernel-version> <markdown-file>" >&2
  exit 2
  ;;
esac
