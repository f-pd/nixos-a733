# GPU and NPU of the A733 on the mainline kernel: the PowerVR BXM-4-64 with
# the kernel's powervr driver and Mesa's Vulkan driver, and the Vivante NPU
# with etnaviv and Mesa's Teflon TensorFlow Lite delegate.
#
# The GPU firmware is Imagination's, from gpu/ (redistributable binary, like
# the AIC8800 one). Mesa's PowerVR Vulkan driver is still experimental and
# only starts with PVR_I_WANT_A_BROKEN_VULKAN_DRIVER=1. No firmware is
# needed for the NPU.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.a733;
  firmware = pkgs.callPackage ../gpu/firmware.nix { };
  mesa = pkgs.callPackage ../gpu/mesa { };
in
{
  options.hardware.a733 = {
    gpu.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        PowerVR BXM-4-64 GPU on the mainline kernel: its firmware from
        Imagination's linux-firmware, and Mesa through hardware.graphics.
        Ignored with hardware.a733.vendor.enable, which has its own.
      '';
    };

    npu.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Vivante NPU on the mainline kernel through etnaviv. Mesa's Teflon
        delegate (libteflon.so in Mesa) runs TensorFlow Lite models on it.
        Ignored with hardware.a733.vendor.enable.
      '';
    };
  };

  config = lib.mkIf (!(cfg.vendor.enable or false)) (
    lib.mkMerge [
      {
        # Before the default of the NixOS module, after a host's own choice.
        hardware.graphics.package = lib.mkOverride 900 mesa;
        # Programs that open the first render node find the GPU there, not
        # the NPU.
        boot.extraModprobeConfig = "softdep etnaviv pre: powervr";
      }
      (lib.mkIf cfg.gpu.enable {
        hardware.a733.components = {
          "PowerVR firmware" = firmware.version;
          Mesa = mesa.version;
        };
        hardware.a733.drivers = [ "powervr" ];
        hardware.firmware = [ firmware ];
        hardware.graphics.enable = lib.mkDefault true;
      })
      (lib.mkIf cfg.npu.enable {
        hardware.a733.drivers = [ "etnaviv" ];
      })
    ]
  );
}
