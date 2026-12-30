# Device trees of the boards, built from the kernel source plus the board
# layer of patches/ (patches/README.md). Kept out of the kernel derivation:
# a change to a board's device tree rebuilds this, not the kernel.
#
# src is the source of the kernel that boots with these trees (by default
# the one of kernel/), so includes and bindings always match that kernel.
{
  lib,
  stdenv,
  callPackage,
  bison,
  flex,
  bc,
  dtc,
  src ? callPackage ./source.nix { },
}:
let
  patches = import ../patches { inherit lib; };
  # The second tree has DisplayPort on the USB-C data port in place of HDMI
  # (hardware.a733.display).
  dtbs = [
    "allwinner/sun60i-a733-orangepi-zero3w.dtb"
    "allwinner/sun60i-a733-orangepi-zero3w-usb-c-dp.dtb"
  ];
in
stdenv.mkDerivation {
  pname = "a733-dtbs";
  version = src.version or "0";
  inherit src;

  patches = map (p: p.path) patches.board;

  nativeBuildInputs = [
    bison
    flex
    bc
    dtc
  ];

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild
    make ARCH=arm64 defconfig
    # One target per make: given together, the tree with the DisplayPort
    # overlay and the base tree it is built from race on the base tree.
    ${lib.concatMapStrings (d: ''
      make ARCH=arm64 -j$NIX_BUILD_CORES ${d}
    '') dtbs}
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    ${lib.concatMapStrings (d: ''
      install -Dm444 arch/arm64/boot/dts/${d} $out/${d}
      # The card detect pin does not work reliably: without polling the
      # kernel can find the slot empty, and the root never comes up.
      fdtget $out/${d} "$(fdtget $out/${d} /aliases mmc0)" broken-cd > /dev/null || {
        echo "${d}: the microSD slot is not polled (broken-cd)" >&2
        exit 1
      }
    '') dtbs}
    runHook postInstall
  '';

  dontFixup = true;

  meta = {
    description = "Device trees of the A733 boards";
    platforms = lib.platforms.linux;
  };
}
