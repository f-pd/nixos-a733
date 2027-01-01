#!/usr/bin/env bash
# Tells the notifiers (ci/notify.sh) when a workflow breaks and when it works
# again. A failure of a push is always sent. Failures of runs that start by
# themselves (nightly, or started by another workflow) are sent once: again
# only after each full week without a good run.
#
# A cancelled run counts as failed (GitHub cancels a job that runs out of
# time), unless a newer run of the same branch took its place.
#
# A run can report on itself from its last job: it has no conclusion yet, so
# the results of the other jobs are given, as toJSON(needs).
#
# Usage: notify-run.sh <run-id> [needs-json]
# (needs GH_TOKEN and GITHUB_REPOSITORY)
set -euo pipefail

id=${1:?notify-run.sh: no run given}
needs=${2:-}
repo=repos/${GITHUB_REPOSITORY:?}

run=$(gh api "$repo/actions/runs/$id")
workflow=$(jq -r .workflow_id <<< "$run")
branch=$(jq -r .head_branch <<< "$run")

own=
if [ -n "$needs" ]; then
  own=$(jq -r '[.[].result] | if index("failure") then "failure"
    elif index("cancelled") then "cancelled" else "success" end' <<< "$needs")
fi

# Newest first. "bad" is true, false, or null for a run that says nothing.
runs=$(gh api "$repo/actions/workflows/$workflow/runs?branch=$branch&per_page=100" | jq -c --argjson id "$id" --arg own "$own" '
  [.workflow_runs[] | select(.event != "pull_request")
   | if .id == $id and $own != "" then .conclusion = $own else . end] | sort_by(.run_number) | reverse
  | . as $all
  | [to_entries[] | .key as $i | .value
    | {id, created_at, event, url: .html_url, name, bad: (
        if .conclusion == "success" then false
        elif .conclusion == "failure" or .conclusion == "timed_out" or .conclusion == "startup_failure" then true
        elif .conclusion == "cancelled" then
          (if $i > 0 and $all[$i - 1].created_at <= .updated_at then null else true end)
        else null end)}]')

# This run, the last one before it that says something, and the first failure
# since the last good run.
state=$(jq -c --argjson id "$id" '
  (map(.id) | index($id)) as $i
  | if $i == null then empty else
      .[$i] as $this | [.[$i + 1:][] | select(.bad != null)] as $before
      | ($before | map(.bad) | index(false) // length) as $n
      | {this: $this, prev: $before[0], first: (if $n > 0 then $before[$n - 1] else $this end)}
    end' <<< "$runs")
[ -n "$state" ] || { echo "Run $id is not among the last runs, nothing to say"; exit 0; }

get() { jq -r "$1" <<< "$state"; }
name=$(get .this.name)
url=$(get .this.url)
what="$name on $branch"

day() { date -u -d "${1:0:10}" +%s; }
weeks() { echo $((($(day "$1") - $(day "$(get .first.created_at)")) / 86400 / 7)); }

case "$(get .this.bad)/$(get .prev.bad)" in
  false/true)
    ci/notify.sh recovered "$what works again." "" "$url"
    ;;
  true/*)
    jobs=$(gh api "$repo/actions/runs/$id/jobs?per_page=100" --jq '
      [.jobs[] | select(.conclusion == "failure" or .conclusion == "timed_out" or .conclusion == "cancelled") | .name] | join(", ")')
    reason=${jobs:+jobs that did not pass: $jobs}
    since=$(get .first.created_at)
    if [ "$(get .prev.bad)" != true ] || [ "$(get .this.event)" = push ]; then
      ci/notify.sh failed "$what failed." "$reason" "$url"
    elif [ "$(weeks "$(get .this.created_at)")" -gt "$(weeks "$(get .prev.created_at)")" ]; then
      ci/notify.sh failed "$what keeps failing since ${since:0:10}." "$reason" "$url"
    else
      echo "$what keeps failing since ${since:0:10}, already sent"
    fi
    ;;
  *) echo "$what: nothing to say" ;;
esac
