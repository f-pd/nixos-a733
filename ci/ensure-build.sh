#!/usr/bin/env bash
# Starts build.yml on a branch unless a build already ran (or is running) for
# a commit since the kernel pin or the nixpkgs lock last changed. Covers a dispatch that failed
# on an earlier night (an API error after the bump was pushed): the next run
# of kernel-bump starts the build that was missed.
# Needs enough history to reach the last change to kernel/version.json or
# flake.lock.
# Usage: ensure-build.sh <branch>
set -euo pipefail

branch=${1:?ensure-build.sh: no branch given}

pin_commit=$(git log -n1 --format=%H -- kernel/version.json flake.lock)
since=$(git rev-list "$pin_commit^..HEAD" 2>/dev/null || git rev-list HEAD)

runs=$(gh run list --workflow build.yml --branch "$branch" --limit 50 \
  --json headSha,status,conclusion --jq '.[] | select(.conclusion != "cancelled") | .headSha')

for sha in $since; do
  if grep -qx "$sha" <<< "$runs"; then
    echo "A build already covers $(git log -n1 --format='%h %s' "$sha")"
    exit 0
  fi
done

# The API sometimes answers 5xx: retry before giving up.
for delay in 0 30 120; do
  sleep "$delay"
  if gh workflow run build.yml --ref "$branch"; then
    echo "Started build.yml on $branch"
    exit 0
  fi
done
echo "::error::Could not start build.yml on $branch; the next run will try again"
exit 1
