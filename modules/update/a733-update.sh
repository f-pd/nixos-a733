# a733-update: unattended updates from the releases of nixos-a733.
#
# The board reads the release pointer from an OCI registry, anonymously,
# builds its own configuration against the sources of that release, and
# tries the result before making it the default:
#
#   * same kernel: "switch-to-configuration test", health check, then
#     "boot" to keep it;
#   * new kernel: a normal restart into it. The first thing it does is
#     make the previous generation the boot default again ("fallback"), so
#     that a hang or a failed check after that ends in a reset (watchdog or
#     reboot) into the previous one. Then the health check, and "boot" to
#     keep it. Not kexec: on the A733 it hangs, with the watchdog stopped.
#
# A generation that fails is put on a list and never tried again. Failures
# turn the status LED on, show at login and go to the configured notifiers.
# Nothing is ever written to the registry or to any forge.
#
# The settings come from the environment, written by modules/update.nix.

set -euo pipefail
shopt -s nullglob

STATE=${A733_UPDATE_STATE:-/var/lib/a733-update}
SRC=$STATE/src
BAD=$STATE/bad
TRIAL=$STATE/trial
PROFILE=/nix/var/nix/profiles/system
ALERT=$STATE/alert
OUTBOX=$STATE/outbox
LAST=$STATE/last
BOOT=$(cat /proc/sys/kernel/random/boot_id)

export NIX_CONFIG="extra-experimental-features = nix-command flakes
${NIX_CONFIG:-}"

log() { echo "a733-update: $*" >&2; }
die() {
  log "$*"
  exit 1
}

now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# ------------------------------------------------------------------ events

# event <kind> <summary> [key=value ...]: one JSON file in the outbox, sent
# by "a733-update notify". Kinds: rejected, skipped, updated, failed,
# recovered.
event() {
  local kind=$1 summary=$2
  shift 2
  mkdir -p "$OUTBOX"
  local args=(--arg kind "$kind" --arg summary "$summary" --arg time "$(now)"
    --arg host "$(cat /proc/sys/kernel/hostname)" --arg running "$(readlink -f /run/current-system)")
  local kv
  for kv in "$@"; do args+=(--arg "${kv%%=*}" "${kv#*=}"); done
  jq -n "${args[@]}" '$ARGS.named' > "$OUTBOX/$(date +%s%N)-$kind.json"
  echo "$kind: $summary" > "$LAST"
}

# ----------------------------------------------------------------- the LED

led() {
  local dir=${A733_UPDATE_LED:-}
  [ -n "$dir" ] && [ -d "$dir" ] || return 0
  case $1 in
    alert)
      echo none > "$dir/trigger"
      cat "$dir/max_brightness" > "$dir/brightness"
      ;;
    normal) echo "${A733_UPDATE_LED_TRIGGER:-heartbeat}" > "$dir/trigger" ;;
  esac
}

alert() {
  mkdir -p "$STATE"
  printf '%s %s\n' "$(now)" "$1" >> "$ALERT"
  led alert
}

# A run that stops on an error: told once, until one gets to its end again.
run_failed() {
  grep -qs ' update failed: ' "$ALERT" && return 0
  local why="the update stopped with an error, see journalctl -u a733-update"
  alert "update failed: $why"
  event failed "a733-update failed" reason="$why"
}

run_worked() {
  grep -qs ' update failed: ' "$ALERT" || return 0
  sed -i '/ update failed: /d' "$ALERT"
  [ -s "$ALERT" ] || ack
  event recovered "a733-update works again"
}

# --------------------------------------------------------------- the source

