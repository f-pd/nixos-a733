#!/usr/bin/env bash
# The release candidate issue: one per build of develop. Opening it mentions
# the owner, so every comment on it reaches him by email: what the build
# applied, what it left out, which checks passed, and whether it was
# released.
#
# Usage:
#   rc.sh open <sha> <kernel-version>   prints the issue number
#   rc.sh comment <number> <markdown-file>
#   rc.sh close <number> <markdown-file>
set -euo pipefail

owner=fulgidus

case ${1:-} in
open)
  sha=${2:?no commit}
  kernel=${3:?no kernel version}
  title="Release candidate: develop@${sha:0:7}, Linux $kernel"
  number=$(gh issue list --state open --limit 200 --json number,title \
    --jq ".[] | select(.title == \"$title\") | .number" | head -n1)
  if [ -n "$number" ]; then
    echo "$number"
    exit 0
  fi
  last=$(git describe --tags --abbrev=0 origin/main 2>/dev/null || echo origin/main)
  body=$(mktemp)
  {
    echo "@$owner: build of \`develop\` at $sha with Linux $kernel."
    echo "If every check passes, this candidate is released to \`main\` by CI; the comments below say how it goes."
    echo
    echo "Changes since $last:"
    echo
    # -n, not head: head closes the pipe early and pipefail ends the script.
    git log -n 50 --no-merges --format='- `%h` %s' "origin/main..$sha"
  } > "$body"
  url=$(gh issue create --title "$title" --label release --body-file "$body" 2> /dev/null \
    || gh issue create --title "$title" --body-file "$body")
  echo "${url##*/}"
  ;;
comment)
  gh issue comment "${2:?no issue}" --body-file "${3:?no file}"
  ;;
close)
  gh issue close "${2:?no issue}" --comment "$(cat "${3:?no file}")"
  ;;
*)
  echo "usage: rc.sh open|comment|close ..." >&2
  exit 2
  ;;
esac
