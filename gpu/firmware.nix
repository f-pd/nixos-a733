# PowerVR BXM-4-64 firmware for the mainline powervr driver, as Imagination
# publishes it in its linux-firmware tree under LICENSE.powervr:
# redistributable unchanged. Runs on the GPU's own microcontroller; no open
# firmware for this core can draw yet. Only this file is fetched, from the
# commit pinned in sources.json.
{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  fw = (lib.importJSON ./sources.json).firmware;
  fetch =
    path: hash:
    fetchurl {
      url = "${fw.url}/-/raw/${fw.rev}/${path}";
      name = "powervr-${baseNameOf path}";
      inherit hash;
    };
in
stdenvNoCC.mkDerivation {
  pname = "powervr-bxm-4-64-firmware";
  version = "0-unstable-${builtins.substring 0 7 fw.rev}";

  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    ${lib.concatStrings (
      lib.mapAttrsToList (path: hash: ''
        install -Dm444 ${fetch path hash} $out/lib/firmware/${path}
      '') fw.files
    )}
    runHook postInstall
  '';

  meta = {
    description = "PowerVR BXM-4-64 GPU firmware from Imagination's linux-firmware";
    homepage = fw.url;
    license = lib.licenses.unfreeRedistributableFirmware;
    sourceProvenance = [ lib.sourceTypes.binaryFirmware ];
    platforms = lib.platforms.linux;
  };
}
