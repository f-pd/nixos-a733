#!/usr/bin/env bash
# Markdown summary of how the patch stack went on a kernel release, from the
# lists the patched source carries (kernel/source.nix).
# Usage: patch-report.sh <patched-source> <kernel-version>
set -euo pipefail

src=${1:?no source}
version=${2:?no version}

total_base=$(jq '[.patches[] | select(.layer == "base")] | length' patches/index.json)
total_optional=$(jq '[.patches[] | select(.layer == "optional")] | length' patches/index.json)
upstream_base=$(grep -c '^base ' "$src/.a733-upstreamed" || true)
upstream_optional=$(grep -c '^optional ' "$src/.a733-upstreamed" || true)
skipped=$(grep -c . "$src/.a733-optional-skipped" || true)

echo "### Patches on Linux $version"
echo
echo "| Layer | Applied | Already upstream | Skipped |"
echo "|---|---|---|---|"
echo "| base | $((total_base - upstream_base)) | $upstream_base | 0 |"
echo "| optional | $((total_optional - upstream_optional - skipped)) | $upstream_optional | $skipped |"
if [ -s "$src/.a733-upstreamed" ]; then
  echo
  echo "Left out, already in the kernel:"
  sed 's/^\([a-z]*\) \(.*\)$/- `\2` (\1)/' "$src/.a733-upstreamed"
fi
if [ -s "$src/.a733-optional-skipped" ]; then
  echo
  echo "Optional, skipped because they do not apply (the features they add are missing from this build):"
  sed 's/^/- `/; s/$/`/' "$src/.a733-optional-skipped"
fi
