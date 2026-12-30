# First login, after the root password: the hostname, the SSH key, the main
# user, then the host's own flake in /etc/nixos, applied once the network is
# up. Run by root's login shell (modules/welcome.nix). Each step is asked
# until it has an answer, so Ctrl-C is safe: the next root login picks up
# where this one stopped.
#
# A733_STATE_VERSION   system.stateVersion written into the new host
# A733_WELCOME_STATE   answers kept between logins (/var/lib/a733-welcome)
# A733_NIXOS_DIR       where the host flake goes (/etc/nixos)

state=${A733_WELCOME_STATE:-/var/lib/a733-welcome}
nixos=${A733_NIXOS_DIR:-/etc/nixos}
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
  echo "Name this board. Lower-case letters, digits and '-', as in 'terminus' or 'garage-pi'."
  while :; do
    read -r -p "Hostname: " name || return 1
    valid_hostname "$name" && break
    echo "That is not a valid hostname."
  done
  echo "$name" > "$state/hostname"
  # Until the host's own configuration sets it for good.
  hostnamectl --transient set-hostname "$name" 2> /dev/null || true
}

ask_key() {
  [ -s "$state/ssh-key" ] && return 0
  local line key
  echo
  echo "SSH lets you in with a key only: logging in over SSH with a password will NOT work."
  echo "Paste the public key you will log in with, on one line: on your computer it is"
  echo "the content of a file such as ~/.ssh/id_ed25519.pub."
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
  local host user key
  host=$(cat "$state/hostname")
  user=$(cat "$state/user")
  key=$(cat "$state/ssh-key")
  mkdir -p "$nixos"
  cat > "$nixos/flake.nix" << EOF
# The configuration of $host, written at its first login. Change it here, or
# keep it in a repository of your own and copy it back. The nightly
# a733-update builds it against the latest nixos-a733 release, and keeps a
# new generation only if it passes the health check.
{
  inputs = {
    nixos-a733.url = "github:f-pd/nixos-a733/main";
    # The nixpkgs of the release: the kernel then comes from its cache.
    nixpkgs.follows = "nixos-a733/nixpkgs";
  };

  outputs =
    { nixpkgs, nixos-a733, ... }:
    {
      nixosConfigurations.$host = nixpkgs.lib.nixosSystem {
        modules = [
          { nixpkgs.hostPlatform = "aarch64-linux"; }
          nixos-a733.nixosModules.default
          ./configuration.nix
        ];
      };
    };
}
EOF
  cat > "$nixos/configuration.nix" << EOF
{ ... }:
{
  networking.hostName = "$host";
  networking.networkmanager.enable = true;

  # The passwords stay on the board, as set at the first login.
  users.mutableUsers = true;
  users.users.$user = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "networkmanager"
    ];
    openssh.authorizedKeys.keys = [ "$key" ];
  };

  # Keys only, and never root.
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  hardware.a733.welcome.enable = true;
  hardware.a733.bootLog.enable = true;
  hardware.a733.update.enable = true;

  # The release this board was first installed with. Never change it.
  system.stateVersion = "${A733_STATE_VERSION:?}";
}
EOF
  echo
  echo "The configuration of $host is in $nixos."
}

apply() {
  [ -e "$nixos/flake.nix" ] && [ -s "$state/hostname" ] || return 0
  local host answer
  host=$(cat "$state/hostname")
  # Applied: /etc/hostname comes from the running configuration.
  [ "$(cat /etc/hostname 2> /dev/null)" = "$host" ] && return 0
  echo
  if ! getent ahosts github.com > /dev/null 2>&1; then
    echo "To apply it the board needs the network: 'radio on', then 'nmtui'."
    echo "Then log in as root again, or run: nixos-rebuild switch --flake $nixos#$host"
    return 0
  fi
  read -r -p "Apply it now? It downloads the release and takes a few minutes. [Y/n] " answer || return 1
  case $answer in
    [nN]*)
      echo "Later: nixos-rebuild switch --flake $nixos#$host"
      return 0
      ;;
  esac
  NIX_CONFIG='experimental-features = nix-command flakes' \
    nixos-rebuild switch --flake "$nixos#$host" ||
    echo "That did not work. Try again with: nixos-rebuild switch --flake $nixos#$host"
}

# Boards whose first login was done before these questions existed keep
# their own configuration: nothing to ask.
if has_main_user && [ ! -e "$state/hostname" ] && [ ! -e "$state/user" ]; then
  exit 0
fi

ask_hostname || exit 1
ask_key || exit 1
ask_user || exit 1
write_flake
apply
