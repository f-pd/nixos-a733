#!/usr/bin/env bash
# Keeps one open issue listing the patches that were left out because their
# changes are already in the kernel, so that the stack can drop them. The
# issue body is rewritten on every build; a new comment is added only when the
# list changes.
# Usage: report-upstreamed.sh <upstreamed-list> <kernel-version>
set -euo pipefail

list=$1
version=${2:?report-upstreamed.sh: no kernel version given}
title="Patches already upstream"

if [ ! -s "$list" ]; then
  echo "No patch is upstream yet"
  exit 0
fi

body=$(mktemp)
{
  echo "Linux $version already holds the changes of these patches, so the build left them out."
  echo "They can be dropped from the stack (and from the next import of it)."
  echo
  sed 's/^\([a-z]*\) \(.*\)$/- `\2` (\1)/' "$list"
} > "$body"

number=$(gh issue list --state open --limit 200 --json number,title \
  --jq ".[] | select(.title == \"$title\") | .number" | head -n1)

if [ -z "$number" ]; then
  gh issue create --title "$title" --label patches --body-file "$body" \
    || gh issue create --title "$title" --body-file "$body"
  exit 0
fi

old=$(gh issue view "$number" --json body --jq .body | sed 1d)
new=$(sed 1d "$body")
gh issue edit "$number" --body-file "$body"
if [ "$old" != "$new" ]; then
  gh issue comment "$number" --body "The list changed with Linux $version."
fi
echo "Updated #$number"
