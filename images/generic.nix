# Generic image: boots to a root login on the serial console. The first login
# sets the root password and creates the main user (modules/welcome.nix); SSH
# starts after that. The first login then switches the board to a configuration
# of its own, modules/welcome-host: what is turned on here belongs there too,
# and checks.first-login-host compares the two.
{ lib, ... }:
{
  networking.hostName = "nixos-a733";

  # nmtui to join a Wi-Fi network once "radio on" has loaded the driver.
  networking.networkmanager.enable = true;

  # The same measurements on every image, Debian included, plus the NPU and
  # GPU ones of the mainline kernel: modules/bench.nix.
  hardware.a733.bench.enable = true;

  # Empty root password, usable only where getty runs: the local consoles.
  # The welcome module makes the first login replace it, and holds SSH back
  # until then.
  users.mutableUsers = true;
  users.users.root.initialHashedPassword = "";
  hardware.a733.welcome.enable = true;

  services.openssh.enable = true;

  # Tells the first login that the board does not run a configuration of its
  # own yet (modules/welcome-provision.sh).
  environment.etc."a733-generic".text = "";

  # The name given at the first login, until the board runs a configuration
  # that sets it: activation puts the image's own back at every boot, and
  # systemd-hostnamed would read it from /etc/static.
  systemd.services.a733-hostname = {
    description = "Use the hostname chosen at the first login";
    wantedBy = [ "multi-user.target" ];
    before = [
      "NetworkManager.service"
      "systemd-hostnamed.service"
      "systemd-user-sessions.service"
    ];
    unitConfig.ConditionPathExists = "/var/lib/a733-welcome/hostname";
    serviceConfig.Type = "oneshot";
    script = ''
      rm -f /etc/hostname
      cp /var/lib/a733-welcome/hostname /etc/hostname
      cat /etc/hostname > /proc/sys/kernel/hostname
    '';
  };
  systemd.services.systemd-hostnamed.environment.SYSTEMD_ETC_HOSTNAME = lib.mkForce "/etc/hostname";

  documentation.enable = false;

  # Boot logs on the FAT partition: the image is often tried without a serial
  # adapter, and this is then the only way to see how far it got.
  hardware.a733.bootLog.enable = true;

  system.stateVersion = lib.trivial.release;
}
