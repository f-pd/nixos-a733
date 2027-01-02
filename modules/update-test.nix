# The trial of a new generation on a VM that starts from its own disk and
# boot menu: one that works is kept, one that fails its health check and one
# that hangs give way to the generation before them, on their own.
{ pkgs }:
let
  inherit (pkgs) lib;
  trial = "/var/lib/a733-update/trial";
  # A release as a733-update downloads it, with two small flakes as sources.
  release = pkgs.runCommand "a733-update-release" { } ''
    mkdir -p $out source
    echo '{ outputs = _: { }; }' > source/flake.nix
    tar -czf $out/nixpkgs.tar.gz source
    echo '{"nodes":{"nixpkgs":{"locked":{"rev":"2222222222222222222222222222222222222222","lastModified":1700000000}},"root":{"inputs":{"nixpkgs":"nixpkgs"}}},"root":"root","version":7}' > source/flake.lock
    tar -czf $out/nixos-a733.tar.gz source
    echo '{"version":"test","rev":"1111111111111111111111111111111111111111"}' > $out/release.json
  '';
in
pkgs.testers.runNixOSTest {
  name = "a733-update";

  requiredFeatures.kvm = false;
  globalTimeout = 3600;

  nodes.machine =
    { config, ... }:
    {
      imports = [ ./update.nix ];
      virtualisation.useBootLoader = true;
      virtualisation.useEFIBoot = true;
      virtualisation.memorySize = 1536;
      virtualisation.cores = 2;
      boot.loader.systemd-boot.enable = true;
      boot.loader.timeout = 0;

      hardware.a733.update = {
        enable = true;
        flake = "/etc/nixos";
        dates = "2099-01-01";
        led.path = null;
        health = {
          timeout = 20;
          defaultRoute = false;
          resolve = [ ];
          units = [ "probe.service" ];
        };
      };
      # On the disk of the machine, which does not see the store outside.
      environment.etc.test-release.source = release;

      systemd.services.probe = {
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = lib.mkDefault "${pkgs.coreutils}/bin/true";
        };
      };

      # Other kernel parameters count as another kernel: a restart.
      specialisation = {
        good.configuration.boot.kernelParams = [ "a733.test=good" ];
        bad.configuration = {
          boot.kernelParams = [ "a733.test=bad" ];
          systemd.services.probe.serviceConfig.ExecStart = "${pkgs.coreutils}/bin/false";
        };
        # Never gets to the health check; the test pulls the plug.
        hang.configuration = {
          boot.kernelParams = [ "a733.test=hang" ];
          systemd.services.a733-update-confirm.serviceConfig.ExecStart =
            lib.mkForce "${pkgs.coreutils}/bin/sleep infinity";
        };
      };
    };

  testScript = ''
    def target(path):
        return machine.succeed(f"readlink -f {path}").strip()

    def running():
        return target("/run/current-system")

    def default():
        return target("/nix/var/nix/profiles/system")

    # Waits for the shell of the next start.
    def next_start():
        machine.connected = False
        machine.connect()

    # Starts a trial and returns in the generation on trial.
    def start_trial(name):
        system = target(f"{base}/specialisation/{name}")
        machine.succeed(f"systemd-run --on-active=2 a733-update try {system} {name}")
        next_start()
        assert running() == system, f"{name} did not start"
        machine.succeed(f"grep a733.test={name} /proc/cmdline")
        return system

    machine.start(allow_reboot=True)
    machine.wait_for_unit("multi-user.target", timeout=1200)
    base = running()
    assert default() == base

    with subtest("the sources of a release are read from its archives"):
        machine.succeed("mkdir -p /var/lib/a733-update/src && cp -rL /etc/test-release /var/lib/a733-update/src/test")
        args = machine.succeed("a733-update nix-args /var/lib/a733-update/src/test").split("\n")
        assert args[3].startswith("path:/nix/store/") and "rev=1111" in args[3], args
        assert "rev=2222" in args[6] and "lastModified=1700000000" in args[6], args
        for url in (args[3], args[6]):
            machine.succeed(
                f"nix --extra-experimental-features 'nix-command flakes' --option flake-registry \"\" flake prefetch '{url}' >&2"
            )

    with subtest("a run that stops on an error raises the alert, once"):
        for _ in range(2):
            machine.fail("systemctl start a733-update.service")
        machine.succeed("test $(grep -c 'update failed' /var/lib/a733-update/alert) = 1")
        machine.succeed("grep '^failed: a733-update failed' /var/lib/a733-update/last")
        machine.succeed("a733-update ack")

    with subtest("a generation that works is kept"):
        good = start_trial("good")
        machine.wait_until_fails("test -e ${trial}", timeout=300)
        assert default() == good
        machine.fail("test -e /var/lib/a733-update/alert")
        # Not at once: the shell has to answer before it goes down.
        machine.succeed("systemd-run --on-active=2 systemctl reboot")
        next_start()
        assert running() == good

    with subtest("one that fails its health check goes back"):
        bad = start_trial("bad")
        next_start()
        assert running() == good
        assert default() == good
        machine.wait_until_fails("test -e ${trial}", timeout=300)
        machine.succeed(f"grep -xF {bad} /var/lib/a733-update/bad")
        machine.succeed("grep 'rejected bad: probe.service' /var/lib/a733-update/alert")
        # Not tried again.
        machine.succeed(f"a733-update try {bad} bad 2>&1 | grep 'failed before'")

    with subtest("one that hangs goes back"):
        hang = start_trial("hang")
        machine.wait_for_unit("a733-update-fallback.service")
        assert default() == good
        machine.crash()
        machine.start(allow_reboot=True)
        machine.wait_for_unit("multi-user.target", timeout=1200)
        assert running() == good
        machine.wait_until_fails("test -e ${trial}", timeout=300)
        machine.succeed(f"grep -xF {hang} /var/lib/a733-update/bad")
  '';
}
