# Benchmarks for test images, not for hosts: a733-bench (tools/a733-bench.sh,
# the same measurements on every image, Debian included), with the GPU ones
# of the mainline kernel.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.a733;
  mainline = !(cfg.vendor.enable or false);

  bench = pkgs.writeShellApplication {
    name = "a733-bench";
    # Each test reports its own failure and the run goes on.
    bashOptions = [ "nounset" ];
    runtimeInputs =
      with pkgs;
      [
        sysbench
        fio
        clinfo
        clpeak
        vulkan-tools
        gst_all_1.gstreamer
      ]
      ++ lib.optionals mainline [
        vkmark
        glmark2
      ];
    runtimeEnv = {
      # videotestsrc and fakesink; the omx plugin comes from GST_PLUGIN_PATH_1_0.
      GST_PLUGIN_SYSTEM_PATH_1_0 = lib.makeSearchPath "lib/gstreamer-1.0" [
        pkgs.gst_all_1.gstreamer.out
        pkgs.gst_all_1.gst-plugins-base
      ];
    }
    // lib.optionalAttrs mainline {
      # Mesa's PowerVR Vulkan driver refuses to start without it.
      PVR_I_WANT_A_BROKEN_VULKAN_DRIVER = "1";
      # No Gallium driver for PowerVR: OpenGL ES (glmark2) and OpenCL go through Zink
      # on its Vulkan driver.
      RUSTICL_ENABLE = "zink";
    };
    text = builtins.readFile ../tools/a733-bench.sh;
  };
in
{
  options.hardware.a733.bench.enable = lib.mkEnableOption ''
    the a733-bench benchmarks, for test images
  '';

  config = lib.mkIf cfg.bench.enable {
    environment.systemPackages = [ bench ];

    # Rusticl, Mesa's OpenCL, for clinfo and clpeak.
    hardware.graphics.extraPackages = lib.mkIf (mainline && cfg.gpu.enable) [ pkgs.mesa.opencl ];
  };
}
