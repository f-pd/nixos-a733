#!/usr/bin/env bash
# Releases a green build of develop: release/<version> from the commit that
# was built, merged into main and back into develop, as by hand before.
# The commit that was built is released, not develop's head, which may have
# moved on during the build.
#
# Version: VERSION on develop when someone raised it above main's, otherwise
# main's version with the patch number raised.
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

# Nothing but VERSION differs: nothing to release.
if git diff --quiet origin/main "$sha" -- . ':(exclude)VERSION'; then
  echo "main already holds ${sha:0:7}" >&2
  exit 0
fi

if [ "$dev_version" != "$main_version" ] &&
  [ "$(printf '%s\n%s\n' "$dev_version" "$main_version" | sort -V | tail -n1)" = "$dev_version" ]; then
  version=$dev_version
else
  IFS=. read -r major minor patch <<< "$main_version"
  version="$major.$minor.$((patch + 1))"
fi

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
