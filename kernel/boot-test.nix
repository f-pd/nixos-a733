# Boots NixOS on the patched kernel in QEMU (arm64 "virt" machine) up to
# multi-user. QEMU cannot emulate the A733, so this proves the parts the board
# shares with any arm64 machine: the kernel starts, the initrd mounts the
# root, systemd comes up, modules of the running kernel load. A patch that
# breaks common code fails here before it can reach a release.
#
# Runs without KVM (GitHub's arm64 runners have none): QEMU falls back to TCG.
{
  pkgs,
  kernel,
}:
pkgs.testers.runNixOSTest {
  name = "a733-kernel-boot";

  # No KVM on the CI runners: run emulated.
  requiredFeatures.kvm = false;
  globalTimeout = 3600;

  nodes.machine = {
    boot.kernelPackages = pkgs.linuxPackagesFor kernel;
    virtualisation.memorySize = 2048;
    virtualisation.cores = 2;
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target", timeout=2400)
    machine.succeed("uname -r | grep -F '${kernel.modDirVersion}'")
    # A module of the running kernel loads: the module tree matches.
    machine.succeed("modprobe loop")
  '';
}
