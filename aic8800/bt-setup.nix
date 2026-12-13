# a733-bt-setup: brings up the Bluetooth core of the AIC8800D80 on ttyS1 and
# attaches it as an H4 HCI (aic8800/bt-setup.c).
{ stdenv, lib }:
stdenv.mkDerivation {
  pname = "a733-bt-setup";
  version = "1";
  src = ./bt-setup.c;
  dontUnpack = true;
  buildPhase = ''
    runHook preBuild
    $CC -O2 -Wall -Wextra -Werror -o a733-bt-setup $src
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm755 a733-bt-setup $out/bin/a733-bt-setup
    runHook postInstall
  '';
  meta = {
    description = "Bring up the AIC8800D80 Bluetooth core on a UART as an H4 HCI";
    license = lib.licenses.gpl2Only;
    platforms = lib.platforms.linux;
    mainProgram = "a733-bt-setup";
  };
}
