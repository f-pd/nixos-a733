#!/usr/bin/env bash
# Sends one event to the notifiers of this repository, with the script the
# boards use (modules/update/a733-update-notify.sh).
#
# The notifiers come from two repository secrets, so nothing here says where
# the events go:
#   NOTIFY_CONFIG  JSON, name -> settings, as hardware.a733.update.notify
#                  (docs/updates.md), without the *File settings
#   NOTIFY_TOKEN   the secret of the notifier (token or URL), if it needs one
# Without NOTIFY_CONFIG (a fork, a pull request) nothing is sent. Runs are
# public: what a failed delivery prints is dropped, and only the fact that it
# failed is logged. It then fails the step, so that the run turns red.
#
# Usage: notify.sh <kind> <summary> [reason] [url]
set -euo pipefail

kind=${1:?notify.sh: no kind given}
summary=${2:?notify.sh: no summary given}
reason=${3:-}
url=${4:-}

if [ -z "${NOTIFY_CONFIG:-}" ]; then
  echo "No notifier configured, not sent: $kind: $summary"
  exit 0
fi

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
chmod 700 "$dir"
mkdir "$dir/outbox"
printf '%s' "${NOTIFY_TOKEN:-}" > "$dir/token"

# Every event goes to every notifier: the kinds of the boards do not apply.
if ! jq --arg file "$dir/token" --arg kind "$kind" '
    map_values(. + {events: [$kind]}
      + if .type == "ntfy" or .type == "telegram" then {tokenFile: $file}
        elif .type == "smtp" then {passwordFile: $file}
        elif .url then {} else {urlFile: $file} end)' \
  <<< "$NOTIFY_CONFIG" > "$dir/notify.json" 2> /dev/null; then
  echo "::error::NOTIFY_CONFIG is not valid, not sent: $kind: $summary"
  exit 1
fi

jq -n --arg kind "$kind" --arg summary "$summary" --arg reason "$reason" --arg url "$url" \
  --arg host "[CI] ${GITHUB_REPOSITORY##*/}" --arg time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
  {$kind, $host, $time, summary: ($summary + if $url == "" then "" else "\n" + $url end)}
  + if $reason == "" then {} else {$reason} end' > "$dir/outbox/1.json"

for delay in ${NOTIFY_RETRY:-0 10 60}; do
  sleep "$delay"
  if A733_UPDATE_STATE=$dir A733_UPDATE_NOTIFY=$dir/notify.json \
    bash "$(dirname "$0")/../modules/update/a733-update-notify.sh" > /dev/null 2>&1; then
    echo "Sent: $kind: $summary"
    exit 0
  fi
done
echo "::error::No notifier took the event: $kind: $summary"
exit 1
