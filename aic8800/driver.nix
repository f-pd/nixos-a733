# aic8800_bsp and aic8800_fdrv, the AIC8800D80 SDIO driver AIC Semiconductor
# submitted to linux-wireless, built out of tree against the board kernel.
# patches/ makes it build on Linux 7.4, loads the Bluetooth firmware and
# takes the firmware from the linux-firmware layout (firmware.nix).
{
  lib,
  stdenv,
  fetchgit,
  kernel,
  kernelModuleMakeFlags,
}:
let
  src = (lib.importJSON ./sources.json).driver;
  tree = fetchgit {
    url = "https://github.com/${src.owner}/${src.repo}.git";
    inherit (src) rev hash;
    sparseCheckout = [ src.path ];
  };
in
stdenv.mkDerivation {
  pname = "aic8800";
  version = "${
    lib.toLower (lib.replaceStrings [ " " ] [ "-" ] src.series)
  }-${builtins.substring 0 7 src.rev}";

  src = tree;

  # fetchgit names the tree after the repository, not "source".
  sourceRoot = "${tree.name}/${src.path}";

  patches = [
    ./patches/0001-wifi-aic-build-against-Linux-7.3.patch
    ./patches/0002-wifi-aic-load-the-AIC8800D80-Bluetooth-firmware.patch
    ./patches/0003-wifi-aic-take-the-firmware-from-the-linux-firmware-l.patch
    ./patches/0004-wifi-aic-wait-for-the-AIC8800D80-Bluetooth-core-to-p.patch
    ./patches/0005-wifi-aic-ignore-the-scan-confirmation-of-an-aborted-.patch
    ./patches/0006-wifi-aic-hold-the-receive-thread-until-it-is-stopped.patch
    ./patches/0007-wifi-aic-build-against-Linux-7.4.patch
  ];

  hardeningDisable = [ "pic" ];

  nativeBuildInputs = kernel.moduleBuildDependencies;

  # The Kconfig of the series, set by hand: SDIO, both modules, the BSP
  # keeps the SDIO function for the WLAN driver.
  makeFlags = kernelModuleMakeFlags ++ [
    "-C"
    "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
    "M=$(PWD)"
    "CONFIG_AIC8800_SDIO_SUPPORT=y"
    "CONFIG_AIC8800_BSP_SUPPORT=m"
    "CONFIG_AIC8800_WLAN_SUPPORT=m"
    "CONFIG_AIC8800_SDIO_PWRCTRL=y"
    "CONFIG_AIC8800_FDRV_NO_REG_SDIO=y"
    "INSTALL_MOD_PATH=$(out)"
    "INSTALL_MOD_STRIP=1"
  ];

  buildFlags = [ "modules" ];
  installTargets = [ "modules_install" ];

  # modules_install signs the modules: a later strip would break that.
  dontStrip = true;

  enableParallelBuilding = true;

  meta = {
    description = "AIC8800D80 SDIO Wi-Fi driver (linux-wireless RFC), with Bluetooth firmware loading";
    homepage = "https://github.com/${src.owner}/${src.repo}/tree/${src.rev}/${src.path}";
    license = lib.licenses.gpl2Only;
    platforms = [ "aarch64-linux" ];
  };
}
