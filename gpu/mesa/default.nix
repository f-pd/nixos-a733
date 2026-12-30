# Mesa with its own later commits for the A733's NPU (Vivante 0x9000, revision
# 0x9202, customer 0x1000003b). Without them Mesa does not find the core in
# its hardware database, takes it for a graphics GPU without an NN engine,
# and so OpenGL lands on it and Teflon crashes on a missing ML device.
{ lib, mesa }:
mesa.overrideAttrs (old: {
  patches =
    (old.patches or [ ])
    # shortcut: assumes that 27.0, branched after them, has all three; check
    # when nixpkgs moves to it.
    ++ lib.optionals (lib.versionOlder mesa.version "27") [
      # https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/46507
      ./0001-etnaviv-hwdb-add-the-allwinner-variants.patch
      # https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/46508
      ./0002-etnaviv-hwdb-clear-core-gpu-for-compute-only.patch
      # https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/46509
      ./0003-etnaviv-ml-encode-ieee-754-post-shift.patch
    ];
})
