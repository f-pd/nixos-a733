#!/usr/bin/env bash
# Reports a failed build: one issue per kernel version, and a comment with the
# run link on that issue when it is already open, so that every failure is
# seen. With ONCE=1 an open issue is left alone instead (for checks that run
# every night on the same version). An empty version is an error in the
# caller, not a version.
# NOTES=<file> puts that file's Markdown in the body of a new issue.
# Usage: [ONCE=1] [NOTES=<file>] report-failure.sh <kernel-version> <run-url>
set -euo pipefail

version=${1:?report-failure.sh: no kernel version given}
run_url=${2:?report-failure.sh: no run URL given}
title="Build failed on Linux $version"

# Exact title match: the search API matches words, not titles.
number=$(gh issue list --state open --limit 200 --json number,title \
  --jq ".[] | select(.title == \"$title\") | .number" | head -n1)

if [ -n "$number" ] && [ "${ONCE:-0}" = 1 ]; then
  echo "Issue already open: #$number $title"
  exit 0
fi

if [ -n "$number" ]; then
  gh issue comment "$number" --body "Failed again: $run_url"
  echo "Commented on #$number: $title"
  exit 0
fi

body=$(mktemp)
{
  echo "The build failed: $run_url"
  echo
  if [ -n "${NOTES:-}" ] && [ -s "$NOTES" ]; then
    cat "$NOTES"
  else
    echo "If the failure is in a base patch, it no longer applies and needs a rebase."
  fi
} > "$body"
gh issue create --title "$title" --body-file "$body"
