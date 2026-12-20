# Wi-Fi and Bluetooth of the Orange Pi Zero 3W on the mainline kernel: the
# AIC8800D80 of its Cdtech module, with the open driver of aic8800/ and the
# firmware AIC Semiconductor publishes in linux-firmware.
#
# Wi-Fi is on SDIO (mmc1), Bluetooth HCI on UART1 (ttyS1) as plain H4. The
# Bluetooth core takes its firmware from the Wi-Fi driver, over SDIO, so
# Bluetooth needs the Wi-Fi driver loaded. Both stay off until "radio on"
# (modules/radio.nix).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.a733;
  wifi = cfg.wifi.enable;
  bt = cfg.bluetooth.enable;
  driver = config.boot.kernelPackages.callPackage ../aic8800/driver.nix { };
  firmware = pkgs.callPackage ../aic8800/firmware.nix { };
  btSetup = pkgs.callPackage ../aic8800/bt-setup.nix { };
  modules = [
    "aic8800_fdrv"
    "aic8800_bsp"
  ];
in
{
  options.hardware.a733 = {
    wifi.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        AIC8800D80 Wi-Fi on the mainline kernel: the aic8800_bsp and
        aic8800_fdrv modules built from aic8800/ and their firmware from
        linux-firmware. Off until "radio on", which asks first whether the
        antenna is connected. Ignored with hardware.a733.vendor.enable,
        which has its own.
      '';
    };

    bluetooth.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        AIC8800D80 Bluetooth on the mainline kernel: the Wi-Fi driver loads
        its firmware over SDIO, then a733-bt-setup (aic8800/bt-setup.c)
        sends the core its vendor setup and attaches the HCI on ttyS1 as H4
        at 1.5 Mbaud. Loads the Wi-Fi driver even with
        hardware.a733.wifi.enable off. Off until "radio on". Ignored with
        hardware.a733.vendor.enable.
      '';
    };
  };

  imports = [ ./radio.nix ];

  config = lib.mkIf (!(cfg.vendor.enable or false) && (wifi || bt)) {
    hardware.a733.components = {
      "AIC8800 driver" = driver.version;
      "AIC8800 firmware" = "linux-firmware ${firmware.version}";
    };

    boot.extraModulePackages = [ driver ];
    hardware.firmware = [ firmware ];

    # The chip enumerates on mmc1 at every boot and both modules match it:
    # keep udev from loading them before "radio on". modprobe by name still
    # works, dependencies included.
    boot.blacklistedKernelModules = modules;
    boot.extraModprobeConfig = lib.optionalString (!bt) ''
      options aic8800_bsp bt_enable=0
    '';

    hardware.a733.radio = {
      # After a cold boot the chip enumerates on mmc1 but its function 2
      # does not answer CMD52, and aic8800_bsp times out (-110) before its
      # firmware. A power cycle of the card right before the modules load
      # brings it up: rebind the host, which switches vcc-wifi (WL_REG_ON).
      rebind = [
        {
          driver = "sunxi-mmc";
          device = "4021000.mmc";
        }
      ];
      load = [ "aic8800_fdrv" ];
      unload = modules;
      services = lib.optional bt "a733-bluetooth";
    };

    hardware.bluetooth.enable = lib.mkIf bt (lib.mkDefault true);

    systemd.services.a733-bluetooth = lib.mkIf bt {
      description = "Attach the AIC8800 Bluetooth core on ttyS1";
      # Started by "radio on", never at boot by itself: see modules/radio.nix.
      after = [ "bluetooth.service" ];
      path = [
        pkgs.coreutils
        pkgs.gnugrep
        config.hardware.bluetooth.package
      ];
      # The Bluetooth core boots from what aic8800_fdrv writes into the chip
      # over SDIO (patch, UART at 1.5 Mbaud with flow control): wait for the
      # Wi-Fi interface. BT_RST_N (PM2) is held low by the device tree.
      preStart = ''
        for _ in $(seq 30); do
          if [ -e /sys/module/aic8800_fdrv ] &&
            grep -qs . /sys/class/net/*/phy80211/name; then
            break
          fi
          sleep 1
        done
        if ! grep -qs . /sys/class/net/*/phy80211/name; then
          echo "aic8800_fdrv is not loaded or has no interface" >&2
          exit 1
        fi
      '';
      # a733-bt-setup sends the core its vendor setup, attaches the HCI on
      # the same open line and holds it: fail unless a controller shows up.
      postStart = ''
        for _ in $(seq 20); do
          timeout 2 btmgmt info 2>/dev/null | grep -q '^hci[0-9]' && exit 0
          sleep 0.5
        done
        echo "no Bluetooth controller after a733-bt-setup" >&2
        exit 1
      '';
      serviceConfig = {
        ExecStart = "${btSetup}/bin/a733-bt-setup /dev/ttyS1";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}
