# Latest stable kernel.org tarball with the A733 patches applied in two layers.
#
# base:     must apply. A failure stops the build.
# optional: applied when it applies cleanly, skipped otherwise. Skipped patches
#           are listed in .a733-optional-skipped at the root of the tree, which
#           CI turns into an issue.
{
  lib,
  stdenvNoCC,
  fetchurl,
  patch,
  writeText,
}:
let
  pin = lib.importJSON ./version.json;
  patches = import ../patches { inherit lib; };

  # One line per patch, store path and name. The lists go through files:
  # with a few hundred patches the commands no longer fit in the builder's
  # environment.
  series =
    layer: list:
    writeText "linux-a733-patches-${layer}" (lib.concatMapStrings (p: "${p.path} ${p.file}\n") list);

  # Patches whose fix reached this kernel in another form (patches/default.nix).
  superseded = p: p ? supersededIn && lib.versionAtLeast pin.version p.supersededIn.version;
  baseSeries = series "base" (lib.filter (p: !superseded p) patches.base);
  optionalSeries = series "optional" (lib.filter (p: !superseded p) patches.optional);
  supersededList = writeText "linux-a733-patches-superseded" (
    lib.concatMapStrings (p: "${p.layer} ${p.file}\t${p.supersededIn.by}\n") (
      lib.filter superseded patches.all
    )
  );
in
stdenvNoCC.mkDerivation {
  pname = "linux-a733-source";
  inherit (pin) version;

  src = fetchurl {
    url = "mirror://kernel/linux/kernel/v${lib.versions.major pin.version}.x/linux-${pin.version}.tar.xz";
    inherit (pin) hash;
  };

  nativeBuildInputs = [ patch ];

  # Each patch is first tried forward. When that fails, a reverse dry-run with
  # no fuzz tells whether the tree already holds every line the patch adds:
  # then the change was merged upstream (often a stable backport) and the
  # patch is left out instead of failing the build. Such patches are listed in
  # .a733-upstreamed, which CI turns into an issue so that the stack can drop
  # them. A patch that is only partly upstream fails both checks and stops
  # the build (base) or is skipped (optional): that needs a human.
  patchPhase = ''
    runHook prePatch
    : > .a733-optional-skipped
    : > .a733-upstreamed
    while IFS=$'\t' read -r entry by; do
      echo "a733: ''${entry#* } is superseded upstream by $by, left out"
      echo "$entry" >> .a733-upstreamed
    done < ${supersededList}

    # Fails when the patch neither applies nor is already in the tree.
    a733_try() {
      local layer=$1 path=$2 file=$3
      if patch -p1 --batch --forward --dry-run --silent < "$path" > /dev/null 2>&1; then
        echo "a733: applying $layer patch $file"
        patch -p1 --batch --forward --silent < "$path"
        return 0
      fi
      if patch -p1 --batch --reverse --fuzz=0 --dry-run --silent < "$path" > /dev/null 2>&1; then
        echo "a733: $layer patch $file is already in the tree, left out"
        echo "$layer $file" >> .a733-upstreamed
        return 0
      fi
      return 1
    }

    while read -r path file; do
      if ! a733_try base "$path" "$file"; then
        echo "a733: base patch $file neither applies nor is already in the tree:"
        patch -p1 --batch --forward --dry-run < "$path" || true
        exit 1
      fi
    done < ${baseSeries}
    while read -r path file; do
      if ! a733_try optional "$path" "$file"; then
        echo "a733: skipping optional patch $file, it does not apply"
        echo "$file" >> .a733-optional-skipped
      fi
    done < ${optionalSeries}
    find . -name '*.orig' -delete

    runHook postPatch
  '';

  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    cp -r . $out
    runHook postInstall
  '';

  passthru = {
    inherit (pin) version;
    patchIndex = patches.all;
  };
}
