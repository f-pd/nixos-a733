# The whole first login in a VM, typed on the console like someone who has
# never seen the project: root password, icons, hostname, key, user, a Wi-Fi
# network joined with a wrong password first, a switch that fails once, one
# that works. The radios are simulated (mac80211_hwsim) and nixos-rebuild is a
# stand-in, as the VM has no internet; what it would switch to is built by
# checks.first-login-host.
{ pkgs }:
let
  inherit (pkgs) lib;

  # The access point: the second radio, in a network namespace of its own, so
  # that the board reaches it over the air only.
  accessPoint = pkgs.writeShellApplication {
    name = "test-access-point";
    runtimeInputs = with pkgs; [
      iproute2
      iw
      hostapd
      dnsmasq
      python3
    ];
    text = ''
      ip netns add ap
      iw phy "$(cat /sys/class/net/wlan1/phy80211/name)" set netns name ap
      ip -n ap link set lo up
      ip -n ap addr add 10.9.0.1/24 dev wlan1
      ip netns exec ap hostapd -B ${pkgs.writeText "hostapd.conf" ''
        interface=wlan1
        driver=nl80211
        ssid=Casa mia
        hw_mode=g
        channel=1
        wpa=2
        wpa_key_mgmt=WPA-PSK
        rsn_pairwise=CCMP
        wpa_passphrase=correct horse
      ''}
      ip netns exec ap dnsmasq --interface=wlan1 --bind-interfaces \
        --dhcp-range=10.9.0.10,10.9.0.50,1h --dhcp-leasefile=/run/ap.leases
      cd ${pkgs.writeTextDir "nix-cache-info" "ok"}
      exec ip netns exec ap python3 -m http.server 80
    '';
  };

  rebuild = lib.hiPrio (
    pkgs.writeShellScriptBin "nixos-rebuild" ''
      echo "$@" >> /root/rebuild
      [ "$(wc -l < /root/rebuild)" -gt 1 ] || exit 1
      rm /etc/a733-generic
      # A switch leaves the running name as it was.
      rm /etc/hostname
      echo garage-pi > /etc/hostname
      echo nixos-a733 > /proc/sys/kernel/hostname
    ''
  );
