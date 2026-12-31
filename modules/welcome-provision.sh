# First login, after the root password: the hostname, the SSH key, the main
# user, then the host's own flake in /etc/nixos, the network, and the switch
# to that flake. Run by root's login shell and by a733-setup
# (modules/welcome.nix). Each step is asked until it has an answer, so Ctrl-C
# is safe: the next run picks up where this one stopped.
#
# A733_HOST_TEMPLATE   the host flake to fill in (modules/welcome-host)
# A733_VENDOR          "true" on the vendor image
# A733_STATE_VERSION   system.stateVersion written into the new host
# A733_WELCOME_STATE   answers kept between logins (/var/lib/a733-welcome)
# A733_NIXOS_DIR       where the host flake goes (/etc/nixos)
# A733_ONLINE_URL      what must answer for the internet to be there

state=${A733_WELCOME_STATE:-/var/lib/a733-welcome}
nixos=${A733_NIXOS_DIR:-/etc/nixos}
url=${A733_ONLINE_URL:-https://cache.nixos.org/nix-cache-info}
mkdir -p "$state"

# A key as ssh-keygen prints it: type, base64, an optional comment. The
# comment goes into a Nix string, so only plain characters are kept.
key_re='^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh\.com|sk-ecdsa-sha2-nistp256@openssh\.com) [A-Za-z0-9+/]+=*( [A-Za-z0-9@._+-]+)?$'

valid_hostname() {
  [[ $1 =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]
}

valid_user() {
  [[ $1 =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] && [ "$1" != root ]
}

# The key in its plain form, or nothing when it is not a public key.
clean_key() {
  local type blob comment
  read -r type blob comment <<< "$1"
  comment=${comment%%[!A-Za-z0-9@._+-]*}
  local key="$type $blob${comment:+ $comment}"
  [[ $key =~ $key_re ]] || return 1
  ssh-keygen -l -f /dev/stdin <<< "$key" > /dev/null 2>&1 || return 1
  echo "$key"
}

ask_hostname() {
  [ -s "$state/hostname" ] && return 0
  local name
  echo
  echo "Name this board. Lower-case letters, digits and '-', as in 'my-board' or 'garage-pi'."
  while :; do
    read -r -p "Hostname: " name || return 1
    valid_hostname "$name" && break
    echo "That is not a valid hostname."
  done
  echo "$name" > "$state/hostname"
  live_hostname
}

# The running name. Not hostnamectl, which leaves it alone while /etc/hostname
# has another; a switch does not change it before the next boot either.
# systemd-hostnamed goes back to /etc/hostname whenever it starts, so that one
# too, until the switch puts the configured one there. a733-hostname
# (images/generic.nix) does the same after a reboot halfway through.
live_hostname() {
  if ! applied; then
    rm -f /etc/hostname
    cp "$state/hostname" /etc/hostname
  fi
  cat "$state/hostname" > /proc/sys/kernel/hostname
}

ask_key() {
  [ -s "$state/ssh-key" ] && return 0
  local line key
  echo
  echo "SSH lets you in with a key only: logging in over SSH with a password will NOT work."
  echo "Paste the public key you will log in with, on one line: on your computer it is"
  echo "the content of a file such as ~/.ssh/id_ed25519.pub. No such file? Create it"
  echo "there with: ssh-keygen -t ed25519"
  while :; do
    read -r -p "Public key: " line || return 1
    key=$(clean_key "$line") && break
    echo "That is not an SSH public key."
  done
  echo "$key" > "$state/ssh-key"
}

# A user of our own with a password set: the first login is done.
has_main_user() {
  awk -F: '
    NR == FNR { if ($2 ~ /^\$/) set[$1]; next }
    $3 >= 1000 && $3 < 30000 && ($1 in set) { found = 1 }
    END { exit !found }
  ' /etc/shadow /etc/passwd
}

ask_user() {
  local name home
  if ! has_main_user; then
    echo
    echo "Create your main user. Its password is for sudo and the local consoles, not for SSH."
    while :; do
      read -r -p "User name: " name || return 1
      if ! valid_user "$name"; then
        echo "Lower-case letters, digits, '-' and '_', starting with a letter."
        continue
      fi
      id -u "$name" > /dev/null 2>&1 || useradd -m -G wheel "$name" || continue
      passwd "$name" && break
    done
    echo "$name" > "$state/user"
  fi
  [ -s "$state/user" ] || return 0
  name=$(cat "$state/user")
  home=$(getent passwd "$name" | cut -d: -f6)
  if [ -n "$home" ] && [ ! -s "$home/.ssh/authorized_keys" ]; then
    install -d -m 700 -o "$name" -g users "$home/.ssh"
    install -m 600 -o "$name" -g users "$state/ssh-key" "$home/.ssh/authorized_keys"
  fi
  systemctl start sshd.service 2> /dev/null || true
}

write_flake() {
  [ -e "$nixos/flake.nix" ] && return 0
  [ -s "$state/hostname" ] && [ -s "$state/user" ] && [ -s "$state/ssh-key" ] || return 0
  local host user key file text update="  hardware.a733.update.enable = true;"
  host=$(cat "$state/hostname")
  user=$(cat "$state/user")
  key=$(cat "$state/ssh-key")
  mkdir -p "$nixos"
  for file in flake.nix configuration.nix; do
    text=$(cat "$A733_HOST_TEMPLATE/$file")
    text=${text//@host@/"$host"}
    text=${text//@user@/"$user"}
    text=${text//@key@/"$key"}
    # The vendor image goes on with the manufacturer's kernel and drivers.
    [ "$A733_VENDOR" != true ] ||
      text=${text/"$update"/"$update"$'\n'"  hardware.a733.vendor.enable = true;"}
    text=${text//@stateVersion@/"$A733_STATE_VERSION"}
    printf '%s\n' "$text" > "$nixos/$file.new"
  done
  # flake.nix last: it is what says that the configuration is there.
  mv "$nixos/configuration.nix.new" "$nixos/configuration.nix"
  mv "$nixos/flake.nix.new" "$nixos/flake.nix"
  echo
  echo "The configuration of $host is in $nixos."
}

# The generic image carries this file, a configuration of the board's own
# does not.
applied() {
  [ ! -e /etc/a733-generic ]
}

# The internet, over TLS: with the clock still wrong (the board has no
# battery for it) this fails until the time is set from the network.
online() {
  curl -fsS -m 10 -o /dev/null "$url" 2> /dev/null
}

wait_online() {
  online && return 0
  # Just after a boot a network joined before is still on its way.
  [ -n "$(ip route show default)" ] || [ -e /var/lib/a733-radio/on ] || return 1
  echo "Checking the connection..."
  for _ in $(seq 15); do
    sleep 2
    online && return 0
  done
  [ -z "$(ip route show default)" ] || echo "There is a network, but no internet through it."
  return 1
}

wifi_device() {
  nmcli -g DEVICE,TYPE device 2> /dev/null | sed -n 's/:wifi$//p' | head -n 1
}

join_wifi() {
  local dev answer ssid pass i
  local -a nets hidden
  if [ -z "$(wifi_device)" ]; then
    # Asks whether the antenna is connected before it transmits.
    radio on || return 1
    for _ in $(seq 30); do
      [ -n "$(wifi_device)" ] && break
      sleep 1
    done
  fi
  dev=$(wifi_device)
  if [ -z "$dev" ]; then
    echo "The Wi-Fi adapter did not come up."
    return 1
  fi
  echo "Looking for Wi-Fi networks..."
  for _ in $(seq 5); do
    mapfile -t nets < <(
      nmcli -e no -g SSID device wifi list ifname "$dev" --rescan yes 2> /dev/null |
        sed 's/[[:cntrl:]]//g' | awk 'NF && !seen[$0]++' | head -n 20
    )
    [ "${#nets[@]}" -gt 0 ] && break
    sleep 2
  done
  for i in "${!nets[@]}"; do
    printf '  %2d. %s\n' "$((i + 1))" "${nets[i]}"
  done
  read -r -p "Number of your network, or the name of a hidden one (Enter: look again): " answer || exit 1
  [ -n "$answer" ] || return 1
  if [[ $answer =~ ^[0-9]{1,2}$ ]] && ((10#$answer >= 1 && 10#$answer <= ${#nets[@]})); then
    ssid=${nets[10#$answer - 1]}
  else
    ssid=$answer
    hidden=(hidden yes)
  fi
  # Not left to nmcli --ask: after a wrong password it asks again with that one
  # already typed in. On its command line only root and the main user could see
  # it, and nobody else has an account yet.
  read -r -s -p "Password of $ssid (not shown; Enter if it has none): " pass || exit 1
  echo
  echo "Joining $ssid..."
  nmcli --wait 60 device wifi connect "$ssid" ifname "$dev" \
    ${pass:+password "$pass"} "${hidden[@]}" && return 0
  # Not to be tried again with a wrong password.
  nmcli connection delete id "$ssid" > /dev/null 2>&1
  echo "Could not join $ssid."
  return 1
}

ask_network() {
  local answer
  wait_online && return 0
  echo
  echo "The board needs the internet to finish: Wi-Fi, or a USB Ethernet adapter."
  while :; do
    if command -v radio > /dev/null; then
      read -r -p "Press Enter to join a Wi-Fi network, or plug in a cable and type 'c': " answer || return 1
      case $answer in
        [cC]*) ;;
        *) join_wifi || continue ;;
      esac
    else
      read -r -p "Plug in a cable, then press Enter: " answer || return 1
    fi
    # An address can take a few seconds to come.
    sleep 3
    if wait_online; then
      echo "Connected."
      return 0
    fi
    echo "Not connected yet."
  done
}

apply() {
  [ -e "$nixos/flake.nix" ] && [ -s "$state/hostname" ] || return 0
  applied && return 0
  local host answer
  host=$(cat "$state/hostname")
  while :; do
    ask_network || return 1
    echo
    echo "Setting up $host: the board now downloads the latest release and switches to"
    echo "it. This takes several minutes. Leave it on."
    # A unit that fails to start makes it fail too, with the switch done.
    NIX_CONFIG='experimental-features = nix-command flakes' \
      nixos-rebuild switch --flake "$nixos#$host" || applied && break
    echo
    echo "That did not work. What was downloaded is kept."
    read -r -p "Press Enter to try again (Ctrl-C to stop): " answer || return 1
  done
  live_hostname
  echo
  echo "DONE. $host is set up, and updates itself every night."
  echo "From your computer: ssh $(cat "$state/user" 2> /dev/null)@$(ip -4 -o addr show scope global | awk '{ sub(/\/.*/, "", $4); print $4; exit }')"
}

# However this ends, say so when the board is not set up.
finish() {
  applied && return
  echo
  echo "NOT DONE YET: this board still runs the generic image, without updates."
  echo "To go on from here: a733-setup"
}

# Boards whose first login was done before these questions existed keep
# their own configuration: nothing to ask.
if has_main_user && [ ! -e "$state/hostname" ] && [ ! -e "$state/user" ]; then
  exit 0
fi

trap finish EXIT
trap 'exit 130' INT
ask_hostname || exit 1
ask_key || exit 1
ask_user || exit 1
write_flake || exit 1
apply
