# Trusted Firmware-A for the A733, built from source: BL31, which the SPL
# loads to the start of DRAM.
#
# Upstream TF-A, then the TF-A series of f-pd/a733-bootchain (the A733
# platform, native CPU_SUSPEND, the Cortex-A76 errata, power-off through
# the AXP318W), then our patches in ./patches/tf-a.
{
  lib,
  buildArmTrustedFirmware,
  fetchFromGitHub,
}:
let
  src = (lib.importJSON ./sources.json).tf-a;
  series = fetchFromGitHub {
    inherit (src.series)
      owner
      repo
      rev
      hash
      ;
  };
in
buildArmTrustedFirmware {
  inherit (src) platform;
  version = "a733-${builtins.substring 0 7 src.rev}";
  src = fetchFromGitHub {
    inherit (src) owner repo;
    inherit (src) rev hash;
  };
  patches =
    map (patch: "${series}/${src.series.dir}/${patch}") src.series.patches
    ++ map (patch: ./patches/tf-a + "/${patch}") src.patches;
  # Newer compilers than the tree was written for may warn: not an error here.
  extraMakeFlags = [ "E=0" ];
  extraMeta.platforms = [ "aarch64-linux" ];
  filesToInstall = [
    "build/${src.platform}/release/bl31.bin"
    "build/${src.platform}/release/bl31/bl31.elf"
  ];
}
