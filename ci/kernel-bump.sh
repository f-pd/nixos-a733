#!/usr/bin/env bash
# Pins a newer kernel.org release in kernel/version.json, but only one on
# which the A733 base patches apply (or are already upstream).
#
# Candidates, newest first:
#   1. the latest stable release;
#   2. the newest release of the series pinned now (e.g. 7.3.y), which keeps
#      getting security fixes while the stack is not ready for the next series.
# Each newer candidate is pinned in turn and the patched source is built
# (nix build .#kernel-source: download and patch, no compile). The first one
# that builds stays pinned; a candidate that fails is reported and skipped.
#
# Writes to $GITHUB_OUTPUT:
#   changed=true|false  version=<pinned now>  blocked=<versions that failed>
# and, for each blocked version, $NOTES_DIR/<version>.md with the failing
# patch and the stable commits that may have taken its place.
set -euo pipefail

file=kernel/version.json
out=${GITHUB_OUTPUT:-/dev/stdout}

releases=$(curl -fsSL --retry 3 https://www.kernel.org/releases.json)
current=$(jq -r .version "$file")
series=$(echo "$current" | cut -d. -f1,2)

latest=$(echo "$releases" | jq -r .latest_stable.version)
in_series=$(echo "$releases" | jq -r --arg s "$series" '
  [.releases[] | select(.moniker == "stable" or .moniker == "longterm")
   | .version | select(startswith($s + "."))] | first // empty')

newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n1)" = "$1" ]; }

candidates=()
for v in "$latest" "$in_series"; do
  [ -n "$v" ] || continue
  newer "$v" "$current" || continue
  [[ " ${candidates[*]} " == *" $v "* ]] || candidates+=("$v")
done

# Logs and issue notes of the candidates, for the next workflow step.
notes=${NOTES_DIR:-$(mktemp -d)}
mkdir -p "$notes"

blocked=()
pinned=$current
cp "$file" "$file.orig"
for v in "${candidates[@]}"; do
  major=${v%%.*}
  url="https://cdn.kernel.org/pub/linux/kernel/v${major}.x/linux-${v}.tar.xz"
  hash=$(nix-prefetch-url --type sha256 "$url")
  jq --arg v "$v" --arg h "sha256:$hash" '.version = $v | .hash = $h' "$file.orig" > "$file"

  echo "::group::Patched source of Linux $v"
  if nix build -L .#kernel-source --no-link 2>&1 | tee "$notes/$v.log"; then
    echo "::endgroup::"
    echo "Linux $v: the base patches apply"
    pinned=$v
    break
  fi
  echo "::endgroup::"
  echo "Linux $v: the base patches do not apply, not pinned"
  blocked+=("$v")
  cp "$file.orig" "$file"

  # Hint for the issue: which stable commit may have taken the patch's place.
  failed=$(sed -n 's/.*a733: base patch \(.*\) neither applies.*/\1/p' "$notes/$v.log" | head -n1)
  if [ -n "$failed" ]; then
    {
      echo "Base patch \`$failed\` neither applies nor is already in the tree."
      echo
      ci/find-superseding.py "patches/base/$failed" "$current" "$v" || echo "(no hint: the stable history could not be read)"
    } > "$notes/$v.md"
  fi
done
rm -f "$file.orig"

{
  echo "version=$pinned"
  echo "blocked=${blocked[*]}"
  if [ "$pinned" = "$current" ]; then echo "changed=false"; else echo "changed=true"; fi
} >> "$out"

if [ "$pinned" = "$current" ]; then
  echo "Kernel stays at $current"
else
  echo "Kernel $current -> $pinned"
fi
