# a733-update-notify: send the events in the outbox of a733-update to every
# configured notifier, and keep an event until each of them has it.
#
# Notifiers are listed in $A733_UPDATE_NOTIFY (a JSON object, name ->
# settings, written by modules/update.nix). Secrets are read from files at
# send time and never stored here. Each kind is one function below with the
# same contract: event JSON on stdin, settings JSON in $1, exit 0 once
# delivered.

set -euo pipefail
shopt -s nullglob

STATE=${A733_UPDATE_STATE:-/var/lib/a733-update}
OUTBOX=$STATE/outbox
CONFIG=${A733_UPDATE_NOTIFY:-/etc/a733-update/notify.json}

secret() {
  local file
  file=$(jq -r ".${1} // empty" <<< "$2")
  [ -n "$file" ] || return 0
  tr -d '\n' < "$file"
}

setting() { jq -r ".${1} // empty" <<< "$2"; }

title() { jq -r '"\(.host): \(.kind)"'; }
text() {
  jq -r '[.summary,
    (if .reason then "Reason: " + .reason else empty end),
    (if .running then "Running: " + .running else empty end)] | join("\n")'
}

send_ntfy() {
  local cfg=$1 ev token
  ev=$(cat)
  token=$(secret tokenFile "$cfg")
  local prio=default
  [ "$(jq -r .kind <<< "$ev")" = rejected ] && prio=high
  curl -fsS -o /dev/null \
    -H "Title: $(title <<< "$ev")" -H "Priority: $prio" -H "Tags: nixos-a733" \
    ${token:+-H "Authorization: Bearer $token"} \
    --data-binary "$(text <<< "$ev")" \
    "$(setting url "$cfg")/$(setting topic "$cfg")"
}

send_homeassistant() {
  local cfg=$1 url
  url=$(setting url "$cfg")
  [ -n "$url" ] || url=$(secret urlFile "$cfg")
  curl -fsS -o /dev/null -H 'Content-Type: application/json' --data-binary @- "$url"
}

send_webhook() {
  local cfg=$1 url headers=()
  url=$(setting url "$cfg")
  [ -n "$url" ] || url=$(secret urlFile "$cfg")
  local line file
  while IFS= read -r line; do
    [ -n "$line" ] && headers+=(-H "$line")
  done < <(jq -r '.headers // {} | to_entries[] | "\(.key): \(.value)"' <<< "$cfg")
  file=$(setting headersFile "$cfg")
  if [ -n "$file" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] && headers+=(-H "$line")
    done < "$file"
  fi
  curl -fsS -o /dev/null -H 'Content-Type: application/json' "${headers[@]}" --data-binary @- "$url"
}

send_telegram() {
  local cfg=$1 ev token
  ev=$(cat)
  token=$(secret tokenFile "$cfg")
  curl -fsS -o /dev/null "https://api.telegram.org/bot$token/sendMessage" \
    --data-urlencode "chat_id=$(setting chatId "$cfg")" \
    --data-urlencode "text=$(title <<< "$ev")
$(text <<< "$ev")"
}

send_smtp() {
  local cfg=$1 ev args
  ev=$(cat)
  args=(--host="$(setting host "$cfg")" --port="$(setting port "$cfg")"
    --from="$(setting from "$cfg")" --tls="$(setting tls "$cfg")")
  if [ -n "$(setting user "$cfg")" ]; then
    args+=(--auth=on --user="$(setting user "$cfg")"
      --passwordeval="cat $(setting passwordFile "$cfg")")
  fi
  {
    printf 'From: %s\nTo: %s\nSubject: %s\n\n' "$(setting from "$cfg")" "$(setting to "$cfg")" "$(title <<< "$ev")"
    text <<< "$ev"
  } | msmtp "${args[@]}" "$(setting to "$cfg")"
}

[ -r "$CONFIG" ] || exit 0
mapfile -t names < <(jq -r 'keys[]' "$CONFIG")
failed=0
for ev in "$OUTBOX"/*.json; do
  done_all=1
  for name in "${names[@]}"; do
    mark=$ev.sent-$name
    [ -e "$mark" ] && continue
    cfg=$(jq -c --arg n "$name" '.[$n]' "$CONFIG")
    kind=$(jq -r .type <<< "$cfg")
    # Only the kinds of event this notifier wants.
    if ! jq -e --slurpfile e "$ev" '(.events // ["rejected", "skipped", "test"]) | index($e[0].kind)' <<< "$cfg" > /dev/null; then
      touch "$mark"
      continue
    fi
    if "send_$kind" "$cfg" < "$ev"; then
      touch "$mark"
    else
      echo "a733-update-notify: $name failed, will retry" >&2
      done_all=0
      failed=1
    fi
  done
  [ $done_all = 1 ] && rm -f "$ev" "$ev".sent-*
done
exit $failed
