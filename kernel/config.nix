# Kernel options on top of the arm64 defconfig and the NixOS common config.
# Only options that exist in mainline go here: options introduced by the A733
# patches belong next to them, gated on the patch being applied.
{ lib }:
with lib.kernel;
{
  ARCH_SUNXI = yes;

  # Serial console on UART0 (ttyS0, 115200 baud)
  SERIAL_8250 = yes;
  SERIAL_8250_CONSOLE = yes;
  SERIAL_8250_DW = yes;

  # SD card and root filesystem
  MMC = yes;
  MMC_SUNXI = yes;
  BTRFS_FS = yes;

  # From here on: options of the base patches (patches/base), which always
  # apply. Needed before any module can load: clocks, pins, the PMIC and its
  # regulators, the RTC, the power domains, PCIe.
  SUN60I_A733_CCU = yes;
  SUN60I_A733_R_CCU = yes;
  SUN60I_A733_CPU_CCU = yes;
  SUN60I_A733_SERDES_CCU = yes;
  PINCTRL_SUN60I_A733 = yes;
  PINCTRL_SUN55I_A523_R = yes;
  MFD_AXP20X_I2C = yes;
  REGULATOR_AXP20X = yes;
  RTC_DRV_SUN6I = yes;
  SUN55I_PCK600 = yes;
  NVMEM_SUNXI_SID = yes;
  PCIE_SUN60I_A733 = yes;

  # The rest of the board, as modules: USB 2 and 3 with their PHYs, the
  # Type-C controller of the Zero 3W, the PCIe PHY, PWM.
  PHY_SUN4I_USB = module;
  USB_MUSB_SUNXI = module;
  PHY_SUN60I_A733_USB2 = module;
  PHY_SUN60I_A733_COMBO = module;
  PHY_SUN60I_A733_PCIE_COMBO = module;
  USB_DWC3 = module;
  USB_DWC3_GENERIC_PLAT = module;
  TYPEC = module;
  TYPEC_TCPM = module;
  TYPEC_FUSB302 = module;
  PWM_SUN8I = module;

  # Audio: the I2S controllers, the HDMI transmitter's I2S input, the
  # sound cards of the device tree and the Bluetooth PCM link.
  SND_SUN4I_I2S = module;
  DRM_DW_HDMI_I2S_AUDIO = module;
  SND_SIMPLE_CARD = module;
  SND_SOC_BT_SCO = module;

  # Video decoding: Cedrus, stateless V4L2.
  VIDEO_SUNXI = yes;
  VIDEO_SUNXI_CEDRUS = module;

  # Camera: the IMX219 module of the camera connector. The CSIC driver
  # comes with its optional patch and is on by default once it applies.
  VIDEO_IMX219 = module;

  # Built in: U-Boot hands over WDT_CPUS running with 16 s on it, and the
  # driver has to take it over before the root is mounted.
  SUNXI_WATCHDOG = yes;
}
