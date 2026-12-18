#!/usr/bin/env bash
# Releases a green build of develop: release/<version> from the commit that
# was built, merged into main and back into develop, as by hand before.
# The commit that was built is released, not develop's head, which may have
# moved on during the build.
#
# Version: <kernel>-r<n>, the mainline kernel pinned in kernel/version.json
# and the number of the release on that kernel, from 1. A new kernel starts
# again from r1; nothing else in the version is written by hand.
#
# Prints the version released, or nothing when there is nothing to release.
# Usage: promote.sh <sha>
set -euo pipefail

sha=${1:?no commit}

git config user.name "Alessio Corsi"
git config user.email "alessio.corsi@gmail.com"
git fetch -q origin main develop

main_version=$(git show origin/main:VERSION | tr -d '[:space:]')
dev_version=$(git show "$sha:VERSION" | tr -d '[:space:]')
kernel=$(git show "$sha:kernel/version.json" | jq -r .version)

# Nothing but VERSION, the nixpkgs lock or text differs: nothing to
# release. The nightly nixpkgs bump alone does not make a release; it ships
# with the next kernel or change of the tree.
if git diff --quiet origin/main "$sha" -- . \
  ':(exclude)VERSION' ':(exclude)flake.lock' ':(exclude)*.md' ':(exclude)docs/**'; then
  echo "nothing to release in ${sha:0:7}: no change beyond nixpkgs or text" >&2
  exit 0
fi

# The last release on this kernel: main's version, or a tag of one that
# never reached main's VERSION.
last=0
for v in "$main_version" $(git ls-remote --tags --refs origin | sed -n 's|.*refs/tags/v||p'); do
  case "$v" in
    "$kernel"-r*)
      n=${v#"$kernel"-r}
      [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -gt "$last" ] && last=$n
      ;;
  esac
done
version="$kernel-r$((last + 1))"

branch="release/$version"
git checkout -q -B "$branch" "$sha"
if [ "$dev_version" != "$version" ]; then
  echo "$version" > VERSION
  git add VERSION
  git commit -q -m "chore(release): $version"
fi
# The README shows the release's version and components: rewrite it on the
# release branch so that main never shows stale values.
python3 ci/readme-versions.py
if ! git diff --quiet -- README.md; then
  git add README.md
  git commit -q -m "docs(readme): versions of $version"
fi

git checkout -q -B main origin/main
git merge -q --no-ff -m "Merge branch '$branch'" "$branch"
git checkout -q -B develop origin/develop
git merge -q --no-ff -m "Merge branch '$branch' into develop" "$branch"

# main first: if develop's push fails, the release still stands and the next
# release merges it back.
git push -q origin main
git push -q origin develop || echo "develop moved during the release; it gets the merge with the next one" >&2

echo "$version"