in
pkgs.testers.runNixOSTest {
  name = "a733-first-login";

  # No KVM on the CI runners: run emulated.
  requiredFeatures.kvm = false;
  globalTimeout = 3600;

  nodes.machine =
    { config, ... }:
    {
      imports = [
        ./welcome.nix
        ./radio.nix
        ../images/generic.nix
        # Options of modules this VM does without.
        {
          options.hardware.a733 = {
            bench.enable = lib.mkEnableOption "";
            bootLog.enable = lib.mkEnableOption "";
          };
        }
      ];
      virtualisation.memorySize = 2048;
      virtualisation.cores = 2;
      hardware.a733.welcome.animation = false;
      hardware.a733.radio.load = [ "mac80211_hwsim" ];
      hardware.a733.radio.services = [ "test-access-point" ];
      systemd.services.test-access-point.serviceConfig.ExecStart = lib.getExe accessPoint;
      # No way out but Wi-Fi.
      virtualisation.vlans = [ ];
      networking.useDHCP = lib.mkForce false;
      # NetworkManager loads its Wi-Fi plugin only when root owns it, which a
      # shared store of a single-user Nix does not give.
      virtualisation.useNixStoreImage = true;
      # VMs have the supplicant forced off, and NetworkManager needs it.
      networking.wireless.enable = lib.mkOverride 0 true;
      # NetworkManager leaves simulated radios alone unless told otherwise.
      services.udev.extraRules = ''
        SUBSYSTEM=="net", KERNEL=="wlan*", ENV{NM_UNMANAGED}="0"
      '';
      networking.networkmanager.unmanaged = [ "type:ethernet" ];
      environment.variables.A733_ONLINE_URL = "http://10.9.0.1/nix-cache-info";
      security.sudo.extraConfig = ''Defaults env_keep += "A733_ONLINE_URL"'';
      environment.systemPackages = [ rebuild ];
      # The test framework sets a root password of its own.
      users.users.root.hashedPasswordFile = lib.mkForce null;
    };

  testScript = ''
    import re
    import time

    key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl me@laptop"

    # Waits for a text on the console; "$" is where the cursor waits, so an
    # older prompt further up does not count.
    def see(text, timeout=180):
        end = time.monotonic() + timeout
        while True:
            lines = [line.rstrip() for line in machine.get_tty_text("1").splitlines()]
            shown = "\n".join(lines).rstrip()
            if re.search(text, shown):
                return
            assert time.monotonic() < end, f"no {text!r} on the console:\n{shown}"
            time.sleep(1)

    def answer(prompt, text):
        see(prompt)
        machine.send_chars(text + "\n")

    machine.wait_for_unit("multi-user.target", timeout=2400)
    machine.fail("systemctl is-active sshd.service")

    answer("login:$", "root")
    answer("New password:$", "correct-battery-1")
    answer("Retype new password:$", "correct-battery-1")
    answer(r"three icons above.*\?.*N\]$", "n")
    answer("Hostname:$", "Not Valid")
    see("not a valid hostname")
    answer("Hostname:$", "garage-pi")
    answer("Public key:$", "hello")
    see("not an SSH public key")
    answer("Public key:$", key)
    answer("User name:$", "ada")
    answer("New password:$", "correct-battery-2")
    answer("Retype new password:$", "correct-battery-2")

    # Radio off until the antenna is confirmed; a no leaves it off.
    answer("type 'c':$", "")
    machine.fail("test -e /sys/module/mac80211_hwsim")
    answer("turn the radio on:$", "no")
    see("Radio left off")
    machine.fail("test -e /sys/module/mac80211_hwsim")
    machine.send_chars("\n")
    answer("turn the radio on:$", "yes")

    # A wrong Wi-Fi password, then the right one.
    try:
        see("1. Casa mia")
    except AssertionError:
        print(machine.execute("nmcli device; nmcli device wifi list; systemctl status NetworkManager wpa_supplicant -n 30 --no-pager; iw dev; udevadm info /sys/class/net/wlan0")[1])
        raise
    answer("look again.:$", "1")
    answer(r"has none\):$", "wrong password")
    see("Could not join Casa mia")
    machine.send_chars("\n")
    see("Looking for Wi-Fi networks[^$]*look again.:$")
    machine.send_chars("1\n")
    answer(r"has none\):$", "correct horse")

    # The first switch fails: it says so and offers to try again.
    see("That did not work")
    machine.succeed("grep -qx 'switch --flake /etc/nixos#garage-pi' /root/rebuild")

    # Stopped here, the board says that it is not done, now and at the next
    # login, and a733-setup goes on without asking anything again.
    machine.send_key("ctrl-c")
    see("NOT DONE YET")
    see("a733-setup")
    machine.succeed("a733-info --issue | grep 'NOT DONE YET'")

    # A reboot halfway through: same name, same network, nothing asked again.
    machine.shutdown()
    machine.start()
    machine.wait_for_unit("multi-user.target", timeout=2400)
    machine.succeed("systemctl restart systemd-hostnamed.service")
    assert machine.succeed("cat /proc/sys/kernel/hostname").strip() == "garage-pi"
    answer("garage-pi login:$", "ada")
    answer("Password:$", "correct-battery-2")
    see("NOT DONE YET")
    machine.send_chars("clear; a733-setup\n")
    answer("password for ada:$", "correct-battery-2")
    see("DONE. garage-pi is set up")
    machine.succeed("test $(wc -l < /root/rebuild) = 2")

    assert machine.succeed("cat /proc/sys/kernel/hostname").strip() == "garage-pi"
    machine.fail("a733-info | grep 'the configuration says'")
    machine.succeed("echo other > /proc/sys/kernel/hostname; a733-info | grep 'the configuration says garage-pi'")

    # What it wrote: valid Nix, with the answers in it.
    config = machine.succeed("cat /etc/nixos/configuration.nix /etc/nixos/flake.nix")
    assert "@" not in re.sub(r"me@laptop", "", config), config
    for text in ["garage-pi", '"ada"', key, "hardware.a733.bench.enable = true;"]:
        assert text in config, text
    machine.succeed("nix-instantiate --store dummy:// --parse /etc/nixos/configuration.nix /etc/nixos/flake.nix")
    machine.succeed("systemctl is-active sshd.service", "grep -q me@laptop /home/ada/.ssh/authorized_keys")
    machine.fail("a733-info --issue | grep 'NOT DONE YET'")

    # Over SSH, with no login prompt to show it, the whole screen comes after
    # the login, a slogan last.
    machine.succeed(
        "ssh-keygen -q -t ed25519 -N ''' -f /root/key",
        "cat /root/key.pub >> /home/ada/.ssh/authorized_keys",
    )
    screen = machine.succeed(
        "echo exit | ssh -tt -i /root/key -o StrictHostKeyChecking=no ada@localhost"
    )
    for text in ["Hardware", "Software", "Network", "Services"]:
        assert text in screen, screen
    slogans = machine.succeed("cat $(sed -n 's/^SLOGANS=//p' $(command -v a733-info))").splitlines()
    lines = [re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]", "", line).strip() for line in screen.splitlines()]
    assert set(lines) & set(slogans), screen
  '';
}
