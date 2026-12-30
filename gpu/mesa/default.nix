# Mesa for the A733's NPU (Vivante VIP9000, 0x9000 revision 0x9202, customer
# 0x1000003b), which release 26.3 does not support.
#
# - Its own later commits: without them Mesa does not find the core in its
#   hardware database, takes it for a graphics GPU without an NN engine, and
#   so OpenGL lands on it and Teflon crashes on a missing ML device.
# - npu/: what this core does differently from the i.MX8M Plus one that Mesa
#   was written for. Without it convolutions hang or give a wrong result.
#   From https://github.com/nicolaudosbrinquedos/linux-a733/tree/main/mesa/npu
#   at 661bb94, rebased on 26.3.3; 0001 to 0005 and 0013 are Mesa's merge
#   requests 46509, 46510 and 46899.
{ lib, mesa }:
mesa.overrideAttrs (old: {
  patches =
    (old.patches or [ ])
    # shortcut: assumes that 27.0, branched after them, has both; check
    # when nixpkgs moves to it.
    ++ lib.optionals (lib.versionOlder mesa.version "27") [
      # https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/46507
      ./0001-etnaviv-hwdb-add-the-allwinner-variants.patch
      # https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/46508
      ./0002-etnaviv-hwdb-clear-core-gpu-for-compute-only.patch
    ]
    # Not tied to a version: a Mesa that they do not fit has to stop the
    # build, not lose the NPU in silence.
    ++ lib.filesystem.listFilesRecursive ./npu;
})
