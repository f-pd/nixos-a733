# AIC8800D80 Wi-Fi and Bluetooth firmware as AIC Semiconductor publishes it
# in linux-firmware: redistributable unchanged under LICENSE.aic. Only these
# files are fetched, from the tag pinned in sources.json, not the whole
# linux-firmware.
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
      name = "aic8800d80-${baseNameOf path}";
      inherit hash;
    };
in
stdenvNoCC.mkDerivation {
  pname = "aic8800d80-firmware";
  version = fw.tag;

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
    description = "AIC8800D80 Wi-Fi and Bluetooth firmware from linux-firmware";
    homepage = fw.url;
    license = lib.licenses.unfreeRedistributableFirmware;
    sourceProvenance = [ lib.sourceTypes.binaryFirmware ];
    platforms = lib.platforms.linux;
  };
}
