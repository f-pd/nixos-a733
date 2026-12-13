# Benchmarks for test images, not for hosts: a733-bench (tools/a733-bench.sh,
# the same measurements on every image, Debian included) and, on the
# mainline kernel, a733-npu-bench (tools/a733-npu-bench.py) with a quantized
# MobileNet run on the CPU and on the NPU through Mesa's Teflon delegate.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.a733;
  mainline = !(cfg.vendor.enable or false);

  # MobileNet v1 1.0 224, 8-bit quantized: the model Mesa's Teflon is
  # tested with.
  mobilenet = pkgs.fetchzip {
    url = "https://storage.googleapis.com/download.tensorflow.org/models/tflite/mobilenet_v1_1.0_224_quant_and_labels.zip";
    hash = "sha256-9II5lwRznsHwrKKGe8790BQiPvJPBGuIEkrb95BtpAI=";
    stripRoot = false;
  };

  npuBench = pkgs.writers.writePython3Bin "a733-npu-bench" {
    libraries = [
      pkgs.python3Packages.ai-edge-litert
      pkgs.python3Packages.numpy
    ];
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ../tools/a733-npu-bench.py);

  npuBenchWrapped = pkgs.writeShellApplication {
    name = "a733-npu-bench";
    runtimeEnv = {
      A733_BENCH_MODEL = "${mobilenet}/mobilenet_v1_1.0_224_quant.tflite";
      A733_BENCH_DELEGATE = "${pkgs.mesa}/lib/libteflon.so";
    };
    text = ''exec ${npuBench}/bin/a733-npu-bench "$@"'';
  };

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
        npuBenchWrapped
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
    the a733-bench and a733-npu-bench benchmarks, for test images
  '';

  config = lib.mkIf cfg.bench.enable {
    environment.systemPackages = [ bench ] ++ lib.optional mainline npuBenchWrapped;

    # Rusticl, Mesa's OpenCL, for clinfo and clpeak.
    hardware.graphics.extraPackages = lib.mkIf (mainline && cfg.gpu.enable) [ pkgs.mesa.opencl ];
  };
}
