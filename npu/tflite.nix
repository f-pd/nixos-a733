# TensorFlow Lite built from source with its CMake build, for its
# benchmark_model and label_image tools: the NPU is measured through Mesa's Teflon delegate
# (--external_delegate_path). XNNPACK and the GPU delegate are left out.
# CMake would download the dependencies; Nix fetches the same commits
# (sources.json) and hands them over as FETCHCONTENT_SOURCE_DIR_*.
{
  lib,
  stdenv,
  fetchgit,
  fetchzip,
  cmake,
  ninja,
  python3,
}:
let
  src' = lib.importJSON ./sources.json;
  git =
    name: s:
    fetchgit {
      inherit (s) url rev hash;
      name = "tflite-dep-${name}";
      fetchSubmodules = false;
    };
  archive =
    name: s:
    fetchzip {
      inherit (s) url hash;
      name = "tflite-dep-${name}";
    };
  deps = lib.mapAttrs git src'.deps // lib.mapAttrs archive src'.archives;
in
stdenv.mkDerivation {
  pname = "tensorflow-lite-benchmark";
  version = lib.removePrefix "v" src'.tensorflow.rev;

  src = fetchgit {
    inherit (src'.tensorflow) url rev hash;
    name = "tensorflow-source";
  };

  nativeBuildInputs = [
    cmake
    ninja
    python3
  ];

  # label_image misses the profile buffer its profiler calls.
  postPatch = ''
    substituteInPlace tensorflow/lite/examples/label_image/CMakeLists.txt \
      --replace-fail '  ''${TFLITE_SOURCE_DIR}/profiling/memory_info.cc' \
        '  ''${TFLITE_SOURCE_DIR}/profiling/memory_info.cc
      ''${TFLITE_SOURCE_DIR}/profiling/profile_buffer.cc'
  '';

  # The dependencies are built in place: give CMake writable copies.
  preConfigure = ''
    mkdir -p "$NIX_BUILD_TOP/deps"
    ${lib.concatStrings (
      lib.mapAttrsToList (name: dep: ''
        cp -r --no-preserve=mode ${dep} "$NIX_BUILD_TOP/deps/${name}"
        cmakeFlagsArray+=("-DFETCHCONTENT_SOURCE_DIR_${lib.toUpper name}=$NIX_BUILD_TOP/deps/${name}")
      '') deps
    )}
    cd tensorflow/lite
  '';

  cmakeFlags = [
    "-DFETCHCONTENT_FULLY_DISCONNECTED=ON"
    "-DTFLITE_ENABLE_XNNPACK=OFF"
    "-DTFLITE_ENABLE_GPU=OFF"
    # Some pinned dependencies still ask for CMake < 3.5.
    "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
  ];

  ninjaFlags = [
    "benchmark_model"
    "label_image"
  ];

  # label_image links "-lprotobuf" by name: the one built here.
  preBuild = ''
    export NIX_LDFLAGS="$NIX_LDFLAGS -L$PWD/_deps/protobuf-build"
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 tools/benchmark/benchmark_model examples/label_image/label_image -t $out/bin
    install -Dm444 ../examples/label_image/testdata/grace_hopper.bmp -t $out/share/tflite
    runHook postInstall
  '';

  meta = {
    description = "TensorFlow Lite benchmark_model and label_image, built from source";
    homepage = "https://ai.google.dev/edge/litert";
    license = lib.licenses.asl20;
    mainProgram = "benchmark_model";
    platforms = lib.platforms.linux;
  };
}
