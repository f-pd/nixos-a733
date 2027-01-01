# a733-update-watch: put an event in the outbox of a733-update when a
# systemd unit fails, and another when it works again.
#
# The units already reported are kept in $STATE/failed-units. One that is
# being started again is neither failed nor recovered: a job that fails every
# night is reported once, not every night. The updater's own units are left
# out: what matters about them has its own events, and a notifier that
# cannot be reached would report itself.

set -euo pipefail

STATE=${A733_UPDATE_STATE:-/var/lib/a733-update}
OUTBOX=$STATE/outbox
KNOWN=$STATE/failed-units

event() {
  local kind=$1 summary=$2 reason=$3
  jq -n --arg kind "$kind" --arg summary "$summary" --arg reason "$reason" \
    --arg time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --arg host "$(cat /proc/sys/kernel/hostname)" \
    --arg running "$(readlink -f /run/current-system)" \
    '{$kind, $summary, $time, $host, $running} + if $reason == "" then {} else {$reason} end' \
    > "$OUTBOX/$(date +%s%N)-$kind.json"
  sent=1
}

mkdir -p "$OUTBOX"
touch "$KNOWN"
sent=0
keep=()

while IFS= read -r unit; do
  [ -n "$unit" ] || continue
  case $(systemctl show -P ActiveState -- "$unit") in
    active | inactive) event recovered "$unit works again" "" ;;
    *) keep+=("$unit") ;;
  esac
done < "$KNOWN"

while IFS= read -r unit; do
  case $unit in a733-update*) continue ;; esac
  for known in "${keep[@]}"; do
    [ "$known" != "$unit" ] || continue 2
  done
  event failed "$unit failed" "$(systemctl show -P Result -- "$unit")"
  keep+=("$unit")
done < <(systemctl list-units --failed --plain --no-legend --full | awk '{print $1}')

{ [ ${#keep[@]} -eq 0 ] || printf '%s\n' "${keep[@]}"; } > "$KNOWN.new"
mv "$KNOWN.new" "$KNOWN"

[ $sent = 0 ] || systemctl start --no-block a733-update-notify.service
