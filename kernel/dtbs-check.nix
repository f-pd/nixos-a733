# Checks the board's device tree against the bindings of the patched tree
# (make dtbs_check). The output is the list of warnings for our device tree;
# CI reports them and does not fail on them, since the vendored stack has
# warnings of its own that are not ours to fix.
{
  lib,
  stdenv,
  callPackage,
  bison,
  flex,
  bc,
  dtc,
  python3,
  which,
  ...
}:
let
  src = callPackage ./source.nix { };
  boardPatches = (import ../patches { inherit lib; }).board;
  dtb = "allwinner/sun60i-a733-orangepi-zero3w.dtb";

  # nixpkgs' libfdt bindings install as "libfdt" while dtschema asks for
  # "pylibfdt": the module is there, only the metadata check fails.
  dtschema = python3.pkgs.dtschema.overridePythonAttrs { dontCheckRuntimeDeps = true; };
in
stdenv.mkDerivation {
  pname = "a733-dtbs-check";
  inherit (src) version;
  inherit src;

  # The board device trees are not in the kernel source: see kernel/dtbs.nix.
  patches = map (p: p.path) boardPatches;

  nativeBuildInputs = [
    bison
    flex
    bc
    dtc
    # The bindings Makefile looks the dtschema tools up with which.
    which
    (python3.withPackages (_: [ dtschema ]))
  ];

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild
    make ARCH=arm64 defconfig
    make ARCH=arm64 -j$NIX_BUILD_CORES CHECK_DTBS=y ${dtb} 2>&1 | tee check.log
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    # Only the warnings about our device tree, not the make progress line
    # that names it.
    grep -F 'sun60i-a733-orangepi-zero3w' check.log | grep -v '^  [A-Z]* ' > $out/warnings.txt || true
    cp check.log $out/full.log
    runHook postInstall
  '';

  meta.description = "dtbs_check of the Orange Pi Zero 3W device tree";
  meta.platforms = lib.platforms.linux;
}