# Fetch the release pointer from the registry into $SRC/<digest>/ and print
# that directory. Anonymous: a pull token for a public repository needs no
# credentials. Every layer is checked against its digest.
fetch_release() {
  local ref=$A733_UPDATE_SOURCE
  local registry=${ref%%/*} rest=${ref#*/}
  local repo=${rest%:*} tag=${rest##*:}
  [ "$tag" != "$rest" ] || tag=latest
  local token manifest digest dir
  token=$(curl -fsS --retry 5 "https://$registry/token?scope=repository:$repo:pull" | jq -r .token)
  manifest=$(curl -fsS --retry 5 -H "Authorization: Bearer $token" \
    -H 'Accept: application/vnd.oci.image.manifest.v1+json' \
    "https://$registry/v2/$repo/manifests/$tag")
  digest=$(printf '%s' "$manifest" | sha256sum | cut -d' ' -f1)
  dir=$SRC/$digest
  if [ ! -e "$dir/release.json" ]; then
    rm -rf "$dir.part"
    mkdir -p "$dir.part"
    local layer name ldigest
    while read -r layer; do
      ldigest=$(jq -r .digest <<< "$layer")
      name=$(jq -r '.annotations["org.opencontainers.image.title"]' <<< "$layer")
      case $name in */* | .* | "") die "bad layer name in the release: $name" ;; esac
      curl -fsSL --retry 5 -H "Authorization: Bearer $token" -o "$dir.part/$name" \
        "https://$registry/v2/$repo/blobs/$ldigest"
      [ "sha256:$(sha256sum "$dir.part/$name" | cut -d' ' -f1)" = "$ldigest" ] ||
        die "layer $name does not match its digest"
    done < <(jq -c '.layers[]' <<< "$manifest")
    [ -e "$dir.part/release.json" ] || die "the release has no release.json"
    rm -rf "$dir"
    mv "$dir.part" "$dir"
    # Keep the two newest releases.
    find "$SRC" -mindepth 1 -maxdepth 1 -type d -printf '%T@ %p\n' |
      sort -rn | tail -n +3 | cut -d' ' -f2- | xargs -r rm -rf
  fi
  echo "$dir"
}

# ---------------------------------------------------------------- building

# Unpack the sources of the release in $1 into the store, as $1/nixos-a733
# and $1/nixpkgs. Not left to Nix: with curl 8.24 it cannot read a large
# tarball+file:// ("Truncated tar archive").
unpack() {
  local dir=$1 name tmp path
  for name in nixos-a733 nixpkgs; do
    [ ! -e "$dir/$name" ] || continue
    tmp=$(mktemp -d "$STATE/unpack.XXXXXX")
    mkdir "$tmp/source"
    tar -xzf "$dir/$name.tar.gz" -C "$tmp/source" --strip-components=1 || return 1
    path=$(nix store add --name source "$tmp/source") || return 1
    nix-store --realise "$path" --add-root "$dir/$name" > /dev/null || return 1
    rm -rf "$tmp"
  done
}

# nix arguments that build the host against the release in $1. nixpkgs gets
# the revision and date of the lock file, which the system's name holds.
nix_args() {
  local dir=$1 input lib nixpkgs
  rm -rf "$STATE"/unpack.*
  unpack "$dir" || return 1
  lib="path:$(readlink -f "$dir/nixos-a733")?rev=$(jq -r .rev "$dir/release.json")"
  nixpkgs="path:$(readlink -f "$dir/nixpkgs")?$(jq -r '.nodes[.nodes.root.inputs.nixpkgs].locked |
    "rev=\(.rev)&lastModified=\(.lastModified)"' "$dir/nixos-a733/flake.lock")"
  local args=(--no-write-lock-file --override-input "$A733_UPDATE_INPUT" "$lib")
  for input in $A733_UPDATE_NIXPKGS_INPUTS; do
    args+=(--override-input "$input" "$nixpkgs")
  done
  printf '%s\n' "${args[@]}"
}

config_attr() {
  echo "$A733_UPDATE_FLAKE#nixosConfigurations.\"$A733_UPDATE_HOST\".config"
}

# Builds that would run here: the configuration's own files are fine, the
# kernel means the cache does not have this release yet. Looked for by its
# derivation: a host also builds small ones named after the kernel, such as
# its initrd and its module tree. When this cannot tell, the build does.
needs_kernel_build() {
  local kernel plan
  kernel=$(nix eval --raw "$@" "$(config_attr).boot.kernelPackages.kernel.drvPath") || return 1
  plan=$(nix build --dry-run --no-link "$@" "$(config_attr).system.build.toplevel" 2>&1) || return 1
  sed -n '/will be built/,/will be fetched/p' <<< "$plan" | grep -F -- "$kernel" > /dev/null
}

build() {
  nix build --no-link --print-out-paths "$@" "$(config_attr).system.build.toplevel"
}

# ----------------------------------------------------------- health check

health() {
  local deadline=$((SECONDS + ${A733_UPDATE_HEALTH_TIMEOUT:-300}))
  local why=
  while :; do
    why=$(health_once) && return 0
    [ $SECONDS -lt $deadline ] || break
    sleep 10
  done
  echo "$why"
  return 1
}

health_once() {
  local unit name
  if [ "${A733_UPDATE_HEALTH_ROUTE:-1}" = 1 ] && [ -z "$(ip route show default)" ]; then
    echo "no default route"
    return 1
  fi
  for name in ${A733_UPDATE_HEALTH_RESOLVE:-}; do
    getent ahosts "$name" > /dev/null || {
      echo "cannot resolve $name"
      return 1
    }
  done
  for unit in ${A733_UPDATE_HEALTH_UNITS:-}; do
    systemctl is-active -q "$unit" || {
      echo "$unit is $(systemctl is-active "$unit" 2> /dev/null || true)"
      return 1
    }
  done
  for unit in ${A733_UPDATE_HEALTH_MOUNTS:-}; do
    mountpoint -q "$unit" || {
      echo "$unit is not mounted"
      return 1
    }
  done
  if [ -n "${A733_UPDATE_HEALTH_COMMAND:-}" ]; then
    "$A733_UPDATE_HEALTH_COMMAND" || {
      echo "the health command failed"
      return 1
    }
  fi
}

# --------------------------------------------------------- the generations

keep() {
  local system=$1
  nix-env -p "$PROFILE" --set "$system" &&
    "$system/bin/switch-to-configuration" boot
}

# Make the generation from before the open trial the boot default again.
fallback() {
  [ -e "$TRIAL" ] || return 0
  local previous generation
  previous=$(jq -r .previous "$TRIAL")
  generation=$(jq -r .generation "$TRIAL")
  # Noted once all of it is done: the profile alone may have been switched
  # when this was interrupted, with the boot menu still to write.
  [ "$(jq -r .back "$TRIAL")" != true ] || return 0
  nix-env -p "$PROFILE" --switch-generation "$generation"
  "$previous/bin/switch-to-configuration" boot
  jq '. + {back: true}' "$TRIAL" > "$TRIAL.new" && mv "$TRIAL.new" "$TRIAL"
  sync
  log "the boot default is generation $generation again until the trial ends"
}

same_boot() {
  local a=$1 b=$2 f
  for f in kernel initrd dtbs; do
    [ "$(readlink -f "$a/$f")" = "$(readlink -f "$b/$f")" ] || return 1
  done
  [ "$(cat "$a/kernel-params")" = "$(cat "$b/kernel-params")" ]
}

reject() {
  local system=$1 version=$2 why=$3
  mkdir -p "$STATE"
  echo "$system" >> "$BAD"
  log "rejected $version: $why"
  alert "rejected $version: $why"
  event rejected "nixos-a733 $version rejected: $why" version="$version" system="$system" reason="$why"
}

# ------------------------------------------------------------------ run

run() {
  local dir version system out
  local -a args
  dir=$(fetch_release)
  version=$(jq -r .version "$dir/release.json")

  if [ -e "$TRIAL" ]; then
    log "a trial is still open, nothing to do until it ends"
    return 0
  fi
  # On its own, so that a failure stops here: without the arguments the host
  # would be built against the release in its lock file.
  out=$(nix_args "$dir")
  mapfile -t args <<< "$out"
  if needs_kernel_build "${args[@]}"; then
    log "$version: the cache has no kernel for it yet, trying again next time"
    event skipped "nixos-a733 $version: kernel not in the cache yet" version="$version"
    return 0
  fi
  system=$(build "${args[@]}")
  try "$system" "$version"
}

# try <system> <version>: try a system that is already built, and keep it if
# it passes.
try() {
  local system version=$2 current
  system=$(readlink -f "$1")
  current=$(readlink -f /run/current-system)
  if [ -e "$TRIAL" ]; then
    log "a trial is still open, nothing to do until it ends"
    return 0
  fi
  if [ "$system" = "$current" ]; then
    log "$version: already running"
    return 0
  fi
  if [ -e "$BAD" ] && grep -qxF "$system" "$BAD"; then
    log "$version: this generation failed before, not trying it again"
    return 0
  fi

  for sv in ${A733_UPDATE_SNAPSHOTS:-}; do
    mkdir -p "$sv/.snapshots"
    btrfs subvolume snapshot -r "$sv" "$sv/.snapshots/pre-$version-$(date +%Y%m%d%H%M)"
  done

  if same_boot "$system" "$current"; then
    log "$version: same kernel, trying it in place"
    "$system/bin/switch-to-configuration" test || true
    local why
    if why=$(health); then
      keep "$system"
      event updated "nixos-a733 $version is running" version="$version" system="$system"
    else
      "$current/bin/switch-to-configuration" test || true
      reject "$system" "$version" "$why"
    fi
    return 0
  fi

  log "$version: new kernel, trying it with a restart"
  # The running system is the one to come back to.
  [ "$(readlink -f "$PROFILE")" = "$current" ] || nix-env -p "$PROFILE" --set "$current"
  local generation
  generation=$(readlink "$PROFILE")
  generation=${generation#system-}
  generation=${generation%-link}
  mkdir -p "$STATE"
  jq -n --arg system "$system" --arg version "$version" --arg previous "$current" \
    --arg generation "$generation" --arg boot "$BOOT" --arg time "$(now)" \
    '$ARGS.named' > "$TRIAL.new"
  mv "$TRIAL.new" "$TRIAL"
  sync
  if ! keep "$system"; then
    fallback
    rm -f "$TRIAL"
    die "$version: could not make it the boot default, staying on the present one"
  fi
  sync
  systemctl reboot
}

# Runs at every boot. Ends a trial: in the generation being tried, after
# the health check; anywhere else, the trial did not make it.
confirm() {
  local current
  current=$(readlink -f /run/current-system)
  [ -e "$ALERT" ] && led alert
  [ -e "$TRIAL" ] || return 0
  # Opened in this boot, before this ran: its restart is still to come.
  [ "$(jq -r .boot "$TRIAL")" != "$BOOT" ] || return 0
  local system version
  system=$(jq -r .system "$TRIAL")
  version=$(jq -r .version "$TRIAL")
  # Done early in the trial; needed here when the previous generation was
  # picked by hand in the boot menu.
  fallback
  if [ "$system" = "$current" ]; then
    local why
    if why=$(health); then
      keep "$system"
      rm -f "$TRIAL"
      event updated "nixos-a733 $version is running" version="$version" system="$system"
    else
      jq --arg why "$why" '. + {failed: $why}' "$TRIAL" > "$TRIAL.new" && mv "$TRIAL.new" "$TRIAL"
      sync
      log "health check failed: $why; restarting into the previous system"
      systemctl reboot
    fi
  else
    local why
    why=$(jq -r '.failed // "did not boot or hung"' "$TRIAL")
    rm -f "$TRIAL"
    reject "$system" "$version" "$why"
  fi
}

status() {
  if [ -e "$TRIAL" ]; then
    echo "Trial open: $(jq -r '.version + " since " + .time' "$TRIAL")"
  fi
  [ -e "$LAST" ] && echo "Last event: $(cat "$LAST")"
  if [ -e "$ALERT" ]; then
    echo "Alert (LED on until 'a733-update ack'):"
    sed 's/^/  /' "$ALERT"
  else
    echo "No alert."
  fi
  local n
  n=$(find "$OUTBOX" -name '*.json' 2> /dev/null | wc -l)
  [ "$n" -eq 0 ] || echo "Notifications waiting to be sent: $n"
}

ack() {
  rm -f "$ALERT"
  led normal
}

case ${1:-} in
  run)
    trap '[ $? -eq 0 ] || run_failed' EXIT
    run
    run_worked
    ;;
  nix-args) nix_args "${2:?usage: a733-update nix-args <release directory>}" ;;
  try) try "${2:?usage: a733-update try <system> [version]}" "${3:-by hand}" ;;
  fallback) fallback ;;
  confirm) confirm ;;
  notify) exec a733-update-notify ;;
  test-notify)
    event test "test notification from $(cat /proc/sys/kernel/hostname)"
    exec a733-update-notify
    ;;
  status | "") status ;;
  ack) ack ;;
  *) die "usage: a733-update [status|ack|run|nix-args|try|fallback|confirm|notify|test-notify]" ;;
esac
